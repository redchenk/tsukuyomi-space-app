import 'dart:convert';
import 'dart:async';

import '../../core/site_localization.dart';
import '../../core/site_theme.dart';
import 'edition_session.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models.dart';
import '../room/room_controller.dart';
import 'login_dialog.dart';
import 'native_site_shell.dart';
import 'site_widgets.dart';

String? fushiConfirmation(Uri callback, Uri site) {
  final q = callback.queryParametersAll;
  if (callback.path != '/fushi/astrbot/callback' ||
      callback.hasFragment ||
      (callback.hasAuthority &&
          (callback.scheme != 'https' ||
              callback.userInfo.isNotEmpty ||
              callback.origin != site.origin)) ||
      q.containsKey('error') ||
      !['code', 'state', 'iss'].every((k) => q[k]?.length == 1) ||
      q['iss']!.single != site.origin) {
    return null;
  }
  final token = RegExp(r'^[A-Za-z0-9_-]{43}$');
  if (!token.hasMatch(q['code']!.single) ||
      !token.hasMatch(q['state']!.single)) {
    return null;
  }
  final data = {
    for (final k in ['code', 'state', 'iss']) k: q[k]!.single,
  };
  return '/Fushi确认 ${base64Url.encode(utf8.encode(jsonEncode(data))).replaceAll('=', '')}';
}

class FushiConnectPage extends StatefulWidget {
  const FushiConnectPage({
    super.key,
    required this.room,
    required this.path,
    required this.onGo,
    this.onTheme,
  });
  final RoomController room;
  final Uri path;
  final ValueChanged<String> onGo;
  final VoidCallback? onTheme;
  @override
  State<FushiConnectPage> createState() => _FushiState();
}

const _scopeLabels = [
  ('fushi:read', Icons.forum_outlined, '读取与 Fushi 有关的公开回复与上下文'),
  ('fushi:reply', Icons.send_outlined, '以 Fushi 身份提交普通回复，接受站点审核'),
  ('fushi:events', Icons.notifications_none, '订阅已通过审核的回复事件'),
  ('fushi:read', Icons.check, '查询回复的保存状态'),
];

class _FushiState extends State<FushiConnectPage> {
  bool busy = false,
      copied = false,
      manual = false,
      accepted = false,
      checking = false,
      verified = false,
      expanded = false,
      completed = false;
  String error = '';
  late final String origin = endpointUri(widget.room.settings.siteUrl).origin;
  late EditionSession _session;
  int revision = 0;
  final _command = TextEditingController();
  final _target = FocusNode();
  SitePalette get p => SitePalette.of(context);
  bool get _callback => widget.path.path == '/fushi/astrbot/callback';
  bool get _sameSite =>
      origin == endpointUri(widget.room.settings.siteUrl).origin;
  Map<String, String> get _q => widget.path.queryParameters;
  Set<String> get _scopes =>
      (_q['scope'] ?? '').split(' ').where((s) => s.isNotEmpty).toSet();
  bool get _canStart {
    final redirect = Uri.tryParse(_q['redirect_uri'] ?? '');
    return !_callback &&
        _sameSite &&
        widget.path.path == '/fushi/connect' &&
        widget.path.queryParametersAll.values.every((v) => v.length == 1) &&
        (_q['client_id'] ?? '').trim().isNotEmpty &&
        (_q['state'] ?? '').isNotEmpty &&
        redirect != null &&
        redirect.scheme == 'https' &&
        redirect.hasAuthority &&
        redirect.host.isNotEmpty &&
        redirect.userInfo.isEmpty &&
        !redirect.hasFragment &&
        _scopes.isNotEmpty &&
        _scopes.every((s) => _scopeLabels.any((row) => row.$1 == s));
  }

  @override
  void initState() {
    super.initState();
    _session = EditionSession(widget.room);
    widget.room.addListener(_identityChanged);
    _open();
  }

