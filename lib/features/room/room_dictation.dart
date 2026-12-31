import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:speech_to_text/speech_to_text.dart';

String joinDictation(String base, String addition) {
  final clean = addition.trim();
  if (clean.isEmpty) return base;
  final prefix = base.trimRight();
  final space =
      RegExp('[A-Za-z0-9]\$').hasMatch(prefix) &&
      RegExp('^[A-Za-z0-9]').hasMatch(clean);
  return prefix + (space ? ' ' : '') + clean;
}

abstract interface class RoomDictation {
  Future<void> start({
    required String language,
    required ValueChanged<String> onText,
    required ValueChanged<String?> onDone,
  });
  Future<void> stop();
  Future<void> cancel();
}

/// The OS owns recognition and permissions. Partial results replace the last
/// hypothesis. They never go through the chat transport and never trigger send.
class DeviceDictation implements RoomDictation {
  final _speech = SpeechToText();
  static DeviceDictation? _owner;
  static Future<void> _cancelled = Future.value();
  ValueChanged<String?>? _onDone;
  Timer? _deadline;
  int _id = 0;
  bool _active(int id) => _owner == this && _id == id && _onDone != null;
  static const _unsupported = '此设备暂不支持语音输入，可以用输入法自带的语音键。';
  static const _permission = '无法使用麦克风或语音识别，请检查设备权限。';
  static const _retry = '语音输入没有成功，请再试一次。';
  static void _status(String status) {
    if (status == SpeechToText.doneStatus) _owner?._end(null);
  }

  void _end(String? error) {
    final done = _onDone;
    _onDone = null;
    _deadline?.cancel();
    if (_owner == this) _owner = null;
    done?.call(error);
  }

  @override
  Future<void> start({
    required String language,
    required ValueChanged<String> onText,
    required ValueChanged<String?> onDone,
  }) async {
    if (_owner != null) {
      onDone('语音输入正在使用中。');
      return;
    }
    if (![
      TargetPlatform.android,
      TargetPlatform.iOS,
      TargetPlatform.macOS,
      TargetPlatform.windows,
    ].contains(defaultTargetPlatform)) {
      onDone(_unsupported);
      return;
    }
    _owner = this;
    final id = ++_id;
    _onDone = onDone;
    try {
      await _cancelled;
      if (!_active(id)) return;
      final ok = await _speech.initialize(
        onStatus: _status,
        onError: (failure) {
          _owner?._end(switch (failure.errorMsg) {
            'error_permission' || 'error_audio' => _permission,
            'error_no_match' || 'error_speech_timeout' => '没有听清，请再说一次。',
            'error_language_not_supported' ||
            'error_language_unavailable' => _unsupported,
            _ => _retry,
          });
        },
      );
      if (!_active(id)) return;
      if (!ok) {
        _end(_permission);
        return;
      }
      final requested = switch (language) {
        'en' => 'en_US',
        'ja' => 'ja_JP',
        _ => 'zh_CN',
      };
      var target = requested;
      try {
        final available = await _speech.locales();
        String normalized(String locale) =>
            locale.replaceAll('-', '_').toLowerCase();
        final matches = available.where(
          (v) =>
              normalized(v.localeId).split('_').first ==
              normalized(requested).split('_').first,
        );
        if (matches.isNotEmpty) {
          target = matches
              .firstWhere(
                (v) => normalized(v.localeId) == normalized(requested),
                orElse: () => matches.first,
              )
              .localeId;
        }
      } catch (_) {}
      if (!_active(id)) return;
      await _speech.listen(
        listenOptions: SpeechListenOptions(
          localeId: target,
          listenMode: ListenMode.dictation,
          cancelOnError: true,
          listenFor: const Duration(minutes: 2),
          pauseFor: const Duration(seconds: 6),
        ),
        onResult: (result) {
          if (_active(id)) onText(result.recognizedWords);
        },
      );
      if (!_active(id)) return;
      _deadline = Timer(const Duration(seconds: 123), () {
        if (_active(id)) unawaited(stop());
      });
    } catch (_) {
      if (_active(id)) _end(_retry);
    }
  }

  @override
  Future<void> stop() async {
    if (_owner != this) return;
    final id = _id;
    _deadline?.cancel();
    _deadline = Timer(const Duration(seconds: 3), () {
      if (_active(id)) _end(null);
    });
    try {
      await _speech.stop();
    } catch (_) {
      if (_active(id)) _end(_retry);
    }
  }

  @override
  Future<void> cancel() async {
    if (_owner != this) return;
    _deadline?.cancel();
    _owner = null;
    _onDone = null;
    _id++;
    if (_speech.isAvailable) {
      _cancelled = _speech.cancel().catchError((_) {});
      await _cancelled;
    }
  }
}
