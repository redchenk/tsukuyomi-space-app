import '../../core/site_localization.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../../core/models.dart';
import '../../core/native_qq_sdk.dart';
import '../../core/site_client.dart';
import '../room/room_controller.dart';
import 'site_widgets.dart';

String sanitizeAuthRedirect(String? value, [String fallback = '/hub']) {
  final raw = (value ?? '').trim();
  if (!raw.startsWith('/') ||
      raw.startsWith('//') ||
      RegExp(r'[\r\n\\]').hasMatch(raw)) {
    return fallback;
  }
  try {
    final uri = Uri.parse('https://tsukuyomi.local').resolve(raw);
    final pathname = uri.path.replaceAll(RegExp(r'/+$'), '');
    if (uri.host != 'tsukuyomi.local' ||
        ['', '/access', '/login', '/register'].contains(pathname)) {
      return fallback;
    }
    return '${uri.path}${uri.hasQuery ? '?${uri.query}' : ''}${uri.hasFragment ? '#${uri.fragment}' : ''}';
  } catch (_) {
    return fallback;
  }
}

class QQOAuthTarget {
  const QQOAuthTarget(this.start, this.configuredSite, {this.provider = 'qq'});
  final String provider;
  String get name => switch (provider) {
    'github' => 'GitHub',
    'google' => 'Google',
    _ => 'QQ',
  };
  final Uri start, configuredSite;
  String get origin => start.origin;
  static QQOAuthTarget fromSettings(
    String site,
    Map settings,
    String redirect, {
    String provider = 'qq',
    bool bind = false,
  }) {
    if (!['qq', 'github'].contains(provider)) throw const ApiFailure('授权服务无效');
    final configured = endpointUri(site),
        raw =
            '${settings[provider == 'github' ? 'githubOAuthStartUrl' : 'qqOAuthStartUrl'] ?? ''}';
    final local = ['localhost', '127.0.0.1', '::1'].contains(configured.host);
    final alternatives =
        settings[provider == 'github'
            ? 'githubOAuthStartUrls'
            : 'qqOAuthStartUrls'];
    final sameSite = alternatives is List
        ? alternatives
              .map((v) => Uri.tryParse('$v'))
              .where(
                (v) =>
                    v != null &&
                    v.hasAuthority &&
                    v.origin == configured.origin,
              )
              .firstOrNull
        : null;
    final endpoint = local
        ? configured.resolve('/api/auth/oauth/$provider/start')
        : sameSite ?? Uri.tryParse(raw);
    if (endpoint == null ||
        !endpoint.hasAuthority ||
        endpoint.userInfo.isNotEmpty ||
        (!local && endpoint.scheme != 'https') ||
        !['http', 'https'].contains(endpoint.scheme) ||
        endpoint.path != '/api/auth/oauth/$provider/start') {
      throw const ApiFailure('OAuth 授权入口配置无效');
    }
    return QQOAuthTarget(
      endpoint.replace(
        queryParameters: {
          'redirect': sanitizeAuthRedirect(redirect),
          if (provider == 'github') 'site': configured.origin,
          if (bind) 'action': 'bind',
        },
        fragment: '',
      ),
      configured,
      provider: provider,
    );
  }

  bool permits(Uri uri) =>
      uri.userInfo.isEmpty &&
      (uri.scheme == 'https' ||
          (uri.scheme == 'http' &&
              start.scheme == 'http' &&
              uri.origin == origin)) &&
      (uri.origin == origin ||
          uri.origin == configuredSite.origin ||
          (provider == 'github'
              ? uri.host == 'github.com'
              : uri.host == 'qq.com' || uri.host.endsWith('.qq.com')));
}

/// QQ's mobile web login opens its client with this narrowly scoped URI.
/// Keep the web page alive: QQ completes the web authorization by polling.
Uri? qqClientLoginUri(QQOAuthTarget target, Uri? source, Uri? destination) {
  if (target.provider != 'qq' ||
      source == null ||
      destination == null ||
      source.scheme != 'https' ||
      source.userInfo.isNotEmpty ||
      !(source.host == 'qq.com' || source.host.endsWith('.qq.com')) ||
      !{
        'wtloginmqq',
        'wtloginmqq2',
        'wtloginmqq3',
      }.contains(destination.scheme) ||
      destination.userInfo.isNotEmpty ||
      destination.hasPort ||
      destination.host != 'ptlogin' ||
      destination.path != '/qlogin' ||
      destination.hasFragment ||
      destination.query.isEmpty) {
    return null;
  }
  return destination;
}

