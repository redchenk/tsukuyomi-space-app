import '../../core/site_localization.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';

import 'two_factor.dart';
import 'device_login.dart';
import 'edition_widgets.dart';
import 'edition_data.dart';
import '../../core/site_theme.dart';

import 'package:flutter/material.dart';

import 'appearance_picker.dart';
import '../../core/app_theme_controller.dart';

import '../../core/models.dart';
import '../../core/site_client.dart';
import '../room/room_controller.dart';
import 'native_site_shell.dart';
import 'qq_auth.dart';
import 'google_auth.dart';
import 'site_widgets.dart';
import 'site_icon.dart';
import '../room/room_style.dart';

/// Accept only a link from the issuer of the current account.
String? registrationProof(String value, String site, {bool internal = false}) {
  final uri = Uri.tryParse(value.trim());
  if (uri == null || uri.path != '/register' || uri.userInfo.isNotEmpty) {
    return null;
  }
  if (uri.hasScheme || uri.hasAuthority) {
    if (!['http', 'https'].contains(uri.scheme) ||
        !uri.hasAuthority ||
        uri.origin != endpointUri(site).origin) {
      return null;
    }
  } else if (!internal) {
    return null;
  }
  return RegExp(r'^verify=([A-Za-z0-9_-]{1,512})$')
      .firstMatch(uri.fragment)?[1];
}

typedef QQAuthorize = Future<QQAuthGrant?> Function(
  BuildContext context,
  RoomController controller, {
  String redirect,
  bool bindCurrentAccount,
});

class NativeAuthPage extends StatefulWidget {
  const NativeAuthPage({
    super.key,
    required this.controller,
    this.path = '/login',
    required this.onGo,
    this.onTheme,
    this.authorize = showQQAuthorization,
    this.authorizeGitHub = showGitHubAuthorization,
    this.authorizeGoogle = showGoogleAuthorization,
    this.autoStartQQ = false,
    this.onAuthenticated,
  });
  final RoomController controller;
  final String path;
  final ValueChanged<String> onGo;
  final VoidCallback? onTheme;
  final QQAuthorize authorize, authorizeGitHub, authorizeGoogle;
  final bool autoStartQQ;
  final VoidCallback? onAuthenticated;
  @override
  State<NativeAuthPage> createState() => _NativeAuthPageState();
}

