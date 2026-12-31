import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

import '../room/room_controller.dart';
import 'edition_actions.dart';
import 'site_widgets.dart';

/// Mirror the journal's attribution window in memory. A background page, a
/// cached page or a recycled session must never count as a visible story.
class StageDiscovery extends StatefulWidget {
  const StageDiscovery({
    super.key,
    required this.controller,
    required this.scroll,
    required this.query,
    required this.articles,
    required this.builder,
    required this.online,
  });
  final RoomController controller;
  final ScrollController scroll;
  final Map<String, dynamic> query;
  final List<Map<String, dynamic>> articles;
  final Widget Function(Map<String, dynamic> article) builder;
  final bool online;
  static final _recent =
      Expando<
        Map<String, ({EditionSession session, String token, DateTime time})>
      >();
  static String? attribution(RoomController c, String id) {
    final item = _recent[c]?[id];
    if (item == null || !item.session.current) return null;
    final age = DateTime.now().difference(item.time);
    return !age.isNegative && age < const Duration(minutes: 20)
        ? item.token
        : null;
  }

  @override
  State<StageDiscovery> createState() => _StageDiscoveryState();
}

class _StageDiscoveryState extends State<StageDiscovery>
    with WidgetsBindingObserver {
  final keys = <int, GlobalKey>{};
  final pending = <int, Timer>{};
  final queue = <int>{}, reported = <int>{};
  Timer? flush;
  bool visible = false, queued = false;
  String receipt = '';
  int generation = 0;
  late EditionSession session;
  @override
  void initState() {
    super.initState();
    session = EditionSession(widget.controller);
    widget.scroll.addListener(_schedule);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = ModalRoute.isCurrentOf(context) ?? true;
    if (active != visible) {
      visible = active;
      _start();
    }
    _schedule();
  }

  @override
  void didUpdateWidget(StageDiscovery old) {
    super.didUpdateWidget(old);
    if (widget.scroll != old.scroll) {
      old.scroll.removeListener(_schedule);
      widget.scroll.addListener(_schedule);
    }
    if (!session.current ||
        widget.controller != old.controller ||
        widget.online != old.online ||
        !mapEquals(widget.query, old.query)) {
      _start();
    }
    _schedule();
  }

  void _reset() {
    _report();
    generation++;
    for (final t in pending.values) {
      t.cancel();
    }
    pending.clear();
    reported.clear();
    receipt = '';
  }

  Future<void> _start() async {
    _reset();
    session = EditionSession(widget.controller);
    if (!visible ||
        !widget.online ||
        widget.articles.isEmpty ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    final ticket = generation;
    try {
      final result = await session.request(
        'POST',
        '/api/articles/discovery/session',
        widget.query,
      );
      if (!mounted || !session.current || ticket != generation) return;
      receipt = textOf(mapOf(result['data']), 'token');
      if (receipt.isNotEmpty) _schedule();
    } catch (_) {
      /* Optional, no retry or inferred impressions. */
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _start();
    } else {
      _reset();
    }
  }

  void _schedule() {
    if (queued || receipt.isEmpty || !visible) return;
    queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      queued = false;
      if (mounted) _check();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool _seen(int id) {
    if (!mounted ||
        !visible ||
        !session.current ||
        receipt.isEmpty ||
        !widget.scroll.hasClients ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return false;
    }
    final box = keys[id]?.currentContext?.findRenderObject();
    final viewport = widget.scroll.position.context.notificationContext
        ?.findRenderObject();
    if (box is! RenderBox ||
        viewport is! RenderBox ||
        !box.attached ||
        !viewport.attached ||
        !box.hasSize ||
        !viewport.hasSize ||
        box.size.isEmpty) {
      return false;
    }
    final rect = box.localToGlobal(Offset.zero) & box.size;
    final bounds = viewport.localToGlobal(Offset.zero) & viewport.size;
    final bottom =
        MediaQuery.sizeOf(context).width < 768 &&
            MediaQuery.viewInsetsOf(context).bottom == 0
        ? 62.0
        : 0.0;
    final cut = rect.intersect(
      Rect.fromLTRB(
        bounds.left,
        bounds.top,
        bounds.right,
        bounds.bottom - bottom,
      ),
    );
    return !cut.isEmpty &&
        cut.width * cut.height >= rect.width * rect.height * .5;
  }

  void _check() {
    for (final id in keys.keys) {
      if (reported.contains(id)) continue;
      if (!_seen(id)) {
        pending.remove(id)?.cancel();
        continue;
      }
      pending.putIfAbsent(
        id,
        () => Timer(const Duration(seconds: 1), () {
          pending.remove(id);
          if (!_seen(id)) return;
          reported.add(id);
          queue.add(id);
          flush?.cancel();
          flush = Timer(const Duration(milliseconds: 100), _report);
        }),
      );
    }
  }

  Future<void> _report() async {
    flush?.cancel();
    final ids = queue.toList(), token = receipt, owner = session;
    queue.clear();
    if (ids.isEmpty || token.isEmpty || !owner.current) return;
    try {
      final result = await owner.request(
        'POST',
        '/api/articles/discovery/impressions',
        {'token': token, 'ids': ids},
      );
      if (!owner.current || mapOf(result['data'])['reason'] != null) return;
      final recent = StageDiscovery._recent[owner.controller] ??= {};
      for (final id in ids) {
        recent.remove('$id');
        recent['$id'] = (session: owner, token: token, time: DateTime.now());
      }
      while (recent.length > 60) {
        recent.remove(recent.keys.first);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _reset();
    WidgetsBinding.instance.removeObserver(this);
    widget.scroll.removeListener(_schedule);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ids = widget.articles.map((a) => editionInt(a['id'])).toSet();
    keys.removeWhere((id, _) => !ids.contains(id));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final row in widget.articles)
          KeyedSubtree(
            key: editionInt(row['id']) > 0
                ? keys.putIfAbsent(editionInt(row['id']), GlobalKey.new)
                : null,
            child: widget.builder(row),
          ),
      ],
    );
  }
}
