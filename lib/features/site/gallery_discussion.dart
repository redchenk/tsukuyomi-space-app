import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models.dart';
import '../../core/site_localization.dart';
import '../../core/site_theme.dart';
import '../drift/drift_submissions.dart';
import '../room/room_controller.dart';
import 'edition_actions.dart';
import 'edition_content.dart';
import 'edition_widgets.dart';
import 'site_icon.dart';
import 'site_widgets.dart';

/// Kept in the current gallery route only. The request ID belongs to the
/// exact message, reply and picture even after an ambiguous network failure.
class PhotoDraft extends ChangeNotifier {
  String text = '', requestId = '', signature = '', error = '';
  Map<String, dynamic>? reply, published;
  bool sending = false, closed = false;

  void target(Map<String, dynamic>? row) {
    if (sending || closed) return;
    reply = row;
    notifyListeners();
  }

  Future<void> send(EditionSession owner, String endpoint) async {
    final content = text.trim();
    if (closed ||
        sending ||
        !owner.current ||
        owner.controller.account == null ||
        owner.controller.sessionExpired ||
        content.isEmpty ||
        text.runes.length > 500) {
      return;
    }
    final body = <String, dynamic>{
      'content': content,
      'reply_to_id': reply?['id'],
    };
    final key = jsonEncode([owner.owner, endpoint, body]);
    if (signature != key) {
      signature = key;
      requestId = DriftSubmissions.uuid();
    }
    sending = true;
    error = '';
    notifyListeners();
    try {
      final result = await owner.request('POST', endpoint, {
        ...body,
        'request_id': requestId,
      });
      if (closed || !owner.current) return;
      final data = mapOf(result['data']);
      if (mapOf(data['item'])['id'] == null) {
        throw const ApiFailure('无法确认评论状态，请重试');
      }
      text = signature = requestId = '';
      reply = null;
      published = data;
    } catch (e) {
      if (!closed && owner.current) {
        error = '$e';
        if (e is ApiFailure && e.code == 'PARENT_NOT_FOUND') reply = null;
      }
    } finally {
      sending = false;
      if (!closed) notifyListeners();
    }
  }

  @override
  void dispose() {
    closed = true;
    reply = null;
    published = null;
    text = signature = requestId = '';
    super.dispose();
  }
}

class GalleryDiscussion extends StatefulWidget {
  const GalleryDiscussion({
    super.key,
    required this.controller,
    required this.assetId,
    required this.draft,
    required this.onGo,
    required this.onCount,
    this.anchor = '',
    this.initialCount = 0,
    this.admin = false,
    this.focusComments = false,
  });
  final RoomController controller;
  final String assetId, anchor;
  final bool admin, focusComments;
  final PhotoDraft draft;
  final int initialCount;
  final ValueChanged<String> onGo;
  final ValueChanged<int> onCount;
  @override
  State<GalleryDiscussion> createState() => _GalleryDiscussionState();
}

