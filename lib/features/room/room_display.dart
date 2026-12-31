import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/season_theme.dart';
import '../../core/storage.dart';

const roomSceneNames = {
  'classic': '和室',
  'spring': '春樱',
  'summer': '夏夜',
  'autumn': '秋枫',
  'winter': '冬雪',
};
const roomSkyNames = {
  'night': '夜间',
  'day': '日间',
  'theme': '跟随网站明暗',
  'auto': '跟随时间',
};
const roomCharacterNames = {'live': 'Live2D 模型', 'art': '撑伞立绘', 'off': '仅看风景'};
const roomIllustration =
    'assets/images/wiki_entries_characters_yachiyo-tsukuyomi.webp';
const roomPortrait = 'assets/edition/room/portrait.webp';
const roomGuideAvatar = 'assets/edition/room/spring-avatar.webp';

@immutable
class RoomDisplay {
  const RoomDisplay({
    this.scene = 'classic',
    this.sky = 'theme',
    this.character = 'live',
    this.quick = true,
    this.right = false,
    this.bubble = 16,
    this.glass = 82,
    this.skipIntro = false,
  });
  final String scene, sky, character;
  final bool quick, right, skipIntro;
  final int bubble, glass;

  factory RoomDisplay.read(
    Map raw, {
    bool linked = false,
    bool studio = false,
  }) {
    String pick(String key, Iterable<String> options, String fallback) {
      final value = raw[key];
      return value is String && options.contains(value) ? value : fallback;
    }

    int integer(String key, int min, int max, int fallback) {
      final value = raw[key];
      return value is int && value >= min && value <= max ? value : fallback;
    }

    return RoomDisplay(
      scene: pick('scene', [
        'site',
        ...roomSceneNames.keys,
      ], linked ? 'site' : 'classic'),
      sky: pick(
        'sky',
        roomSkyNames.keys,
        linked
            ? 'auto'
            : studio
            ? 'night'
            : 'theme',
      ),
      character: studio
          ? 'live'
          : pick('character', roomCharacterNames.keys, 'live'),
      quick: raw['quick'] != false,
      right: raw['layout'] == 'right',
      bubble: integer('bubble', 14, 22, 16),
      glass: integer('glass', 72, 100, 82),
      skipIntro: raw['skipIntro'] == true,
    );
  }
  Map<String, dynamic> toJson() => {
    'scene': scene,
    'sky': sky,
    'character': character,
    'quick': quick,
    'layout': right ? 'right' : 'left',
    'bubble': bubble,
    'glass': glass,
    'skipIntro': skipIntro,
  };
  String effectiveScene(SiteSeason season) =>
      scene == 'site' ? season.name : scene;
  bool daylight(bool dark, {DateTime? time, bool? clockDay}) => switch (sky) {
    'theme' => !dark,
    'auto' => clockDay ?? roomDaytime(time ?? DateTime.now()),
    'day' => true,
    _ => false,
  };
  String image(SiteSeason season, bool day) {
    final name = effectiveScene(season);
    return name == 'classic'
        ? 'assets/edition/room/classic-${day ? 'day' : 'night'}.webp'
        : SeasonalArt(SiteSeason.values.byName(name)).room(day);
  }
}

/// Device preferences are independent of provider credentials and account data.
/// Opening the preview must not pin today's scene or the rehearsal lighting.
class RoomDisplayController extends ChangeNotifier {
  RoomDisplayController(this.storage);
  final RoomStorage storage;
  static const key = 'tsukuyomi_room_display_v1',
      introKey = 'tsukuyomi_room_intro_day';
  RoomDisplay value = const RoomDisplay();
  RoomDisplay get studio =>
      RoomDisplay.read(_raw, linked: _linked, studio: true);
  Map<String, dynamic> _raw = {};
  bool _linked = false, _disposed = false, failed = false, _restored = false;
  bool get restored => _restored;
  int _revision = 0;
  Future<void> _writes = Future.value();
  String _seen = '';
  bool _claimed = false;
  String _date(DateTime d) => '${d.year}-${d.month}-${d.day}';

  Future<void> restore() async {
    final revision = ++_revision;
    await _writes;
    Future<Map<String, dynamic>> read(String key) async {
      try {
        final data = jsonDecode(await storage.draft(key));
        if (data is Map<String, dynamic>) return data;
      } catch (_) {}
      return {};
    }

    final prefs = await read(key),
        ordinary = await read(SeasonThemeController.storageKey);
    String seen = '';
    try {
      seen = await storage.draft(introKey);
    } catch (_) {}
    if (_disposed || revision != _revision) return;
    _restored = true;
    _raw = prefs;
    _linked = ordinary.isNotEmpty;
    _seen = seen;
    value = RoomDisplay.read(_raw, linked: _linked);
    notifyListeners();
  }

  void linkSeason(bool linked) {
    if (_disposed || _linked == linked) return;
    _linked = linked;
    if (_raw['scene'] == null || _raw['sky'] == null) {
      value = RoomDisplay.read(_raw, linked: _linked);
      notifyListeners();
    }
  }

  Future<bool> update(Map<String, dynamic> changes) {
    if (_disposed) return Future.value(false);
    final revision = ++_revision;
    final next = {..._raw, ...changes};
    final display = RoomDisplay.read(next, linked: _linked);
    final valid = display.toJson();
    // A change to bubble size alone does not alter implicit light preferences.
    _raw = {
      for (final key in next.keys)
        if (valid.containsKey(key)) key: valid[key],
    };
    final encoded = jsonEncode(_raw);
    value = display;
    failed = false;
    final write = _writes.then((_) async {
      try {
        await storage.saveDraft(key, encoded);
        return true;
      } catch (_) {
        if (!_disposed && revision == _revision) {
          failed = true;
          notifyListeners();
        }
        return false;
      }
    });
    _writes = write.then((_) {});
    notifyListeners();
    return write;
  }

  bool claimWelcome({DateTime? now, bool reducedMotion = false}) {
    if (_disposed ||
        _claimed ||
        value.skipIntro ||
        reducedMotion ||
        _seen == _date(now ?? DateTime.now())) {
      return false;
    }
    _claimed = true;
    return true;
  }

  void finishWelcome({DateTime? now, bool shown = true}) {
    if (!_claimed) return;
    _claimed = false;
    if (!shown) return;
    _seen = _date(now ?? DateTime.now());
    unawaited(storage.saveDraft(introKey, _seen).catchError((_) {}));
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class RoomDisplayScope extends InheritedWidget {
  const RoomDisplayScope({
    super.key,
    required this.value,
    required super.child,
  });
  final RoomDisplay value;
  static RoomDisplay of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RoomDisplayScope>()?.value ??
      const RoomDisplay();
  @override
  bool updateShouldNotify(RoomDisplayScope oldWidget) =>
      oldWidget.value != value;
}
