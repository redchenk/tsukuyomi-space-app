import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/site_localization.dart';
import '../../core/site_theme.dart';
import '../room/room_controller.dart';
import 'edition_actions.dart';
import 'edition_widgets.dart';
import 'management_service.dart';
import 'site_icon.dart';
import 'site_widgets.dart';

Map<String, dynamic> _review(Map row) {
  try {
    return row['review'] is Map
        ? mapOf(row['review'])
        : mapOf(jsonDecode(textOf(row, 'review', '{}')));
  } catch (_) {
    return {};
  }
}

List<String> editionDriftHosts(Map row) {
  final hosts = _review(row)['externalHosts'];
  return hosts is List ? hosts.whereType<String>().toList() : [];
}

class EditionDriftQueue extends StatelessWidget {
  const EditionDriftQueue({
    super.key,
    required this.rows,
    required this.busy,
    required this.onReview,
  });
  final bool busy;
  final List<Map<String, dynamic>> rows;
  final void Function(Map<String, dynamic>, String) onReview;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 12,
    children: [
      const SiteText('审核待处理的瓶子和回信。命中关键词不代表内容违规。'),
      for (final item in rows)
        SiteCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              Text(
                '${siteTranslate(context, item['kind'] == 'bottles' ? '漂流瓶' : '回信')} #${item['id']}',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
              SelectableText(textOf(item, 'content')),
              Text('${item["user_id"]} · ${dateText(item["created_at"])}'),
              if (_review(item)['reason'] == 'user_report')
                const SiteText('用户举报，原对话已关闭'),
              if (_review(item)['matchedKeywords'] is List)
                Text((_review(item)['matchedKeywords'] as List).join('、')),
              if (editionDriftHosts(item).isNotEmpty)
                Text(editionDriftHosts(item).join('、')),
              Wrap(
                spacing: 10,
                children: [
                  FilledButton(
                    onPressed: busy ? null : () => onReview(item, 'approved'),
                    child: const SiteText('通过'),
                  ),
                  OutlinedButton(
                    onPressed: busy ? null : () => onReview(item, 'rejected'),
                    child: const SiteText('拒绝'),
                  ),
                ],
              ),
            ],
          ),
        ),
    ],
  );
}

class EditionDashboard extends StatefulWidget {
  const EditionDashboard({
    super.key,
    required this.controller,
    required this.stats,
    required this.api,
    required this.onGo,
    required this.openPanel,
    required this.superAdmin,
  });
  final RoomController controller;
  final Map<String, dynamic> stats;
  final ManagementService api;
  final ValueChanged<String> onGo, openPanel;
  final bool superAdmin;
  @override
  State<EditionDashboard> createState() => _EditionDashboardState();
}

