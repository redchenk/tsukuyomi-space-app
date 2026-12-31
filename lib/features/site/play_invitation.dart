import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/site_localization.dart';
import '../../core/site_theme.dart';
import 'edition_session.dart';
import 'site_widgets.dart';

const deliveryLabels = {
  'sent': '邮件服务已接收',
  'sending': '正在发送',
  'failed': '发送失败',
  'unknown': '发送结果待核实',
};

/// The attempt, recipient and version always come from a single server preview.
/// The edit box never participates in the send payload.
class PlayInvitation extends StatefulWidget {
  const PlayInvitation({
    super.key,
    required this.owner,
    required this.application,
    required this.initial,
  });
  final EditionSession owner;
  final String application;
  final Map<String, dynamic> initial;
  @override
  State<PlayInvitation> createState() => _PlayInvitationState();
}

class _PlayInvitationState extends State<PlayInvitation> {
  final link = TextEditingController();
  late Map<String, dynamic> snapshot;
  String error = '', notice = '';
  bool confirmed = false,
      saving = false,
      sending = false,
      uncertain = false,
      denied = false;
  bool get busy => saving || sending;
  bool get current => mounted && widget.owner.current;
  bool get changed => link.text.trim() != snapshot['actionUrl'];
  bool get delivered => const {
    'unknown',
    'sending',
    'sent',
  }.contains(mapOf(snapshot['delivery'])['status']);
  String get id => Uri.encodeComponent(widget.application);
  bool get valid =>
      textOf(snapshot, 'applicationId') == widget.application &&
      [
        'email',
        'attemptId',
        'version',
        'actionUrl',
      ].every((k) => textOf(snapshot, k).trim().isNotEmpty);
  bool get maySend =>
      current &&
      !busy &&
      !uncertain &&
      !denied &&
      !changed &&
      valid &&
      snapshot['configured'] == true &&
      !delivered;

  @override
  void initState() {
    super.initState();
    _setPreview(widget.initial);
  }

  void _setPreview(Map<String, dynamic> data) {
    snapshot = Map.unmodifiable(data);
    link.text = textOf(data, 'actionUrl');
    confirmed = false;
    uncertain = false;
  }

  @override
  void dispose() {
    link.dispose();
    super.dispose();
  }

  void _handle(Object e) {
    if (!current) return;
    setState(() {
      confirmed = false;
      error = e is ApiFailure ? e.message : '操作失败，请稍后重试';
      if (e is ApiFailure && const {401, 403}.contains(e.status)) denied = true;
    });
  }

  Future<void> _refresh() async {
    final raw = mapOf(
      await widget.owner.get('/api/admin/play-testing/$id/invitation-preview'),
    );
    if (!current) return;
    if (textOf(raw, 'applicationId') != widget.application) {
      throw const ApiFailure('申请已变化，请重新打开预览');
    }
    setState(() => _setPreview(raw));
  }

  Future<void> _save() async {
    if (!current ||
        busy ||
        !changed ||
        link.text.trim().isEmpty ||
        denied ||
        uncertain) {
      return;
    }
    setState(() {
      confirmed = false;
      saving = true;
      error = '';
      notice = '';
    });
    try {
      await widget.owner.request(
        'POST',
        '/api/admin/play-testing/invitation-settings',
        {
          'actionUrl': link.text.trim(),
          'previousActionUrl': snapshot['actionUrl'],
        },
      );
      if (!current) return;
      uncertain = true;
      await _refresh();
      if (current) notice = '邀请邮件链接已保存，后续邀请将使用此链接。';
    } catch (e) {
      _handle(e);
    } finally {
      if (current) setState(() => saving = false);
    }
  }

