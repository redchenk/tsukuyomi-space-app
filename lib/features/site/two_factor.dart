import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/models.dart';
import '../../core/site_localization.dart';
import '../../core/site_theme.dart';
import '../room/room_controller.dart';
import 'edition_actions.dart';
import 'native_site_shell.dart';
import 'site_icon.dart';
import 'site_widgets.dart';

class TwoFactorField extends StatefulWidget {
  const TwoFactorField({
    super.key,
    required this.controller,
    this.busy = false,
    this.onSubmit,
    this.enrolling = false,
  });
  final TextEditingController controller;
  final bool busy, enrolling;
  final VoidCallback? onSubmit;
  @override
  State<TwoFactorField> createState() => _TwoFactorFieldState();
}

class _TwoFactorFieldState extends State<TwoFactorField> {
  bool recovery = false;
  @override
  Widget build(BuildContext context) {
    final p = SitePalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          key: const Key('two-factor-code'),
          controller: widget.controller,
          enabled: !widget.busy,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          keyboardType: recovery
              ? TextInputType.visiblePassword
              : TextInputType.number,
          maxLength: recovery ? 19 : 6,
          autofillHints: const [AutofillHints.oneTimeCode],
          inputFormatters: [
            if (!recovery) FilteringTextInputFormatter.digitsOnly,
          ],
          onFieldSubmitted: (_) => widget.onSubmit?.call(),
          validator: (value) {
            final text = value?.trim() ?? '';
            final valid = recovery
                ? RegExp(r'^[a-zA-Z0-9]{16}$')
                      .hasMatch(text.replaceAll(RegExp(r'[\s-]'), ''))
                : RegExp(r'^\d{6}$').hasMatch(text);
            return valid
                ? null
                : siteTranslate(context, recovery ? '请输入恢复码' : '请输入 6 位动态码');
          },
          decoration: InputDecoration(
            counterText: '',
            hintText: recovery ? 'xxxx-xxxx-xxxx-xxxx' : '000000',
            labelText: siteTranslate(context, recovery ? '恢复码' : '身份验证器动态码'),
            prefixIcon: const Padding(
              padding: EdgeInsets.all(14),
              child: SiteIcon('shield', size: 18),
            ),
          ),
        ),
        const SizedBox(height: 8),
        SiteText(
          recovery ? '每个恢复码只能使用一次。' : '打开身份验证器，输入月读空间的 6 位动态码。',
          style: TextStyle(fontSize: 13, height: 1.5, color: p.muted),
        ),
        if (!widget.enrolling)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: widget.busy
                  ? null
                  : () {
                      widget.controller.clear();
                      setState(() => recovery = !recovery);
                    },
              child: SiteText(recovery ? '使用动态码' : '使用恢复码'),
            ),
          ),
      ],
    );
  }
}

class TwoFactorSettings extends StatefulWidget {
  const TwoFactorSettings({super.key, required this.controller});
  final RoomController controller;
  @override
  State<TwoFactorSettings> createState() => _TwoFactorSettingsState();
}

class _TwoFactorSettingsState extends State<TwoFactorSettings> {
  final _password = TextEditingController(), _code = TextEditingController();
  final _form = GlobalKey<FormState>();
  late EditionSession _session;
  int _revision = 0, _remaining = 0;
  bool _busy = false, _copied = false;
  bool? _enabled;
  String _step = '', _error = '', _secret = '', _uri = '';
  List<String> _codes = [];
  Timer? _timer;
  @override
  void initState() {
    super.initState();
    _session = EditionSession(widget.controller);
    widget.controller.addListener(_checkOwner);
    _submit();
  }

  void _checkOwner() {
    if (_session.current && !widget.controller.sessionExpired) return;
    _revision++;
    _session = EditionSession(widget.controller);
    setState(() {
      _clear();
      _busy = false;
      _enabled = null;
    });
    if (widget.controller.account != null &&
        !widget.controller.sessionExpired) {
      _submit();
    }
  }

  void _clear() {
    _timer?.cancel();
    _password.clear();
    _code.clear();
    _error = _step = _uri = _secret = '';
    _copied = false;
    _codes = [];
  }