/// Shared native flow for UserCenter's QQ binding action. This completes the
/// provider cookie round trip, optional account/email form and session import.
Future<bool> showNativeQQBinding(
  BuildContext context,
  RoomController controller,
) async {
  var completed = false;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => Dialog(
      insetPadding: const EdgeInsets.all(12),
      child: SizedBox(
        width: 960,
        height: MediaQuery.sizeOf(dialogContext).height * .9,
        child: Stack(
          children: [
            NativeAuthPage(
              controller: controller,
              path: '/login?redirect=%2Fuser-center',
              autoStartQQ: true,
              onAuthenticated: () => completed = true,
              onGo: (_) {
                Navigator.pop(dialogContext);
              },
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                tooltip: '关闭绑定',
                onPressed: () => Navigator.pop(dialogContext),
                icon: const Icon(Icons.close),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  return completed;
}

class _NativeAuthPageState extends State<NativeAuthPage> {
  final _form = GlobalKey<FormState>();
  final _factorCode = TextEditingController();
  String _registrationToken = '', _verifiedEmail = '', _factorOwner = '';
  String _registrationMethod = 'code';
  SiteLoginChallenge? _step;
  bool _inlineFactor = false;
  bool get _registering => _mode == 'register' && !qq;
  bool get _confirmed =>
      _registering &&
      _registrationToken.isNotEmpty &&
      _verifiedEmail == _email.text.trim().toLowerCase();
  bool get _factorStep =>
      _step != null || _grant?.transport.hasFactorStep == true;
  bool get _link => _registering && _registrationMethod == 'link';
  final _name = TextEditingController(),
      _email = TextEditingController(),
      _password = TextEditingController(),
      _confirm = TextEditingController(),
      _code = TextEditingController(),
      _qqName = TextEditingController();
  final _cooldowns = <String, DateTime>{};
  Timer? _timer;
  String _mode = 'password',
      _message = '',
      _origin = '',
      _qqMode = '',
      _provider = 'qq',
      _bindMethod = 'password';
  bool _busy = false, _failure = false, _showPassword = false;
  int _generation = 0;
  QQAuthGrant? _grant;
  Map<String, dynamic> _qqProfile = {};
  RoomController get c => widget.controller;
  Uri get route => Uri.parse(widget.path);
  String get redirect =>
      sanitizeAuthRedirect(route.queryParameters['redirect']);
  String get title => _factorStep
      ? '二次验证'
      : _grant != null
      ? (_qqMode == 'email' ? '绑定邮箱' : '$providerName 登录确认')
      : switch (_mode) {
          'register' => '创建账号',
          'reset' => '重设密码',
          _ => '欢迎回来',
        };
  String get providerName => _provider == 'google'
      ? 'Google'
      : _provider == 'github'
      ? 'GitHub'
      : 'QQ';
  bool get githubExisting =>
      _provider == 'github' &&
      _qqProfile['hasEmailMatch'] == true &&
      _email.text.trim().toLowerCase() ==
          textOf(_qqProfile, 'email').toLowerCase();
  bool get qq => _grant != null;
  bool get needsCode => qq
      ? _qqMode == 'email' || (_qqMode == 'bind' && _bindMethod == 'code')
      : _mode != 'password' && !_link && !_confirmed;
  bool get needsPassword => qq
      ? (_qqMode == 'email' && !githubExisting) ||
            (_qqMode == 'bind' && _bindMethod == 'password')
      : _mode != 'code';
  bool get newPassword => qq
      ? _qqMode == 'email' && !githubExisting
      : ['register', 'reset'].contains(_mode);
  String get purpose => qq
      ? (_qqMode == 'email' ? 'oauth_bind' : 'login')
      : switch (_mode) {
          'register' => 'register',
          'reset' => 'password_reset',
          _ => 'login',
        };
  String get codeEmail =>
      (qq
              ? (_qqMode == 'email' ? _email : _name)
              : (_mode == 'code' ? _name : _email))
          .text
          .trim();
  String get cooldownKey => '$purpose:${codeEmail.toLowerCase()}';
  int get cooldown =>
      (_cooldowns[cooldownKey]?.difference(DateTime.now()).inSeconds ?? 0)
          .clamp(0, 60);
  static bool validEmail(String value) =>
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value.trim()) &&
      !value.trim().toLowerCase().endsWith('@oauth.yachiyo.local');
  String? _emailValidation(String? value) =>
      validEmail(value ?? '') ? null : '请输入真实且有效的邮箱';
  @override
  void initState() {
    super.initState();
    _origin = endpointUri(c.settings.siteUrl).origin;
    _setRoute();
    c.addListener(_originChanged);
    _captureInvite();
    if (widget.autoStartQQ) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _startQQ());
    }
  }

  void _setRoute() {
    _mode = route.path == '/register'
        ? 'register'
        : (route.queryParameters['mode'] == 'reset' ||
              route.queryParameters['forgot'] == '1')
        ? 'reset'
        : 'password';
    if (_registering && route.fragment.isNotEmpty) {
      final path = widget.path;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.path == path) {
          _checkRegistration(path, internal: true);
        }
      });
    }
    final oauthError = route.queryParameters['oauth_error'];
    if (oauthError != null) {
      _message = qqOAuthErrors[oauthError] ?? 'QQ 登录失败，请重新授权';
      _failure = true;
    }
    if (route.queryParameters['ticket'] != null) {
      _message = '请在此应用内重新进行 QQ 授权；外部浏览器的授权绑定不能转移到应用。';
      _failure = true;
    }
  }

  @override
  void didUpdateWidget(covariant NativeAuthPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _generation++;
      _clearProof();
      _clearQQ();
      _message = '';
      _failure = false;
      _busy = false;
      _setRoute();
      _captureInvite();
    }
  }

  void _originChanged() {
    final origin = endpointUri(c.settings.siteUrl).origin;
    if (origin == _origin) return;
    _origin = origin;
    _generation++;
    _clearProof();
    _clearQQ();
    for (final field in [_name, _email, _password, _confirm, _code, _qqName]) {
      field.clear();
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _message = '站点已切换，请重新登录';
        _failure = true;
      });
    }
  }

  void _forgetRegistration() {
    _registrationToken = _verifiedEmail = '';
    _registrationMethod = 'code';
  }

  Future<void> _checkRegistration(String value, {bool internal = false}) async {
    if (_busy || !_registering) return;
    final token = registrationProof(
      value,
      c.settings.siteUrl,
      internal: internal,
    );
    if (token == null) {
      setState(() {
        _failure = true;
        _message = '确认链接无效或已过期，请重新发送';
      });
      return;
    }
    final request = ++_generation, owner = c.scope;
    setState(() {
      _message = '';
      _busy = true;
    });
    try {
      final response = await (c.site as SiteDataService).request(
        c.settings.siteUrl,
        'POST',
        '/api/auth/register-link',
        {'token': token},
      );
      if (!mounted || request != _generation || owner != c.scope) return;
      final email = textOf(
        mapOf(response['data']),
        'email',
      ).trim().toLowerCase();
      if (!validEmail(email)) throw const ApiFailure('确认链接无效或已过期，请重新发送');
      if (_email.text.trim().isNotEmpty &&
          _email.text.trim().toLowerCase() != email) {
        _name.clear();
        _password.clear();
        _confirm.clear();
      }
      setState(() {
        _code.clear();
        _verifiedEmail = _email.text = email;
        _registrationMethod = 'link';
        _registrationToken = token;
        _failure = false;
        _message = '邮箱已确认';
      });
    } catch (e) {
      if (mounted && request == _generation) {
        setState(() {
          _failure = true;
          _message = '$e';
        });
      }
    } finally {
      if (mounted && request == _generation) setState(() => _busy = false);
    }
  }

  Future<void> _pasteRegistration() async {
    try {
      final value = await Clipboard.getData(Clipboard.kTextPlain);
      if (mounted) await _checkRegistration(value?.text ?? '');
    } catch (_) {
      if (mounted) {
        setState(() {
          _failure = true;
          _message = '无法读取剪贴板，请使用邮箱验证码';
        });
      }
    }
  }

  void _clearProof() {
    _factorCode.clear();
    _inlineFactor = false;
    final step = _step;
    _step = null;
    if (step != null) unawaited(step.cancel());
    _factorOwner = '';
    _forgetRegistration();
  }

  Future<void> _cancelStep() async {
    if (_busy) return;
    final transport = _grant?.transport;
    if (transport != null && transport.hasFactorStep) {
      setState(() => _busy = true);
      try {
        await transport.request('POST', '/api/auth/two-factor/cancel');
      } catch (_) {
        /* Browser grants also expire on their own. */
      }
      if (!mounted) return;
    }
    setState(() {
      _clearProof();
      _clearQQ();
      _busy = false;
      _message = '';
      _failure = false;
    });
  }

  String get referralKey => 'pending-referral:$_origin';
  Future<void> _captureInvite() async {
    final invite = (route.queryParameters['invite'] ?? '').trim().toUpperCase();
    if (RegExp(r'^[A-F0-9]{10}$').hasMatch(invite)) {
      try {
        await c.storage.saveDraft(referralKey, invite);
      } catch (_) {}
    }
  }

  Future<void> _claimInvite() async {
    final key = referralKey, origin = _origin, account = c.account?.id;
    if (account == null) return;
    try {
      final code = await c.storage.draft(key);
      if (!RegExp(r'^[A-F0-9]{10}$').hasMatch(code) ||
          origin != _origin ||
          account != c.account?.id) {
        return;
      }
      await (c.site as SiteDataService).request(
        c.settings.siteUrl,
        'POST',
        '/api/growth/referrals/claim',
        {'code': code},
      );
      await c.storage.saveDraft(key, '');
    } on ApiFailure catch (e) {
      if (e.status != null && e.status! >= 400 && e.status! < 500) {
        await c.storage.saveDraft(key, '');
      }
    } catch (_) {
      /* A transient claim can be retried at the next login. */
    }
  }

  void _clearQQ() {
    _grant?.transport.dispose();
    _grant = null;
    _qqProfile = {};
    _qqMode = '';
    _password.clear();
    _confirm.clear();
    _code.clear();
  }

  void _changeMode(String value) {
    if (_busy) return;
    setState(() {
      if (value == 'reset' && _name.text.trim().contains('@')) {
        _email.text = _name.text.trim();
      }
      _clearProof();
      _mode = value;
      _message = '';
      _failure = false;
      _password.clear();
      _confirm.clear();
      _code.clear();
    });
  }

  void _startCountdown() {
    _cooldowns[cooldownKey] = DateTime.now().add(const Duration(seconds: 60));
    _timer ??= Timer.periodic(const Duration(seconds: 1), (timer) {
      _cooldowns.removeWhere((_, until) => until.isBefore(DateTime.now()));
      if (!mounted || _cooldowns.isEmpty) {
        timer.cancel();
        _timer = null;
      }
      if (mounted) setState(() {});
    });
  }

  Future<void> _sendCode() async {
    if (_busy || cooldown > 0) return;
    if (!validEmail(codeEmail)) {
      setState(() {
        _message = '发送验证码前请填写有效邮箱';
        _failure = true;
      });
      return;
    }
    final ticket = ++_generation, email = codeEmail, requestPurpose = purpose;
    setState(() {
      _busy = true;
      _message = '';
    });
    try {
      final body = {'email': email, 'purpose': requestPurpose};
      if (qq) {
        await _grant!.transport.request('POST', '/api/auth/email-code', body);
      } else {
        await (c.site as SiteDataService).request(
          c.settings.siteUrl,
          'POST',
          '/api/auth/email-code',
          body,
        );
      }
      if (!mounted || ticket != _generation) return;
      // Cooldown belongs to the mailbox and purpose that actually received it.
      _cooldowns['$requestPurpose:${email.toLowerCase()}'] = DateTime.now().add(
        const Duration(seconds: 60),
      );
      _startCountdown();
      setState(() {
        _message = _registering ? '邮件已发送，可输入验证码或点击邮件里的确认链接。' : '验证码已发送，请查看邮箱';
        _failure = false;
      });
    } catch (e) {
      if (mounted && ticket == _generation) {
        setState(() {
          _message = '$e';
          _failure = true;
        });
      }
    } finally {
      if (mounted && ticket == _generation) setState(() => _busy = false);
    }
  }

  Future<void> _startQQ([String provider = 'qq']) async {
    if (_busy) return;
    final ticket = ++_generation, authorizingAccount = c.account?.id;
    setState(() {
      _busy = true;
      _message = '';
      _clearQQ();
      _provider = provider;
    });
    try {
      final grant =
          await (provider == 'google'
              ? widget.authorizeGoogle
              : provider == 'github'
              ? widget.authorizeGitHub
              : widget.authorize)(
            context,
            c,
            redirect: redirect,
            bindCurrentAccount: c.account != null && !c.sessionExpired,
          );
      if (!mounted || ticket != _generation) {
        grant?.transport.dispose();
        return;
      }
      if (authorizingAccount != c.account?.id) {
        grant?.transport.dispose();
        throw const ApiFailure('账号已切换，请重新授权');
      }
      if (grant == null) return;
      if (grant.target.configuredSite.origin != _origin ||
          grant.transport.origin != grant.target.origin) {
        grant.transport.dispose();
        throw const ApiFailure('QQ 授权站点不匹配');
      }
      _grant = grant;
      _factorOwner = c.scope;
      if (grant.transport.hasFactorStep) return;
      if (grant.ticket.isEmpty) {
        await _finishQQ(grant, {'redirect': grant.redirect});
        return;
      }
      final response = await grant.transport.request(
        'GET',
        '/api/auth/oauth/$_provider/pending?ticket=${Uri.encodeQueryComponent(grant.ticket)}',
      );
      if (!mounted || ticket != _generation) return;
      setState(() {
        _qqProfile = mapOf(response['data']);
        _qqMode =
            _provider == 'github' || _qqProfile['requiresEmailBinding'] == true
            ? 'email'
            : _qqProfile['hasEmailMatch'] == true
            ? 'bind'
            : 'create';
        _qqName.text = textOf(
          _qqProfile,
          'suggestedUsername',
          textOf(_qqProfile, 'nickname'),
        );
        _email.text = textOf(_qqProfile, 'email');
        _name.text = _email.text;
      });
    } catch (e) {
      if (mounted && ticket == _generation) {
        setState(() {
          _message = '$e';
          _failure = true;
          _clearQQ();
        });
      }
    } finally {
      if (mounted && ticket == _generation) setState(() => _busy = false);
    }
  }

  Future<void> _finishQQ(QQAuthGrant grant, Map response) async {
    final session = grant.transport.sessionCookie;
    if (session == null) throw const ApiFailure('QQ 授权未返回有效会话');
    if (grant.target.configuredSite.origin != _origin ||
        grant.transport.origin != grant.target.origin) {
      throw const ApiFailure('QQ 授权站点不匹配');
    }
    await c.acceptSiteSession(grant.target.configuredSite.toString(), session);
    await _claimInvite();
    if (mounted) {
      widget.onAuthenticated?.call();
      widget.onGo(
        sanitizeAuthRedirect(
          '${response['redirect'] ?? grant.redirect}',
          redirect,
        ),
      );
    }
  }

  Future<void> _submit({bool passkey = false}) async {
    if (_busy ||
        (!passkey && !_form.currentState!.validate()) ||
        _link && !_confirmed) {
      return;
    }
    if ((_factorStep || _inlineFactor || qq) && _factorOwner != c.scope) {
      await _cancelStep();
      if (mounted) {
        setState(() {
          _message = '账号已切换，请重新登录';
          _failure = true;
        });
      }
      return;
    }
    final ticket = ++_generation;
    setState(() {
      _busy = true;
      _message = '';
      _failure = false;
    });
    try {
      if (_factorStep) {
        final body = {'twoFactorCode': _factorCode.text.trim()};
        if (_grant != null) {
          final grant = _grant!;
          final result = await grant.transport.request(
            'POST',
            '/api/auth/two-factor/complete',
            body,
          );
          if (mounted && ticket == _generation) {
            await _finishQQ(grant, mapOf(result['data']));
          }
        } else {
          await c.login(
            '',
            '',
            credentials: body,
            authPath: '/api/auth/two-factor/complete',
            challenge: _step,
          );
          if (!mounted || ticket != _generation) return;
          _step = null;
          _factorCode.clear();
          await _claimInvite();
          if (mounted && ticket == _generation) {
            widget.onAuthenticated?.call();
            widget.onGo(redirect);
          }
        }
        return;
      }
      if (qq) {
        final grant = _grant!;
        final body = <String, dynamic>{'ticket': grant.ticket};
        final path = '/api/auth/oauth/$_provider/$_qqMode';
        if (_qqMode == 'email') {
          body.addAll({
            'email': _email.text.trim(),
            'emailCode': _code.text.trim(),
            'username': _qqName.text.trim(),
            if (!githubExisting) 'newPassword': _password.text,
          });
        } else if (_qqMode == 'bind') {
          body.addAll({
            'username': _name.text.trim(),
            'password': _password.text,
            'emailCode': _code.text.trim(),
            'loginMethod': _bindMethod,
          });
        } else {
          body['username'] = _qqName.text.trim();
        }
        if (_inlineFactor) body['twoFactorCode'] = _factorCode.text.trim();
        final response = await grant.transport.request('POST', path, body);
        if (!mounted || ticket != _generation) return;
        await _finishQQ(grant, mapOf(response['data']));
      } else {
        Map<String, dynamic>? proof;
        if (passkey) {
          final site = c.settings.siteUrl, owner = c.scope;
          final client = c.site as SiteClient;
          proof = await startAppPasskey(context, site, (action, body) async {
            if (action != 'cancel' &&
                (!mounted || owner != c.scope || ticket != _generation)) {
              throw const ApiFailure('账号已切换，请重新登录', status: 410);
            }
            final result = await client.request(
              site,
              'POST',
              '/api/auth/device/$action',
              body,
            );
            return mapOf(result['data']);
          });
          if (!mounted || ticket != _generation || proof == null) return;
          if (owner != c.scope || site != c.settings.siteUrl) {
            throw const ApiFailure('账号已切换，请重新登录');
          }
        }
        final body =
            proof ??
            switch (_mode) {
              'register' => {
                'username': _name.text.trim(),
                'email': _email.text.trim(),
                if (_confirmed)
                  'registrationToken': _registrationToken
                else
                  'emailCode': _code.text.trim(),
                'password': _password.text,
              },
              'reset' => {
                'email': _email.text.trim(),
                'emailCode': _code.text.trim(),
                'newPassword': _password.text,
                if (_inlineFactor) 'twoFactorCode': _factorCode.text.trim(),
                'redirect': redirect,
              },
              'code' => {
                'username': _name.text.trim(),
                'emailCode': _code.text.trim(),
                'loginMethod': 'code',
              },
              _ => {
                'username': _name.text.trim(),
                'password': _password.text,
                'loginMethod': 'password',
              },
            };
        await c.login(
          _name.text.trim(),
          _password.text,
          credentials: body,
          authPath: passkey
              ? '/api/auth/device/consume'
              : switch (_mode) {
                  'register' => '/api/auth/register',
                  'reset' => '/api/auth/password/reset',
                  _ => '/api/auth/login',
                },
        );
        if (!mounted || ticket != _generation) return;
        await _claimInvite();
        if (mounted && ticket == _generation) {
          widget.onAuthenticated?.call();
          widget.onGo(redirect);
        }
      }
    } catch (e) {
      if (mounted && ticket == _generation) {
        setState(() {
          _factorCode.clear();
          if (e is SiteLoginChallenge) {
            _step = e;
            _factorOwner = c.scope;
            _password.clear();
            _code.clear();
            _failure = false;
            _message = '';
          } else {
            if (e is ApiFailure &&
                e.status == 428 &&
                !_factorStep &&
                (qq || _mode == 'reset')) {
              _inlineFactor = true;
              _factorOwner = c.scope;
            }
            _message = '$e';
            _failure = true;
          }
        });
      } else if (e is SiteLoginChallenge) {
        unawaited(e.cancel());
      }
    } finally {
      if (mounted && ticket == _generation) setState(() => _busy = false);
    }
  }

  String _authPath(String path) => Uri(
    path: path,
    queryParameters: {
      'redirect': redirect,
      if (route.queryParameters['invite'] != null)
        'invite': route.queryParameters['invite']!,
    },
  ).toString();
  Widget _field(
    String key,
    TextEditingController field,
    String label, {
    String? Function(String?)? validator,
    bool secret = false,
    bool email = false,
    int? maxLength,
    List<String>? autofill,
  }) {
    final login = !qq && !_factorStep && !_registering && _mode != 'reset';
    final showForgot = login && (key == 'password' || key == 'code');
    final sendInRow =
        (key == 'email' && (needsCode || (_link && !_confirmed))) ||
        (key == 'code' && needsCode && (login || (qq && _qqMode == 'bind')));
    final control = TextFormField(
      key: Key('auth-$key'),
      controller: field,
      enabled: !_busy,
      readOnly: key == 'email' && _confirmed,
      validator: (value) {
        final message = validator?.call(value);
        return message == null ? null : siteTranslate(context, message);
      },
      obscureText: secret && !_showPassword,
      maxLength: maxLength,
      autofillHints: autofill,
      onChanged: (_) => setState(() {}),
      textInputAction:
          !qq &&
              ((_mode == 'password' && key == 'password') ||
                  (_mode == 'code' && key == 'code'))
          ? TextInputAction.done
          : TextInputAction.next,
      onFieldSubmitted: (_) {
        if (!qq &&
            ((_mode == 'password' && key == 'password') ||
                (_mode == 'code' && key == 'code'))) {
          _submit();
        }
      },
      keyboardType: email
          ? TextInputType.emailAddress
          : key == 'code'
          ? TextInputType.number
          : TextInputType.text,
      style: const TextStyle(fontSize: 16),
      decoration: InputDecoration(
        counterText: '',
        prefixIconColor: SitePalette.of(context).muted,
        suffixIconColor: SitePalette.of(context).muted,
        enabledBorder: OutlineInputBorder(
          borderSide: BorderSide(color: SitePalette.of(context).line),
          borderRadius: BorderRadius.circular(12),
        ),
        focusedBorder: OutlineInputBorder(
          borderSide: BorderSide(
            color: SitePalette.of(context).accent,
            width: 2,
          ),
          borderRadius: BorderRadius.circular(12),
        ),
        hintText: siteTranslate(context, switch (key) {
          'name' when _registering => '请输入用户名',
          'name' when label == '邮箱' => '请输入邮箱',
          'email' => '请输入邮箱',
          'name' => '请输入用户名或邮箱',
          'code' => '请输入 6 位验证码',
          'confirm' => '请再次输入密码',
          _ => secret ? '请输入密码' : label,
        }),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 13,
        ),
        isDense: true,
        prefixIcon: Padding(
          padding: const EdgeInsets.all(13),
          child: SiteIcon(
            secret
                ? 'lock'
                : email
                ? 'mail'
                : key == 'code'
                ? 'keyRound'
                : 'user',
            size: 18,
          ),
        ),
        suffixIcon: secret
            ? IconButton(
                tooltip: siteTranslate(
                  context,
                  _showPassword ? '隐藏密码' : '显示密码',
                ),
                onPressed: () => setState(() => _showPassword = !_showPassword),
                icon: SiteIcon(_showPassword ? 'eyeOff' : 'eye', size: 18),
              )
            : null,
      ),
    );
    return Padding(
      padding: EdgeInsets.only(bottom: login ? 24 : 17),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: SiteText(
                  label,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (showForgot)
                Flexible(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(40, 30),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: _busy ? null : () => _changeMode('reset'),
                      child: const SiteText(
                        '忘记密码',
                        style: TextStyle(fontSize: 13),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (!sendInRow)
            control
          else
            LayoutBuilder(
              builder: (ctx, box) {
                final button = TextButton(
                  key: const Key('auth-send-code'),
                  onPressed: _busy || cooldown > 0 ? null : _sendCode,
                  style: TextButton.styleFrom(
                    side: BorderSide(color: SitePalette.of(context).line),
                    foregroundColor: SitePalette.of(context).ink,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    minimumSize: const Size(40, 44),
                  ),
                  child: SiteText(
                    cooldown > 0
                        ? siteTr(
                            context,
                            'nativeAuthResendSeconds',
                            fallback: '{count}s 后重发',
                            params: {'count': cooldown},
                          )
                        : _link
                        ? '发送链接'
                        : '发送验证码',
                    style: const TextStyle(fontSize: 13),
                  ),
                );
                if (box.maxWidth < 310 ||
                    MediaQuery.textScalerOf(ctx).scale(14) > 18) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [control, const SizedBox(height: 8), button],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: control),
                    const SizedBox(width: 9),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: box.maxWidth * .43),
                      child: button,
                    ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }

  String? _required(String? value) =>
      (value ?? '').trim().isEmpty ? '请填写此项' : null;
  Widget _methods(
    String value,
    ValueChanged<String> change, {
    Map<String, String> labels = const {'password': '密码登录', 'code': '验证码登录'},
  }) {
    final p = SitePalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: p.line)),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            spacing: 30,
            children: [
              for (final item in labels.entries)
                Semantics(
                  selected: value == item.key,
                  button: true,
                  child: InkWell(
                    key: Key('auth-method-${item.key}'),
                    onTap: _busy ? null : () => change(item.key),
                    child: Stack(
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 46),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            child: SiteText(
                              item.value,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: value == item.key
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: value == item.key ? p.ink : p.muted,
                              ),
                            ),
                          ),
                        ),
                        if (value == item.key)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            height: 3,
                            child: DecoratedBox(
                              decoration: BoxDecoration(gradient: p.rainbow),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _fields() => [
    if (_registering && !_confirmed) ...[
      _methods(_registrationMethod, (method) {
        if (_busy) return;
        setState(() {
          _registrationMethod = method;
          _message = '';
          _code.clear();
        });
      }, labels: const {'code': '邮箱验证码', 'link': '邮件链接'}),
    ],
    if (qq && _qqMode.isEmpty) const LinearProgressIndicator(),
    if (qq && _qqProfile.isNotEmpty) ...[
      SiteAvatar(
        value: textOf(_qqProfile, 'avatar'),
        name: textOf(_qqProfile, 'nickname', 'QQ 用户'),
        site: _grant!.target.origin,
        size: 72,
      ),
      const SizedBox(height: 12),
      Text(
        textOf(_qqProfile, 'nickname', 'QQ 用户'),
        style: const TextStyle(fontSize: 22),
      ),
      const SizedBox(height: 16),
      SiteText(
        _qqMode == 'email'
            ? '$providerName 授权已完成。请验证邮箱；已注册邮箱绑定已有账号并保留其密码，新邮箱需设置密码。'
            : 'QQ 授权已完成。可以开通新账号，也可以验证并绑定已有站内账号。',
      ),
      const SizedBox(height: 20),
      if (_qqMode != 'email')
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final entry in {'create': 'QQ 一键进入', 'bind': '绑定已有账号'}.entries)
              ChoiceChip(
                label: SiteText(entry.value),
                selected: _qqMode == entry.key,
                onSelected: _busy
                    ? null
                    : (_) => setState(() {
                        _qqMode = entry.key;
                        _password.clear();
                        _code.clear();
                        _message = '';
                      }),
              ),
          ],
        ),
      const SizedBox(height: 16),
    ],
    if (!qq && ['password', 'code'].contains(_mode))
      _methods(_mode, _changeMode),
    if (qq && _qqMode == 'bind')
      _methods(
        _bindMethod,
        (value) => setState(() {
          _bindMethod = value;
          _password.clear();
          _code.clear();
        }),
      ),
    if ((qq && _qqMode == 'bind') || (!qq && _mode != 'reset'))
      _field(
        'name',
        _name,
        (!qq && _mode == 'register')
            ? '登录用户名'
            : ((qq ? _bindMethod : _mode) == 'code' ? '邮箱' : '用户名或邮箱'),
        autofill: const [AutofillHints.username],
        validator: (value) {
          if ((!qq && _mode == 'code') || (qq && _bindMethod == 'code')) {
            return _emailValidation(value);
          }
          if (!qq &&
              _mode == 'register' &&
              ((value ?? '').trim().length > 32 ||
                  RegExp(r'[\x00-\x1f\x7f<>/\\]').hasMatch(value ?? ''))) {
            return '用户名格式无效或超过 32 位';
          }
          return _required(value);
        },
      ),
    if (qq && _qqMode == 'create')
      _field(
        'qq-name',
        _qqName,
        '站内登录用户名',
        maxLength: 24,
        validator: _required,
      ),
    if ((qq && _qqMode == 'email') ||
        (!qq && ['register', 'reset'].contains(_mode)))
      _field(
        'email',
        _email,
        '邮箱',
        email: true,
        autofill: const [AutofillHints.email],
        validator: _emailValidation,
      ),
    if (_confirmed)
      TextButton.icon(
        icon: const SiteIcon('check', size: 16),
        label: const SiteText('更换邮箱'),
        onPressed: _busy
            ? null
            : () => setState(() {
                _forgetRegistration();
                _email.clear();
                _message = '';
              }),
      ),
    if (_link && !_confirmed) ...[
      Wrap(
        spacing: 6,
        children: [
          OutlinedButton.icon(
            key: const Key('auth-paste-link'),
            icon: const SiteIcon('link', size: 16),
            onPressed: _busy ? null : _pasteRegistration,
            label: const SiteText('粘贴确认链接'),
          ),
        ],
      ),
      const SizedBox(height: 8),
      const SiteText(
        '点击邮件里的按钮即可确认邮箱。跨设备时，可在打开链接的设备继续注册，或回到这里输入同一封邮件里的验证码。',
        style: TextStyle(fontSize: 13, height: 1.6),
      ),
      const SizedBox(height: 16),
    ],
    if (needsCode) ...[
      _field(
        'code',
        _code,
        '邮箱验证码',
        maxLength: 6,
        autofill: const [AutofillHints.oneTimeCode],
        validator: (value) => RegExp(r'^\d{6}$').hasMatch((value ?? '').trim())
            ? null
            : '请输入 6 位邮箱验证码',
      ),
    ],
    if (needsPassword)
      _field(
        'password',
        _password,
        newPassword && !_registering ? '新密码' : '密码',
        secret: true,
        autofill: [
          newPassword ? AutofillHints.newPassword : AutofillHints.password,
        ],
        validator: (value) {
          final text = value ?? '';
          if (newPassword && text.length < 8) {
            return '密码至少需要 8 位';
          }
          if (newPassword && (qq || _mode == 'reset') && text.length > 128) {
            return '密码需为 8-128 位';
          }
          return text.isEmpty ? '请输入密码' : null;
        },
      ),
    if (newPassword)
      _field(
        'confirm',
        _confirm,
        '确认密码',
        secret: true,
        autofill: const [AutofillHints.newPassword],
        validator: (value) =>
            value == _password.text && (value ?? '').isNotEmpty
            ? null
            : '两次输入的密码不一致',
      ),
  ];
  @override
  void dispose() {
    _generation++;
    _timer?.cancel();
    _clearProof();
    _factorCode.dispose();
    c.removeListener(_originChanged);
    _grant?.transport.dispose();
    for (final field in [_name, _email, _password, _confirm, _code, _qqName]) {
      field.dispose();
    }
    super.dispose();
  }

  Widget _providerButtons() => LayoutBuilder(
    builder: (context, box) {
      final dense = box.maxWidth < 370;

      return Row(
        children: [
          for (final (id, label, icon) in [
            (
              'qq',
              'QQ',
              Image.asset(
                'assets/images/qq-login.png',
                width: 18,
                height: 18,
                excludeFromSemantics: true,
              ),
            ),
            ('github', 'GitHub', const SiteIcon('github', size: 18)),
            (
              'google',
              'Google',
              Image.asset(
                'assets/edition/account/google-login.png',
                width: 18,
                height: 18,
                excludeFromSemantics: true,
              ),
            ),
          ]) ...[
            if (id != 'qq') const SizedBox(width: 8),
            Expanded(
              child: Tooltip(
                message: siteTranslate(context, '$label 登录'),
                child: OutlinedButton(
                  key: Key('auth-$id'),
                  onPressed: _busy ? null : () => _startQQ(id),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 8,
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      icon,
                      const SizedBox(width: 5),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            label,
                            style: TextStyle(fontSize: dense ? 12 : 13),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      );
    },
  );
  int _portrait = 0;
  Widget _authCard() {
    final register = _registering;
    final login = !qq && !_factorStep && !register && _mode != 'reset';
    final alternate = register ? '/login' : '/register';
    return AutofillGroup(
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: EditionTitle(
                title,
                _factorStep
                    ? 'Verify'
                    : qq
                    ? 'OAuth'
                    : register
                    ? 'Sign Up'
                    : _mode == 'reset'
                    ? 'Recover'
                    : 'Sign In',
                size: MediaQuery.sizeOf(context).width < 768
                    ? 30
                    : (MediaQuery.sizeOf(context).width * .031625).clamp(
                        32,
                        43,
                      ),
              ),
            ),
            if (register || login)
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SiteText(
                    register ? '已有账号？' : '还没有账号？',
                    style: TextStyle(
                      fontSize: 14,
                      color: RoomStyle(context).muted,
                    ),
                  ),
                  TextButton.icon(
                    key: const Key('auth-alternate'),
                    iconAlignment: IconAlignment.end,
                    icon: const SiteIcon('arrowRight', size: 14),
                    onPressed: _busy
                        ? null
                        : () => widget.onGo(_authPath(alternate)),
                    label: SiteText(register ? '登录' : '注册月读空间'),
                  ),
                ],
              )
            else if (!_factorStep)
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 14),
                child: SiteText(qq ? '$providerName 授权与账号绑定' : '验证邮箱，重新设置密码'),
              ),
            SizedBox(height: _factorStep ? 28 : 10),
            if (!_factorStep) ..._fields(),
            if (_factorStep || _inlineFactor)
              TwoFactorField(
                controller: _factorCode,
                busy: _busy,
                onSubmit: _submit,
              ),
            if (_message.isNotEmpty)
              Semantics(
                liveRegion: true,
                child: nativeSiteFeedback(context, _message, error: _failure),
              ),
            const SizedBox(height: 8),
            FilledButton.icon(
              icon: const SiteIcon('arrowRight', size: 15),
              iconAlignment: IconAlignment.end,
              key: const Key('auth-submit'),
              style: FilledButton.styleFrom(minimumSize: const Size(60, 48)),
              onPressed:
                  _busy ||
                      (_link && !_confirmed) ||
                      (qq && !_factorStep && _qqMode.isEmpty)
                  ? null
                  : _submit,
              label: SiteText(
                _busy
                    ? '正在处理…'
                    : _factorStep
                    ? '验证并登录'
                    : qq
                    ? switch (_qqMode) {
                        'email' => '绑定邮箱并进入',
                        'bind' => '绑定并登录',
                        _ => '一键开通并进入',
                      }
                    : switch (_mode) {
                        'register' => '注册并进入',
                        'reset' => '重设密码并登录',
                        _ => '登录',
                      },
              ),
            ),
            if (login &&
                c.site is SiteClient &&
                canUseDeviceLogin(c.settings.siteUrl))
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: OutlinedButton.icon(
                  key: const Key('auth-passkey'),
                  icon: const Icon(Icons.fingerprint, size: 20),
                  onPressed: _busy ? null : () => _submit(passkey: true),
                  label: const SiteText('通行密钥登录'),
                ),
              ),
            if (_factorStep)
              TextButton(
                onPressed: _busy ? null : _cancelStep,
                child: const SiteText('返回普通登录'),
              )
            else if (qq || _mode == 'reset')
              TextButton(
                onPressed: _busy
                    ? null
                    : () {
                        if (qq) {
                          setState(() {
                            _clearProof();
                            _clearQQ();
                            _message = '';
                          });
                        } else {
                          _changeMode('password');
                        }
                      },
                child: const SiteText('返回普通登录'),
              )
            else ...[
              const SizedBox(height: 22),
              Row(
                children: [
                  const Expanded(child: Divider()),
                  Flexible(
                    flex: 2,
                    fit: FlexFit.tight,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: SiteText(
                        '其他方式登录',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          color: RoomStyle(context).muted,
                        ),
                      ),
                    ),
                  ),
                  const Expanded(child: Divider()),
                ],
              ),
              const SizedBox(height: 16),
              _providerButtons(),
            ],
          ],
        ),
      ),
    );
  }

  Widget _theme(bool mobile) {
    if (AppThemeScope.maybeOf(context) != null) {
      return const AppearancePicker(compact: true);
    }
    final p = SitePalette.of(context);
    return IconButton(
      onPressed: widget.onTheme,
      tooltip: siteTranslate(context, p.dark ? '浅色模式' : '深色模式'),
      style: IconButton.styleFrom(
        backgroundColor: mobile ? const Color(0x88132031) : p.soft,
        foregroundColor: mobile ? Colors.white : p.ink,
      ),
      icon: SiteIcon(p.dark ? 'sun' : 'moon', size: 18),
    );
  }

  Widget _picture(bool mobile, double width, double height) {
    final portrait = editionCast[_portrait];
    final pad = (width * (mobile ? .06 : .072)).clamp(20.0, 64.0);
    final small = mobile && width <= 600;
    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            'assets/edition/portraits/still-${portrait.slug}.webp',
            alignment: [
              Alignment(0, mobile ? -.48 : -.36),
              const Alignment(-.38, -.48),
              const Alignment(.54, -.42),
              const Alignment(.06, -.3),
            ][_portrait],
            fit: BoxFit.cover,
            gaplessPlayback: true,
            cacheWidth:
                (math.max(width, height * 1.78) *
                        MediaQuery.devicePixelRatioOf(context))
                    .ceil()
                    .clamp(500, 2300),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0, .24, .66, 1],
                colors: [
                  Color(0x751a153e),
                  Colors.transparent,
                  Colors.transparent,
                  Color(0xbf130f31),
                ],
              ),
            ),
          ),
          Positioned(
            top: mobile ? 17 + MediaQuery.paddingOf(context).top : 36,
            left: pad,
            child: InkWell(
              onTap: () => widget.onGo('/hub'),
              child: EditionBrand(
                inverse: true,
                small: mobile,
                seal: false,
                emblem: width >= 350,
              ),
            ),
          ),
          if (mobile)
            Positioned(
              top: 15 + MediaQuery.paddingOf(context).top,
              right: (width * .05).clamp(12, 34),
              child: _theme(true),
            ),
          Positioned(
            left: pad,
            right: pad,
            bottom: mobile ? 32 : (height * .05).clamp(24.0, 55.0),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          editionText(context, portrait.names),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: small ? 15 : 21,
                          ),
                        ),
                        if (!small &&
                            SiteLocaleScope.maybeOf(context)?.language != 'en')
                          Text(
                            portrait.names.$2,
                            style: const TextStyle(
                              color: Colors.white,
                              letterSpacing: .8,
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                for (var i = 0; i < 4; i++)
                  Semantics(
                    selected: i == _portrait,
                    button: true,
                    label: editionText(context, editionCast[i].names),
                    child: InkWell(
                      onTap: () => setState(() => _portrait = i),
                      child: SizedBox(
                        width: width < 310
                            ? 24
                            : mobile
                            ? 32
                            : 40,
                        height: 44,
                        child: Center(
                          child: Container(
                            width: mobile ? 23 : 30,
                            height: 4,
                            decoration: BoxDecoration(
                              color: _portrait == i
                                  ? Colors.white
                                  : Colors.white54,
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _footer() => Wrap(
    alignment: WrapAlignment.center,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      TextButton(
        onPressed: () => widget.onGo('/privacy'),
        child: const SiteText('隐私政策'),
      ),
      const Text('·'),
      TextButton(
        onPressed: () => widget.onGo('/'),
        child: const SiteText('返回首页'),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final p = SitePalette.of(context);
    final viewport = MediaQuery.sizeOf(context);
    final mobile =
        viewport.width <= 880 &&
        !(viewport.width > 600 && viewport.height < 500);
    return Scaffold(
      backgroundColor: p.surface,
      body: SafeArea(
        top: !mobile,
        child: LayoutBuilder(
          builder: (context, box) {
            final w = box.maxWidth, h = box.maxHeight;
            final visualWidth = mobile ? w : math.min(w - 366, w * 1.05 / 2.05);
            // The web header uses svh and draws the artwork behind the
            // status bar. Keep the controls clear of any camera cutout.
            final artHeight = w < 460 && viewport.height < 690
                ? 155.0
                : w <= 600
                ? (viewport.height * .27).clamp(180.0, 241.0)
                : (viewport.height * .33).clamp(200.0, 378.0);
            final visualHeight = mobile
                ? math.max(artHeight, MediaQuery.paddingOf(context).top + 144)
                : h;
            final form = Container(
              width: double.infinity,
              padding: EdgeInsets.fromLTRB(
                mobile ? math.max(22, w * .06) : 32,
                mobile ? (w < 460 && viewport.height < 690 ? 16 : 28) : 22,
                mobile ? math.max(22, w * .06) : 32,
                12,
              ),
              constraints: BoxConstraints(
                minHeight: mobile ? math.max(0, h - visualHeight + 28) : h,
              ),
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: mobile
                    ? const BorderRadius.vertical(top: Radius.circular(28))
                    : null,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  if (!mobile)
                    Row(
                      children: [
                        TextButton.icon(
                          onPressed: () => widget.onGo('/hub'),
                          icon: const SiteIcon('arrowLeft', size: 16),
                          label: const SiteText('回到大厅'),
                        ),
                        const Spacer(),
                        _theme(false),
                      ],
                    ),
                  Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: mobile ? 472 : 404),
                      child: _authCard(),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: _footer(),
                  ),
                ],
              ),
            );
            return mobile
                ? SingleChildScrollView(
                    child: Stack(
                      children: [
                        _picture(true, w, visualHeight),
                        Padding(
                          padding: EdgeInsets.only(top: visualHeight - 28),
                          child: form,
                        ),
                      ],
                    ),
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _picture(false, visualWidth, h),
                      Expanded(child: SingleChildScrollView(child: form)),
                    ],
                  );
          },
        ),
      ),
    );
  }
}
