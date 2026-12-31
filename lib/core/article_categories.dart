import 'dart:async';

import 'site_client.dart';

/// Foreground subscription matching useArticleCategories.js. Each route owns
/// one cancellable long poll. A stale request can never roll the list back.
class ArticleCategoryWatch {
  ArticleCategoryWatch(this.onChange);
  final void Function(List<Map<String, dynamic>>) onChange;
  SiteDataService? _api;
  String _site = '', _revision = '';
  bool _visible = false, _disposed = false, _snapshot = false;
  Duration _retry = const Duration(seconds: 1);
  List<Map<String, dynamic>> _rows = const [];
  Timer? _timer;
  Completer<void>? _abort;
  int _epoch = 0;

  static String _version(Map<String, dynamic> doc) {
    final rev = doc['revision']?.toString() ?? '';
    if (doc['success'] == false ||
        doc['data'] is! List ||
        !RegExp(r'^[1-9]\d*$').hasMatch(rev)) {
      return '';
    }
    return rev;
  }

  bool _apply(Map<String, dynamic> doc) {
    final revision = _version(doc);
    if (revision.isEmpty) {
      throw const FormatException('Invalid category response');
    }
    if (_revision.isNotEmpty &&
        BigInt.parse(revision) <= BigInt.parse(_revision)) {
      return false;
    }
    final rows = <Map<String, dynamic>>[];
    for (final item in doc['data'] as List) {
      if (item is! Map || item['name'] is! String) {
        throw const FormatException('Invalid category item');
      }
      rows.add(Map<String, dynamic>.unmodifiable(item));
    }
    _rows = List.unmodifiable(rows);
    _revision = revision;
    return true;
  }

  /// Older servers may have no revision. Still present their initial list.
  List<Map<String, dynamic>> seed(
    SiteDataService api,
    String site,
    Map<String, dynamic> doc,
  ) {
    if (_disposed) return const [];
    if (_site != site || !identical(api, _api)) {
      reset();
      _site = site;
      _api = api;
    }
    if (_version(doc).isEmpty) {
      if (_revision.isNotEmpty) return _rows;
      final data = doc['data'];
      return data is List
          ? [
              for (final item in data.whereType<Map>())
                Map<String, dynamic>.from(item),
            ]
          : const [];
    }
    _apply(doc);
    _schedule(const Duration(milliseconds: 800));
    return _rows;
  }

  void reset() {
    _stop();
    _api = null;
    _site = _revision = '';
    _rows = const [];
    _retry = const Duration(seconds: 1);
    _snapshot = false;
  }

  set visible(bool value) {
    if (_visible == value || _disposed) return;
    _visible = value;
    if (value) {
      _schedule(Duration.zero);
    } else {
      _stop();
    }
  }

  void _stop() {
    _epoch++;
    _timer?.cancel();
    _timer = null;
    final abort = _abort;
    _abort = null;
    if (abort != null && !abort.isCompleted) abort.complete();
  }

  void _schedule(Duration wait) {
    if (_disposed ||
        !_visible ||
        _api == null ||
        _revision.isEmpty ||
        _timer != null ||
        _abort != null) {
      return;
    }
    _timer = Timer(wait, () {
      _timer = null;
      unawaited(_poll());
    });
  }

  Future<void> _poll() async {
    final epoch = _epoch, api = _api!, abort = _abort = Completer<void>();
    final revision = _snapshot ? '' : _revision;
    var delay = const Duration(milliseconds: 100);
    try {
      final doc = await (api is SiteClient
          ? api.categoryChanges(_site, revision, abort)
          : api.request(
              _site,
              'GET',
              revision.isEmpty
                  ? '/api/article-categories'
                  : '/api/article-categories/changes?revision=$revision',
            ));
      if (_epoch != epoch) return;
      final changed = _apply(doc);
      _snapshot = false;
      _retry = const Duration(seconds: 1);
      if (revision.isEmpty || !changed) {
        delay = const Duration(milliseconds: 800);
      }
      if (changed) onChange(_rows);
    } catch (_) {
      if (_epoch != epoch) return;
      _snapshot = true;
      delay = _retry;
      _retry = Duration(seconds: (_retry.inSeconds * 2).clamp(1, 30));
    } finally {
      if (_epoch == epoch) {
        _abort = null;
        _schedule(delay);
      }
    }
  }

  void dispose() {
    _disposed = true;
    reset();
  }
}
