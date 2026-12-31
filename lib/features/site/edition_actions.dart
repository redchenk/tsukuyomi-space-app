import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'edition_session.dart';
import '../../core/site_localization.dart';
import '../room/room_controller.dart';
import 'site_widgets.dart';

export 'edition_session.dart';

int editionInt(dynamic value, [int fallback = 0]) =>
    value is num ? value.toInt() : int.tryParse('$value') ?? fallback;
String editionArticlePath(Map item) {
  final id = Uri.encodeComponent(textOf(item, 'id'));
  final slug = Uri.encodeComponent(textOf(item, 'slug'));
  return id.isEmpty ? '/stage' : '/articles/$id${slug.isEmpty ? '' : '/$slug'}';
}

String editionLoginPath(String redirect) =>
    '/login?redirect=${Uri.encodeComponent(redirect)}';

void editionMessage(BuildContext context, String message) {
  if (context.mounted) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: SiteText(message)));
  }
}

typedef ReactionKey = ({bool image, String id});

class ViewerReaction extends ChangeNotifier {
  ViewerReaction(Map row)
    : likes = editionInt(row['like_count'] ?? row['likes']),
      liked = (row['viewer_liked'] ?? row['liked']) == true,
      saved = (row['viewer_bookmarked'] ?? row['bookmarked']) == true;
  bool liked, saved, ready = false, pending = false;
  int likes;
  Completer<void>? loading;
  void changed() => notifyListeners();
}

/// Batch the buttons built in one frame. A tile and a story row showing the
/// same work subscribe to one record. Never guess a DELETE on a failed read.
class EditionActions {
  EditionActions(this.c, this.onGo) : session = EditionSession(c);
  final RoomController c;
  final ValueChanged<String> onGo;
  final EditionSession session;
  final Map<ReactionKey, ViewerReaction> _states = {};
  final Set<ReactionKey> _queue = {};
  bool _disposed = false;
  bool get current => !_disposed && session.current;

  ViewerReaction entry(ReactionKey key, Map row) {
    return _states.putIfAbsent(key, () {
      final state = ViewerReaction(row);
      if (c.account != null && key.id.isNotEmpty) _enqueue(key, state);
      return state;
    });
  }

  void _enqueue(ReactionKey key, ViewerReaction state) {
    if (!current || state.loading != null || state.pending) return;
    state.loading = Completer<void>();
    if (_queue.isEmpty) scheduleMicrotask(_flush);
    _queue.add(key);
  }

  Future<void> _flush() async {
    if (!current) return;
    final pending = _queue.toList();
    _queue.clear();
    for (final image in [false, true]) {
      final keys = pending.where((k) => k.image == image).toList();
      for (var start = 0; start < keys.length; start += 48) {
        final batch = keys.sublist(start, math.min(start + 48, keys.length));
        unawaited(_fetch(batch, image));
      }
    }
  }

  Future<void> _fetch(List<ReactionKey> batch, bool image) async {
    final ids = batch.map((k) => Uri.encodeComponent(k.id)).join(',');
    try {
      final data = await session
          .get(
            image
                ? '/api/assets/gallery-likes?ids=${Uri.encodeQueryComponent(batch.map((k) => k.id).join(','))}&details=1'
                : '/api/user/article-reactions?ids=$ids',
          )
          .timeout(const Duration(seconds: 10));
      if (!current) return;
      for (final row in rowsOf(data)) {
        final key = (image: image, id: textOf(row, 'id'));
        if (!batch.contains(key)) continue;
        final entry = _states[key];
        if (entry == null || entry.pending) continue;
        entry
          ..ready = true
          ..liked = (row[image ? 'viewer_liked' : 'liked'] == true)
          ..saved = (row[image ? 'viewer_bookmarked' : 'bookmarked'] == true)
          ..likes = editionInt(row['like_count'], entry.likes);
      }
    } catch (_) {
      // The work stays readable. The next explicit tap retries the read.
    } finally {
      if (!_disposed) {
        for (final key in batch) {
          final state = _states[key];
          state?.loading?.complete();
          state?.loading = null;
          if (current) state?.changed();
        }
      }
    }
  }

  Future<void> toggle(
    BuildContext context,
    ReactionKey key, {
    required bool save,
    required String destination,
    void Function(bool)? onChanged,
  }) async {
    if (!current) return;
    if (c.account == null || c.sessionExpired) {
      onGo(editionLoginPath(destination));
      return;
    }
    final item = _states[key];
    if (item == null || item.pending) return;
    if (!item.ready) {
      _enqueue(key, item);
      await item.loading?.future;
      if (!current || !context.mounted || item.pending) return;
      if (!item.ready) {
        editionMessage(context, '状态读取失败，请重试');
        return;
      }
    }
    final add = !(save ? item.saved : item.liked);
    final id = Uri.encodeComponent(key.id);
    final path = key.image
        ? '/api/assets/gallery/$id/${save ? "bookmark" : "like"}'
        : '/api/user/${save ? "bookmarks" : "article-likes"}/$id';
    item
      ..pending = true
      ..changed();
    try {
      final response = await session.request(add ? 'POST' : 'DELETE', path);
      if (!current) return;
      final data = mapOf(response['data']);
      final field =
          '${key.image ? "viewer_" : ""}${save ? "bookmarked" : "liked"}';
      final confirmed = data[field] is bool ? data[field] as bool : add;
      if (save) {
        item.saved = confirmed;
      } else {
        item.likes = editionInt(
          data[key.image ? 'like_count' : 'count'],
          math.max(
            0,
            item.likes +
                (confirmed == item.liked
                    ? 0
                    : confirmed
                    ? 1
                    : -1),
          ),
        );
        item.liked = confirmed;
      }
      if (context.mounted) onChanged?.call(confirmed);
    } catch (e) {
      if (current && context.mounted) editionMessage(context, '$e');
      // A dropped response may have been applied. Read again before retry.
      item.ready = false;
    } finally {
      if (current) {
        item
          ..pending = false
          ..changed();
      }
    }
  }

  void dispose() {
    _disposed = true;
    for (final entry in _states.values) {
      entry.loading?.complete();
      entry.dispose();
    }
    _states.clear();
    _queue.clear();
  }
}

class EditionFeed extends StatefulWidget {
  const EditionFeed({
    super.key,
    required this.controller,
    required this.onGo,
    required this.child,
  });
  final RoomController controller;
  final ValueChanged<String> onGo;
  final Widget child;
  static Widget bind(EditionActions actions, Widget child) =>
      _FeedScope(actions: actions, child: child);
  static EditionActions of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_FeedScope>()!.actions;
  @override
  State<EditionFeed> createState() => _EditionFeedState();
}

class _EditionFeedState extends State<EditionFeed> {
  late EditionActions actions = EditionActions(widget.controller, widget.onGo);
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_sync);
  }

  @override
  void didUpdateWidget(EditionFeed oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_sync);
      widget.controller.addListener(_sync);
    }
    if (!actions.current || oldWidget.controller != widget.controller) {
      _replace();
    }
  }

  void _sync() {
    if (mounted && !actions.current) setState(_replace);
  }

  void _replace() {
    actions.dispose();
    actions = EditionActions(widget.controller, widget.onGo);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_sync);
    actions.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _FeedScope(actions: actions, child: widget.child);
}

class _FeedScope extends InheritedWidget {
  const _FeedScope({required this.actions, required super.child});
  final EditionActions actions;
  @override
  bool updateShouldNotify(_FeedScope oldWidget) => actions != oldWidget.actions;
}