class _GalleryDiscussionState extends State<GalleryDiscussion> {
  late final EditionSession owner;
  late final TextEditingController input;
  final focus = FocusNode();
  final target = GlobalKey();
  final busy = <String>{};
  final records = <Map<String, dynamic>>[];
  late int total;
  String next = '', feedback = '', readError = '', confirm = '';
  bool loading = false, shown = false;
  int version = 0;
  PhotoDraft get draft => widget.draft;
  bool get signed =>
      widget.controller.account != null && !widget.controller.sessionExpired;
  String get path =>
      '/api/assets/gallery/${Uri.encodeComponent(widget.assetId)}/comments';
  bool get valid => mounted && !draft.closed && owner.current;
  @override
  void initState() {
    super.initState();
    total = widget.initialCount;
    owner = EditionSession(widget.controller);
    input = TextEditingController(text: draft.text);
    draft.addListener(_sync);
    _load();
    if (draft.published != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (valid) _sync();
      });
    }
  }

  void _sync() {
    if (!valid) return;
    final posted = draft.published;
    if (posted != null) {
      version++;
      final row = mapOf(posted['item']);
      records.removeWhere((r) => r['id'] == row['id']);
      records.insert(0, row);
      total = editionInt(posted['total'], total);
      widget.onCount(total);
      input.clear();
      feedback = row['status'] == 'approved' ? '评论已发表' : '已提交审核，通过后公开显示';
      draft.published = null;
    }
    setState(() {});
  }

  @override
  void dispose() {
    draft.removeListener(_sync);
    focus.dispose();
    input.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (loading || !valid) return;
    final stamp = version;
    final query = Uri(
      queryParameters: {
        if (next.isNotEmpty)
          'before': next
        else if (widget.anchor.isNotEmpty)
          'anchor': widget.anchor,
      },
    ).query;
    setState(() {
      loading = true;
      readError = '';
    });
    try {
      final data = mapOf(
        await owner.get(query.isEmpty ? path : '$path?$query'),
      );
      if (!valid) return;
      if (data['items'] is! List) throw const ApiFailure('评论读取失败');
      final unique = {for (final row in records) textOf(row, 'id'): row};
      final anchor = mapOf(data['anchor']);
      if (anchor.isNotEmpty) {
        unique.putIfAbsent(textOf(anchor, 'id'), () => anchor);
      }
      if (widget.anchor.isNotEmpty &&
          data.containsKey('anchor') &&
          data['anchor'] == null) {
        feedback = '这条评论已删除或暂未公开';
      }
      for (final row in rowsOf(data['items'])) {
        unique.putIfAbsent(textOf(row, 'id'), () => row);
      }
      records
        ..clear()
        ..addAll(unique.values);
      next = textOf(data, 'next');
      if (stamp == version) {
        total = editionInt(data['total'], total);
        widget.onCount(total);
      }
    } catch (e) {
      if (valid) readError = e is ApiFailure ? '$e' : '评论读取失败';
    } finally {
      if (valid) {
        setState(() => loading = false);
        if (!shown && (widget.anchor.isNotEmpty || widget.focusComments)) {
          shown = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!valid) return;
            Scrollable.ensureVisible(
              target.currentContext ?? context,
              alignment: .12,
            );
          });
        }
      }
    }
  }

  void _login() => widget.onGo(
    editionLoginPath(
      '/gallery?image=${Uri.encodeComponent(widget.assetId)}&discussion=1',
    ),
  );
  Future<void> _send() async {
    if (loading || draft.sending) return;
    if (!signed) {
      _login();
      return;
    }
    setState(() => feedback = '');
    await draft.send(owner, path);
  }

  Future<void> _act(Map<String, dynamic> item, {bool remove = false}) async {
    if (!signed) {
      _login();
      return;
    }
    final id = textOf(item, 'id');
    if (!busy.add(id)) return;
    final active = item['viewer_liked'] == true;
    setState(() {
      feedback = '';
      confirm = '';
    });
    try {
      final result = await owner.request(
        remove || active ? 'DELETE' : 'POST',
        '$path/${Uri.encodeComponent(id)}${remove ? "" : "/like"}',
      );
      if (!valid) return;
      final data = mapOf(result['data']);
      if (remove) {
        version++;
        total = editionInt(data['total'], mathDecrement(total));
        widget.onCount(total);
        records.remove(item);
        for (final row in records) {
          if (row['reply_to_id'] == item['id']) row['reply_to_name'] = null;
        }
        if (draft.reply?['id'] == item['id']) draft.target(null);
        feedback = '评论已删除';
      } else {
        item.addAll(data);
      }
    } catch (e) {
      if (valid) feedback = '$e';
    } finally {
      if (valid) setState(() => busy.remove(id));
    }
  }

  int mathDecrement(int n) => n > 0 ? n - 1 : 0;
  Widget _row(Map<String, dynamic> item) {
    final id = textOf(item, 'id'), user = textOf(item, 'username');
    final name = userDisplayName(item);
    final approved = item['status'] == 'approved';
    final p = SitePalette.of(context),
        isBusy = busy.contains(id),
        highlight = id == widget.anchor;
    final avatar = item['has_avatar'] == true && user.isNotEmpty
        ? '/api/user/public/${Uri.encodeComponent(user)}/avatar?v=${Uri.encodeComponent(textOf(item, "avatar_updated_at"))}'
        : '';
    return Container(
      key: highlight ? target : ValueKey('gallery-comment-$id'),
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
      decoration: BoxDecoration(
        color: highlight ? p.selected : null,
        border: Border(top: BorderSide(color: p.line)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SiteAvatar(value: avatar, name: name, site: owner.site, size: 32),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    InkWell(
                      onTap: user.isEmpty
                          ? null
                          : () => widget.onGo(
                              '/users/${Uri.encodeComponent(user)}',
                            ),
                      child: Text(
                        name,
                        style: TextStyle(
                          fontSize: 14,
                          color: p.ink,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (!approved) const EditionTopic('审核中', gold: true),
                    if (item['reply_to_name'] != null)
                      Text(
                        '${siteTranslate(context, "回复")} ${item["reply_to_name"]}',
                        style: TextStyle(fontSize: 12, color: p.muted),
                      ),
                    Text(
                      dateText(item['created_at']),
                      style: TextStyle(fontSize: 11, color: p.muted),
                    ),
                  ],
                ),
                SelectableText(
                  textOf(item, 'content'),
                  style: TextStyle(fontSize: 14, color: p.ink, height: 1.7),
                ),
                if (confirm == id)
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const SiteText('删除这条评论？'),
                      TextButton(
                        onPressed: isBusy
                            ? null
                            : () => _act(item, remove: true),
                        child: SiteText(
                          '确认删除',
                          style: TextStyle(color: p.danger),
                        ),
                      ),
                      TextButton(
                        onPressed: () => setState(() => confirm = ''),
                        child: const SiteText('取消'),
                      ),
                    ],
                  )
                else
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    children: [
                      if (approved) ...[
                        EditionActionButton(
                          'heart',
                          item['viewer_liked'] == true ? '已赞' : '点赞',
                          text: editionCount(item['like_count']),
                          active: item['viewer_liked'] == true,
                          onTap: isBusy ? null : () => _act(item),
                        ),
                        TextButton.icon(
                          icon: const SiteIcon('reply', size: 14),
                          label: const SiteText('回复'),
                          onPressed: draft.sending
                              ? null
                              : () {
                                  if (!signed) {
                                    _login();
                                    return;
                                  }
                                  draft.target(item);
                                  focus.requestFocus();
                                },
                        ),
                      ],
                      if (signed &&
                          (widget.admin ||
                              item['can_delete'] == true ||
                              textOf(item, 'user_id') ==
                                  widget.controller.account?.id))
                        TextButton(
                          onPressed: isBusy
                              ? null
                              : () => setState(() => confirm = id),
                          child: const SiteText('删除'),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = SitePalette.of(context), len = input.text.runes.length;
    final canSend =
        !draft.sending &&
        !loading &&
        len <= 500 &&
        input.text.trim().isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          EditionLabel('评论', 'message', trailing: Text('$total')),
          if (signed) ...[
            if (draft.reply != null)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${siteTranslate(context, "回复")} ${userDisplayName(draft.reply!)}',
                    ),
                  ),
                  TextButton(
                    onPressed: draft.sending ? null : () => draft.target(null),
                    child: const SiteText('取消回复'),
                  ),
                ],
              ),
            CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.enter, control: true):
                    _send,
                const SingleActivator(LogicalKeyboardKey.enter, meta: true):
                    _send,
              },
              child: TextField(
                key: const Key('gallery-comment-body'),
                controller: input,
                focusNode: focus,
                minLines: 2,
                maxLines: 5,
                enabled: !draft.sending,
                maxLength: 500,
                decoration: InputDecoration(
                  hintText: siteTranslate(context, '说说你的想法…'),
                  counterText: '',
                ),
                onChanged: (v) => setState(() {
                  draft.text = v;
                  draft.error = '';
                  feedback = '';
                }),
              ),
            ),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '$len / 500',
                  style: TextStyle(color: len > 500 ? p.danger : p.muted),
                ),
                FilledButton(
                  onPressed: canSend ? _send : null,
                  child: SiteText(
                    draft.sending
                        ? '发送中…'
                        : draft.reply != null
                        ? '发表回复'
                        : '发表评论',
                  ),
                ),
              ],
            ),
          ] else
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                onPressed: _login,
                child: const SiteText('登录后评论'),
              ),
            ),
          if (feedback.isNotEmpty || draft.error.isNotEmpty)
            Semantics(
              liveRegion: true,
              child: SiteText(
                draft.error.isEmpty ? feedback : draft.error,
                style: TextStyle(
                  color: draft.error.isEmpty ? p.muted : p.danger,
                ),
              ),
            ),
          for (final row in records) _row(row),
          if (loading)
            const SiteText('正在加载评论…')
          else if (readError.isNotEmpty)
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SiteText(readError),
                TextButton(onPressed: _load, child: const SiteText('重试')),
              ],
            )
          else if (next.isNotEmpty)
            TextButton(onPressed: _load, child: const SiteText('查看更多评论'))
          else if (records.isEmpty)
            const SiteText('还没有评论，来聊聊这张图吧。'),
        ],
      ),
    );
  }
}