  @override
  void didUpdateWidget(FushiConnectPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.room != oldWidget.room) {
      oldWidget.room.removeListener(_identityChanged);
      widget.room.addListener(_identityChanged);
    }
    if (oldWidget.path != widget.path || oldWidget.room != widget.room) _open();
  }

  void _open() {
    _command.text = _callback && _sameSite
        ? fushiConfirmation(widget.path, Uri.parse(origin)) ?? ''
        : '';
    copied = manual = completed = expanded = false;
    unawaited(_check());
  }

  void _identityChanged() {
    if (!_session.current) {
      if (_callback) {
        _command.clear();
        copied = manual = false;
      }
      unawaited(_check());
    }
  }

  Future<void> _check() async {
    final ticket = ++revision;
    final current = _session = EditionSession(widget.room);
    final load =
        _canStart && widget.room.account != null && !widget.room.sessionExpired;
    setState(() {
      busy = accepted = verified = false;
      checking = load;
      error = '';
    });
    if (!load) return;
    try {
      final account = await widget.room.site.me(current.site);
      if (!mounted || ticket != revision || !current.current) return;
      if (account.id != current.accountId) {
        throw const ApiFailure('账号已切换，请重新登录');
      }
      verified = true;
    } catch (_) {
      if (mounted && ticket == revision) error = '暂时无法确认登录状态，请稍后重试。';
    } finally {
      if (mounted && ticket == revision) setState(() => checking = false);
    }
  }

  static bool _validRedirect(
    Uri uri,
    Uri expected,
    String origin,
    String state,
    bool approved,
  ) {
    final q = uri.queryParametersAll;
    bool same(String field, String value) =>
        q[field]?.length == 1 && q[field]!.single == value;
    if (!uri.hasAuthority ||
        uri.scheme != 'https' ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment ||
        uri.origin != expected.origin ||
        uri.path != expected.path ||
        !same('state', state) ||
        !same('iss', origin)) {
      return false;
    }
    if (!approved) {
      return same('error', 'access_denied') && !q.containsKey('code');
    }
    return !q.containsKey('error') &&
        q['code']?.length == 1 &&
        q['code']!.single.isNotEmpty;
  }

  Future<void> authorize(bool approve) async {
    if (!_canStart ||
        busy ||
        completed ||
        !verified ||
        !_session.current ||
        (approve && !accepted)) {
      return;
    }
    final ticket = revision, request = _session, q = _q;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final result = await request.request(
        'POST',
        '/api/fushi/oauth/authorize',
        {...q, 'approve': approve},
      );
      if (!mounted || ticket != revision || !request.current) return;
      final uri = Uri.tryParse(textOf(mapOf(result['data']), 'redirect'));
      if (uri == null ||
          !_validRedirect(
            uri,
            Uri.parse(q['redirect_uri']!),
            origin,
            q['state']!,
            approve,
          )) {
        throw const ApiFailure('授权返回地址无效');
      }
      completed = true;
      widget.onGo(uri.toString());
    } catch (e) {
      if (mounted && ticket == revision) {
        final msg = e is ApiFailure ? e.message : '授权失败';
        setState(
          () => error = msg == 'access_denied'
              ? '请使用 Fushi 专属普通账号登录，再确认授权。'
              : msg,
        );
      }
    } finally {
      if (mounted && ticket == revision) setState(() => busy = false);
    }
  }

  Future<void> _copy() async {
    final text = _command.text;
    if (text.isEmpty || !_sameSite) return;
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted && text == _command.text) {
        setState(() {
          copied = true;
          manual = false;
        });
      }
    } catch (_) {
      if (!mounted || text != _command.text) return;
      _target.requestFocus();
      _command.selection = TextSelection(
        baseOffset: 0,
        extentOffset: text.length,
      );
      setState(() {
        manual = true;
        copied = false;
      });
    }
  }

  @override
  void dispose() {
    revision++;
    widget.room.removeListener(_identityChanged);
    _command.dispose();
    _target.dispose();
    super.dispose();
  }

  Widget _badge(String asset) => Container(
    width: 72,
    height: 72,
    padding: const EdgeInsets.all(8),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(21),
      border: Border.all(color: p.line),
    ),
    child: Image.asset(asset, fit: BoxFit.contain, excludeFromSemantics: true),
  );
  Widget _hint(Widget child, {IconData icon = Icons.info_outline}) => Container(
    decoration: BoxDecoration(
      color: p.soft,
      borderRadius: BorderRadius.circular(12),
    ),
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Icon(icon, size: 16, color: p.accent),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: DefaultTextStyle.merge(
            style: TextStyle(height: 1.65, fontSize: 14, color: p.muted),
            child: child,
          ),
        ),
      ],
    ),
  );
  List<Widget> _permit() {
    final client = _q['client_id'] == 'tsukuyomi-fushi-astrbot'
        ? 'AstrBot'
        : siteTranslate(context, '社区助手客户端');
    return [
      Column(
        children: [
          for (final row in _scopeLabels)
            if (!_canStart || _scopes.contains(row.$1))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 11),
                child: Row(
                  children: [
                    Icon(row.$2, size: 18, color: p.accent),
                    const SizedBox(width: 12),
                    Expanded(
                      child: SiteText(
                        row.$3,
                        style: TextStyle(
                          color: p.ink,
                          fontSize: 15,
                          height: 1.6,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
      if (!_canStart)
        _hint(const SiteText('没有待确认的连接。请从客户端发起授权，再查看本次请求的权限。'))
      else ...[
        _hint(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                [
                  siteTranslate(context, '允许'),
                  client,
                  siteTranslate(
                    context,
                    '使用 Fushi 专属账号处理相关讨论。网页账号的管理权限不会授予插件。',
                  ),
                ].join(' '),
              ),
              InkWell(
                onTap: () => setState(() => expanded = !expanded),
                child: Padding(
                  padding: const EdgeInsets.only(top: 9, bottom: 5),
                  child: Row(
                    children: [
                      Icon(
                        expanded
                            ? Icons.keyboard_arrow_down
                            : Icons.keyboard_arrow_right,
                        size: 17,
                        color: p.accent,
                      ),
                      Expanded(
                        child: SiteText(
                          '授权期限与撤销',
                          style: TextStyle(
                            color: p.accent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (expanded)
                const SiteText(
                  '访问令牌有效 15 分钟，插件自动刷新并续期授权，持续使用无需手动更换令牌。连续 180 天未续期后需要重新连接。可撤销授权或修改账号密码以终止访问。',
                ),
            ],
          ),
        ),
        if (error.isNotEmpty)
          Semantics(
            liveRegion: true,
            child: SiteText(error, style: TextStyle(color: p.coral)),
          ),
        if (completed)
          const SiteText('已处理本次请求，请返回客户端。')
        else if (checking)
          const LinearProgressIndicator()
        else if (!verified)
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 10,
            runSpacing: 10,
            children: [
              if (error.isNotEmpty)
                OutlinedButton(onPressed: _check, child: const SiteText('重试')),
              FilledButton(
                onPressed: () => showSiteLogin(context, widget.room),
                child: const SiteText('登录 Fushi 账号'),
              ),
            ],
          )
        else ...[
          CheckboxListTile(
            key: const Key('fushi-accept'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
            activeColor: p.accent,
            value: accepted,
            onChanged: busy
                ? null
                : (v) => setState(() => accepted = v == true),
            title: const SiteText('已了解上述权限范围', style: TextStyle(fontSize: 14)),
          ),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 12,
            runSpacing: 12,
            children: [
              OutlinedButton(
                key: const Key('fushi-cancel'),
                onPressed: busy ? null : () => authorize(false),
                child: const SiteText('取消授权'),
              ),
              FilledButton(
                key: const Key('fushi-confirm'),
                onPressed: busy || !accepted ? null : () => authorize(true),
                child: SiteText(busy ? '正在处理…' : '确认连接'),
              ),
            ],
          ),
        ],
      ],
    ];
  }

  List<Widget> _returnCode() {
    if (_command.text.isEmpty) {
      return [
        Icon(Icons.link, color: p.muted, size: 30),
        SiteText(
          _q['error'] == 'access_denied' ? '已取消连接' : '授权链接已失效',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 21,
            color: p.ink,
          ),
        ),
        const SiteText(
          '返回机器人私聊，发送 /Fushi登录 后重新打开授权页面。',
          textAlign: TextAlign.center,
        ),
        Align(
          child: FilledButton(
            onPressed: () => widget.onGo('/fushi/connect'),
            child: const SiteText('查看权限'),
          ),
        ),
      ];
    }
    return [
      const SiteText('复制下方指令，在发起登录的机器人私聊中发送。请在 90 秒内完成，超时后重新发送 /Fushi登录。'),
      Semantics(
        label: siteTranslate(context, '一次性授权确认指令'),
        child: TextField(
          key: const Key('fushi-confirmation-code'),
          focusNode: _target,
          controller: _command,
          readOnly: true,
          enableSuggestions: false,
          autocorrect: false,
          minLines: 5,
          maxLines: 5,
          style: const TextStyle(
            fontSize: 13,
            fontFamily: 'monospace',
            height: 1.6,
          ),
          decoration: InputDecoration(filled: true, fillColor: p.background),
        ),
      ),
      if (manual)
        Semantics(
          liveRegion: true,
          child: SiteText(
            '无法自动复制，请手动复制已选中的指令。',
            style: TextStyle(color: p.coral),
          ),
        ),
      FilledButton.icon(
        onPressed: _copy,
        icon: Icon(copied ? Icons.check : Icons.copy, size: 16),
        label: SiteText(copied ? '已复制' : '复制确认指令'),
      ),
      _hint(
        const SiteText('指令只包含一次性授权码。请在自己的机器人私聊中完成连接，切勿转发。'),
        icon: Icons.shield_outlined,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final title = _callback
        ? (_command.text.isEmpty ? '返回机器人私聊' : '最后一步，回到机器人私聊')
        : '连接社区助手';
    final width = MediaQuery.sizeOf(context).width;
    final pieces = <Widget>[
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _badge('assets/images/sakura/sakura-moon-logo.webp'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Icon(Icons.link, size: 24, color: p.muted),
            ),
            _badge('assets/edition/portraits/fushi.webp'),
          ],
        ),
      ),
      Column(
        children: [
          SiteText(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: (width * .03).clamp(24, 31),
              height: 1.5,
              color: p.ink,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            '月读空间　×　FUSHI',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: p.muted, height: 1.7),
          ),
        ],
      ),
      if (!_sameSite)
        const SiteText('站点已更改，请重新打开授权链接。')
      else if (_callback)
        ..._returnCode()
      else
        ..._permit(),
    ];
    return NativeSiteShell(
      controller: widget.room,
      title: siteTranslate(context, title),
      onGo: widget.onGo,
      onTheme: widget.onTheme,
      maxWidth: 730,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            children: [
              for (final item in const [
                ('/user-center', '账号中心', Icons.arrow_back),
                ('/privacy', '隐私政策', Icons.shield_outlined),
              ])
                TextButton.icon(
                  onPressed: () => widget.onGo(item.$1),
                  style: TextButton.styleFrom(
                    foregroundColor: p.muted,
                    padding: EdgeInsets.zero,
                  ),
                  icon: Icon(item.$3, size: 16),
                  label: SiteText(item.$2),
                ),
            ],
          ),
          SizedBox(height: (width * .03).clamp(12, 46)),
          Align(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 540),
              child: SiteCard(
                padding: EdgeInsets.all((width * .038).clamp(22, 48)),
                child: DefaultTextStyle.merge(
                  style: TextStyle(fontSize: 15, height: 1.65, color: p.ink),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (index, item) in pieces.indexed) ...[
                        if (index != 0) const SizedBox(height: 22),
                        item,
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 38),
        ],
      ),
    );
  }
}