/// Ephemeral OAuth transport. Browser-binding cookies never enter the ordinary
/// SiteClient cookie jar, disk caches, or logs. Only the server-issued session
/// is passed to RoomController after /me verification at the configured site.
class QQOAuthHttp {
  QQOAuthHttp(this.origin, {http.Client? client, this.provider = 'qq'})
    : _client = client ?? http.Client();
  final String origin, provider;
  final http.Client _client;
  final _cookies = <String, String>{};
  static const _steps = {'tsukuyomi_step', '__Host-tsukuyomi_step'};
  static const _factorPaths = {
    '/api/auth/two-factor/complete',
    '/api/auth/two-factor/cancel',
  };
  bool get hasFactorStep => _cookies.keys.where(_steps.contains).length == 1;
  static const cookieNames = {
    ..._steps,
    'tsukuyomi_session',
    '__Host-tsukuyomi_qq_oauth',
    'tsukuyomi_qq_oauth',
  };
  static const paths = {
    '/api/auth/oauth/qq/native/start',
    '/api/auth/oauth/qq/native/complete',
    '/api/auth/oauth/qq/pending',
    '/api/auth/oauth/qq/email',
    '/api/auth/oauth/qq/bind',
    '/api/auth/oauth/qq/create',
    '/api/auth/email-code',
  };
  String? get sessionCookie => _cookies['tsukuyomi_session'] == null
      ? null
      : 'tsukuyomi_session=${_cookies['tsukuyomi_session']}';
  bool get hasBinding =>
      _cookies.keys.where((key) => key.endsWith('qq_oauth')).length == 1;
  void importCookies(Iterable<MapEntry<String, String>> cookies) {
    _cookies.clear();
    for (final cookie in cookies) {
      if (cookieNames.contains(cookie.key) &&
          (!_steps.contains(cookie.key) ||
              (RegExp(r'^[a-f0-9]{64}$').hasMatch(cookie.value) &&
                  (!cookie.key.startsWith('__Host-') ||
                      Uri.parse(origin).scheme == 'https'))) &&
          RegExp(r'^[A-Za-z0-9._~\-]+$').hasMatch(cookie.value)) {
        _cookies[cookie.key] = cookie.value;
      }
    }
  }

  Future<Map<String, dynamic>> request(
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    final uri = Uri.parse(origin).resolve(path);
    if (uri.origin != origin ||
        !(_factorPaths.contains(uri.path) &&
                method == 'POST' &&
                hasFactorStep) &&
            !(provider == 'github'
                    ? {
                        '/api/auth/oauth/github/pending',
                        '/api/auth/oauth/github/email',
                        '/api/auth/email-code',
                      }
                    : paths)
                .contains(uri.path) ||
        !['GET', 'POST'].contains(method)) {
      throw const ApiFailure('授权接口地址无效');
    }
    final request = http.Request(method, uri)
      ..followRedirects = false
      ..headers.addAll({
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        'Origin': origin,
        'X-Requested-With': 'XMLHttpRequest',
        'Cache-Control': 'no-cache',
        'Cookie': _cookies.entries
            .where(
              (e) => _factorPaths.contains(uri.path)
                  ? _steps.contains(e.key)
                  : !_steps.contains(e.key),
            )
            .map((e) => '${e.key}=${e.value}')
            .join('; '),
      });
    if (body != null) request.body = jsonEncode(body);
    try {
      final response = await (() async {
        final stream = await _client.send(request), bytes = <int>[];
        await for (final chunk in stream.stream) {
          bytes.addAll(chunk);
          if (bytes.length > 1024 * 1024) throw const ApiFailure('授权响应过大');
        }
        return http.Response.bytes(
          bytes,
          stream.statusCode,
          headers: stream.headers,
        );
      })().timeout(const Duration(seconds: 25));
      final value = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode == 428 &&
          uri.path == '/api/auth/oauth/qq/native/complete' &&
          value is Map &&
          value['twoFactorRequired'] == true) {
        final step = RegExp(
          r'(?:^|,\s*)((?:__Host-)?tsukuyomi_step)=([a-f0-9]{64})(?:;|,|$)',
        ).allMatches(response.headers['set-cookie'] ?? '').toList();
        if (step.length == 1) {
          importCookies([MapEntry(step.single[1]!, step.single[2]!)]);
        }
        if (!hasFactorStep) throw const ApiFailure('请重新进行 QQ 授权');
        return {
          'data': {'twoFactorRequired': true},
        };
      }
      if (value is! Map ||
          response.statusCode >= 300 ||
          value['success'] != true) {
        throw ApiFailure(
          value is Map ? '${value['message'] ?? 'QQ 授权请求失败'}' : 'QQ 授权响应异常',
          status: response.statusCode,
        );
      }
      if (_factorPaths.contains(uri.path)) {
        _cookies.removeWhere((key, _) => _steps.contains(key));
      }
      final setCookie = response.headers['set-cookie'] ?? '';
      for (final match in RegExp(
        r'(?:^|,\s*)(tsukuyomi_session|__Host-tsukuyomi_qq_oauth|tsukuyomi_qq_oauth)=([^;,\s]*)',
      ).allMatches(setCookie)) {
        final name = match[1]!, value = match[2]!;
        if (value.isEmpty) {
          _cookies.remove(name);
        } else if (RegExp(r'^[A-Za-z0-9._~\-]+$').hasMatch(value)) {
          _cookies[name] = value;
        }
      }
      return Map<String, dynamic>.from(value);
    } on TimeoutException {
      throw const ApiFailure('QQ 授权连接超时，请重试');
    } on FormatException {
      throw const ApiFailure('QQ 授权响应异常');
    } on http.ClientException {
      throw const ApiFailure('QQ 授权网络连接失败');
    }
  }

  void dispose() {
    _cookies.clear();
    _client.close();
  }
}

