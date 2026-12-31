import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../core/models.dart';
import 'edition_actions.dart';
import 'site_widgets.dart';

const plazaFilters = {
  'latest': '最新',
  'hot': '高赞',
  'replied': '有回复',
  'mine': '我的',
  'saved': '已收藏',
};
const plazaCategories = {'': '全部', 'creative': '创作', 'chat': '闲聊'};

String plazaPageUrl({
  required int page,
  required String category,
  required String search,
  required String sort,
  required String tag,
  String? anchor,
}) {
  final query = Uri(
    queryParameters: {
      'view': 'plaza',
      'limit': '8',
      'page': '$page',
      'sort': plazaFilters.containsKey(sort) ? sort : 'latest',
      if (category.isNotEmpty && plazaCategories.containsKey(category))
        'category': category,
      if (search.trim().isNotEmpty)
        'q': String.fromCharCodes(search.trim().runes.take(120)),
      if (tag.isNotEmpty) 'tag': tag,
      if (anchor != null && RegExp(r'^[1-9]\d*$').hasMatch(anchor))
        'anchor_id': anchor,
    },
  ).query;
  return '/api/messages?$query';
}

/// Older installations and public snapshots return an unpaged flat list.
/// Only those results need the client-side filtering and slicing fallback.
Map<String, dynamic> normalizePlazaPage(Map<String, dynamic> payload) {
  final page = mapOf(payload['data']);
  if (page['messages'] is! List) return payload;
  return {
    ...payload,
    'data': page['messages'],
    'activity': page['activity'],
    'pagination': page['pagination'],
    'anchor_id': page['anchor_id'],
    'paged': true,
  };
}

/// Account-only reactions are kept outside all public feed snapshots.
class PlazaReactions {
  PlazaReactions(this.owner, this.changed);
  final EditionSession owner;
  final VoidCallback changed;
  final liked = <String>{},
      saved = <String>{},
      loaded = <String>{},
      pending = <String>{};
  final counts = <String, int>{};
  final _writes = <String, int>{};
  final _reads = <String, Future<void>>{};
  bool closed = false;
  bool get active =>
      !closed &&
      owner.current &&
      !owner.controller.sessionExpired &&
      owner.controller.account != null;
  void close() {
    closed = true;
    liked.clear();
    saved.clear();
    counts.clear();
    loaded.clear();
    pending.clear();
  }

  bool has(Map row, {bool save = false, bool savedPage = false}) {
    final id = textOf(row, 'id');
    if (loaded.contains(id)) return (save ? saved : liked).contains(id);
    return save
        ? row['viewer_saved'] == true || savedPage
        : row['viewer_liked'] == true;
  }

  Future<void> hydrate(Iterable<Map> rows) async {
    if (!active) return;
    final ids = rows
        .map((r) => textOf(r, 'id'))
        .where((id) => id.isNotEmpty && !pending.contains(id))
        .toSet()
        .toList();
    for (var i = 0; i < ids.length && active; i += 64) {
      final batch = ids.sublist(i, math.min(i + 64, ids.length));
      final request = _refetch(batch);
      for (final id in batch) {
        _reads[id] = request;
      }
      try {
        await request;
      } finally {
        for (final id in batch) {
          if (identical(_reads[id], request)) _reads.remove(id);
        }
      }
    }
  }

  int generation = 0;
  final _stamps = <String, int>{};
  Future<void> _refetch(List<String> ids) async {
    final rev = ++generation;
    final before = {for (final id in ids) id: _writes[id]};
    for (final id in ids) {
      _stamps[id] = rev;
    }
    try {
      final result = await owner.request(
        'GET',
        '/api/messages/liked?ids=${Uri.encodeQueryComponent(ids.join(","))}&details=1',
      );
      if (!active || result['data'] is! List) return;
      final likes = (result['data'] as List).map((v) => '$v').toSet();
      final saves = (result['saved'] as List?)?.map((v) => '$v').toSet();
      for (final id in ids) {
        if (_stamps[id] != rev ||
            pending.contains(id) ||
            before[id] != _writes[id]) {
          continue;
        }
        loaded.add(id);
        if (likes.contains(id)) {
          liked.add(id);
        } else {
          liked.remove(id);
        }
        if (saves != null) {
          if (saves.contains(id)) {
            saved.add(id);
          } else {
            saved.remove(id);
          }
        }
      }
      changed();
    } catch (_) {
      /* Public replies remain readable. Retry before mutation. */
    }
  }

  Future<bool?> toggle(Map row, {required bool save}) async {
    final id = textOf(row, 'id');
    if (!active || pending.contains(id) || id.isEmpty) return null;
    final read = _reads[id];
    if (read != null) {
      await read;
    } else if (!loaded.contains(id)) {
      await hydrate([row]);
    }
    if (!active || pending.contains(id)) return null;
    if (!loaded.contains(id)) throw const ApiFailure('状态读取失败，请重试');
    final add = !has(row, save: save);
    pending.add(id);
    _writes[id] = (_writes[id] ?? 0) + 1;
    changed();
    try {
      final result = await owner.request(
        add ? 'POST' : 'DELETE',
        '/api/messages/${Uri.encodeComponent(id)}/${save ? "bookmark" : "like"}',
      );
      if (!active) return null;
      final data = mapOf(result['data']);
      final confirmed = data[save ? 'bookmarked' : 'viewer_liked'];
      if (confirmed is! bool) throw const ApiFailure('未能确认操作状态，请重试');
      final set = save ? saved : liked;
      if (confirmed) {
        set.add(id);
      } else {
        set.remove(id);
      }
      if (!save) {
        counts[id] = editionInt(
          data['like_count'],
          editionInt(row['like_count']),
        );
      }
      return confirmed;
    } catch (_) {
      loaded.remove(id);
      rethrow;
    } finally {
      pending.remove(id);
      if (active) changed();
    }
  }
}