class _EditionDashboardState extends State<EditionDashboard>
    with WidgetsBindingObserver {
  Timer? poll;
  late EditionSession owner;
  Map<String, dynamic> analysis = {};
  String metric = 'visits', note = '';
  int period = 7;
  int? dayIndex;
  bool loading = false, failed = false, visible = true;
  @override
  void initState() {
    super.initState();
    owner = EditionSession(widget.controller);
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final show = ModalRoute.isCurrentOf(context) ?? true;
    if (!show) poll?.cancel();
    if (show && !visible) {
      visible = true;
      _load();
    }
    visible = show;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      poll?.cancel();
    } else if (visible) {
      _load();
    }
  }

  @override
  void dispose() {
    poll?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  List<Map<String, dynamic>> get groups => rowsOf(analysis['groups']);
  int _sum(String key) => groups.fold(0, (n, row) => n + editionInt(row[key]));
  Future<void> _load({bool retry = false}) async {
    if (!mounted || !visible || loading || !owner.current) return;
    poll?.cancel();
    setState(() => loading = true);
    try {
      if (retry) {
        final result = mapOf(
          await widget.api.data('POST', '/content-analysis/retry', {}),
        );
        if (!mounted || !owner.current) return;
        note = '已重新加入队列 ${result["count"]} 项';
      }
      final result = mapOf(
        await widget.api.data('GET', '/content-analysis/overview'),
      );
      if (mounted && owner.current) {
        setState(() {
          analysis = result;
          failed = false;
        });
      }
    } catch (_) {
      if (mounted && owner.current) setState(() => failed = true);
    } finally {
      if (mounted && owner.current) {
        setState(() => loading = false);
        if (analysis['enabled'] == true &&
            visible &&
            WidgetsBinding.instance.lifecycleState ==
                AppLifecycleState.resumed) {
          final pending = _sum('ready') + _sum('failed') < _sum('total');
          poll = Timer(Duration(seconds: pending ? 12 : 45), _load);
        }
      }
    }
  }

  Widget _overview(SitePalette p) {
    final total = _sum('total'), done = _sum('ready'), errors = _sum('failed');
    const names = {
      'article': '文章',
      'gallery': '画廊',
      'inline': '正文与封面',
      'message': '广场与文章评论',
      'discussion': '图片评论',
      'reference': '百科与指南',
      'link': '友链',
      'pixel': '像素画',
      'chat': '公开聊天',
    };
    return SiteCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          EditionLabel(
            '内容分析',
            'layers',
            trailing: IconButton(
              tooltip: siteTranslate(context, '刷新'),
              onPressed: loading ? null : _load,
              icon: const SiteIcon('refresh'),
            ),
          ),
          if (failed)
            const SiteText('暂时无法读取分类进度')
          else if (analysis.isNotEmpty) ...[
            SiteText(
              analysis['enabled'] != true
                  ? '未开启'
                  : analysis['online'] != true
                  ? '等待服务恢复'
                  : analysis['paused'] == true
                  ? '资源繁忙，稍后继续'
                  : done + errors < total
                  ? '分析中'
                  : errors > 0
                  ? '有待重试的内容'
                  : '已同步',
            ),
            if (total > 0) ...[
              Text(
                '$done / $total · ${siteTranslate(context, "已分析")}    ${_sum("visual")} · ${siteTranslate(context, "已读图")}',
              ),
              LinearProgressIndicator(value: (done / total).clamp(0, 1)),
              Wrap(
                spacing: 22,
                runSpacing: 12,
                children: [
                  for (final group in groups)
                    Text(
                      '${siteTranslate(context, names[group["kind"]] ?? textOf(group, "kind"))}  ${group["ready"]} / ${group["total"]}',
                    ),
                ],
              ),
              Wrap(
                spacing: 10,
                runSpacing: 6,
                children: [
                  for (final topic in rowsOf(analysis['topics']))
                    Chip(label: Text('${topic["name"]}  ${topic["total"]}')),
                ],
              ),
              SiteText('仅分析已公开内容。作者手选的分类优先。', style: TextStyle(color: p.muted)),
              if (errors > 0)
                OutlinedButton(
                  onPressed: loading || analysis['online'] != true
                      ? null
                      : () => _load(retry: true),
                  child: SiteText('重试失败任务 ($errors)'),
                ),
            ],
          ],
          if (note.isNotEmpty) SiteText(note),
        ],
      ),
    );
  }

  Widget _trend(SitePalette p) {
    final all = rowsOf(widget.stats['daily']);
    final days = all.skip(math.max(0, all.length - period)).toList();
    final active = (dayIndex ?? days.length - 1)
        .clamp(0, math.max(0, days.length - 1))
        .toInt();
    final series = [for (final item in days) item[metric] as num?];
    return SiteCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          const EditionLabel('访问趋势', 'chart'),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              EditionTabs(
                labels: const {'visits': '每日访客', 'accounts': '新增账号'},
                value: metric,
                onChanged: (value) => setState(() => metric = value),
              ),
              EditionTabs(
                labels: const {7: '近 7 天', 30: '近 30 天'},
                value: period,
                onChanged: (int v) => setState(() {
                  period = v;
                  dayIndex = null;
                }),
              ),
            ],
          ),
          if (days.isEmpty || !series.any((x) => x != null))
            const SiteText('暂无记录')
          else ...[
            Semantics(
              liveRegion: true,
              child: Text(
                '${days[active]["day"]}    ${series[active] ?? "—"}',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: p.accent,
                  fontSize: 17,
                ),
              ),
            ),
            LayoutBuilder(
              builder: (context, box) {
                void select(Offset local) {
                  final position = (local.dx / box.maxWidth).clamp(0, 1);
                  setState(
                    () => dayIndex = (position * (days.length - 1)).round(),
                  );
                }

                return MouseRegion(
                  onHover: (e) => select(e.localPosition),
                  child: GestureDetector(
                    onTapDown: (e) => select(e.localPosition),
                    onHorizontalDragUpdate: (e) => select(e.localPosition),
                    behavior: HitTestBehavior.opaque,
                    child: CustomPaint(
                      size: Size(box.maxWidth, 180),
                      painter: _Trend(series, active, p),
                    ),
                  ),
                );
              },
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (var i = 0; i < days.length; i++)
                  if (i == 0 || i == days.length - 1 || i == days.length ~/ 2)
                    Text(
                      textOf(days[i], 'day'),
                      style: TextStyle(fontSize: 11, color: p.muted),
                    ),
              ],
            ),
            if (days.length > 1)
              Slider(
                value: active.toDouble(),
                max: days.length - 1.0,
                divisions: days.length - 1,
                onChanged: (v) => setState(() => dayIndex = v.round()),
                semanticFormatterCallback: (v) =>
                    '${days[v.round()]["day"]}  ${series[v.round()] ?? "—"}',
              ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = SitePalette.of(context);
    final tasks = SiteCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const EditionLabel('待处理', 'list'),
          for (final (label, url, field) in [
            ('留言审核', '/admin?tab=messages', 'pendingMessages'),
            ('图片评论', '/admin?tab=galleryComments', 'pendingGalleryComments'),
            ('星海来信', '/admin?tab=drift', ''),
            if (widget.superAdmin) ...[
              ('注销申请', '/admin/account-deletions', ''),
              ('测试申请', '/admin/play-testing', ''),
            ],
          ])
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: SiteText(label),
              onTap: () => widget.onGo(url),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (field.isNotEmpty) Text(textOf(widget.stats, field, '—')),
                  const SizedBox(width: 10),
                  const SiteIcon('chevronRight', size: 16),
                ],
              ),
            ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 18,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final count = box.maxWidth >= 830 ? 4 : 2;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final item in const [
                  ('todayViews', '今日访客', 'activity', 'analytics'),
                  ('users', '用户总数', 'users', 'users'),
                  ('articles', '文章总数', 'fileText', 'articles'),
                  ('pendingMessages', '待审留言', 'message', 'messages'),
                ])
                  SizedBox(
                    width: (box.maxWidth - 12 * (count - 1)) / count,
                    child: Material(
                      color: p.surface,
                      clipBehavior: Clip.antiAlias,
                      shape: RoundedRectangleBorder(
                        side: BorderSide(color: p.line),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: InkWell(
                        onTap: () => widget.openPanel(item.$4),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 12,
                            children: [
                              Row(
                                children: [
                                  SiteIcon(item.$3, color: p.cyan),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: SiteText(
                                      item.$2,
                                      style: TextStyle(color: p.muted),
                                    ),
                                  ),
                                ],
                              ),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  textOf(widget.stats, item.$1, '—'),
                                  style: TextStyle(
                                    fontSize: 32,
                                    color: p.ink,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        LayoutBuilder(
          builder: (context, box) => box.maxWidth >= 860
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 2, child: _trend(p)),
                    const SizedBox(width: 18),
                    Expanded(child: tasks),
                  ],
                )
              : Column(spacing: 16, children: [_trend(p), tasks]),
        ),
        _overview(p),
      ],
    );
  }
}