class QQAuthGrant {
  const QQAuthGrant({
    required this.target,
    required this.transport,
    this.ticket = '',
    this.redirect = '/hub',
  });
  final QQOAuthTarget target;
  final QQOAuthHttp transport;
  final String ticket, redirect;
}

const qqOAuthErrors = {
  'github_not_configured': 'GitHub 登录暂未配置，请稍后再试',
  'github_start_failed': 'GitHub 登录启动失败，请重试',
  'github_denied': 'GitHub 授权已取消',
  'github_missing_code': 'GitHub 回调缺少授权码，请重试',
  'github_invalid_state': 'GitHub 登录状态已过期，请重新授权',
  'github_callback_failed': 'GitHub 回调处理失败，请重试',
  'github_login_required': '请先登录当前账号',
  'github_account_unavailable': '当前账号不可用',
  'github_already_bound': '该 GitHub 已绑定其他账号',
  'qq_not_configured': 'QQ 登录暂未配置，请稍后再试',
  'qq_start_failed': 'QQ 登录启动失败，请稍后再试',
  'qq_denied': 'QQ 授权已取消',
  'qq_missing_code': 'QQ 回调缺少授权码，请重新登录',
  'qq_invalid_state': 'QQ 登录状态已过期，请重新授权',
  'qq_callback_failed': 'QQ 回调处理失败，请稍后再试',
};

