import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/room_files.dart';
import '../../core/site_localization.dart';
import '../site/site_social_share.dart';
import '../site/site_widgets.dart' show mapOf, textOf;
import 'room_controller.dart';
import 'room_share_card.dart';

Future<void> shareRoomTurn(
  BuildContext context,
  RoomController c,
  ChatTurn turn,
) => showDialog<void>(
  context: context,
  builder: (context) => RoomShareDialog(controller: c, turn: turn),
);

class RoomShareDialog extends StatefulWidget {
  const RoomShareDialog({
    super.key,
    required this.controller,
    required this.turn,
    this.render = renderRoomShareCard,
  });
  final RoomController controller;
  final ChatTurn turn;
  final Future<Uint8List> Function(RoomCardDraft, String Function(String))
  render;
  @override
  State<RoomShareDialog> createState() => _RoomShareState();
}

class _RoomShareState extends State<RoomShareDialog> {
  final title = TextEditingController();
  late final RoomSharePublisher publisher;
  late final Map<String, dynamic> available;
  late RoomShareLocation location = available.containsKey('city')
      ? RoomShareLocation.city
      : RoomShareLocation.hidden;
  String get cacheKey => '${publisher.owner.owner}.share.${widget.turn.id}';
  bool restoring = true, working = false, generating = false, verified = false;
  int revision = 0;
  Timer? debounce;
  String error = '', progress = '';
  RoomShareLink? share;
  RoomCardDraft? rendered;
  Uint8List? jpeg;
  bool get current => mounted && publisher.current;
  String tr(String text) => siteTranslate(context, text);
  String get automaticTitle {
    final city = location == RoomShareLocation.hidden
        ? ''
        : textOf(available, 'city');
    return city.isEmpty
        ? tr('与八千代的一次对话')
        : tr('{0} · 与八千代的一次对话').replaceFirst('{0}', city);
  }

  RoomCardDraft get draft => RoomCardDraft(
    turn: widget.turn,
    title: title.text,
    scene: available,
    location: location,
  );

  @override
  void initState() {
    super.initState();
    publisher = RoomSharePublisher(widget.controller);
    available = publicRoomScene(
      widget.controller.workspace.currentWorld,
      RoomShareLocation.address,
    );
    widget.controller.addListener(_checkOwner);
    unawaited(_restore());
  }

  void _checkOwner() {
    if (!current && mounted) {
      debounce?.cancel();
      setState(() {});
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_checkOwner);
    debounce?.cancel();
    title.dispose();
    super.dispose();
  }

  Future<void> _restore() async {
    try {
      final raw = await widget.controller.storage.draft(cacheKey);
      if (!current || raw.isEmpty) return;
      final saved = mapOf(jsonDecode(raw));
      final link = RoomShareLink.read(saved, publisher.owner.site);
      share = link;
      title.text = textOf(saved, 'title', automaticTitle);
      // A turn can be edited after publishing. Never include today's private
      // text, title or location when re-sharing an old public link.
      final snapshot = mapOf(
        await publisher.owner.get('/api/room/shares/${link.key}'),
      );
      if (!current) return;
      final recovered = RoomShareLink.read({
        'shareKey': link.key,
        'link': link.url,
        ...snapshot,
      }, publisher.owner.site);
      if (recovered.key != link.key ||
          snapshot['userMessage'] is! String ||
          snapshot['assistantMessage'] is! String ||
          snapshot['scene'] is! Map) {
        throw const FormatException();
      }
      share = recovered;
      title.text = textOf(snapshot, 'title', title.text);
      verified = true;
      final publicTurn = ChatTurn(
        id: widget.turn.id,
        user: snapshot['userMessage'],
        assistant: snapshot['assistantMessage'],
        createdAt: widget.turn.createdAt,
      );
      unawaited(
        _generate(
          RoomCardDraft(
            turn: publicTurn,
            title: title.text,
            scene: mapOf(snapshot['scene']),
            location: RoomShareLocation.address,
          ),
        ),
      );
    } catch (e) {
      if (!current) return;
      if (share != null && e is ApiFailure && e.status == 404) {
        share = null;
        await _persist();
      } else {
        error = share == null ? '上次分享记录读取失败，可重新创建链接' : '无法读取公开对话，可稍后重试或撤销链接';
      }
    } finally {
      if (current) {
        setState(() => restoring = false);
        if (share == null) {
          title.text = automaticTitle;
          unawaited(_generate(draft));
        }
      }
    }
  }

