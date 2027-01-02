import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'models.dart';
import 'room_events.dart';

/// A server challenge is neither an authenticated account nor a durable
/// credential. Only the initiating client can return it, to the same origin,
/// on a completion or cancellation request.
class SiteLoginChallenge extends ApiFailure {
  SiteLoginChallenge._(this._client, this._origin, this._value)
    : _expires = DateTime.now().add(const Duration(minutes: 5)),
      super('请完成二次验证', status: 428);
  final SiteClient _client;
  final String _origin;
  final DateTime _expires;
  String? _value;
  String _consumeFor(SiteClient client, String origin, String path) {
    if (!identical(client, _client) ||
        origin != _origin ||
        !{
          '/api/auth/two-factor/complete',
          '/api/auth/two-factor/cancel',
        }.contains(path) ||
        _value == null ||
        DateTime.now().isAfter(_expires)) {
      throw const ApiFailure('验证已过期，请重新登录');
    }
    return _value!;
  }

  Future<void> cancel() async {
    if (_value == null) return;
    try {
      final send = _client._request(
        _origin,
        'POST',
        '/api/auth/two-factor/cancel',
        null,
        step: this,
      );
      _value = null;
      await send;
    } catch (_) {
      /* A failed cancel also expires on the server. */
    } finally {
      _value = null;
    }
  }
}

abstract interface class SiteService {
  String? get cookie;
  set cookie(String? value);
  Future<Account> login(String site, String username, String password);
  Future<Account> me(String site);
  Future<void> logout(String site);
  Future<List<ChatTurn>> history(String site);
  Future<void> saveTurn(String site, ChatTurn turn);
  void dispose();
}

abstract interface class SiteDataService {
  Future<Map<String, dynamic>> request(
    String site,
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]);
}

abstract interface class OfficialDataService {
  Future<Map<String, dynamic>> officialRequest(
    String site,
    String method,
    String path, {
    String? account,
    Map<String, dynamic>? body,
  });
}