  @override
  void dispose() {
    _revision++;
    widget.controller.removeListener(_checkOwner);
    _timer?.cancel();
    _password.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy ||
        !_session.current ||
        widget.controller.sessionExpired ||
        widget.controller.account == null) {
      return;
    }
    if (_step.isNotEmpty && !(_form.currentState?.validate() ?? false)) return;
    final ticket = ++_revision, session = _session, action = _step;
    bool valid() => mounted && ticket == _revision && session.current;
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      final body = switch (action) {
        'setup' => {'password': _password.text},
        'enable' => {'code': _code.text.trim()},
        'disable' => {
          'password': _password.text,
          'twoFactorCode': _code.text.trim(),
        },
        _ => null,
      };
      const path = '/api/auth/two-factor';
      final result = await session.request(
        body == null ? 'GET' : 'POST',
        body == null ? path : '$path/$action',
        body,
      );
      if (!valid()) return;
      final data = mapOf(result['data']);
      if (action == 'setup') {
        final credential = textOf(data, 'key'), qr = textOf(data, 'uri');
        if (credential.isEmpty ||
            !qr.startsWith('otpauth://totp/') ||
            qr.length > 2000) {
          throw const ApiFailure('验证服务暂不可用，请稍后重试');
        }
        setState(() {
          _clear();
          _step = 'enable';
          _secret = credential;
          _uri = qr;
          _timer = Timer(const Duration(minutes: 10), () {
            if (mounted && _step == 'enable') {
              setState(() {
                _clear();
                _error = '验证已过期，请重新设置';
              });
            }
          });
        });
        return;
      }
      if (data['enabled'] is! bool) throw const ApiFailure('验证服务暂不可用，请稍后重试');
      setState(() {
        _clear();
        _enabled = data['enabled'] == true;
        _remaining = editionInt(data['remaining']);
        if (action == 'enable' && data['codes'] is List) {
          _codes = (data['codes'] as List).whereType<String>().toList();
          _step = 'recovery';
        }
      });
    } catch (e) {
      if (valid()) {
        setState(() {
          _code.clear();
          _error = '$e';
        });
      }
    } finally {
      if (valid()) setState(() => _busy = false);
    }
  }

  Future<void> _copy() async {
    if (_codes.isEmpty || !_session.current) return;
    try {
      await Clipboard.setData(ClipboardData(text: _codes.join('\n')));
      if (mounted && _step == 'recovery') setState(() => _copied = true);
    } catch (_) {
      if (mounted) editionMessage(context, '复制失败，请手动复制');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = SitePalette.of(context);
    final disabling = _step == 'disable';
    return NativeSiteSection(
      title: '登录二次验证',
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            if (_enabled != null)
              SiteText(
                _enabled! ? '已开启' : '未开启',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: _enabled! ? p.success : p.muted,
                ),
              ),
            if (_busy) const LinearProgressIndicator(minHeight: 2),
            if (_error.isNotEmpty)
              Semantics(
                liveRegion: true,
                child: SiteText(_error, style: TextStyle(color: p.danger)),
              ),
            if (_enabled == null) ...[
              if (!_busy)
                TextButton(onPressed: _submit, child: const SiteText('重试')),
            ] else if (_step.isEmpty) ...[
              const SiteText('开启后，使用密码、邮箱或第三方账号登录时，还需输入身份验证器动态码。'),
              if (_enabled!) SiteText('剩余 $_remaining 个恢复码'),
              OutlinedButton(
                onPressed: _busy
                    ? null
                    : () => setState(
                        () => _step = _enabled! ? 'disable' : 'setup',
                      ),
                child: SiteText(_enabled! ? '关闭二次验证' : '开启二次验证'),
              ),
            ] else if (_step == 'recovery') ...[
              const SiteText('二次验证已开启。请离线保存以下恢复码，每个只能用一次，关闭后不再显示。'),
              Wrap(
                spacing: 18,
                runSpacing: 10,
                children: [
                  for (final code in _codes)
                    SelectableText(
                      code,
                      style: const TextStyle(fontFamily: 'monospace'),
                    ),
                ],
              ),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: _copy,
                    child: SiteText(_copied ? '已复制' : '复制恢复码'),
                  ),
                  FilledButton(
                    onPressed: () => setState(_clear),
                    child: const SiteText('我已保存'),
                  ),
                ],
              ),
            ] else ...[
              if (_step == 'enable') ...[
                const SiteText('用身份验证器扫描二维码，或手动输入下方密钥。请在 10 分钟内完成验证。'),
                Center(
                  child: QrImageView(
                    data: _uri,
                    backgroundColor: Colors.white,
                    size: 188,
                    errorCorrectionLevel: QrErrorCorrectLevel.M,
                    semanticsLabel: siteTranslate(context, '身份验证器配对二维码'),
                  ),
                ),
                SelectableText(
                  _secret,
                  style: const TextStyle(fontFamily: 'monospace'),
                ),
              ] else
                TextFormField(
                  controller: _password,
                  key: const Key('factor-password'),
                  enabled: !_busy,
                  obscureText: true,
                  enableSuggestions: false,
                  autocorrect: false,
                  autofillHints: const [AutofillHints.password],
                  decoration: InputDecoration(
                    labelText: siteTranslate(context, '当前密码'),
                  ),
                  validator: (s) => s == null || s.isEmpty
                      ? siteTranslate(context, '请填写此项')
                      : null,
                ),
              if (_step != 'setup')
                TwoFactorField(
                  controller: _code,
                  enrolling: !disabling,
                  busy: _busy,
                  onSubmit: _submit,
                ),
              Wrap(
                spacing: 10,
                children: [
                  FilledButton(
                    onPressed: _busy ? null : _submit,
                    style: disabling
                        ? FilledButton.styleFrom(
                            backgroundColor: p.danger,
                            foregroundColor: p.surface,
                          )
                        : null,
                    child: SiteText(
                      disabling
                          ? '确认关闭'
                          : _step == 'setup'
                          ? '下一步'
                          : '确认开启',
                    ),
                  ),
                  TextButton(
                    onPressed: _busy ? null : () => setState(_clear),
                    child: const SiteText('取消'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