  Future<void> _persist() async {
    final link = share;
    try {
      await widget.controller.storage.saveDraft(
        cacheKey,
        link == null
            ? ''
            : jsonEncode({
                'shareKey': link.key,
                'link': link.url,
                'title': title.text.trim(),
              }),
      );
    } catch (_) {
      if (current) {
        setState(
          () => error = link == null
              ? '公开链接已撤销，本地记录清理失败'
              : '公开链接已创建，请复制保存，本地记录写入失败',
        );
      }
    }
  }

  void _refresh({bool delay = false}) {
    if (working || restoring || share != null || !current) return;
    debounce?.cancel();
    revision++;
    setState(() {
      rendered = null;
      jpeg = null;
      error = '';
      generating = true;
    });
    if (delay) {
      debounce = Timer(const Duration(milliseconds: 280), () {
        if (current) unawaited(_generate(draft));
      });
    } else {
      unawaited(_generate(draft));
    }
  }

  Future<void> _generate(RoomCardDraft data) async {
    final task = ++revision;
    setState(() => generating = true);
    try {
      final bytes = await widget.render(data, tr);
      if (!current || task != revision) return;
      setState(() {
        rendered = data;
        jpeg = bytes;
      });
    } catch (_) {
      if (current && task == revision) setState(() => error = '分享卡生成失败，请重试');
    } finally {
      if (current && task == revision) setState(() => generating = false);
    }
  }

  void _select(RoomShareLocation? value) {
    if (value == null || value == location || working) return;
    final automatic = title.text.trim() == automaticTitle;
    location = value;
    if (automatic) title.text = automaticTitle;
    _refresh();
  }

  Future<void> _save() async {
    final data = rendered, bytes = jpeg;
    if (working || !current || data == null || bytes == null) return;
    try {
      await exportRoomFile(context, bytes, data.filename, 'image/jpeg');
    } catch (_) {
      if (current) setState(() => error = '图片保存失败，请重试');
    }
  }

  Future<void> _publish() async {
    final data = rendered, bytes = jpeg;
    if (!current || working || share != null || data == null || bytes == null) {
      return;
    }
    setState(() {
      working = true;
      error = '';
    });
    try {
      final created = await publisher.publish(
        data,
        bytes,
        phase: (value) {
          if (current) setState(() => progress = value);
        },
      );
      if (!current) return;
      share = created;
      verified = true;
      await _persist();
    } catch (e) {
      if (current) {
        setState(() => error = e is ApiFailure ? e.message : '创建公开链接失败，请检查网络');
      }
    } finally {
      if (current) {
        setState(() {
          working = false;
          progress = '';
        });
      }
    }
  }