class _Trend extends CustomPainter {
  const _Trend(this.values, this.selected, this.palette);
  final List<num?> values;
  final int selected;
  final SitePalette palette;
  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = palette.line
      ..strokeWidth = 1;
    for (var i = 0; i < 5; i++) {
      final y = 8 + (size.height - 16) * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), stroke);
    }
    final peak = values.whereType<num>().fold<num>(1, math.max);
    Offset? last;
    for (var i = 0; i < values.length; i++) {
      final x = 5 + (size.width - 10) * i / math.max(values.length - 1, 1);
      if (i == selected) {
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), stroke);
      }
      final value = values[i];
      if (value == null) {
        last = null;
        continue;
      }
      final point = Offset(
        x,
        size.height - 8 - value / peak * (size.height - 16),
      );
      if (last != null) {
        canvas.drawLine(
          last,
          point,
          Paint()
            ..color = palette.cyan
            ..strokeWidth = 2.5,
        );
      }
      canvas.drawCircle(
        point,
        i == selected ? 5 : 2.5,
        Paint()..color = i == selected ? palette.coral : palette.cyan,
      );
      last = point;
    }
  }

  @override
  bool shouldRepaint(_Trend old) =>
      values != old.values ||
      palette != old.palette ||
      selected != old.selected;
}
