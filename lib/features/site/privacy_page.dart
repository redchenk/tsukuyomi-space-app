import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/models.dart';
import '../../core/privacy_policy.dart';
import '../../core/site_client.dart';
import '../../core/site_localization.dart';
import '../room/room_controller.dart';
import 'native_site_shell.dart';
import '../../core/site_theme.dart';
import 'edition_widgets.dart';
import 'edition_rail.dart';
import 'site_icon.dart';
import 'site_widgets.dart';

class PrivacyPage extends StatefulWidget {
  const PrivacyPage({
    super.key,
    required this.controller,
    required this.onGo,
    this.path = '/privacy',
    this.onTheme,
  });
  final RoomController controller;
  final ValueChanged<String> onGo;
  final String path;
  final VoidCallback? onTheme;
  @override
  State<PrivacyPage> createState() => _PrivacyPageState();
}

class _PrivacyPageState extends State<PrivacyPage> {
  RoomController get c => widget.controller;
  final Map<String, dynamic> _policy = privacyPolicy;
  String get _deletionPolicyVersion => textOf(_policy, 'version');
  final _scroll = ScrollController();
  final _index = ScrollController();
  final _anchors = <int, GlobalKey>{}, _entries = <int, GlobalKey>{};
  int _active = 0;
  bool _syncPending = false;
  void _jump(int i) {
    final target = _anchors[i]?.currentContext;
    if (target != null) {
      Scrollable.ensureVisible(
        target,
        alignment: .04,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 230),
      );
    }
  }

  Future<void> _initial() async {
    // A signed-in request may add confirmation controls or a receipt above
    // the policy. Resolve direct links only once the final layout is ready.
    final path = widget.path, scope = _identity;
    if (_deleting) await _load();
    if (!mounted || path != widget.path || scope != _identity) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || path != widget.path || scope != _identity) return;
      final fragment = Uri.parse(widget.path).fragment;
      if (_deleting) {
        if (fragment == 'data-scope') _jump(7);
        return;
      }
      if (fragment.startsWith('privacy-')) {
        _jump((int.tryParse(fragment.substring(8)) ?? 0) - 1);
      }
    });
  }

  void _sync() {
    if (_syncPending || _deleting) return;
    _syncPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncPending = false;
      if (!mounted || !_scroll.hasClients || _deleting) return;
      final edge = MediaQuery.sizeOf(context).width <= 895 ? 114 : 148;
      var next = 0;
      for (final e in _anchors.entries) {
        final box = e.value.currentContext?.findRenderObject();
        if (box is RenderBox &&
            box.hasSize &&
            box.localToGlobal(Offset.zero).dy <= edge) {
          next = e.key;
        }
      }
      if (_scroll.position.extentAfter < 2) next = _anchors.length - 1;
      if (next == _active || next < 0) return;
      setState(() => _active = next);
      final node = _entries[next]?.currentContext?.findRenderObject();
      if (node != null && _index.hasClients) {
        _index.position.ensureVisible(node, alignment: .4);
      }
    });
  }

  Map<String, dynamic> _request = {};
  String _error = '', _scope = '', _mailError = '';
  bool _busy = false, _loading = true, _confirmed = false;
  int _epoch = 0;
  bool get _deleting => Uri.parse(widget.path).path == '/delete-account';
  bool get _loggedIn => !c.loading && c.account != null && !c.sessionExpired;
  String get _identity =>
      '${endpointUri(c.settings.siteUrl).origin}:${c.account?.id}:${c.sessionExpired}:${c.loading}:${c.site is SiteClient ? (c.site as SiteClient).sessionRevision : 0}';
  bool get _english =>
      (SiteLocaleScope.maybeOf(context)?.language ?? 'zh') != 'zh';
  String t(String zh, String en) => _english ? en : zh;

  @override
  void initState() {
    super.initState();
    _scope = _identity;
    _scroll.addListener(_sync);
    c.addListener(_accountChanged);
    _initial();
  }

  void _accountChanged() {
    if (_scope == _identity) return;
    _scope = _identity;
    _epoch++;
    setState(() {
      _request = {};
      _confirmed = false;
      _error = '';
      _busy = false;
    });
    if (_deleting) _initial();
  }

  @override
  void didUpdateWidget(covariant PrivacyPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != c) {
      oldWidget.controller.removeListener(_accountChanged);
      c.addListener(_accountChanged);
      _accountChanged();
    }
    if (oldWidget.path != widget.path) {
      _epoch++;
      _request = {};
      _confirmed = false;
      _loading = _deleting;
      _initial();
    }
  }

  @override
  void dispose() {
    _epoch++;
    _index.dispose();
    _scroll.dispose();
    c.removeListener(_accountChanged);
    super.dispose();
  }

  Future<void> _load() async {
    if (!_loggedIn) {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
      return;
    }
    await _run(
      'GET',
      '/api/account-deletion/me?_=${DateTime.now().millisecondsSinceEpoch}',
    );
  }

  Future<void> _run(
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    if (!_loggedIn) return;
    final epoch = ++_epoch, scope = _identity;
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      final result = await (c.site as SiteDataService).request(
        c.settings.siteUrl,
        method,
        path,
        body,
      );
      if (!mounted || epoch != _epoch || scope != _identity || !_loggedIn) {
        return;
      }
      setState(() {
        _request = mapOf(result['data']);
        _confirmed = false;
      });
    } catch (error) {
      if (mounted && epoch == _epoch && scope == _identity) {
        setState(() {
          _error = error is ApiFailure
              ? error.message
              : t(
                  '请求失败，请重试或通过邮箱联系。',
                  'Request failed. Retry or contact us by email.',
                );
        });
      }
    } finally {
      if (mounted && epoch == _epoch) {
        setState(() {
          _busy = false;
          _loading = false;
        });
      }
    }
  }

  Future<void> _email() async {
    final uri = Uri(
      scheme: 'mailto',
      path: textOf(_policy, 'contact'),
      queryParameters: {'subject': '月读空间 / Tsukuyomi Space 账号注销申请'},
    );
    try {
      if (await launchUrl(uri)) return;
    } catch (_) {
      /* Address remains selectable. */
    }
    if (mounted) {
      setState(() {
        _mailError = t(
          '未能打开邮件应用，请复制邮箱地址自行发送。',
          'Could not open mail. Copy the email address and send your request.',
        );
      });
    }
  }

  Widget _paragraph(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: SelectableText(
      text,
      style: TextStyle(
        height: 2,
        fontSize: MediaQuery.sizeOf(context).width < 768 ? 15 : 16,
        color: SitePalette.of(context).muted,
      ),
    ),
  );
  Widget _requestCard() {
    final status = textOf(_request, 'status');
    final active = ['pending', 'processing'].contains(status);
    final label = {
      'pending': t('等待站长核验', 'Awaiting verification'),
      'processing': t('站长处理中', 'Being processed'),
      'cancelled': t('已撤回申请', 'Request cancelled'),
      'completed': t('已完成处理', 'Completed'),
    }[status];
    return SiteCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            t('提交与进度', 'Request and status'),
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 20,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 20),
          if (_loggedIn)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Row(
                children: [
                  SiteAvatar(
                    site: c.settings.siteUrl,
                    value: c.account!.avatar,
                    name: c.account!.displayName,
                    size: 44,
                    fushiFallback: true,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      c.account!.displayName,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          _paragraph(
            t(
              '由站长核验身份并处理，通常在收到申请后 30 日内完成。提交申请不会立即删除账号或扣除余额。',
              'The administrator verifies and handles your request, normally within 30 days of receipt. Submitting does not immediately delete your account or deduct your balance.',
            ),
          ),
          if (_busy || _loading) const LinearProgressIndicator(),
          if (_error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                _error,
                key: const Key('deletion-error'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (_request.isNotEmpty) ...[
            Text(
              label ?? status,
              key: const Key('deletion-status'),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            _paragraph('${t('申请编号', 'Reference')}: ${textOf(_request, 'id')}'),
            _paragraph(
              '${t('预计处理日期', 'Expected handling date')}: ${textOf(_request, 'due_at').split('T').first}',
            ),
            if (textOf(_request, 'resolution').isNotEmpty)
              _paragraph(textOf(_request, 'resolution')),
            _paragraph(
              t(
                '请保存申请编号。完成后会通过核验后的邮箱通知。',
                'Keep your reference number. Completion will be sent to your verified email.',
              ),
            ),
          ],
          if (_loggedIn && !_loading && !active && _error.isEmpty) ...[
            CheckboxListTile(
              key: const Key('deletion-confirm'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              visualDensity: VisualDensity.compact,
              checkboxShape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(5),
              ),
              titleAlignment: ListTileTitleAlignment.top,
              dense: true,
              value: _confirmed,
              onChanged: _busy
                  ? null
                  : (v) => setState(() {
                      _confirmed = v ?? false;
                    }),
              title: Text(
                t(
                  '我已阅读下方的数据范围与余额处理说明，申请注销当前登录的月读空间账号及其关联数据。',
                  'I have read the data and balance information below and request deletion of my signed-in Tsukuyomi Space account and associated data.',
                ),
                style: const TextStyle(fontSize: 14, height: 1.85),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              key: const Key('deletion-submit'),
              onPressed: !_confirmed || _busy || _policy.isEmpty
                  ? null
                  : () => _run('POST', '/api/account-deletion', {
                      'confirmation': 'DELETE_ACCOUNT',
                      'policyVersion': _deletionPolicyVersion,
                    }),
              child: Text(
                _busy
                    ? t('正在提交…', 'Submitting…')
                    : t('提交注销申请', 'Submit deletion request'),
              ),
            ),
          ],
          const SizedBox(height: 20),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              if (_loggedIn && status == 'pending')
                OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => _run(
                          'POST',
                          '/api/account-deletion/${Uri.encodeComponent(textOf(_request, 'id'))}/cancel',
                          {},
                        ),
                  child: Text(t('撤回申请', 'Cancel request')),
                ),
              if (_loggedIn)
                SizedBox(
                  width:
                      MediaQuery.sizeOf(context).width <= 760 &&
                          status != 'pending'
                      ? double.infinity
                      : null,
                  child: OutlinedButton(
                    onPressed: _busy ? null : _load,
                    child: Text(t('刷新状态', 'Refresh status')),
                  ),
                ),
              if (!_loggedIn)
                FilledButton(
                  onPressed: () =>
                      widget.onGo('/login?redirect=/delete-account'),
                  child: Text(t('登录后在线提交', 'Sign in to submit')),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _requestHelp() {
    const heading = TextStyle(
      fontSize: 20,
      height: 1.45,
      fontWeight: FontWeight.w700,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SiteText('数据处理范围', style: heading),
        const SizedBox(height: 12),
        _paragraph(
          t(
            '请先阅读下方的保存、删除、备份与余额处理说明。',
            'Read the information about retention, deletion, backups and your balance below.',
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const Key('deletion-data-scope'),
            style: TextButton.styleFrom(padding: EdgeInsets.zero),
            onPressed: () => _jump(7),
            label: const SiteText('查看处理说明'),
            iconAlignment: IconAlignment.end,
            icon: const SiteIcon('arrowDown', size: 15),
          ),
        ),
        const SizedBox(height: 28),
        Text(
          t('无法登录或已卸载 App？', 'Cannot sign in or already uninstalled?'),
          style: heading,
        ),
        const SizedBox(height: 12),
        _paragraph(
          t(
            '无需重新安装。请从绑定邮箱发送邮件，说明用户名和注销或部分数据删除请求。不要提供密码、验证码或 API 密钥。',
            'No reinstall is required. Email us from your linked address with your username and account or selected-data deletion request. Never send passwords, verification codes or API keys.',
          ),
        ),
        SelectableText(textOf(_policy, 'contact')),
        if (_mailError.isNotEmpty)
          Text(
            _mailError,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton.icon(
            onPressed: _email,
            icon: const SiteIcon('mail', size: 16),
            label: Text(t('发送注销申请邮件', 'Email a deletion request')),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final copy = mapOf(_policy[_english ? 'en' : 'zh']);
    final allSections = rowsOf(copy['sections']);
    final p = SitePalette.of(context);
    final contact = textOf(_policy, 'contact');
    final title = _deleting
        ? t('账号注销', 'Delete account')
        : textOf(copy, 'title');
    Widget section(int i) {
      final item = allSections[i];
      return Container(
        key: _anchors.putIfAbsent(i, GlobalKey.new),
        padding: const EdgeInsets.only(top: 30, bottom: 16),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: p.line)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!_deleting) ...[
                  Text(
                    (i + 1).toString().padLeft(2, '0'),
                    style: TextStyle(
                      fontSize: MediaQuery.sizeOf(context).width < 768
                          ? 19
                          : 22,
                      color: p.accent,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 13),
                ],
                Expanded(
                  child: Text(
                    textOf(item, 'title'),
                    style: TextStyle(
                      color: p.ink,
                      fontSize: MediaQuery.sizeOf(context).width < 768
                          ? 19
                          : 22,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            for (final line in item['paragraphs'] as List) _paragraph('$line'),
          ],
        ),
      );
    }

    Widget contents(bool compact) {
      final links = [
        for (final (i, s) in allSections.indexed)
          Padding(
            padding: EdgeInsets.only(
              right: compact ? 8 : 0,
              bottom: compact ? 0 : 4,
            ),
            child: Semantics(
              selected: i == _active,
              child: Material(
                color: _active == i
                    ? p.selected
                    : compact
                    ? p.soft
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  key: _entries.putIfAbsent(i, GlobalKey.new),
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _jump(i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 11,
                    ),
                    child: Row(
                      mainAxisSize: compact
                          ? MainAxisSize.min
                          : MainAxisSize.max,
                      children: [
                        Text(
                          (i + 1).toString().padLeft(2, '0'),
                          style: TextStyle(
                            fontSize: 12,
                            color: _active == i ? p.accent : p.muted,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            textOf(s, 'title'),
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: _active == i
                                  ? FontWeight.bold
                                  : FontWeight.w500,
                              color: _active == i ? p.accent : p.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ];
      return SingleChildScrollView(
        controller: _index,
        scrollDirection: compact ? Axis.horizontal : Axis.vertical,
        child: compact
            ? Row(children: links)
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(left: 12, bottom: 12),
                    child: SiteText(
                      '目录',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  ...links,
                ],
              ),
      );
    }

    return NativeSiteShell(
      controller: c,
      title: title,
      onGo: widget.onGo,
      onTheme: widget.onTheme,
      scrollController: _scroll,
      maxWidth: 1250,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_deleting)
            Padding(
              padding: const EdgeInsets.only(top: 16, bottom: 20),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => widget.onGo('/privacy'),
                  icon: const SiteIcon('arrowLeft', size: 16),
                  label: const SiteText('隐私政策'),
                  style: TextButton.styleFrom(
                    foregroundColor: p.ink,
                    padding: EdgeInsets.zero,
                  ),
                ),
              ),
            ),
          if (!_deleting && MediaQuery.sizeOf(context).width < 768)
            const SizedBox(height: 18),
          EditionHeading(
            title,
            _deleting ? 'ACCOUNT DELETION' : 'YOUR PRIVACY',
            translate: false,
            stackBelow: _deleting ? (_english ? 460 : 325) : 300,
            actions: _deleting
                ? TextButton.icon(
                    onPressed: _email,
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      foregroundColor: p.ink,
                    ),
                    icon: const SiteIcon('mail', size: 16),
                    label: Text(contact, style: const TextStyle(fontSize: 13)),
                  )
                : TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: p.muted,
                      padding: EdgeInsets.zero,
                    ),
                    onPressed: () => widget.onGo('/delete-account'),
                    label: Text(t('申请注销账号', 'Request account deletion')),
                    icon: const SiteIcon('arrowUpRight', size: 15),
                    iconAlignment: IconAlignment.end,
                  ),
          ),
          if (_deleting) ...[
            LayoutBuilder(
              builder: (context, box) {
                final width = MediaQuery.sizeOf(context).width;
                if (width <= 760 ||
                    box.maxWidth < 650 ||
                    MediaQuery.textScalerOf(context).scale(14) > 18) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _requestCard(),
                      const SizedBox(height: 24),
                      _requestHelp(),
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 10, child: _requestCard()),
                    SizedBox(width: (width * .05).clamp(28, 75)),
                    Expanded(flex: 9, child: _requestHelp()),
                  ],
                );
              },
            ),
            for (int i = 7; i < 10 && i < allSections.length; i++) section(i),
            const SizedBox(height: 22),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                onPressed: () => widget.onGo('/privacy'),
                child: Text(t('阅读完整隐私政策', 'Read the full privacy policy')),
              ),
            ),
          ] else
            EditionRail(
              scroll: _scroll,
              contents: (compact) => compact
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(left: 11, bottom: 12),
                          child: SiteText(
                            '目录',
                            style: TextStyle(fontSize: 13, color: p.muted),
                          ),
                        ),
                        contents(true),
                      ],
                    )
                  : contents(false),
              breakpoint: 820,
              page: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    runSpacing: 8,
                    children: [
                      Text(
                        textOf(copy, 'intro'),
                        style: TextStyle(
                          color: p.ink,
                          fontSize: MediaQuery.sizeOf(context).width < 768
                              ? 18
                              : 21,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Chip(label: Text(textOf(_policy, 'updatedAt'))),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 15,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: p.soft,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      children: [
                        const SiteIcon('info', size: 16),
                        Text(textOf(_policy, 'app')),
                        TextButton(
                          onPressed: () =>
                              launchUrl(Uri(scheme: 'mailto', path: contact)),
                          child: Text(contact),
                        ),
                      ],
                    ),
                  ),
                  for (int i = 0; i < allSections.length; i++) section(i),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => widget.onGo('/reality'),
                      icon: const SiteIcon('arrowLeft', size: 16),
                      label: const SiteText('现实锚点'),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