  Future<void> _send() async {
    if (!confirmed || !maySend) return;
    final reviewed = snapshot;
    setState(() {
      sending = true;
      confirmed = false;
      error = '';
      notice = '';
    });
    try {
      final doc = await widget.owner.request(
        'POST',
        '/api/admin/play-testing/$id/invite',
        {
          'confirmation': 'SEND_PLAY_INVITATION',
          'confirmTesterAdded': true,
          for (final k in [
            'email',
            'version',
            'attemptId',
            'previousAttemptId',
          ])
            if (reviewed.containsKey(k)) k: reviewed[k],
        },
      );
      if (!mounted || !widget.owner.current) return;
      final response = mapOf(doc['data']);
      Navigator.pop(
        context,
        response['alreadySent'] == true
            ? '这封邀请已经发送，本次未重复发送。'
            : textOf(mapOf(response['delivery']), 'result', '已提交邀请，请核对发送状态。'),
      );
    } catch (e) {
      if (!current) return;
      // SMTP may have accepted a message even when HTTP failed. Do not
      // re-enable sending until durable delivery state has been fetched.
      uncertain = true;
      _handle(e);
      if (!denied) {
        try {
          await _refresh();
        } catch (e) {
          _handle(e);
        }
      }
    } finally {
      if (current) setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.owner.controller,
    builder: (context, _) {
      final p = SitePalette.of(context), delivery = mapOf(snapshot['delivery']);
      if (!widget.owner.current || denied) {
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
      return PopScope(
        canPop: !busy,
        child: Dialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 24,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: SiteText(
                          '确认测试邀请邮件',
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                      IconButton(
                        onPressed: busy ? null : () => Navigator.pop(context),
                        tooltip: siteTranslate(context, '关闭预览'),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text('收件邮箱  ${textOf(snapshot, 'email')}'),
                  Text('主题  ${textOf(snapshot, 'subject')}'),
                  const SizedBox(height: 18),
                  TextField(
                    controller: link,
                    maxLength: 300,
                    enabled: !busy && !uncertain,
                    autocorrect: false,
                    enableSuggestions: false,
                    keyboardType: TextInputType.url,
                    decoration: InputDecoration(
                      labelText: siteTranslate(context, '邀请链接'),
                      counterText: '',
                    ),
                    onChanged: (_) => setState(() => confirmed = false),
                  ),
                  const SizedBox(height: 8),
                  const SiteText('保存后会更新当前预览，并用于后续邀请邮件。已发送的邮件保持原链接。'),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed:
                          busy ||
                              uncertain ||
                              !changed ||
                              link.text.trim().isEmpty
                          ? null
                          : _save,
                      child: SiteText(saving ? '正在保存…' : '保存链接并更新预览'),
                    ),
                  ),
                  if (changed)
                    SiteText(
                      '链接尚未保存，请先保存并检查更新后的邮件预览。',
                      style: TextStyle(color: p.accent),
                    ),
                  SiteText(
                    snapshot['track'] == 'internal'
                        ? '内部测试邀请 · 不计入封闭测试的连续 14 天'
                        : '封闭测试邀请 · 曾加入内部测试的用户需先退出内部测试',
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      color: p.soft,
                    ),
                    child: SelectableText(
                      textOf(
                        snapshot,
                        'text',
                        plainText(textOf(snapshot, 'html')),
                      ),
                      style: TextStyle(color: p.ink, height: 1.6),
                    ),
                  ),
                  SelectableText(
                    textOf(snapshot, 'actionUrl'),
                    style: TextStyle(color: p.accent),
                  ),
                  const SizedBox(height: 12),
                  if (busy) const LinearProgressIndicator(),
                  if (error.isNotEmpty)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        error,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  if (notice.isNotEmpty) SiteText(notice),
                  if (delivered)
                    Text(
                      '${deliveryLabels[delivery['status']]} · ${textOf(delivery, 'result')}。不会重复发送。',
                    )
                  else if (uncertain || !valid)
                    const SiteText('请关闭预览，重新读取本次邀请状态。')
                  else if (snapshot['configured'] != true)
                    const SiteText('邮件通道未配置，暂时无法发送。')
                  else ...[
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const SiteText(
                        '我已将此邮箱加入该链接对应的 Google Play 测试名单，确认向该邮箱发送以上邀请。',
                      ),
                      value: confirmed,
                      onChanged: maySend
                          ? (v) => setState(() => confirmed = v == true)
                          : null,
                    ),
                    OutlinedButton(
                      onPressed: maySend && confirmed ? _send : null,
                      child: SiteText(sending ? '正在发送邀请…' : '确认发送邀请邮件'),
                    ),
                    const SizedBox(height: 8),
                    SiteText(
                      '邮件服务接收后自动登记为已发邀请，不代表用户已读或已加入测试。',
                      style: TextStyle(fontSize: 13, color: p.muted),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
