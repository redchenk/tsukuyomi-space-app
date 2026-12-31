import 'dart:async';

import '../../core/storage.dart';

/// Views of a single document share the read/compare/write queue, but each
/// instance remembers only the version that this editor actually opened.
final class ArticleDraftStore {
  ArticleDraftStore(this.storage, this.key);
  final RoomStorage storage;
  final String key;
  String? _expected;
  static final _queues = Expando<Map<String, Future<void>>>();

  Future<T> _serial<T>(Future<T> Function() run) async {
    final jobs = _queues[storage] ??= <String, Future<void>>{};
    final previous = jobs[key];
    final done = Completer<void>();
    jobs[key] = done.future;
    try {
      if (previous != null) await previous;
      return await run();
    } finally {
      if (identical(jobs[key], done.future)) jobs.remove(key);
      done.complete();
    }
  }

  Future<String> open() =>
      _serial(() async => _expected = await storage.draft(key));
  Future<bool> write(String value) => _serial(() async {
    final stored = await storage.draft(key);
    if (_expected == null || stored != _expected) return false;
    if (stored != value) await storage.saveDraft(key, value);
    _expected = value;
    return true;
  });
}