Future<QQAuthGrant?> showQQAuthorization(
  BuildContext context,
  RoomController controller, {
  String redirect = '/hub',
  bool bindCurrentAccount = false,
  String provider = 'qq',
}) async {
  if (kIsWeb ||
      ![
        TargetPlatform.android,
        TargetPlatform.iOS,
        TargetPlatform.macOS,
        TargetPlatform.windows,
      ].contains(defaultTargetPlatform)) {
    throw const ApiFailure('当前平台没有支持 OAuth 浏览器绑定 Cookie 的授权容器，请使用密码或邮箱验证码登录');
  }
  final site = controller.settings.siteUrl, account = controller.account?.id;
  final response = await (controller.site as SiteDataService).request(
    site,
    'GET',
    '/api/settings',
  );
  if (provider == 'qq' && defaultTargetPlatform == TargetPlatform.android) {
    if (mapOf(response['data'])['qqNativeAppId'] != NativeQQSdk.appId) {
      throw const ApiFailure('当前站点尚未启用 QQ 原生登录，请稍后重试或使用密码登录');
    }
    final configured = endpointUri(site);
    if (configured.scheme != 'https' &&
        !(configured.scheme == 'http' &&
            ['localhost', '127.0.0.1', '::1'].contains(configured.host))) {
      throw const ApiFailure('QQ 原生登录需要安全的站点地址');
    }
    if (!context.mounted) return null;
    final consent = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('使用 QQ 登录'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '继续后将启用深圳市腾讯计算机系统有限公司的 QQ 互联 SDK，'
                '检查 QQ 安装情况并打开 QQ。腾讯会处理设备型号等必要信息；'
                '月读空间会接收你授权的账号标识、昵称和头像，用于登录或绑定账号。'
                '你也可以取消并使用密码或邮箱登录。',
              ),
              TextButton(
                onPressed: () => launchUrl(
                  Uri.parse('https://wiki.connect.qq.com/qq互联sdk隐私保护声明/'),
                  mode: LaunchMode.externalApplication,
                ),
                child: const Text('阅读 QQ 互联 SDK 隐私保护声明'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('同意并打开 QQ'),
          ),
        ],
      ),
    );
    if (consent != true || !context.mounted) return null;
    final target = QQOAuthTarget(
      configured.resolve('/api/auth/oauth/qq/native/start'),
      configured,
    );
    final transport = QQOAuthHttp(configured.origin);
    if (bindCurrentAccount) {
      final session = RegExp(r'(?:^|;\s*)tsukuyomi_session=([A-Za-z0-9._~\-]+)')
          .firstMatch(controller.site.cookie ?? '');
      if (session != null) {
        transport.importCookies([MapEntry('tsukuyomi_session', session[1]!)]);
      }
    }
    return authorizeNativeQQ(
      target,
      transport,
      NativeQQSdk(),
      redirect: redirect,
      bind: bindCurrentAccount,
      isCurrent: () =>
          context.mounted &&
          account == controller.account?.id &&
          endpointUri(controller.settings.siteUrl).origin == configured.origin,
    );
  }
  final target = QQOAuthTarget.fromSettings(
    site,
    mapOf(response['data']),
    redirect,
    provider: provider,
    bind: bindCurrentAccount,
  );
  if (endpointUri(controller.settings.siteUrl).origin !=
          target.configuredSite.origin ||
      account != controller.account?.id) {
    throw const ApiFailure('账号或站点已切换，请重新授权');
  }
  if (bindCurrentAccount && target.origin != target.configuredSite.origin) {
    throw const ApiFailure('绑定 QQ 需要当前站点与授权入口同源；请在授权入口对应站点登录后绑定');
  }
  if (!context.mounted) return null;
  final grant = await showDialog<QQAuthGrant>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _QQBrowser(
      controller: controller,
      target: target,
      redirect: sanitizeAuthRedirect(redirect),
      seedSession: bindCurrentAccount ? controller.site.cookie : null,
    ),
  );
  if (endpointUri(controller.settings.siteUrl).origin !=
          target.configuredSite.origin ||
      account != controller.account?.id) {
    grant?.transport.dispose();
    throw const ApiFailure('账号或站点已切换，请重新授权');
  }
  return grant;
}

/// Exchanges only in-memory SDK credentials at the configured site's origin.
/// The server verifies the QQ token, AppID and OpenID before issuing a session.
Future<QQAuthGrant?> authorizeNativeQQ(
  QQOAuthTarget target,
  QQOAuthHttp transport,
  NativeQQSdk sdk, {
  required bool Function() isCurrent,
  String redirect = '/hub',
  bool bind = false,
}) async {
  var retained = false;
  void checkCurrent() {
    if (!isCurrent()) throw const ApiFailure('账号或站点已切换，请重新授权');
    if (transport.origin != target.configuredSite.origin ||
        target.origin != transport.origin) {
      throw const ApiFailure('QQ 授权站点不匹配');
    }
  }

  try {
    checkCurrent();
    final start = mapOf(
      (await transport.request('POST', '/api/auth/oauth/qq/native/start', {
        'action': bind ? 'bind' : 'login',
        'redirect': sanitizeAuthRedirect(redirect),
      }))['data'],
    );
    if (start['appId'] != NativeQQSdk.appId ||
        !RegExp(r'^[a-f0-9]{48}$').hasMatch('${start['state'] ?? ''}') ||
        !transport.hasBinding) {
      throw const ApiFailure('QQ 原生登录配置无效');
    }
    checkCurrent();
    final credentials = await sdk.login();
    if (credentials == null) return null;
    checkCurrent();
    final complete = mapOf(
      (await transport.request('POST', '/api/auth/oauth/qq/native/complete', {
        ...credentials,
        'state': start['state'],
      }))['data'],
    );
    checkCurrent();
    final ticket = '${complete['ticket'] ?? ''}';
    if (ticket.isEmpty
        ? transport.sessionCookie == null && !transport.hasFactorStep
        : !RegExp(r'^[a-f0-9]{48}$').hasMatch(ticket) ||
              !transport.hasBinding) {
      throw const ApiFailure('QQ 授权未返回有效会话');
    }
    retained = true;
    return QQAuthGrant(
      target: target,
      transport: transport,
      ticket: ticket,
      redirect: sanitizeAuthRedirect('${complete['redirect'] ?? redirect}'),
    );
  } finally {
    if (!retained) transport.dispose();
  }
}

