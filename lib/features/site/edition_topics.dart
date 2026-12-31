import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/site_localization.dart';
import '../../core/site_theme.dart';
import '../room/room_controller.dart';
import 'edition_actions.dart';
import 'edition_content.dart';
import 'site_icon.dart';
import 'site_widgets.dart';

const galleryTypes = editionImageCategories;

class EditionAnalysis {
  EditionAnalysis._(this.session);
  final EditionSession session;
  static final _memo = Expando<EditionAnalysis>();
  static EditionAnalysis of(RoomController controller) {
    var value = _memo[controller];
    if (value == null || !value.session.current) {
      value = _memo[controller] = EditionAnalysis._(EditionSession(controller));
    }
    return value;
  }

  DateTime? expiry;
  Future<bool?>? _checking;
  Future<bool?> available() {
    if (_checking != null && expiry?.isAfter(DateTime.now()) == true) {
      return _checking!;
    }
    expiry = DateTime.now().add(const Duration(seconds: 30));
    return _checking = _read();
  }

  Future<bool?> _read() async {
    try {
      final status = await session
          .get('/api/content-analysis/status')
          .timeout(const Duration(milliseconds: 1800));
      return mapOf(status)['enabled'] as bool?;
    } catch (_) {
      expiry = null;
      return null;
    }
  }

  Future<Map<String, dynamic>?> details(String kind, String id) async {
    if (id.isEmpty || !session.current) return null;
    try {
      final value = mapOf(
        await session
            .get('/api/content-analysis/items/$kind/${Uri.encodeComponent(id)}')
            .timeout(const Duration(seconds: 4)),
      );
      return value.isEmpty ? null : value;
    } catch (_) {
      return null;
    }
  }
}

/// The feed follows at most one post. Stop on account changes, navigation,
/// or when the backend is unavailable. Never poll all items in a page.
class PublishedTopics {
  Timer? _timer;
  int _sequence = 0;
  void clear() {
    _sequence++;
    _timer?.cancel();
  }

  void follow(
    RoomController c,
    String kind,
    String id,
    ValueChanged<Map<String, dynamic>> ready,
  ) {
    clear();
    if (id.isEmpty) return;
    final seq = _sequence, analysis = EditionAnalysis.of(c);
    var attempt = 0;
    void schedule() {
      if (seq != _sequence || !analysis.session.current || attempt >= 7) return;
      _timer = Timer(Duration(milliseconds: 1300 + 650 * attempt++), () async {
        if (seq != _sequence ||
            !analysis.session.current ||
            await analysis.available() != true ||
            seq != _sequence) {
          return;
        }
        final next = await analysis.details(kind, id);
        if (seq != _sequence || !analysis.session.current || next == null) {
          return;
        }
        if (next['state'] == 'ready') {
          ready(next);
        } else {
          schedule();
        }
      });
    }

    schedule();
  }
}

class EditionTopicFilter extends StatefulWidget {
  const EditionTopicFilter({
    super.key,
    required this.controller,
    required this.collection,
    required this.active,
    required this.onSelect,
    this.revision = 0,
  });
  final RoomController controller;
  final String collection, active;
  final ValueChanged<String> onSelect;
  final int revision;
  @override
  State<EditionTopicFilter> createState() => _EditionTopicFilterState();
}

