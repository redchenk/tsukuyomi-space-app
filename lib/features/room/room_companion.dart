import 'package:flutter/material.dart';

import '../../core/site_localization.dart';
import '../site/edition_actions.dart';
import '../site/login_dialog.dart';
import '../site/site_icon.dart';
import '../site/site_widgets.dart';
import 'room_controller.dart';
import 'room_style.dart';

class RoomGrowthLink extends StatefulWidget {
  const RoomGrowthLink({
    super.key,
    required this.controller,
    required this.open,
  });
  final RoomController controller;
  final VoidCallback open;
  @override
  State<RoomGrowthLink> createState() => _RoomGrowthLinkState();
}

class _RoomGrowthLinkState extends State<RoomGrowthLink> {
  Map<String, dynamic> level = {}, today = {};
  late EditionSession session;
  @override
  void initState() {
    super.initState();
    session = EditionSession(widget.controller);
    load();
  }

  Future<void> load() async {
    try {
      final result = mapOf(await session.get('/api/growth/me'));
      if (mounted && session.current) {
        setState(() {
          level = mapOf(result['level']);
          today = mapOf(result['today']);
        });
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final p = RoomStyle(context);
    if (!session.current || level.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 6),
      child: Align(
        alignment: Alignment.centerLeft,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: OutlinedButton(
            onPressed: widget.open,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 45),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              foregroundColor: p.ink,
              side: BorderSide(color: p.line),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SiteIcon('sparkles', size: 16, color: p.accent),
                const SizedBox(width: 10),
                Text(
                  'Lv.${level['level']} ${textOf(level, 'title')}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (today.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Text(
                    "${today['completed']}/${today['total']} ${siteTranslate(context, '今日约定')}",
                    style: TextStyle(fontSize: 12, color: p.muted),
                  ),
                ],
                const SizedBox(width: 12),
                const SiteIcon('arrowRight', size: 16),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showRoomRelationship(
  BuildContext context,
  RoomController room,
) async {
  if (room.account == null || room.sessionExpired) {
    await showSiteLogin(context, room);
    if (!context.mounted || room.account == null || room.sessionExpired) return;
  }
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    constraints: const BoxConstraints(maxWidth: 530),
    builder: (_) => _Affinity(room),
  );
}

class _Affinity extends StatefulWidget {
  const _Affinity(this.room);
  final RoomController room;
  @override
  State<_Affinity> createState() => _AffinityState();
}

class _AffinityState extends State<_Affinity> {
  late final EditionSession owner;
  Map<String, dynamic> data = {};
  final rows = <Map<String, dynamic>>[];
  bool busy = false;
  String error = '';
  @override
  void initState() {
    super.initState();
    owner = EditionSession(widget.room);
    widget.room.addListener(_check);
    read();
  }

  void _check() {
    if (!owner.current && mounted) {
      setState(() {
        data = {};
        rows.clear();
      });
    }
  }

  @override
  void dispose() {
    widget.room.removeListener(_check);
    super.dispose();
  }

  Future<void> read({bool more = false}) async {
    if (busy || !owner.current) return;
    setState(() {
      error = '';
      busy = true;
    });
    try {
      final cursor = more ? textOf(data, 'nextCursor') : '';
      final result = mapOf(
        await owner.get(
          '/api/room/relationship${cursor.isEmpty ? '' : '?before=${Uri.encodeQueryComponent(cursor)}'}',
        ),
      );
      if (!mounted || !owner.current) return;
      if (!more ||
          textOf(result, 'ledgerRevision') != textOf(data, 'ledgerRevision') ||
          result['totalDelta'] != data['totalDelta'] ||
          result['totalRecords'] != data['totalRecords']) {
        rows.clear();
        if (more) {
          data = {};
          error = '记录有更新，请重新加载';
          return;
        }
      }
      data = result;
      final ids = rows.map((row) => row['turnId']).toSet();
      rows.addAll(
        rowsOf(result['records']).where((row) => ids.add(row['turnId'])),
      );
    } catch (e) {
      error = '$e';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = RoomStyle(context), next = mapOf(data['nextStage']);
    final score = editionInt(data['score']),
        max = editionInt(data['max'], 1000);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              SiteIcon('heart', color: p.accent),
              const SizedBox(width: 10),
              const Expanded(
                child: SiteText(
                  '好感度',
                  style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                tooltip: siteTranslate(context, '关闭'),
                icon: const SiteIcon('x'),
              ),
            ],
          ),
          if (!owner.current)
            const SiteText('账号已切换，请重新打开')
          else ...[
            if (data.isNotEmpty && data['enabled'] != false) ...[
              Text(
                '${siteTranslate(context, textOf(data, 'stage'))}　$score / $max',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: p.ink,
                ),
              ),
              const SizedBox(height: 12),
              LinearProgressIndicator(
                value: max <= 0 ? 0 : (score / max).clamp(0, 1),
                minHeight: 6,
                borderRadius: BorderRadius.circular(6),
              ),
              if (next.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    '${siteTranslate(context, '下一阶段')}　${siteTranslate(context, textOf(next, 'name'))}　+${next['remaining']}',
                  ),
                ),
              const SiteText('好感度记录已保存对话中的互动。日记存档的历史数值单独保留。'),
              if (editionInt(data['pending']) > 0)
                const SiteText('有对话正在处理')
              else if (editionInt(data['failed']) > 0)
                const SiteText('有对话未完成分析'),
              const SizedBox(height: 18),
              const SiteText(
                '互动记录',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
              ),
              if (rows.isEmpty) const SiteText('暂无记录'),
              for (final record in rows)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: SiteText(textOf(record, 'reason')),
                  subtitle: Text(textOf(record, 'createdAt')),
                  trailing: Text(
                    "${editionInt(record['delta']) > 0 ? '+' : ''}${record['delta']}",
                  ),
                ),
              if (textOf(data, 'nextCursor').isNotEmpty)
                TextButton(
                  onPressed: busy ? null : () => read(more: true),
                  child: const SiteText('加载更多'),
                ),
            ] else if (!busy && error.isEmpty)
              const SiteText('互动记录暂不可用'),
            if (busy) const LinearProgressIndicator(),
            if (error.isNotEmpty)
              Text(error, style: TextStyle(color: p.danger)),
            TextButton.icon(
              onPressed: busy ? null : read,
              icon: const SiteIcon('refresh', size: 15),
              label: const SiteText('刷新'),
            ),
          ],
        ],
      ),
    );
  }
}