  Future<void> _revoke() async {
    final link = share;
    if (!current || link == null || working) return;
    setState(() {
      working = true;
      error = '';
    });
    try {
      try {
        await publisher.revoke(link);
      } on ApiFailure catch (e) {
        if (e.status != 404) rethrow;
      }
      if (!current) return;
      share = null;
      verified = false;
      revision++;
      jpeg = null;
      rendered = null;
      title.text = automaticTitle;
      await _persist();
      if (current) unawaited(_generate(draft));
    } catch (e) {
      if (current) {
        setState(() => error = e is ApiFailure ? e.message : '撤销公开链接失败，请重试');
      }
    } finally {
      if (current) setState(() => working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!publisher.current) {
      return AlertDialog(
        title: const SiteText('登录状态已变化，请重试'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const SiteText('关闭'),
          ),
        ],
      );
    }
    final theme = Theme.of(context), colors = theme.colorScheme;
    final link = share, bytes = jpeg;
    final editable = !working && link == null && !restoring;
    final place = draft.place;
    final ready = bytes != null && !generating;
    return PopScope(
      canPop: !working,
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 22),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(21),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'ROOM MEMORY',
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              color: colors.primary,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.7,
                            ),
                          ),
                          SiteText(
                            '对话分享卡',
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: working ? null : () => Navigator.pop(context),
                      tooltip: tr('关闭'),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                if (restoring)
                  const LinearProgressIndicator()
                else ...[
                  TextField(
                    controller: title,
                    enabled: editable,
                    maxLength: 80,
                    onChanged: (_) => _refresh(delay: true),
                    decoration: InputDecoration(labelText: tr('标题')),
                  ),
                  if (link == null) ...[
                    if (available.containsKey('city') ||
                        available.containsKey('address')) ...[
                      DropdownButtonFormField<RoomShareLocation>(
                        initialValue: location,
                        isExpanded: true,
                        onChanged: editable ? _select : null,
                        decoration: InputDecoration(labelText: tr('分享地点')),
                        items: [
                          const DropdownMenuItem(
                            value: RoomShareLocation.hidden,
                            child: SiteText('隐藏地点'),
                          ),
                          if (available.containsKey('city'))
                            const DropdownMenuItem(
                              value: RoomShareLocation.city,
                              child: SiteText('只显示城市'),
                            ),
                          if (available.containsKey('address'))
                            const DropdownMenuItem(
                              value: RoomShareLocation.address,
                              child: SiteText('显示详细地点'),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          place.isEmpty
                              ? tr('卡片和场景均隐藏地点。')
                              : tr('将显示 {0}').replaceFirst('{0}', place),
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.primary.withValues(alpha: .075),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: SiteText(
                          '公开链接包含本轮问答和场景。分享前请检查标题与对话中的个人信息。',
                          style: theme.textTheme.bodySmall?.copyWith(
                            height: 1.6,
                          ),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  if (generating || ready)
                    AspectRatio(
                      aspectRatio: 1200 / 630,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: generating
                            ? Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const CircularProgressIndicator(),
                                    const SizedBox(height: 8),
                                    SiteText(
                                      '正在生成分享卡',
                                      style: theme.textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              )
                            : Image.memory(
                                bytes!,
                                fit: BoxFit.contain,
                                semanticLabel: title.text,
                              ),
                      ),
                    ),
                  if (progress.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    const LinearProgressIndicator(),
                    Semantics(liveRegion: true, child: SiteText(progress)),
                  ],
                  if (error.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Semantics(
                        liveRegion: true,
                        child: SiteText(
                          error,
                          style: TextStyle(color: colors.error),
                        ),
                      ),
                    ),
                  const SizedBox(height: 16),
                  if (link == null)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed:
                              editable && ready && rendered!.title.isNotEmpty
                              ? _publish
                              : null,
                          icon: const Icon(Icons.open_in_new, size: 17),
                          label: SiteText(working ? '正在创建' : '创建公开链接'),
                        ),
                        OutlinedButton.icon(
                          onPressed: editable && !generating ? _refresh : null,
                          icon: const Icon(Icons.refresh, size: 17),
                          label: const SiteText('更新预览'),
                        ),
                        TextButton.icon(
                          onPressed: editable && ready ? _save : null,
                          icon: const Icon(Icons.download, size: 17),
                          label: const SiteText('保存图片'),
                        ),
                      ],
                    )
                  else ...[
                    if (verified)
                      AbsorbPointer(
                        absorbing: working,
                        child: PublicShareActions(
                          controller: widget.controller,
                          data: PublicShare(
                            title: title.text,
                            url: link.url,
                            imageUrl: link.imageUrl,
                            text: rendered?.turn.assistant ?? '',
                          ),
                          save: ready ? _save : null,
                        ),
                      ),
                    TextButton(
                      onPressed: working ? null : _revoke,
                      style: TextButton.styleFrom(
                        foregroundColor: colors.error,
                      ),
                      child: const SiteText('撤销公开链接'),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