Future<QQAuthGrant?> showGitHubAuthorization(
  BuildContext context,
  RoomController controller, {
  String redirect = '/hub',
  bool bindCurrentAccount = false,
}) => showQQAuthorization(
  context,
  controller,
  redirect: redirect,
  bindCurrentAccount: bindCurrentAccount,
  provider: 'github',
);

Future<bool> showNativeGitHubBinding(
  BuildContext context,
  RoomController controller,
) async {
  final grant = await showGitHubAuthorization(
    context,
    controller,
    redirect: '/user-center',
    bindCurrentAccount: true,
  );
  if (grant == null) return false;
  try {
    if (grant.ticket.isNotEmpty || grant.transport.sessionCookie == null) {
      throw const ApiFailure('GitHub 绑定未完成，请重新授权');
    }
    await controller.acceptSiteSession(
      grant.target.configuredSite.toString(),
      grant.transport.sessionCookie!,
    );
    return true;
  } finally {
    grant.transport.dispose();
  }
}

class _QQBrowser extends StatefulWidget {
  const _QQBrowser({
    required this.controller,
    required this.target,
    required this.redirect,
    this.seedSession,
  });
  final RoomController controller;
  final QQOAuthTarget target;
  final String redirect;
  final String? seedSession;
  @override
  State<_QQBrowser> createState() => _QQBrowserState();
}

class _QQBrowserState extends State<_QQBrowser> {
  CookieManager? _cookies;
  WebViewEnvironment? _environment;
  Directory? _temporary;
  InAppWebViewController? _browser;
  final _popupWindows = <int, Uri>{};
  String _error = '';
  int _progress = 0;
  bool _ready = false, _finishing = false;
  Future<void>? _preparation;
  @override
  void initState() {
    super.initState();
    _preparation = _prepare();
  }

  Future<void> _clearOAuthCookies(CookieManager manager) async {
    final url = WebUri('${widget.target.origin}/');
    final cookies = await manager.getCookies(url: url);
    for (final cookie in cookies.where(
      (cookie) =>
          QQOAuthHttp.cookieNames.contains(cookie.name) ||
          cookie.name == 'tsukuyomi_admin_session',
    )) {
      await manager.deleteCookie(
        url: url,
        name: cookie.name,
        path: cookie.path ?? '/',
        domain: cookie.domain,
      );
    }
  }

  Future<void> _prepare() async {
    try {
      if (defaultTargetPlatform == TargetPlatform.windows &&
          _environment == null) {
        _temporary = await Directory.systemTemp.createTemp('tsukuyomi-qq-');
        _environment = await WebViewEnvironment.create(
          settings: WebViewEnvironmentSettings(
            userDataFolder: _temporary!.path,
          ),
        );
      }
      final manager = CookieManager.instance(webViewEnvironment: _environment);
      _cookies = manager;
      final url = WebUri('${widget.target.origin}/');
      await _clearOAuthCookies(manager);
      if (!mounted) return;
      final match = RegExp(r'(?:^|;\s*)tsukuyomi_session=([A-Za-z0-9._~\-]+)')
          .firstMatch(widget.seedSession ?? '');
      if (match != null &&
          widget.target.origin == widget.target.configuredSite.origin) {
        await manager.setCookie(
          url: url,
          name: 'tsukuyomi_session',
          value: match[1]!,
          isHttpOnly: true,
          isSecure: widget.target.start.scheme == 'https',
          sameSite: HTTPCookieSameSitePolicy.LAX,
        );
      }
      if (mounted) setState(() => _ready = true);
    } catch (e) {
      if (mounted) setState(() => _error = '无法创建 ${widget.target.name} 授权窗口');
    }
  }