class _EditionTopicFilterState extends State<EditionTopicFilter> {
  List<Map<String, dynamic>> topics = [];
  bool failed = false;
  int token = 0;
  late EditionSession owner;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(EditionTopicFilter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller ||
        oldWidget.collection != widget.collection ||
        !owner.current) {
      topics = [];
      failed = false;
      _load();
    } else if (widget.revision != oldWidget.revision) {
      _load();
    }
  }

  Future<void> _load() async {
    final seq = ++token;
    owner = EditionSession(widget.controller);
    try {
      final data = await owner.get(
        '/api/content-analysis/topics/${widget.collection}',
      );
      if (!mounted || seq != token || !owner.current) return;
      if (data is! List) throw const ApiFailure('标签暂时无法加载');
      setState(() {
        topics = rowsOf(data)
            .where((t) => textOf(t, 'name').isNotEmpty)
            .toList();
        failed = false;
      });
    } catch (_) {
      if (mounted && seq == token && owner.current) {
        setState(() => failed = true);
      }
    }
  }

  void _select(String tag) => widget.onSelect(tag == widget.active ? '' : tag);
  Future<void> _all() async {
    final prior = owner;
    final result = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 680),
      builder: (ctx) => ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(ctx).height * .68,
        ),
        child: FutureBuilder<void>(
          future: _refresh,
          builder: (ctx, state) => ListView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 36),
            shrinkWrap: true,
            children: [
              Row(
                children: [
                  Expanded(
                    child: SiteText(
                      '全部标签',
                      style: Theme.of(ctx).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(ctx),
                    icon: const SiteIcon('x'),
                    tooltip: siteTranslate(ctx, '关闭'),
                  ),
                ],
              ),
              if (state.connectionState == ConnectionState.waiting)
                const LinearProgressIndicator(minHeight: 2),
              if (failed)
                ListTile(
                  title: const SiteText('标签暂时无法加载'),
                  trailing: TextButton(
                    onPressed: () => Navigator.pop(ctx, '\u0000'),
                    child: const SiteText('重试'),
                  ),
                ),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final t in topics)
                    ChoiceChip(
                      selected: t['name'] == widget.active,
                      onSelected: (_) => Navigator.pop(ctx, t['name']),
                      label: Text(
                        '${siteTranslate(ctx, textOf(t, "name"))}  ${t["count"] ?? ""}',
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || result == null || !prior.current) return;
    if (result == '\u0000') {
      _open();
      return;
    }
    _select(result);
  }

  Future<void>? _refresh;
  void _open() {
    _refresh = _load();
    _all();
  }

  @override
  Widget build(BuildContext context) {
    final labels = topics.take(5).map((e) => textOf(e, 'name')).toList();
    if (widget.active.isNotEmpty && !labels.contains(widget.active)) {
      labels.insert(0, widget.active);
    }
    if (labels.isEmpty && !failed) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            TextButton.icon(
              onPressed: _open,
              icon: const SiteIcon('sparkles', size: 15),
              label: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SiteText('全部标签'),
                  SizedBox(width: 3),
                  SiteIcon('chevronDown', size: 14),
                ],
              ),
            ),
            for (final label in labels)
              Padding(
                padding: const EdgeInsets.only(left: 5),
                child: ChoiceChip(
                  showCheckmark: false,
                  label: SiteText(label),
                  selected: widget.active == label,
                  onSelected: (_) => _select(label),
                  avatar: widget.active == label
                      ? const SiteIcon('x', size: 13)
                      : null,
                  visualDensity: VisualDensity.compact,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class EditionAnalysisLine extends StatefulWidget {
  const EditionAnalysisLine({
    super.key,
    required this.controller,
    required this.kind,
    required this.id,
    this.onClassified,
    this.onTopic,
  });
  final RoomController controller;
  final String kind, id;
  final ValueChanged<Map<String, dynamic>>? onClassified;
  final ValueChanged<String>? onTopic;
  @override
  State<EditionAnalysisLine> createState() => _EditionAnalysisLineState();
}

class _EditionAnalysisLineState extends State<EditionAnalysisLine>
    with WidgetsBindingObserver {
  Timer? timer;
  late EditionAnalysis service;
  Map<String, dynamic> info = {};
  int revision = 0, turns = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  @override
  void didUpdateWidget(EditionAnalysisLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id ||
        oldWidget.kind != widget.kind ||
        oldWidget.controller != widget.controller ||
        !service.session.current) {
      info = {};
      _start();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _start();
    } else {
      revision++;
      timer?.cancel();
    }
  }

  void _start() {
    timer?.cancel();
    turns = 0;
    service = EditionAnalysis.of(widget.controller);
    final ticket = ++revision;
    if (widget.id.isNotEmpty) {
      timer = Timer(const Duration(milliseconds: 160), () => _read(ticket));
    }
  }

  Future<void> _read(int ticket) async {
    if (!mounted ||
        ticket != revision ||
        ModalRoute.of(context)?.isCurrent == false ||
        await service.available() != true ||
        ticket != revision) {
      return;
    }
    final result = await service.details(widget.kind, widget.id);
    if (!mounted ||
        ticket != revision ||
        result == null ||
        !service.session.current) {
      return;
    }
    setState(() {
      info = result;
      turns++;
    });
    if (textOf(info, 'current').isNotEmpty) widget.onClassified?.call(info);
    if (turns < 10 && ['pending', 'running'].contains(info['state'])) {
      timer = Timer(
        Duration(milliseconds: (1000 + 600 * turns).clamp(0, 6000)),
        () => _read(ticket),
      );
    }
  }

  @override
  void dispose() {
    revision++;
    timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final automatic = info['automatic'] == true;
    final assigned = automatic && info['suggestion'] == info['current'];
    final ready = info['state'] == 'ready';
    final tags = ready
        ? (info['tags'] as List?)?.whereType<String>().toList() ?? <String>[]
        : <String>[];
    final caption = ready
        ? (assigned
              ? (info['tentative'] == true ? 'AI 初判' : 'AI 分类')
              : tags.isNotEmpty
              ? 'AI 标签'
              : '')
        : !automatic
        ? ''
        : info['state'] == 'failed'
        ? '暂未识别分类'
        : turns >= 10 || info['state'] == 'retry'
        ? '等待自动分类'
        : '正在自动分类';
    if (caption.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 6,
        children: [
          SiteIcon('sparkles', size: 16, color: SitePalette.of(context).cyan),
          SiteText(caption),
          if (ready && tags.isEmpty && assigned)
            SiteText(galleryTypes[info['current']] ?? textOf(info, 'current')),
          for (final tag in tags)
            if (widget.onTopic == null)
              SiteText(tag)
            else
              TextButton(
                onPressed: () => widget.onTopic!(tag),
                child: SiteText(tag),
              ),
        ],
      ),
    );
  }
}
