import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/room_files.dart';
import '../../core/room_diary_conversation.dart';
import '../../core/site_localization.dart';
import 'room_style.dart';
import 'room_controller.dart';

export 'room_share_dialog.dart' show shareRoomTurn;

Future<void> editRoomTurn(
  BuildContext context,
  RoomController c,
  ChatTurn turn,
) async {
  final field = TextEditingController(text: turn.user), scope = c.scope;
  try {
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('编辑最后一条消息'),
        content: SizedBox(
          width: 480,
          child: TextField(
            controller: field,
            maxLines: 8,
            minLines: 3,
            maxLength: 12000,
            autofocus: true,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, field.text.trim()),
            child: const Text('保存并重新生成'),
          ),
        ],
      ),
    );
    if (value != null && value.isNotEmpty && scope == c.scope) {
      await c.send(value, replacement: turn);
    }
  } finally {
    field.dispose();
  }
}

Future<void> endRoomConversation(
  BuildContext context,
  RoomController c,
  VoidCallback onDiary,
) async {
  if (c.generating || !c.canSend) return;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => _EndConversation(controller: c, onDiary: onDiary),
  );
}

class _EndConversation extends StatefulWidget {
  const _EndConversation({required this.controller, required this.onDiary});
  final RoomController controller;
  final VoidCallback onDiary;
  @override
  State<_EndConversation> createState() => _EndConversationState();
}

class _EndConversationState extends State<_EndConversation> {
  bool reading = true, working = false, exporting = false;
  String error = '', notice = '';
  int? count;
  Map<String, dynamic>? entry;
  RoomController get c => widget.controller;
  late final String owner;
  @override
  void initState() {
    super.initState();
    owner = c.scope;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _read();
    });
  }

  Future<void> _read() async {
    setState(() {
      reading = true;
      error = '';
    });
    try {
      final total = await c.diaryMessageCount();
      if (!mounted || owner != c.scope) return;
      if (total == 0 && c.pendingDiary == null) {
        throw const ApiFailure('本次还没有可记录的对话，先说一句吧。');
      }
      setState(() => count = total);
    } catch (e) {
      if (mounted) {
        setState(() => error = e is ApiFailure ? e.message : '完整对话读取失败，请重试');
      }
    } finally {
      if (mounted) setState(() => reading = false);
    }
  }

  Future<void> _export() async {
    if (exporting || owner != c.scope) return;
    setState(() => exporting = true);
    try {
      final ok = await exportDiaryArchive(
        context,
        c.workspace.archive.exportText(),
      );
      if (mounted) setState(() => notice = ok ? '存档已导出' : '已取消导出');
    } catch (_) {
      if (mounted) setState(() => notice = '导出失败，请稍后重试');
    } finally {
      if (mounted) setState(() => exporting = false);
    }
  }

  Future<void> finish(bool skip) async {
    if (working || reading || owner != c.scope) return;
    setState(() {
      working = true;
      error = notice = '';
    });
    try {
      final result = await c.finishDiary(withoutDiary: skip);
      if (!mounted || owner != c.scope) return;
      if (skip) {
        Navigator.pop(context);
      } else {
        setState(() => entry = result);
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is ApiFailure ? e.message : '日记同步尚未完成，原对话已保留，请重试',
        );
      }
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !working && !exporting,
    child: AnimatedBuilder(
      animation: c,
      builder: (context, _) {
        final p = RoomStyle(context);
        final ready = entry;
        final cloud = c.account != null && !c.settings.demo;
        final close = TextButton(
          onPressed: exporting ? null : () => Navigator.pop(context),
          child: const SiteText('继续聊天'),
        );
        final export = TextButton(
          onPressed: exporting ? null : _export,
          child: const SiteText('导出存档'),
        );
        if (owner != c.scope || (cloud && c.sessionExpired)) {
          return AlertDialog(
            title: const SiteText('登录状态已变化，请重试'),
            actions: [close],
          );
        }
        final preview = ready != null;
        return AlertDialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 24,
          ),
          backgroundColor: p.surface,
          title: preview
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${ready['characterName'] ?? '八千代'} · 日记',
                      style: TextStyle(fontSize: 15, color: p.accent),
                    ),
                    Text(
                      '${ready['date']}  ${ready['time']}',
                      style: TextStyle(
                        color: p.ink,
                        fontSize: 20,
                        fontFamily: RoomStyle.serif,
                      ),
                    ),
                  ],
                )
              : SiteText(
                  working
                      ? '正在结束聊天'
                      : reading
                      ? '正在读取本次完整对话…'
                      : c.pendingDiary != null
                      ? '上次日记已保留'
                      : '结束本次聊天，并写一篇日记？',
                ),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (preview) ...[
                    SelectableText(
                      cleanDiaryContent(ready['content'] as String),
                      style: TextStyle(
                        color: p.ink,
                        fontFamily: RoomStyle.serif,
                        fontSize: 17,
                        height: 1.9,
                      ),
                    ),
                    const SizedBox(height: 20),
                    SiteText(
                      c.diaryStatus,
                      style: TextStyle(color: p.muted, fontSize: 13),
                    ),
                  ] else if (reading || working) ...[
                    SiteText(
                      reading
                          ? (cloud ? '会合并同一账号在各设备上的已同步消息。' : '正在读取本机对话')
                          : c.diaryStatus,
                    ),
                    const SizedBox(height: 16),
                    const LinearProgressIndicator(),
                    if (working && c.diaryText.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Text(c.diaryText),
                    ],
                  ] else if (error.isNotEmpty) ...[
                    SiteText(error, style: TextStyle(color: p.danger)),
                    const SizedBox(height: 12),
                    SiteText(
                      c.pendingDiary != null
                          ? '重试不会重复生成日记。'
                          : '对话仍保留，网络恢复后可以重试。',
                    ),
                  ] else if (c.pendingDiary != null)
                    const SiteText('重试会确认上次的保存结果，不会再次生成日记。')
                  else ...[
                    SiteText(
                      '将根据本次完整的 $count 条对话生成日记${cloud ? "（含其他设备已同步的聊天）" : ""}。',
                    ),
                    const SizedBox(height: 12),
                    const SiteText('结束后会清空当前聊天，记忆和已经保存的日记会保留。'),
                  ],
                  if (notice.isNotEmpty)
                    SiteText(notice, style: TextStyle(color: p.accent)),
                ],
              ),
            ),
          ),
          actions: preview
              ? [
                  export,
                  TextButton(
                    onPressed: exporting
                        ? null
                        : () {
                            Navigator.pop(context);
                            widget.onDiary();
                          },
                    child: const SiteText('打开日记本'),
                  ),
                  close,
                ]
              : working
              ? [
                  if (c.canCancelDiary)
                    TextButton(
                      onPressed: c.cancelDiary,
                      child: const SiteText('停止生成并保留对话'),
                    ),
                ]
              : reading
              ? [close]
              : [
                  if (error.isNotEmpty) export,
                  close,
                  if (count != null)
                    TextButton(
                      onPressed: exporting ? null : () => finish(true),
                      child: const SiteText('结束但不写日记'),
                    ),
                  FilledButton(
                    onPressed: exporting
                        ? null
                        : count == null
                        ? _read
                        : () => finish(false),
                    child: SiteText(
                      error.isNotEmpty || c.pendingDiary != null
                          ? '重试'
                          : '确认结束并写日记',
                    ),
                  ),
                ],
        );
      },
    ),
  );
}