  Future<void> _check(WebUri? webUri) async {
    if (_finishing || webUri == null || !mounted) return;
    final uri = Uri.tryParse(webUri.toString());
    if (uri == null || !widget.target.permits(uri)) return;
    if (uri.origin != widget.target.origin &&
        uri.origin != widget.target.configuredSite.origin) {
      return;
    }
    final error = uri.queryParameters['oauth_error'];
    if (['/login', '/user-center'].contains(uri.path) && error != null) {
      setState(
        () => _error = qqOAuthErrors[error] ?? '${widget.target.name} 登录失败，请重试',
      );
      return;
    }
    final ticket =
        uri.path == '/login' &&
            uri.queryParameters['oauth'] == widget.target.provider
        ? uri.queryParameters['ticket'] ?? ''
        : '';
    final expected = Uri.parse(widget.redirect);
    final needsFactor =
        uri.path == '/login' &&
        uri.queryParameters['two_factor'] == '1' &&
        uri.origin == widget.target.origin;
    if (ticket.isEmpty && !needsFactor && uri.path != expected.path) return;
    if (ticket.isNotEmpty &&
        (uri.origin != widget.target.origin ||
            !RegExp(r'^[a-f0-9]{48}$').hasMatch(ticket))) {
      setState(() => _error = '${widget.target.name} 授权站点或票据不匹配，请重新授权');
      return;
    }
    _finishing = true;
    QQOAuthHttp? transport;
    try {
      final cookies = await _cookies!.getCookies(
        url: WebUri('${widget.target.origin}/'),
      );
      transport = QQOAuthHttp(
        widget.target.origin,
        provider: widget.target.provider,
      )..importCookies(cookies.map((c) => MapEntry(c.name, c.value)));
      if (ticket.isNotEmpty && !transport.hasBinding) {
        throw const ApiFailure('授权浏览器绑定已丢失，请重新授权');
      }
      if (needsFactor && !transport.hasFactorStep) {
        throw const ApiFailure('二次验证已过期，请重新登录');
      }
      if (ticket.isEmpty && !needsFactor && transport.sessionCookie == null) {
        transport.dispose();
        _finishing = false;
        return;
      }
      if (!mounted) {
        transport.dispose();
        return;
      }
      Navigator.pop(
        context,
        QQAuthGrant(
          target: widget.target,
          transport: transport,
          ticket: ticket,
          redirect: widget.redirect,
        ),
      );
    } catch (e) {
      transport?.dispose();
      if (mounted) {
        setState(() {
          _error = '$e';
          _finishing = false;
        });
      }
    }
  }

  @override
  void dispose() {
    unawaited(_releaseBrowser());
    super.dispose();
  }

  Future<void> _releaseBrowser() async {
    // HttpOnly OAuth cookies require CookieManager's native cookie store. The
    // incognito WebKit store is different, so clear these scoped cookies when
    // the grant is copied or canceled rather than leaving a browser session.
    try {
      await _preparation;
      if (_cookies != null) await _clearOAuthCookies(_cookies!);
    } catch (_) {
      /* A closed platform view may already have removed its cookie store. */
    } finally {
      try {
        await _environment?.dispose();
      } catch (_) {}
      final directory = _temporary;
      if (directory != null) {
        try {
          await directory.delete(recursive: true);
        } catch (_) {}
      }
    }
  }

  Future<Uri?> _source(InAppWebViewController view, int? windowId) async {
    final current = Uri.tryParse((await view.getUrl())?.toString() ?? '');
    // about:blank inherits its opener's origin. Retain it for a popup that
    // immediately invokes QQ before navigating to an HTTPS document.
    return current == null ||
            current.toString().isEmpty ||
            current.toString() == 'about:blank'
        ? _popupWindows[windowId]
        : current;
  }