class SiteClient
    implements
        SiteService,
        SiteDataService,
        SiteRoomEventService,
        OfficialDataService {
  SiteClient({http.Client? client, this.timeout = const Duration(seconds: 25)})
    : _client = client ?? http.Client();
  final http.Client _client;
  final Duration timeout;
  bool Function()? contentTranslation;
  bool translatesContent(String site) =>
      const {
        'tsukuyomi-space.com',
        'www.tsukuyomi-space.com',
      }.contains(endpointUri(site).host) &&
      (contentTranslation?.call() ?? true);
  String contentMode(String site) =>
      translatesContent(site) ? 'en' : 'original';
  Future<List<String>> translatePrivate(String site, List<String> texts) async {
    if (!const {
          'tsukuyomi-space.com',
          'www.tsukuyomi-space.com',
        }.contains(endpointUri(site).host) ||
        texts.isEmpty ||
        texts.length > 8 ||
        texts.any((t) => t.length > 2000)) {
      throw const ApiFailure('无法翻译这封来信');
    }
    final result = await _request(site, 'POST', '/en-translate-private', {
      'texts': texts,
      'private': true,
    }, privateTranslation: true);
    final rows = result['translations'];
    if (rows is! List ||
        rows.length != texts.length ||
        rows.any((v) => v is! String)) {
      throw const ApiFailure('翻译响应无效');
    }
    return rows.cast<String>();
  }

  Future<Map<String, dynamic>> terminalOfficialRequest(
    String site,
    String method,
    String path,
    String account,
    Map<String, dynamic>? body,
  ) {
    if (!const {'settings', 'reconciliation', 'reconcile'}.contains(path) ||
        account.isEmpty) {
      throw const ApiFailure('请重新读取服务配置');
    }
    return _request(
      site,
      method,
      '/api/admin/official-services/llm/$path',
      body,
      account: account,
    );
  }

  String? _cookie;
  String? _cookieOrigin;
  final readerCookies = <String, String>{};
  final visitorCookies = <String, String>{};
  void Function(String origin, String value)? onReaderCookie;
  void Function(String origin, String? value)? onVisitorCookie;
  void Function(String origin, String? value)? onSessionCookie;
  int _revision = 0, _musicEpoch = 0;
  String? _musicCookie, _musicOrigin;
  void Function(String origin, String? value)? onMusicCookie;
  void cancelMusicRequests() {
    _musicEpoch++;
  }

  void setMusicSession(String site, String? value) {
    _musicEpoch++;
    _musicOrigin = endpointUri(site).origin;
    _musicCookie =
        value != null &&
            RegExp(r'^tsukuyomi_music=[a-f0-9]{64}$').hasMatch(value)
        ? value
        : null;
  }

  /// Identity epoch, including logout/relogin even when the account ID is the same.
  int get sessionRevision => _revision;
  bool _disposed = false;
  void Function()? onUnauthorized;
  @override
  String? get cookie => _cookie;
  @override
  set cookie(String? value) {
    _cookie = value;
    if (value == null) _cookieOrigin = null;
    _revision++;
  }

  /// Restore a persisted or OAuth session together with the site that issued it.
  void setSessionCookie(String site, String? value) {
    _cookie = value;
    _cookieOrigin = value == null ? null : endpointUri(site).origin;
    _revision++;
  }

  String? _cookieFor(String origin) {
    if (_cookie == null) return null;
    // Legacy callers can supply a cookie before their first request. Once its
    // owner is known it must never be sent to another service.
    _cookieOrigin ??= origin;
    if (_cookieOrigin != origin) {
      throw const ApiFailure('登录会话与站点不匹配，请重新登录', status: 409);
    }
    return _cookie;
  }

  @override
  void dispose() {
    _disposed = true;
    _client.close();
  }

  @override
  Stream<RoomServerEvent> roomEvents(String site) =>
      _events(site, '/api/room/memory/events');

  Stream<RoomServerEvent> channelEvents(
    String site,
    String channel,
    Future<void> stop,
  ) => _events(
    site,
    '/api/chatroom/live?channel=${Uri.encodeQueryComponent(channel)}',
    stop,
  );

  Stream<RoomServerEvent> _events(
    String site,
    String path, [
    Future<void>? stop,
  ]) async* {
    if (_disposed) return;
    final base = endpointUri(site), revision = _revision;
    final sessionCookie = _cookieFor(base.origin);
    final abort = Completer<void>();
    final request =
        http.AbortableRequest(
            'GET',
            base.resolve(path),
            abortTrigger: stop == null
                ? abort.future
                : Future.any([abort.future, stop]),
          )
          ..followRedirects = false
          ..headers.addAll({
            'Accept': 'text/event-stream',
            'Origin': base.origin,
            'Cache-Control': 'no-cache',
            'Cookie': ?sessionCookie,
          });
    try {
      final response = await _client.send(request).timeout(timeout);
      if (response.statusCode == 401 && !_disposed && revision == _revision) {
        onUnauthorized?.call();
      }
      if (response.statusCode != 200 ||
          !(response.headers['content-type'] ?? '').startsWith(
            'text/event-stream',
          )) {
        throw ApiFailure('实时连接暂不可用', status: response.statusCode);
      }
      await for (final event in decodeRoomEvents(
        response.stream.timeout(const Duration(seconds: 55)),
      )) {
        if (revision != _revision) return;
        yield event;
      }
    } catch (_) {
      // Closing the app or replacing the session can close the socket before
      // stream cancellation finishes. That connection no longer has an owner.
      if (!_disposed && revision == _revision) rethrow;
    } finally {
      if (!abort.isCompleted) abort.complete();
    }
  }

  @override
  Future<Map<String, dynamic>> request(
    String site,
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) => _request(site, method, path, body);

  @override
  Future<Map<String, dynamic>> officialRequest(
    String site,
    String method,
    String path, {
    String? account,
    Map<String, dynamic>? body,
  }) {
    if (!RegExp(
          r'^/api/[a-z0-9/?=&%_.-]+$',
          caseSensitive: false,
        ).hasMatch(path) ||
        Uri.decodeComponent(path).contains('..') ||
        (method != 'GET' && (account == null || account.isEmpty))) {
      throw const ApiFailure('请刷新支付中心，确认当前账号后重试');
    }
    return _request(
      site,
      method,
      '/official-api$path',
      body,
      official: true,
      account: account,
    );
  }

  Future<Map<String, dynamic>> categoryChanges(
    String site,
    String revision,
    Completer<void> cancel,
  ) => _request(
    site,
    'GET',
    revision.isEmpty
        ? '/api/article-categories'
        : '/api/article-categories/changes?revision=${Uri.encodeQueryComponent(revision)}',
    null,
    cancellation: cancel,
  );

  Future<Map<String, dynamic>> _request(
    String site,
    String method,
    String path,
    Map<String, dynamic>? body, {
    bool official = false,
    bool privateTranslation = false,
    Completer<void>? cancellation,
    SiteLoginChallenge? step,
    String? account,
  }) async {
    final base = endpointUri(site);
    var target = base.resolve(path);
    if (target.origin != base.origin ||
        !(privateTranslation
            ? target.path == '/en-translate-private'
            : target.path.startsWith(
                official ? '/official-api/api/' : '/api/',
              ))) {
      throw const ApiFailure('无效的站点接口地址');
    }
    if (!official &&
        translatesContent(site) &&
        !{
          '/api/pixel-art/like-states',
          '/api/messages/liked',
        }.contains(target.path) &&
        !RegExp(r'^/api/articles/[^/]+/live/[^/]+$').hasMatch(target.path) &&
        !RegExp(
          r'^/api/(?:live/[^/]+/)?(?:assets/gallery/|messages/(?:bookmarks?|saved|mine|liked)(?:/|$))',
        ).hasMatch(target.path) &&
        !const {'mine', 'saved'}.contains(target.queryParameters['sort']) &&
        !target.queryParameters.keys.any(
          const {
            'scope',
            'listing',
            'saved',
            'mine',
            'bookmarked',
            'liked',
          }.contains,
        ) &&
        const {'GET', 'HEAD'}.contains(method) &&
        RegExp(
          r'^/api/(?:live/[^/]+/)?(?:settings|hub-preview|articles|messages|assets/gallery|pixel-art|friend-links)(?:[/?#]|$)',
        ).hasMatch(path)) {
      target = base.resolve('/en-api${path.substring(4)}');
    }
    final stepCookie = step?._consumeFor(this, base.origin, target.path);
    final revision = _revision, musicEpoch = _musicEpoch;
    final musicRequest = target.path.startsWith('/api/music/');
    final musicLoginRequest = target.path.startsWith('/api/music/qr');
    final publicCatalog = method == 'GET' && target.path == '/api/app/releases';
    final sessionCookie = publicCatalog ? null : _cookieFor(base.origin);
    final abort = cancellation ?? Completer<void>();
    final req =
        http.AbortableRequest(method, target, abortTrigger: abort.future)
          ..followRedirects = false
          ..headers.addAll({
            'Accept': 'application/json',
            'Content-Type': 'application/json',
            'Origin': base.origin,
            'X-Requested-With': 'XMLHttpRequest',
            'Cache-Control': 'no-cache',
            'X-Official-Expected-Account': ?account,
            if (!publicCatalog &&
                (stepCookie != null ||
                    sessionCookie != null ||
                    readerCookies.containsKey(base.origin) ||
                    visitorCookies.containsKey(base.origin) ||
                    (musicRequest &&
                        _musicOrigin == base.origin &&
                        _musicCookie != null)))
              'Cookie': [
                ?sessionCookie,
                ?stepCookie,
                if (musicRequest && _musicOrigin == base.origin) ?_musicCookie,
                if (readerCookies.containsKey(base.origin))
                  readerCookies[base.origin]!,
                if (visitorCookies.containsKey(base.origin))
                  visitorCookies[base.origin]!,
              ].join('; '),
          });
    if (body != null) req.body = jsonEncode(body);
    try {
      final response =
          await (() async {
            final stream = await _client.send(req);
            final bytes = <int>[];
            await for (final chunk in stream.stream) {
              bytes.addAll(chunk);
              if (bytes.length > 12 * 1024 * 1024) {
                throw const ApiFailure('站点响应过大');
              }
            }
            return http.Response.bytes(
              bytes,
              stream.statusCode,
              headers: stream.headers,
            );
          })().timeout(
            publicCatalog
                ? const Duration(seconds: 8)
                : musicRequest
                ? const Duration(seconds: 15)
                : timeout,
          );
      if (publicCatalog) {
        if (response.statusCode != 200) throw const ApiFailure('无法获取发行信息');
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        if (data is! Map<String, dynamic> || data['success'] != true) {
          throw const ApiFailure('发行信息有误');
        }
        return data;
      }
      // Visitor identity belongs to the browser installation, independently of
      // login. Preserve a late visitor Set-Cookie even if its account changed.
      final visitor = RegExp(r'(?:^|,\s*)tsukuyomi_visitor=([^;,\s]*)')
          .firstMatch(response.headers['set-cookie'] ?? '');
      if (visitor != null) {
        final id = visitor.group(1)!;
        if (id.isEmpty || RegExp(r'^[A-Za-z0-9_-]{20,128}$').hasMatch(id)) {
          final value = id.isEmpty ? null : 'tsukuyomi_visitor=$id';
          if (value == null) {
            visitorCookies.remove(base.origin);
          } else {
            visitorCookies[base.origin] = value;
          }
          onVisitorCookie?.call(base.origin, value);
        }
      }
      // A late response must never replace another account's cookie or data.
      if (revision != _revision ||
          (musicLoginRequest && musicEpoch != _musicEpoch)) {
        throw const ApiFailure('账号已切换，请重试', status: 409);
      }
      if (response.statusCode == 401 &&
          !target.path.startsWith('/api/admin/') &&
          !musicRequest &&
          !{
            '/api/auth/login',
            '/api/auth/device/consume',
            '/api/auth/register',
            '/api/auth/password/reset',
            '/api/auth/two-factor/complete',
            '/api/auth/two-factor/cancel',
            '/api/auth/two-factor/setup',
            '/api/auth/two-factor/enable',
            '/api/auth/two-factor/disable',
          }.contains(target.path)) {
        onUnauthorized?.call();
      }
      if (musicRequest) {
        final token = RegExp(r'(?:^|,\s*)tsukuyomi_music=([a-f0-9]*)(?:;|$)')
            .firstMatch(response.headers['set-cookie'] ?? '');
        if (token != null &&
            (token.group(1)!.isEmpty || token.group(1)!.length == 64)) {
          _musicCookie = token.group(1)!.isEmpty
              ? null
              : 'tsukuyomi_music=${token.group(1)}';
          _musicOrigin = base.origin;
          onMusicCookie?.call(base.origin, _musicCookie);
        }
      }
      if (method == 'GET' &&
          target.path == '/api/admin/play-testing/export' &&
          response.statusCode == 200 &&
          (response.headers['content-type'] ?? '').toLowerCase().startsWith(
            'text/csv',
          )) {
        return {'success': true, 'data': utf8.decode(response.bodyBytes)};
      }
      Map<String, dynamic> json;
      try {
        json = Map<String, dynamic>.from(
          jsonDecode(utf8.decode(response.bodyBytes)) as Map,
        );
      } catch (_) {
        throw ApiFailure(
          '站点响应异常（HTTP ${response.statusCode}）',
          status: response.statusCode,
        );
      }
      if (response.statusCode == 428 &&
          json['twoFactorRequired'] == true &&
          const {
            '/api/auth/login',
            '/api/auth/device/consume',
          }.contains(target.path) &&
          method == 'POST') {
        final matches = RegExp(
          r'(?:^|,\s*)((?:__Host-)?tsukuyomi_step=[a-f0-9]{64})(?:;|,|$)',
        ).allMatches(response.headers['set-cookie'] ?? '').toList();
        if (matches.length != 1 ||
            (matches.single[1]!.startsWith('__Host-') &&
                base.scheme != 'https')) {
          throw const ApiFailure('未收到有效的二次验证凭证，请重新登录');
        }
        throw SiteLoginChallenge._(this, base.origin, matches.single[1]!);
      }
      if (response.statusCode >= 300 ||
          (!official && !privateTranslation && json['success'] != true)) {
        throw ApiFailure(
          official && json['error'] is Map && json['error']['message'] is String
              ? json['error']['message'] as String
              : json['message'] is String
              ? json['message']
              : '站点请求失败',
          status: response.statusCode,
          code: json['code'] is String ? json['code'] as String : null,
        );
      }
      final setCookie = response.headers['set-cookie'] ?? '';
      final sessions = RegExp(
        r'(?:^|,\s*)(tsukuyomi_session|tsukuyomi_admin_session)=([^;,\s]*)',
      ).allMatches(setCookie);
      if (sessions.isNotEmpty) {
        final saved = <String, String>{};
        for (final part in (_cookie ?? '').split(';')) {
          final pair = part.trim().split('=');
          if (pair.length == 2 &&
              {
                'tsukuyomi_session',
                'tsukuyomi_admin_session',
              }.contains(pair[0])) {
            saved[pair[0]] = pair[1];
          }
        }
        for (final session in sessions) {
          final name = session.group(1)!;
          final value = session.group(2)!;
          if (value.isEmpty) {
            saved.remove(name);
          } else {
            saved[name] = value;
          }
        }
        final nextCookie = saved.isEmpty
            ? null
            : saved.entries
                  .map((entry) => '${entry.key}=${entry.value}')
                  .join('; ');
        _cookie = nextCookie;
        _cookieOrigin = nextCookie == null ? null : base.origin;
        onSessionCookie?.call(base.origin, _cookie);
      }
      final reader = RegExp(r'(?:^|,\s*)tsukuyomi_reader=([^;,\s]+)')
          .firstMatch(response.headers['set-cookie'] ?? '');
      if (reader != null) {
        final value = 'tsukuyomi_reader=${reader.group(1)}';
        readerCookies[base.origin] = value;
        onReaderCookie?.call(base.origin, value);
      }
      return json;
    } on TimeoutException {
      throw const ApiFailure('连接超时，请检查网络后重试');
    } on http.ClientException {
      throw const ApiFailure('无法连接月读空间，已保留本机内容');
    } finally {
      if (!abort.isCompleted) abort.complete();
    }
  }

  Future<dynamic> _data(
    String site,
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async => (await request(site, method, path, body))['data'];
  Account _account(dynamic data) {
    final user = data['user'] ?? data;
    return Account(
      '${user['id']}',
      '${user['username']}',
      role: '${user['role'] ?? 'user'}',
      scope: user['scope'] == 'admin' ? 'admin' : 'user',
      nickname: '${user['nickname'] ?? ''}',
      avatar: '${user['avatar'] ?? ''}',
    );
  }

  Future<Account> authenticate(
    String site,
    Map<String, dynamic> body, {
    String path = '/api/auth/login',
    SiteLoginChallenge? challenge,
  }) async {
    final previousCookie = cookie, previousOrigin = _cookieOrigin;
    cookie = null;
    try {
      if (path == '/api/auth/two-factor/complete' && challenge == null) {
        throw const ApiFailure('验证已过期，请重新登录');
      }
      final response = await _request(
        site,
        'POST',
        path,
        body,
        step: challenge,
      );
      challenge?._value = null;
      final account = _account(response['data']);
      if (cookie == null) throw const ApiFailure('站点未返回会话，请检查服务地址');
      return account;
    } catch (_) {
      cookie = previousCookie;
      _cookieOrigin = previousOrigin;
      rethrow;
    }
  }

  @override
  Future<Account> login(String site, String username, String password) =>
      authenticate(site, {'username': username, 'password': password});
  @override
  Future<Account> me(String site) async =>
      _account(await _data(site, 'GET', '/api/auth/me'));
  @override
  Future<void> logout(String site) async {
    await _data(site, 'POST', '/api/auth/logout');
    cookie = null;
  }

  @override
  Future<List<ChatTurn>> history(String site) async {
    final rows = await _data(site, 'GET', '/api/room/chat?limit=100') as List;
    final grouped = <String, Map<String, dynamic>>{};
    for (final row in rows) {
      final id = '${row['turnId'] ?? row['id']}';
      (grouped[id] ??= {
        'id': id,
        'createdAt': row['createdAt'],
      })['${row['role']}'] = row['content'];
      if (row['image'] is Map) grouped[id]!['image'] = row['image'];
      if (row['deepseek'] is Map) {
        (grouped[id]!.putIfAbsent('deepseek', () => <String, dynamic>{})
                as Map)[row['role']] =
            row['deepseek'];
      }
    }
    return grouped.values
        .where((r) => r['assistant'] is String)
        .map(
          (r) => ChatTurn(
            id: r['id'],
            deepseek: r['deepseek'] is Map
                ? Map<String, dynamic>.from(r['deepseek'])
                : null,
            user: r['user'] as String? ?? '',
            assistant: r['assistant'],
            image: r['image'] is Map
                ? Map<String, dynamic>.from(r['image'])
                : null,
            createdAt:
                DateTime.tryParse('${r['createdAt'] ?? ''}') ??
                DateTime.fromMillisecondsSinceEpoch(0),
          ),
        )
        .toList();
  }

  @override
  Future<void> saveTurn(String site, ChatTurn turn) async {
    await _data(site, 'POST', '/api/room/chat/turn', {
      'turnId': turn.id,
      if (turn.deepseek != null) 'deepseek': turn.deepseek,
      'userMessage': turn.user,
      'assistantMessage': turn.assistant,
      'memoryEnabled': turn.memorySource != 'local' && turn.memoryEnabled,
      if (turn.memorySource == 'local') 'memorySource': 'local',
      if (turn.image?['id'] != null) 'imageId': turn.image!['id'],
      if (turn.user.isEmpty) 'opener': true,
    });
  }
}
