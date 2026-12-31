import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/widgets.dart';

import 'storage.dart';

/// The site remembers one appearance choice per device. System is a mode, not
/// the current brightness. An explicit light/dark choice survives OS changes.
class AppThemeController extends ChangeNotifier {
  AppThemeController(this.storage, {Brightness? brightness})
    : _systemDark =
          (brightness ?? PlatformDispatcher.instance.platformBrightness) ==
          Brightness.dark;

  static const storageKey = 'app-theme';
  final RoomStorage storage;
  bool _systemDark, _disposed = false, _saved = true;
  String _mode = 'system';
  int _changes = 0, _readVersion = 0, _pending = 0;
  Future<void>? _restoreFuture;
  Future<void> _pendingSave = Future.value();
  bool get dark => _mode == 'system' ? _systemDark : _mode == 'dark';
  String get mode => _mode;
  bool get saved => _saved;
  String _normalize(String value) =>
      value == 'dark' || value == 'light' ? value : 'system';

  void updateBrightness(Brightness brightness) {
    if (_disposed) return;
    final before = dark;
    _systemDark = brightness == Brightness.dark;
    if (dark != before) notifyListeners();
  }

  Future<void> restore() => _restoreFuture ??= _read(initial: true);

  Future<void> resume(Brightness brightness) async {
    updateBrightness(brightness);
    if (_disposed || _pending != 0 || !_saved) return;
    await _read();
  }

  Future<void> _read({bool initial = false}) async {
    if (_disposed || (initial && _changes != 0)) return;
    final revision = _changes, read = ++_readVersion;
    String value;
    try {
      value = await storage.draft(storageKey);
    } catch (_) {
      return;
    }
    if (_disposed || _changes != revision || _readVersion != read) return;
    final next = _normalize(value);
    if (next != _mode) {
      _mode = next;
      notifyListeners();
    }
  }

  Future<bool> toggle() => setDark(!dark);
  Future<bool> setDark(bool value) => select(value ? 'dark' : 'light');
  Future<bool> select(String requested) {
    if (_disposed) return Future.value(false);
    final value = _normalize(requested);
    final revision = ++_changes;
    final changed = _mode != value || !_saved;
    _mode = value;
    _saved = true;
    _pending++;
    // Enqueue before notifying. A listener may immediately choose a new mode.
    final result = _pendingSave.then((_) async {
      var success = true;
      try {
        await storage.saveDraft(storageKey, value);
      } catch (_) {
        success = false;
      }
      _pending--;
      if (!_disposed && _changes == revision && _saved != success) {
        _saved = success;
        notifyListeners();
      }
      return success;
    });
    _pendingSave = result.then((_) {});
    if (changed) notifyListeners();
    return result;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class AppThemeScope extends InheritedNotifier<AppThemeController> {
  const AppThemeScope({
    super.key,
    required AppThemeController controller,
    required super.child,
  }) : super(notifier: controller);
  static AppThemeController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppThemeScope>()?.notifier;
}