  Future<bool> _openQQ(
    InAppWebViewController view,
    Uri? uri,
    int? windowId,
  ) async {
    if (uri == null ||
        !{'wtloginmqq', 'wtloginmqq2', 'wtloginmqq3'}.contains(uri.scheme)) {
      return false;
    }
    final current = await _source(view, windowId);
    final target = qqClientLoginUri(widget.target, current, uri);
    if (target == null) return false;
    var opened = false;
    try {
      opened = await launchUrl(target, mode: LaunchMode.externalApplication);
    } catch (_) {
      /* Preserve the web login when QQ is unavailable. */
    }
    if (mounted) {
      setState(
        () => _error = opened ? '' : '无法打开 QQ，请确认已安装 QQ 并允许应用跳转，或在授权页使用账号密码登录。',
      );
    }
    return true;
  }

  Widget _webView({int? windowId}) => InAppWebView(
    windowId: windowId,
    webViewEnvironment: _environment,
    initialUrlRequest: windowId == null
        ? URLRequest(url: WebUri(widget.target.start.toString()))
        : null,
    initialSettings: InAppWebViewSettings(
      useShouldOverrideUrlLoading: true,
      javaScriptEnabled: true,
      javaScriptCanOpenWindowsAutomatically: true,
      supportMultipleWindows: true,
      thirdPartyCookiesEnabled: true,
    ),
    onWebViewCreated: (view) {
      if (windowId == null) _browser = view;
    },
    onProgressChanged: (_, progress) {
      if (mounted) setState(() => _progress = progress);
    },
    onLoadStop: (_, url) => _check(url),
    onUpdateVisitedHistory: (_, url, _) => _check(url),
    shouldOverrideUrlLoading: (view, action) async {
      final uri = Uri.tryParse(action.request.url?.toString() ?? '');
      if (await _openQQ(view, uri, windowId)) {
        return NavigationActionPolicy.CANCEL;
      }
      return uri != null &&
              (widget.target.permits(uri) ||
                  (windowId != null && uri.toString() == 'about:blank'))
          ? NavigationActionPolicy.ALLOW
          : NavigationActionPolicy.CANCEL;
    },
    onCreateWindow: (view, action) async {
      final uri = Uri.tryParse(action.request.url?.toString() ?? '');
      if (await _openQQ(view, uri, windowId)) return false;
      final current = await _source(view, windowId);
      if (!mounted ||
          current == null ||
          !widget.target.permits(current) ||
          (uri != null &&
              uri.toString().isNotEmpty &&
              uri.toString() != 'about:blank' &&
              !widget.target.permits(uri)) ||
          _popupWindows.length >= 3) {
        return false;
      }
      // Use the native window ID so window.opener and blank-window redirects
      // survive. Reloading the URL in the parent loses this OAuth context.
      setState(() => _popupWindows[action.windowId] = current);
      return true;
    },
    onCloseWindow: (_) {
      if (mounted && windowId != null) {
        setState(() => _popupWindows.remove(windowId));
      }
    },
    onReceivedError: (_, request, error) {
      if (request.isForMainFrame == true && mounted) {
        setState(
          () => _error = '${widget.target.name} 授权页面加载失败：${error.description}',
        );
      }
    },
  );

  @override
  Widget build(BuildContext context) => Dialog(
    insetPadding: const EdgeInsets.all(12),
    child: SizedBox(
      width: 960,
      height: MediaQuery.sizeOf(context).height * .88,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: SiteText('${widget.target.name} 授权 · 完成后返回原生应用'),
                ),
                IconButton(
                  tooltip: '取消授权',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          if (_progress < 100)
            LinearProgressIndicator(value: _ready ? _progress / 100 : null),
          if (_error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  Text(_error),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _error = '';
                        _popupWindows.clear();
                      });
                      if (_browser != null) {
                        _browser!.loadUrl(
                          urlRequest: URLRequest(
                            url: WebUri(widget.target.start.toString()),
                          ),
                        );
                      } else {
                        _preparation = _prepare();
                      }
                    },
                    child: const SiteText('重新授权'),
                  ),
                ],
              ),
            ),
          if (_ready)
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Offstage(
                    offstage: _popupWindows.isNotEmpty,
                    child: _webView(),
                  ),
                  for (final id in _popupWindows.keys)
                    Offstage(
                      key: ValueKey(id),
                      offstage: id != _popupWindows.keys.last,
                      child: _webView(windowId: id),
                    ),
                ],
              ),
            )
          else
            const Expanded(child: Center(child: CircularProgressIndicator())),
        ],
      ),
    ),
  );
}
