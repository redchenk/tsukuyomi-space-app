import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../core/storage.dart';

const rehearsalFaces = {
  'neutral': ('自然', 'Neutral', '自然'),
  'smile': ('微笑', 'Smile', '笑顔'),
  'bsmile': ('害羞', 'Shy', '照れる'),
  'tears': ('泪光', 'Tears', '涙'),
};
const rehearsalPoses = {
  'nod': ('点头', 'Nod', 'うなずく'),
  'shake_head': ('摇头', 'Shake', '首を振る'),
  'lean_in': ('靠近', 'Lean', '前傾'),
  'sway': ('轻晃', 'Sway', '揺れる'),
  'lean_left': ('左倾', 'Left', '左へ'),
  'lean_right': ('右倾', 'Right', '右へ'),
  'bounce': ('轻跳', 'Bounce', '弾む'),
  'emphasis': ('强调', 'Hit', '強調'),
};

/// Only the five rehearsal controls are shared across visits. Stage lighting
/// is a temporary override of RoomDisplay, never a room preference write.
class StudioControls extends ChangeNotifier {
  StudioControls(this.storage);
  final RoomStorage storage;
  static const key = 'tsukuyomi.studio.controls';
  int scale = 100, intensity = 70, hold = 2400;
  String expression = 'neutral', pose = 'nod';
  bool? saved;
  bool _closed = false;
  int _revision = 0;
  Future<void> _writes = Future.value();
  Future<void> get pending => _writes;
  Map<String, dynamic> get sample => {
    'expression': expression,
    'bodyPose': pose,
    'intensity': intensity / 100,
    'durationMs': hold,
  };

  // Send only normalized actions. Supplying bodyPose as well would cause a
  // second motion in clients that also implement the legacy actuator.
  Map<String, dynamic> command({bool faceOnly = false}) => {
    'expression': expression,
    'expressionMix': [
      {'expression': expression, 'weight': 1.0},
    ],
    if (!faceOnly)
      'behaviorActions': [
        {'type': pose, 'durationMs': hold, 'intensity': intensity / 100},
      ],
    'intensity': intensity / 100,
    'durationMs': hold,
  };

  Future<void> restore() async {
    final revision = _revision;
    try {
      final raw = await storage.draft(key);
      if (raw.isEmpty || revision != _revision || _closed || revision != 0) {
        return;
      }
      final map = jsonDecode(raw);
      if (map is! Map) return;
      int getInt(String key, int low, int high, int fallback) {
        final n = map[key];
        return n is int && n >= low && n <= high ? n : fallback;
      }

      scale = getInt('scale', 66, 145, 100);
      intensity = getInt('intensity', 10, 100, 70);
      hold = getInt('hold', 1000, 8000, 2400);
      if (rehearsalFaces.containsKey(map['expression'])) {
        expression = map['expression'];
      }
      if (rehearsalPoses.containsKey(map['pose'])) pose = map['pose'];
      notifyListeners();
    } catch (_) {
      /* A bad preference never prevents local animation. */
    }
  }

  void zoom(int next) {
    scale = next.clamp(66, 145);
    remember();
  }

  void adjust({int? strength, int? duration}) {
    intensity = (strength ?? intensity).clamp(10, 100);
    hold = (duration ?? hold).clamp(1000, 8000);
    remember();
  }

  void remember() {
    if (_closed) return;
    final revision = ++_revision;
    final raw = jsonEncode({
      'scale': scale,
      'intensity': intensity,
      'hold': hold,
      'expression': expression,
      'pose': pose,
    });
    _writes = _writes.then((_) async {
      if (revision != _revision) return;
      bool ok;
      try {
        await storage.saveDraft(key, raw);
        ok = true;
      } catch (_) {
        ok = false;
      }
      if (!_closed && revision == _revision && saved != ok) {
        saved = ok;
        notifyListeners();
      }
    });
    notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}
