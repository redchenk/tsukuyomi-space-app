import '../../core/site_localization.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/models.dart';
import '../../core/site_client.dart';
import '../../core/site_repository.dart';
import '../room/room_controller.dart';
import '../room/room_style.dart';
import '../settings/settings_dialog.dart';
import 'login_dialog.dart';
import 'site_message_anchor.dart';
import 'site_notification.dart';
import 'site_chrome.dart';
import 'site_share_actions.dart';
import 'site_widgets.dart';
import 'native_site_shell.dart';
import 'site_navigation.dart';
import 'native_gallery_details.dart';
import 'plaza_copy.dart';
import 'plaza_composer.dart';
import 'plaza_social_text.dart';
import '../../core/site_routes.dart';

class SitePage extends StatefulWidget {
  const SitePage({
    super.key,
    required this.controller,
    required this.path,
    this.onTheme,
  });
  final RoomController controller;
  final String path;
  final VoidCallback? onTheme;
  @override
  State<SitePage> createState() => _SitePageState();
}

class _SitePageState extends State<SitePage> with WidgetsBindingObserver {
  late final SiteRepository repo;
  late final SiteShareActions _shares;
  late final NativePublicUserLevels _levels;
  final _search = TextEditingController(), _composer = TextEditingController();
  final _scroll = ScrollController();
  final _messageAnchorKeys = <String, GlobalKey>{};
  String? _fragmentOverride;
  SiteMessageAnchor? _pendingAnchor;
  int _anchorRevision = 0;
  bool _anchorDataReady = false;
  Map<String, dynamic> _payload = {}, _extra = {};
  String _error = '',
      _notice = '',
      _scope = '',
      _category = '',
      _sort = 'latest',
      _tab = '会话';
  bool _loading = true, _working = false, _copying = false;
  bool _notificationBusy = false, _stageMoreFailed = false;
  int _stageStart = 1;
  String tr(String zh, String en, String ja) =>
      switch (SiteLocaleScope.maybeOf(context)?.language) {
        'en' => en,
        'ja' => ja,
        _ => zh,
      };
  int _page = 1, _request = 0, _writeRevision = 0;
  Timer? _debounce, _readingTimer;
  final _visibleReading = Stopwatch();
  String _readingToken = '';
  Duration _requiredReading = Duration.zero;
  bool _submittingRead = false, _routeVisible = false;
  int _readRetries = 0, _readEpoch = 0;
  DateTime? _articleHiddenAt;
  bool _openedArticle = false;
  String _growthInviteSource = '';
  String _profileTab = '个人资料';
  final List<String> _diaryCursors = [''];
  final Set<String> _expandedReplies = {};
  RoomController get c => widget.controller;
  String get pagePath {
    final path = nativeSitePath(Uri.parse(widget.path)) ?? widget.path;
    return _fragmentOverride == null
        ? path
        : Uri.parse(path).replace(fragment: _fragmentOverride).toString();
  }

  String get route => Uri.parse(pagePath).path;
  bool get article =>
      nativeSitePath(Uri.parse(widget.path)) != null &&
      route.startsWith('/articles/');
  String get articleId =>
      Uri.parse(pagePath).pathSegments.elementAtOrNull(1) ?? '';
  bool get privatePage =>
      ['/growth', '/user', '/conversations', '/notifications'].contains(route);
  String get title => article ? '文章阅读' : siteDestinations[route] ?? '月读空间';
  String get draftKey => 'site-draft:${repo.identityScope}:$route';
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    repo = SiteRepository(
      api: c.site as SiteDataService,
      storage: c.storage,
      site: () => c.settings.siteUrl,
      accountId: () => c.account?.id,
    );
    _shares = SiteShareActions(
      repository: repo,
      canRecordGrowth: () => c.account != null && !c.sessionExpired,
    );
    _levels = NativePublicUserLevels(c);
    _scope = repo.scope;
    _pendingAnchor = SiteMessageAnchor.parse(
      route,
      Uri.parse(pagePath).fragment,
    );
    _applyRouteQuery();
    if (Uri.parse(pagePath).queryParameters['tab'] == 'diary') _tab = '日记';
    c.addListener(_accountChanged);
    _restoreDraft();
    _load();
  }

  @override
  void didUpdateWidget(covariant SitePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path == widget.path) return;
    final oldPath = nativeSitePath(Uri.parse(oldWidget.path)) ?? oldWidget.path;
    _fragmentOverride = null;
    final documentChanged =
        Uri.parse(oldPath).replace(fragment: '') !=
        Uri.parse(pagePath).replace(fragment: '');
    _queueAnchor(Uri.parse(pagePath).fragment, stopScrolling: false);
    if (documentChanged) {
      _resetReading();
      _request++;
      _writeRevision++;
      _working = false;
      _payload = {};
      _extra = {};
      _page = 1;
      _anchorDataReady = false;
      _expandedReplies.clear();
      _messageAnchorKeys.clear();
      _applyRouteQuery();
      _tab = Uri.parse(pagePath).queryParameters['tab'] == 'diary'
          ? '日记'
          : '会话';
      _restoreDraft();
      _load();
    } else {
      _revealPendingAnchor();
    }
  }

  void _applyRouteQuery() {
    final query = Uri.parse(pagePath).queryParameters;
    _search.text = (route == '/plaza' && (query['topic'] ?? '').isNotEmpty)
        ? '#${query['topic']}'
        : query['q'] ?? '';
    if (route == '/stage') {
      _sort = const {'featured', 'daily'}.contains(query['sort'])
          ? query['sort']!
          : 'latest';
      _category = query['category'] == 'all' ? '' : query['category'] ?? '';
      _page = (int.tryParse(query['page'] ?? '') ?? 1).clamp(1, 99999);
    }
  }

  String get _stageReturnPath {
    final query = {
      if (_sort != 'latest') 'sort': _sort,
      if (_stageStart > 1) 'page': '$_stageStart',
      if (_category.isNotEmpty) 'category': _category,
      if (_search.text.trim().isNotEmpty) 'q': _search.text.trim(),
    };
    return Uri(
      path: '/stage',
      queryParameters: query.isEmpty ? null : query,
    ).toString();
  }

  String get _articleReturnPath {
    final raw = Uri.parse(pagePath).queryParameters['from'] ?? '';
    final target = Uri.tryParse(raw);
    if (target == null ||
        target.hasScheme ||
        target.hasAuthority ||
        target.path != '/stage') {
      return '/stage';
    }
    final source = target.queryParameters;
    final query = <String, String>{};
    if (const {'latest', 'featured', 'daily'}.contains(source['sort'])) {
      query['sort'] = source['sort']!;
    }
    final page = int.tryParse(source['page'] ?? '') ?? 1;
    if (page > 1) query['page'] = '${page.clamp(1, 99999)}';
    for (final entry in const {'category': 40, 'q': 120}.entries) {
      final value = source[entry.key] ?? '';
      if (value.isNotEmpty) {
        query[entry.key] = value.substring(
          0,
          math.min(value.length, entry.value),
        );
      }
    }
    return Uri(
      path: '/stage',
      queryParameters: query.isEmpty ? null : query,
    ).toString();
  }

  Future<void> _restoreDraft() async {
    final owner = repo.scope;
    final value = await c.storage.draft(draftKey);
    if (mounted && owner == repo.scope) _composer.text = value;
  }

  void _accountChanged() {
    if (!mounted) return;
    if (_scope != repo.scope) {
      _resetReading();
      _scope = repo.scope;
      _request++;
      _writeRevision++;
      _working = false;
      _payload = {};
      _extra = {};
      _notificationBusy = false;
      if (route == '/plaza') _page = 1;
      _cancelAnchor();
      _anchorDataReady = false;
      _messageAnchorKeys.clear();
      _expandedReplies.clear();
      if (_scroll.hasClients) _scroll.jumpTo(0);
      _composer.clear();
      _restoreDraft();
      _load();
    }
    setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _routeVisible = ModalRoute.isCurrentOf(context) ?? true;
    _scheduleReading();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (article && state != AppLifecycleState.resumed) {
      _articleHiddenAt ??= DateTime.now();
    }
    if (article && state == AppLifecycleState.resumed) {
      final hidden = _articleHiddenAt;
      _articleHiddenAt = null;
      if (_routeVisible &&
          hidden != null &&
          DateTime.now().difference(hidden) >= const Duration(minutes: 30)) {
        _resetReading();
        unawaited(_load());
      }
    }
    _scheduleReading();
    if (state == AppLifecycleState.resumed && _routeVisible && !article) {
      _load();
    }
  }

  @override
  void dispose() {
    _request++;
    _writeRevision++;
    _debounce?.cancel();
    _readingTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    c.removeListener(_accountChanged);
    _search.dispose();
    _composer.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _go(String path) {
    try {
      final value = path.startsWith('#')
          ? Uri.parse(pagePath).replace(fragment: path.substring(1)).toString()
          : path;
      final target = resolveSiteTarget(c.settings.siteUrl, value).nativePath;
      if (target != null &&
          Uri.parse(target).replace(fragment: '') ==
              Uri.parse(pagePath).replace(fragment: '')) {
        setState(() => _queueAnchor(Uri.parse(target).fragment));
        _revealPendingAnchor();
        return;
      }
    } catch (_) {
      // Shared navigation handles unsupported or malformed URLs.
    }
    if (path == pagePath) return;
    navigateSite(context, c, path, replace: true);
  }

  void _cancelAnchor({bool stopScrolling = true}) {
    _anchorRevision++;
    _pendingAnchor = null;
    if (stopScrolling && _scroll.hasClients) _scroll.jumpTo(_scroll.offset);
  }

  void _queueAnchor(String fragment, {bool stopScrolling = true}) {
    _cancelAnchor(stopScrolling: stopScrolling);
    _fragmentOverride = fragment;
    _pendingAnchor = SiteMessageAnchor.parse(route, fragment);
    if (!stopScrolling) {
      final revision = _anchorRevision, owner = repo.scope;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            revision == _anchorRevision &&
            owner == repo.scope &&
            _scroll.hasClients) {
          _scroll.jumpTo(_scroll.offset);
        }
      });
    }
  }

  void _revealPendingAnchor() {
    final anchor = _pendingAnchor;
    if (anchor == null || !_anchorDataReady || !mounted) return;
    final rows = route == '/plaza'
        ? _plazaRows()
        : messageThreads(rowsOf(_extra['comments']));
    final location = findSiteMessageAnchor(rows, anchor.id);
    // Consume the request once, including missing/deleted targets. A later
    // rebuild or a manual page change must not pull the reader back.
    _pendingAnchor = null;
    if (location == null) return;
    setState(() {
      if (route == '/plaza') _page = location.page;
      if (location.reply) _expandedReplies.add(location.rootId);
    });
    final revision = _anchorRevision, owner = repo.scope, request = _request;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          revision != _anchorRevision ||
          owner != repo.scope ||
          request != _request ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      final target = _messageAnchorKeys[anchor.id]?.currentContext;
      if (target == null) return;
      unawaited(
        Scrollable.ensureVisible(
          target,
          alignment: .5,
          duration: article || MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 240),
        ),
      );
    });
  }

  Future<void> _login() async {
    await showSiteLogin(context, c);
    if (mounted) await _load();
  }

  void _toast(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _load({bool append = false}) async {
    if (!mounted || (append && (route != '/stage' || _loading))) return;
    final nextPage = append ? _page + 1 : _page;
    final snapshot = append && _sort != 'latest'
        ? textOf(_payload, 'recommendationSnapshot')
        : '';
    final snapshotQuery = RegExp(r'^[a-f0-9]{24}$').hasMatch(snapshot)
        ? '&snapshot=$snapshot'
        : '';
    _stageMoreFailed = false;
    final ticket = ++_request;
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      if (route == '/growth') {
        await _captureGrowthInvite();
        if (!mounted || ticket != _request) return;
      }
      if (!article &&
          !const {
            '/stage',
            '/plaza',
            '/growth',
            '/user',
            '/notifications',
            '/conversations',
          }.contains(route)) {
        throw const FormatException('此页面暂未提供原生版本');
      }
      String path;
      if (article) {
        path = '/api/articles/${Uri.encodeComponent(articleId)}';
      } else {
        path = switch (route) {
          '/plaza' => '/api/messages',
          '/growth' => '/api/growth/me',
          '/user' => '/api/user/profile',
          '/notifications' => _notificationPath(_page),
          '/conversations' =>
            _tab == '记忆'
                ? '/api/room/memory?view=manage&limit=30&offset=${(_page - 1) * 30}&q=${Uri.encodeQueryComponent(_search.text)}'
                : _tab == '日记'
                ? '/api/room/diary?cursor=${Uri.encodeQueryComponent(_diaryCursors.last)}'
                : '/api/room/chat?limit=100',
          _ =>
            '/api/articles?limit=6&page=$nextPage&sort=$_sort$snapshotQuery&category=${Uri.encodeQueryComponent(_category)}&q=${Uri.encodeQueryComponent(_search.text)}',
        };
      }
      if (_payload.isEmpty) {
        final saved = await repo.cached(path, private: privatePage);
        if (saved != null && mounted && ticket == _request) {
          setState(() {
            _payload = saved.payload;
            _notice = saved.notice;
          });
        }
      }
      final doc = await repo.read(path, private: privatePage);
      if (!mounted || ticket != _request) return;
      var payload = doc.payload;
      if (route == '/growth' && !doc.cached) {
        final claimed = await _claimGrowthInvite();
        if (!mounted || ticket != _request) return;
        if (claimed != null) payload = {...payload, 'data': claimed};
      }
      setState(() {
        if (route == '/stage') {
          if (append) {
            final combined = {
              for (final a in [
                ...rowsOf(_payload['data']),
                ...rowsOf(payload['data']),
              ])
                a['id']: a,
            };
            payload = {...payload, 'data': combined.values.toList()};
          } else {
            _stageStart = nextPage;
          }
          _page =
              (mapOf(payload['pagination'])['page'] as num?)?.toInt() ??
              nextPage;
        }
        _payload = payload;
        if (route == '/plaza') _anchorDataReady = true;
        if (route == '/notifications') {
          final page = mapOf(_payload['pagination'])['page'];
          if (page is num) _page = page.toInt().clamp(1, 0x7fffffff);
        }
        _notice = doc.notice;
        _loading = false;
      });
      if (route == '/notifications' && !doc.cached) {
        final first = _notificationItems(_payload).firstOrNull;
        if (_page == 1 &&
            first != null &&
            ModalRoute.of(context)?.isCurrent == true) {
          unawaited(SiteChromeScope.maybeOf(context)?.rememberInbox(first.id));
        }
        publishSiteUnread(
          context,
          notificationUnreadCount(
            _payload['unread'],
            _notificationItems(_payload),
          ),
        );
      }
      if (route == '/plaza') _revealPendingAnchor();
      if (article && !doc.cached && _readingToken.isEmpty) {
        final api = repo.api;
        if (api is SiteClient && api.translatesContent(c.settings.siteUrl)) {
          unawaited(_fetchReaderReceipt(ticket));
        } else {
          _beginReading(doc.payload);
        }
      }
      final extras = <String, String>{
        if ((article || route == '/plaza') && c.account != null)
          'likedMessages': '/api/messages/liked',
        if (article) 'comments': '/api/articles/$articleId/messages',
        if (article && c.account != null) ...{
          'bookmark': '/api/user/bookmarks/$articleId/status',
          'like': '/api/user/article-likes/$articleId/status',
        },
        if (route == '/plaza') ...{
          'stats': '/api/stats',
          'topics': '/api/messages/topics',
        },
        if (route == '/user') ...{
          'bookmarks': '/api/user/bookmarks',
          'articles': '/api/user/articles',
          'messages': '/api/messages/mine',
        },
        if (route == '/stage') 'categories': '/api/article-categories',
      };
      await Future.wait(
        extras.entries.map((entry) async {
          try {
            final data = await repo.read(
              entry.value,
              private: route == '/user',
            );
            if (mounted && ticket == _request) {
              setState(() {
                _extra[entry.key] = data.data;
                if (entry.key == 'comments') _anchorDataReady = true;
                if (data.notice.isNotEmpty) _notice = data.notice;
              });
              if (entry.key == 'comments') _revealPendingAnchor();
            }
          } catch (_) {
            if (mounted && ticket == _request) {
              setState(() => _notice = '部分内容暂未同步，请重试；本机内容已保留');
            }
          }
        }),
      );
      if (mounted &&
          ticket == _request &&
          (route == '/stage' || route == '/plaza' || article)) {
        try {
          final authors = [
            ...rowsOf(_payload['data'])
                .map((row) => row['author_id'] ?? row['user_id']),
            ...rowsOf(_extra['comments']).map((row) => row['user_id']),
            if (article) mapOf(_payload['data'])['author_id'],
          ];
          await _levels.hydrate(authors);
          if (mounted && ticket == _request) setState(() {});
        } catch (_) {
          // Optional public badges cannot hide articles or comments.
        }
      }
    } catch (e) {
      if (!mounted || ticket != _request) return;
      if (append && e is ApiFailure && e.status == 409) {
        _page = _stageStart;
        await _load();
        return;
      }
      setState(() {
        _stageMoreFailed = append;
        _error = '$e';
      });
    } finally {
      if (mounted && ticket == _request) setState(() => _loading = false);
    }
  }

  Future<void> _fetchReaderReceipt(int ticket) async {
    try {
      final payload = await repo.api.request(
        c.settings.siteUrl,
        'GET',
        '/api/articles/${Uri.encodeComponent(articleId)}/live/${DateTime.now().millisecondsSinceEpoch}',
      );
      if (mounted && ticket == _request) _beginReading(payload);
    } catch (_) {
      /* The published translation remains available to read. */
    }
  }

  void _resetReading() {
    _readEpoch++;
    _readingTimer?.cancel();
    _visibleReading
      ..stop()
      ..reset();
    _readingToken = '';
    _openedArticle = false;
    _articleHiddenAt = null;
    _readRetries = 0;
    _submittingRead = false;
  }

  void _beginReading(Map<String, dynamic> payload) {
    final reading = mapOf(payload['reading']);
    final token = textOf(reading, 'token');
    if (token.isEmpty || _readingToken.isNotEmpty) return;
    _resetReading();
    _readingToken = token;
    final seconds = num.tryParse('${reading['seconds']}');
    _requiredReading = Duration(
      milliseconds:
          (((seconds != null && seconds.isFinite && seconds > 0
                      ? seconds.clamp(0.001, 86400)
                      : 3) *
                  1000)
              .ceil()),
    );
    _scheduleReading();
  }

  void _scheduleReading() {
    _readingTimer?.cancel();
    _visibleReading.stop();
    if (!_routeVisible ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        _readingToken.isEmpty ||
        _submittingRead) {
      return;
    }
    if (!_openedArticle) unawaited(_recordArticleOpen());
    _visibleReading.start();
    _readingTimer = Timer(
      _requiredReading - _visibleReading.elapsed,
      _submitRead,
    );
  }

  Future<void> _recordArticleOpen() async {
    final epoch = _readEpoch;
    _openedArticle = true;
    try {
      await repo.api.request(
        c.settings.siteUrl,
        'POST',
        '/api/articles/${Uri.encodeComponent(articleId)}/open',
        {'token': _readingToken},
      );
    } catch (_) {
      if (mounted && epoch == _readEpoch) _openedArticle = false;
    }
  }

  Future<void> _submitRead() async {
    if (!_routeVisible ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    final epoch = _readEpoch;
    _visibleReading.stop();
    _submittingRead = true;
    try {
      final result = await repo.api.request(
        c.settings.siteUrl,
        'POST',
        '/api/articles/${Uri.encodeComponent(articleId)}/read',
        {'token': _readingToken},
      );
      if (!mounted || epoch != _readEpoch) return;
      final data = mapOf(result['data']);
      if (data['reason'] == 'too_soon') throw const FormatException('too_soon');
      if (data['viewCount'] is num && _payload['data'] is Map) {
        setState(
          () => _payload = {
            ..._payload,
            'data': {
              ...mapOf(_payload['data']),
              'view_count': data['viewCount'],
            },
          },
        );
      }
    } catch (_) {
      if (!mounted || epoch != _readEpoch || ++_readRetries > 2) return;
      _submittingRead = false;
      _visibleReading.reset();
      _requiredReading = const Duration(seconds: 1);
      _scheduleReading();
    }
  }

  Future<Map<String, dynamic>?> _write(
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    if (!mounted || _working) return null;
    if (c.account == null || c.sessionExpired) {
      await _login();
      return null;
    }
    final revision = ++_writeRevision, owner = repo.scope;
    setState(() => _working = true);
    try {
      final result = await repo.write(method, path, body);
      if (!mounted || revision != _writeRevision || owner != repo.scope) {
        return null;
      }
      return result;
    } catch (e) {
      if (mounted && revision == _writeRevision && owner == repo.scope) {
        _toast('$e');
      }
      return null;
    } finally {
      if (mounted && revision == _writeRevision && owner == repo.scope) {
        setState(() => _working = false);
      }
    }
  }

  Future<void> _submitPost({String? replyId, String? content}) async {
    final text = content ?? _composer.text.trim();
    if (text.isEmpty) return;
    final key = draftKey;
    final result = await _write(
      'POST',
      replyId == null ? '/api/messages' : '/api/messages/$replyId/reply',
      {
        'content': text,
        if (article && replyId == null) 'article_id': articleId,
      },
    );
    if (result == null || !mounted) return;
    if (replyId == null) {
      _composer.clear();
      await c.storage.saveDraft(key, '');
    }
    _toast(textOf(result, 'message', '已提交'));
    await _load();
  }

  Future<void> _editText({
    required String heading,
    required String initial,
    required String draftId,
    required Future<bool> Function(String) save,
    int maxLength = 4000,
  }) async {
    final owner = repo.scope;
    final key = 'editor:$owner:$draftId';
    final draft = await c.storage.draft(key);
    if (!mounted) return;
    final input = TextEditingController(
      text: draft.isNotEmpty ? draft : initial,
    );
    var working = false, failure = '';
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, change) => AlertDialog(
          title: Text(heading),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: input,
                    maxLines: 8,
                    minLines: 3,
                    maxLength: maxLength,
                    enabled: !working,
                    onChanged: (text) => c.storage.saveDraft(key, text),
                    decoration: InputDecoration(
                      hintText: siteTranslate(context, '写下你的内容…'),
                    ),
                  ),
                  if (failure.isNotEmpty)
                    Text(
                      failure,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: working ? null : () => Navigator.pop(context),
              child: const SiteText('保留草稿并返回'),
            ),
            FilledButton(
              onPressed: working
                  ? null
                  : () async {
                      if (input.text.trim().isEmpty) return;
                      change(() {
                        working = true;
                        failure = '';
                      });
                      try {
                        if (repo.scope != owner) {
                          throw const ApiFailure('账号已切换，草稿保留在原账号');
                        }
                        if (await save(input.text.trim())) {
                          await c.storage.saveDraft(key, '');
                          if (context.mounted) Navigator.pop(context);
                        } else {
                          failure = '提交未完成，内容已保留；检查网络或重新登录后重试';
                        }
                      } catch (e) {
                        failure = '$e';
                      }
                      if (context.mounted) change(() => working = false);
                    },
              child: Text(working ? '正在保存…' : '保存'),
            ),
          ],
        ),
      ),
    );
    input.dispose();
    if (mounted) await _load();
  }

  Future<bool> _confirm(String text) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const SiteText('确认操作'),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const SiteText('返回'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const SiteText('确认'),
            ),
          ],
        ),
      ) ??
      false;
  void _searchChanged(String value) {
    _debounce?.cancel();
    if (route == '/plaza') {
      _cancelAnchor();
      setState(() => _page = 1);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 450), () {
      _page = 1;
      _load();
    });
  }

  Widget _heading(
    String heading,
    String subtitle, {
    String? kicker,
    Widget? action,
  }) => Padding(
    padding: EdgeInsets.symmetric(
      vertical: MediaQuery.sizeOf(context).width < 650 ? 8 : 18,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (kicker != null)
          Text(
            kicker,
            style: TextStyle(
              letterSpacing: 3,
              fontSize: 11,
              color: RoomStyle(context).accent,
            ),
          ),
        if (kicker != null || MediaQuery.sizeOf(context).width >= 650)
          const SizedBox(height: 8),
        if (action != null &&
            MediaQuery.sizeOf(context).width <
                540 * MediaQuery.textScalerOf(context).scale(12) / 12)
          Wrap(
            spacing: 16,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                heading,
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w600,
                  fontFamily: RoomStyle.serif,
                ),
              ),
              action,
            ],
          )
        else
          Row(
            children: [
              Expanded(
                child: Text(
                  heading,
                  style: TextStyle(
                    fontSize: MediaQuery.sizeOf(context).width < 700 ? 28 : 38,
                    fontWeight: FontWeight.w600,
                    fontFamily: RoomStyle.serif,
                  ),
                ),
              ),
              ?action,
            ],
          ),
        const SizedBox(height: 8),
        Text(
          subtitle,
          style: TextStyle(color: RoomStyle(context).muted, height: 1.7),
        ),
      ],
    ),
  );
  Widget _searchBox(String hint) => SizedBox(
    width: 340,
    child: TextField(
      controller: _search,
      onChanged: _searchChanged,
      decoration: InputDecoration(
        hintText: hint,
        prefixIcon: const Icon(CupertinoIcons.search),
      ),
    ),
  );
  Widget _pill(String label, bool selected, VoidCallback tap) => Padding(
    padding: const EdgeInsets.only(right: 8, bottom: 8),
    child: ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => tap(),
      showCheckmark: false,
      selectedColor: RoomStyle(context).palette.primary,
      backgroundColor: RoomStyle(context).surface,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      labelStyle: TextStyle(
        fontSize: 12,
        color: selected ? Colors.white : RoomStyle(context).ink,
      ),
      shape: const StadiumBorder(side: BorderSide.none),
    ),
  );
  Widget _empty(String text) => Padding(
    padding: const EdgeInsets.all(32),
    child: Center(child: Text(text)),
  );
  Widget _pager(int totalPages) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 20),
    child: Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        TextButton(
          onPressed:
              _page > 1 &&
                  !_loading &&
                  !(route == '/notifications' && _notificationBusy)
              ? () {
                  if (route == '/plaza') _cancelAnchor();
                  _page--;
                  if (route == '/plaza') {
                    setState(() {});
                  } else {
                    _load();
                  }
                }
              : null,
          child: const SiteText('上一页'),
        ),
        Text('第 $_page 页 / 共 $totalPages 页'),
        if (totalPages > 1)
          SizedBox(
            width: 80,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: TextFormField(
                key: ValueKey('page-jump-$_page-$totalPages'),
                initialValue: '$_page',
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.go,
                decoration: const InputDecoration(
                  labelText: '跳至',
                  isDense: true,
                ),
                onFieldSubmitted:
                    _loading || (route == '/notifications' && _notificationBusy)
                    ? null
                    : (value) {
                        final page = int.tryParse(value.trim());
                        if (page == null ||
                            page < 1 ||
                            page > totalPages ||
                            (page == _page &&
                                !(route == '/stage' && _stageStart != _page))) {
                          return;
                        }
                        if (route == '/plaza') _cancelAnchor();
                        setState(() => _page = page);
                        if (route != '/plaza') _load();
                      },
              ),
            ),
          ),
        TextButton(
          onPressed:
              _page < totalPages &&
                  !_loading &&
                  !(route == '/notifications' && _notificationBusy)
              ? () {
                  if (route == '/plaza') _cancelAnchor();
                  _page++;
                  if (route == '/plaza') {
                    setState(() {});
                  } else {
                    _load();
                  }
                }
              : null,
          child: const SiteText('下一页'),
        ),
      ],
    ),
  );
  Widget _articleCard(Map a) => LayoutBuilder(
    builder: (context, box) {
      final paint = RoomStyle(context), cover = textOf(a, 'cover_image');
      final author = userDisplayName(
        a,
        prefix: 'author',
        fallback: tr('月下旅人', 'Moonlit traveler', '月下の旅人'),
      );
      final username = textOf(a, 'author_username'), slug = textOf(a, 'slug');
      final uri = Uri(
        pathSegments: ['', 'articles', '${a['id']}', if (slug.isNotEmpty) slug],
        queryParameters: route == '/stage' ? {'from': _stageReturnPath} : null,
      );
      final readTime = textOf(a, 'read_time');
      final date = dateText(
        a['published_at'] ?? a['created_at'] ?? a['publish_date'],
      );
      final width = box.maxWidth;
      final thumb = width >= 650
          ? math.min(255.0, width * .25)
          : math.min(112.0, width * .25);
      return DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: paint.line)),
        ),
        child: InkWell(
          onTap: () => _go(uri.toString()),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 12,
                        runSpacing: 5,
                        children: [
                          Text(
                            textOf(a, 'category'),
                            style: TextStyle(color: paint.accent),
                          ),
                          if (a['pinned_at'] != null)
                            Text(tr('精选', 'Featured', 'おすすめ')),
                          if (readTime.isNotEmpty) Text(readTime),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        textOf(a, 'title'),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: RoomStyle.serif,
                          fontWeight: FontWeight.w600,
                          fontSize: width >= 650 ? 27 : 21,
                          color: paint.ink,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        plainText(textOf(a, 'excerpt')),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(height: 1.6, color: paint.muted),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 10,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          InkWell(
                            onTap: username.isEmpty
                                ? null
                                : () => _go(
                                    '/users/${Uri.encodeComponent(username)}',
                                  ),
                            child: Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 5,
                              children: [
                                SiteAvatar(
                                  value: textOf(a, 'author_avatar'),
                                  name: author,
                                  site: c.settings.siteUrl,
                                  size: 22,
                                ),
                                Text(
                                  author,
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                          if (a['author_id'] != null)
                            NativeUserLevelBadge(
                              level: _levels.level(a['author_id']),
                              compact: true,
                              showTitle: false,
                            ),
                          Text(
                            date,
                            style: TextStyle(fontSize: 12, color: paint.muted),
                          ),
                          Text(
                            '♡ ${a['like_count'] ?? 0}   ◉ ${a['view_count'] ?? a['views'] ?? 0}',
                            style: TextStyle(fontSize: 12, color: paint.muted),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (cover.isNotEmpty) ...[
                  const SizedBox(width: 14),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: nativeSiteImage(
                      c.settings.siteUrl,
                      cover,
                      width: thumb,
                      height: thumb * .65,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget _articles() {
    final rows = rowsOf(_payload['data']);
    final pages = (mapOf(_payload['pagination'])['totalPages'] as num? ?? 1)
        .toInt()
        .clamp(1, 99999);
    final categories = rowsOf(_extra['categories']);
    final filters = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final category in [
            '',
            ...categories.map((c) => textOf(c, 'name')),
          ])
            _pill(
              category.isEmpty ? '全部' : category,
              _category == category,
              () {
                _category = category;
                _page = 1;
                _load();
              },
            ),
        ],
      ),
    );
    final sorting = Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: RoomStyle(context).soft,
        borderRadius: BorderRadius.circular(30),
      ),
      child: Wrap(
        children: [
          for (final item in const {
            'featured': '编辑精选',
            'daily': '每日推荐',
            'latest': '最新发布',
          }.entries)
            InkWell(
              onTap: () {
                _sort = item.key;
                _page = 1;
                _load();
              },
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: _sort == item.key
                      ? RoomStyle(context).surface
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: SiteText(
                  item.value,
                  style: const TextStyle(fontSize: 11),
                ),
              ),
            ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _heading(
          tr('主舞台', 'The journal', 'メインステージ'),
          tr(
            '故事、创作与生活的切片。每一种表达，都有自己的光。',
            'Stories, creations, and everyday discoveries. Every voice has its own light.',
            '物語、創作、日々の発見。それぞれの表現に光があります。',
          ),
          kicker: 'THE JOURNAL',
          action: OutlinedButton.icon(
            key: const Key('stage-new-article'),
            onPressed: () => _go('/editor'),
            icon: const Icon(CupertinoIcons.pencil, size: 16),
            label: Text(tr('写点什么', 'Write a story', '書いてみる')),
          ),
        ),
        const SizedBox(height: 12),
        _searchBox(tr('搜索文章…', 'Search stories…', '記事を検索…')),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, box) => box.maxWidth >= 850
              ? Row(
                  children: [
                    Expanded(child: filters),
                    const SizedBox(width: 16),
                    sorting,
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [filters, sorting],
                ),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Text(
            '${_category.isEmpty ? tr('所有故事', 'All stories', 'すべての記事') : _category}  ·  ${mapOf(_payload['pagination'])['total'] ?? rows.length} ${tr('篇文字', 'stories', '件の記事')}',
          ),
        ),
        for (final a in rows) _articleCard(a),
        if (rows.isEmpty && !_loading)
          _empty(
            tr(
              '这里还没有找到故事。换一个关键词试试。',
              'No stories found. Try another search.',
              '記事が見つかりません。検索語を変えてみてください。',
            ),
          ),
        if (rows.isEmpty && (_category.isNotEmpty || _search.text.isNotEmpty))
          TextButton(
            onPressed: () {
              _category = '';
              _search.clear();
              _page = 1;
              _load();
            },
            child: Text(tr('浏览全部文章', 'See all stories', 'すべての記事を見る')),
          ),
        if (rows.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(
              '${tr('已读到这里', 'You’re here', 'ここまで読みました')} · ${rows.length} / ${mapOf(_payload['pagination'])['total'] ?? rows.length}',
            ),
          ),
        if (_page < pages)
          OutlinedButton.icon(
            key: const Key('stage-more'),
            onPressed: _loading ? null : () => _load(append: true),
            icon: const Icon(Icons.arrow_downward, size: 16),
            label: Text(tr('再读一些', 'More stories', '続きを読む')),
          ),
        _pager(pages),
      ],
    );
  }

  Widget _postComposer() => SiteCard(
    child: c.account == null
        ? Column(
            children: [
              const SiteText('登录后开放留言终端'),
              const SizedBox(height: 12),
              FilledButton(onPressed: _login, child: const SiteText('去登录')),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _composer,
                maxLines: 4,
                maxLength: 4000,
                enabled: !_working,
                onChanged: (text) => c.storage.saveDraft(draftKey, text),
                decoration: InputDecoration(
                  hintText: article ? '写下你的评论…' : '问候、反馈和灵感都可以落在这里…',
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: _working ? null : _submitPost,
                  child: Text(_working ? '提交中…' : '发布'),
                ),
              ),
            ],
          ),
  );
  bool _messageLiked(Map m) =>
      m['viewer_liked'] == true ||
      (_extra['likedMessages'] is List &&
          (_extra['likedMessages'] as List).any((id) => '$id' == '${m['id']}'));

  Widget _message(Map m, {bool reply = false, bool preview = false}) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: SiteCard(
      key: ValueKey('site-message-${m['id']}'),
      padding: EdgeInsets.all(reply ? 14 : 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            key: _messageAnchorKeys.putIfAbsent('${m['id']}', GlobalKey.new),
            builder: (context, box) {
              final author = Row(
                children: [
                  SiteAvatar(
                    value: textOf(m, 'avatar', textOf(m, 'author_avatar')),
                    name: userDisplayName(m, prefix: 'author'),
                    site: c.settings.siteUrl,
                    size: route == '/plaza' && !reply ? 40 : 32,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: InkWell(
                      onTap: textOf(m, 'author').isEmpty
                          ? null
                          : () => _go(
                              '/users/${Uri.encodeComponent(textOf(m, "author"))}',
                            ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                userDisplayName(m, prefix: 'author'),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (m['user_id'] != null)
                                NativeUserLevelBadge(
                                  level: _levels.level(m['user_id']),
                                  compact: true,
                                  showTitle: false,
                                ),
                            ],
                          ),
                          if (route == '/plaza') ...[
                            const SizedBox(height: 4),
                            Text(
                              _plazaDate(m['created_at']),
                              style: TextStyle(
                                fontSize: 11,
                                color: RoomStyle(context).muted,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              );
              final date = Text(
                dateText(m['created_at']),
                style: const TextStyle(fontSize: 11),
              );
              if (route == '/plaza') {
                return Row(
                  children: [
                    Expanded(child: author),
                    if (!reply) ...[
                      const SizedBox(width: 8),
                      Text(
                        '#${_plazaNumber(m)}',
                        style: TextStyle(
                          fontSize: 11,
                          color: RoomStyle(context).muted,
                        ),
                      ),
                    ],
                  ],
                );
              }
              return box.maxWidth >=
                      450 * (MediaQuery.textScalerOf(context).scale(14) / 14)
                  ? Row(
                      children: [
                        Expanded(child: author),
                        const SizedBox(width: 12),
                        date,
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        author,
                        const SizedBox(height: 8),
                        Align(alignment: Alignment.centerRight, child: date),
                      ],
                    );
            },
          ),
          const SizedBox(height: 14),
          if (reply && textOf(m, 'reply_to_author').isNotEmpty)
            Text(
              '回复 ${m['reply_to_nickname'] ?? m['reply_to_author']}',
              style: TextStyle(fontSize: 12, color: RoomStyle(context).accent),
            ),
          if (preview)
            Text(
              textOf(m, 'content'),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(height: 1.7),
            )
          else if (route == '/plaza')
            PlazaSocialText(
              content: textOf(m, 'content'),
              onMention: (name) => _go('/users/${Uri.encodeComponent(name)}'),
              onTopic: _selectPlazaTopic,
            )
          else
            SelectableText(
              textOf(m, 'content'),
              style: const TextStyle(height: 1.7),
            ),
          Wrap(
            children: [
              if (!(route == '/plaza' && reply))
                TextButton.icon(
                  onPressed: _working
                      ? null
                      : () async {
                          if (await _write(
                                _messageLiked(m) ? 'DELETE' : 'POST',
                                '/api/messages/${m['id']}/like',
                              ) !=
                              null) {
                            await _load();
                          }
                        },
                  icon: SiteLikeIcon(_messageLiked(m), size: 16),
                  label: Text(
                    '${route == '/plaza' ? '${plazaCopy(context, '喜欢')} ' : ''}${m['like_count'] ?? 0}',
                  ),
                ),
              TextButton.icon(
                onPressed: () => _editText(
                  heading: '回复 ${userDisplayName(m, prefix: 'author')}',
                  initial: '',
                  draftId: 'reply:${m['id']}',
                  save: (text) async =>
                      await _write('POST', '/api/messages/${m['id']}/reply', {
                        'content': text,
                      }) !=
                      null,
                ),
                icon: const Icon(CupertinoIcons.chat_bubble, size: 16),
                label: Text(
                  '${siteTranslate(context, '回复')}${route == '/plaza' && reply ? '' : ' ${rowsOf(m['replies']).length}'}',
                ),
              ),
              if (route == '/plaza')
                IconButton(
                  tooltip: siteTranslate(context, '复制链接'),
                  onPressed: _copying
                      ? null
                      : () => _copyLink(
                          '/plaza#msg-${m['id']}',
                          '链接已复制',
                          recordGrowth: false,
                        ),
                  icon: const Icon(CupertinoIcons.doc_on_doc, size: 16),
                ),
              if (route != '/plaza')
                TextButton.icon(
                  onPressed: _copying
                      ? null
                      : () => _copyLink(
                          '${m['article_id'] != null ? '/articles/${m['article_id']}' : '/plaza'}#${m['article_id'] != null ? 'comment' : 'msg'}-${m['id']}',
                          '链接已复制',
                          recordGrowth: false,
                        ),
                  icon: const Icon(CupertinoIcons.link, size: 16),
                  label: const SiteText('复制链接'),
                ),
            ],
          ),
          for (final child in rowsOf(m['replies']).take(
            _expandedReplies.contains('${m['id']}')
                ? rowsOf(m['replies']).length
                : route == '/plaza'
                ? 1
                : 2,
          ))
            _message(
              child,
              reply: true,
              preview:
                  route == '/plaza' && !_expandedReplies.contains('${m['id']}'),
            ),
          if (rowsOf(m['replies']).length > (route == '/plaza' ? 0 : 2))
            TextButton(
              onPressed: () => setState(() {
                if (!_expandedReplies.add('${m['id']}')) {
                  _expandedReplies.remove('${m['id']}');
                }
              }),
              child: Text(
                _expandedReplies.contains('${m['id']}')
                    ? plazaCopy(context, '收起回复')
                    : rowsOf(m['replies']).length == 1
                    ? plazaCopy(context, '展开完整回复')
                    : '${siteTranslate(context, '查看全部')} ${rowsOf(m['replies']).length} ${plazaCopy(context, '条回复')}',
              ),
            ),
        ],
      ),
    ),
  );
  List<Map<String, dynamic>> _plazaRows() {
    var rows = messageThreads(rowsOf(_payload['data']));
    int newest(Map a, Map b) =>
        _plazaTime(b['created_at']).compareTo(_plazaTime(a['created_at']));
    for (final row in rows) {
      (row['replies'] as List<Map<String, dynamic>>).sort((a, b) {
        final time = newest(a, b);
        return time != 0
            ? time
            : (int.tryParse('${b['id']}') ?? 0).compareTo(
                int.tryParse('${a['id']}') ?? 0,
              );
      });
    }
    rows.sort(newest);
    final query = _search.text.trim().toLowerCase();
    if (query.isNotEmpty) {
      rows = rows
          .where(
            (m) => [m, ...rowsOf(m['replies'])].any(
              (item) =>
                  '${item['content']} ${userDisplayName(item, prefix: 'author')}'
                      .toLowerCase()
                      .contains(query),
            ),
          )
          .toList();
    }
    if (_sort == 'likes') {
      rows.sort((a, b) {
        final count = ((b['like_count'] as num?) ?? 0).compareTo(
          (a['like_count'] as num?) ?? 0,
        );
        return count == 0 ? newest(a, b) : count;
      });
    }
    if (_sort == 'replies') {
      rows = rows.where((m) => rowsOf(m['replies']).isNotEmpty).toList()
        ..sort((a, b) {
          final count = rowsOf(b['replies']).length
              .compareTo(rowsOf(a['replies']).length);
          return count == 0 ? newest(a, b) : count;
        });
    }
    if (_sort == 'mine') {
      rows = rows.where((m) => '${m['user_id']}' == c.account?.id).toList();
    }
    return rows;
  }

  // SQLite timestamps are UTC in the site's date contract. Compare instants,
  // including explicit offsets, rather than their different string formats.
  int _plazaTime(dynamic value) {
    if (value is num) return value.toInt();
    var source = '$value'.trim();
    if (RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}(?:\.\d+)?$')
        .hasMatch(source)) {
      source = '${source.replaceFirst(' ', 'T')}Z';
    }
    return DateTime.tryParse(source)?.millisecondsSinceEpoch ?? 0;
  }

  String _plazaDate(dynamic value) {
    final time = _plazaTime(value);
    if (time == 0) return '';
    final date = DateTime.fromMillisecondsSinceEpoch(
      time,
      isUtc: true,
    ).add(const Duration(hours: 8));
    String pad(int n) => n.toString().padLeft(2, '0');
    return '${date.year}/${pad(date.month)}/${pad(date.day)} ${pad(date.hour)}:${pad(date.minute)}:${pad(date.second)}';
  }

  int _plazaNumber(Map message) {
    final roots = messageThreads(rowsOf(_payload['data']))
      ..sort((a, b) {
        final time = _plazaTime(a['created_at'])
            .compareTo(_plazaTime(b['created_at']));
        return time != 0
            ? time
            : (int.tryParse('${a['id']}') ?? 0).compareTo(
                int.tryParse('${b['id']}') ?? 0,
              );
      });
    return roots.indexWhere((item) => '${item['id']}' == '${message['id']}') +
        1;
  }

  void _selectPlazaTopic(String topic) {
    _cancelAnchor();
    _search.text = topic.isEmpty ? '' : '#$topic';
    setState(() {
      _sort = 'latest';
      _page = 1;
    });
  }

  Widget _plaza() {
    final rows = _plazaRows();
    final pages = (rows.length / 8).ceil().clamp(1, 99999);
    if (_page > pages) _page = pages;
    final composer = PlazaComposer(
      controller: _composer,
      signedIn: c.account != null && !c.sessionExpired,
      author: c.account?.displayName ?? '',
      avatar: c.account?.avatar ?? '',
      site: c.settings.siteUrl,
      busy: _working,
      onSubmit: _submitPost,
      onLogin: _login,
      onChanged: (text) => unawaited(c.storage.saveDraft(draftKey, text)),
    );
    final wall = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Wrap(
                spacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    plazaCopy(context, '留言墙'),
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '${messageThreads(rowsOf(_payload['data'])).length}',
                    style: TextStyle(
                      fontSize: 12,
                      color: RoomStyle(context).accent,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              key: const Key('plaza-refresh'),
              tooltip: plazaCopy(context, '刷新留言'),
              onPressed: _loading ? null : _load,
              icon: const Icon(CupertinoIcons.refresh, size: 19),
            ),
          ],
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, box) {
            final filters = Wrap(
              spacing: 0,
              children: [
                for (final item in const {
                  'latest': '最新',
                  'likes': '高赞',
                  'replies': '有回复',
                  'mine': '我的',
                }.entries)
                  _pill(plazaCopy(context, item.value), _sort == item.key, () {
                    if (item.key == 'mine' &&
                        (c.account == null || c.sessionExpired)) {
                      unawaited(_login());
                      return;
                    }
                    _cancelAnchor();
                    setState(() {
                      _sort = item.key;
                      _page = 1;
                    });
                  }),
              ],
            );
            final search = TextField(
              key: const Key('plaza-search'),
              controller: _search,
              onChanged: _searchChanged,
              decoration: InputDecoration(
                hintText: plazaCopy(context, '搜索留言、用户或话题'),
                prefixIcon: const Icon(CupertinoIcons.search, size: 18),
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: plazaCopy(context, '清除搜索'),
                        onPressed: () => _selectPlazaTopic(''),
                        icon: const Icon(Icons.close, size: 18),
                      ),
              ),
            );
            return box.maxWidth >=
                    720 * (MediaQuery.textScalerOf(context).scale(14) / 14)
                ? Row(
                    children: [
                      filters,
                      const SizedBox(width: 14),
                      Expanded(child: search),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [filters, const SizedBox(height: 8), search],
                  );
          },
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            runSpacing: 8,
            children: [
              Text(
                '${plazaCopy(context, '当前')} ${rows.isEmpty ? 0 : (_page - 1) * 8 + 1}–${math.min(_page * 8, rows.length)} / ${rows.length}',
                style: TextStyle(fontSize: 11, color: RoomStyle(context).muted),
              ),
              Text(
                '${plazaCopy(context, '第')} $_page / $pages',
                style: TextStyle(fontSize: 11, color: RoomStyle(context).muted),
              ),
            ],
          ),
        ),
        for (final row in rows.skip((_page - 1) * 8).take(8))
          RepaintBoundary(child: _message(row)),
        if (rows.isEmpty && !_loading)
          SiteCard(
            child: Column(
              children: [
                _empty(plazaCopy(context, '还没有匹配的留言。')),
                TextButton(
                  onPressed: () => _selectPlazaTopic(''),
                  child: Text(plazaCopy(context, '查看全部留言')),
                ),
              ],
            ),
          ),
        _pager(pages),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            0,
            MediaQuery.sizeOf(context).width <= 860 ? 0 : 20,
            0,
            32,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'TSUKUYOMI PLAZA',
                style: TextStyle(
                  letterSpacing: 2,
                  color: RoomStyle(context).accent,
                  fontSize: 11,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: SiteText(
                      '月读广场',
                      style: TextStyle(
                        fontSize: MediaQuery.sizeOf(context).width < 650
                            ? 30
                            : 40,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (MediaQuery.sizeOf(context).width > 700)
                    Chip(
                      avatar: const Icon(Icons.chat_bubble_outline, size: 16),
                      label: Text(plazaCopy(context, '公共留言墙')),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                plazaCopy(context, '留下一句问候，分享一点灵感。在这里，遇见同频的朋友。'),
                style: TextStyle(
                  fontSize: 13,
                  height: 1.7,
                  color: RoomStyle(context).muted,
                ),
              ),
            ],
          ),
        ),
        LayoutBuilder(
          builder: (context, box) {
            final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
            final compact = box.maxWidth < 940 * scale;
            return compact
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      composer,
                      const SizedBox(height: 20),
                      _plazaSidebar(compact: true),
                      const SizedBox(height: 30),
                      wall,
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            composer,
                            const SizedBox(height: 30),
                            wall,
                          ],
                        ),
                      ),
                      const SizedBox(width: 24),
                      SizedBox(
                        width: 296,
                        child: _plazaSidebar(compact: false),
                      ),
                    ],
                  );
          },
        ),
      ],
    );
  }

  Widget _plazaDisclosure({
    required String title,
    required IconData icon,
    required bool expanded,
    required String id,
    required List<Widget> children,
  }) => SiteCard(
    padding: EdgeInsets.zero,
    child: ExpansionTile(
      key: PageStorageKey('$id-$expanded'),
      initiallyExpanded: expanded,
      maintainState: true,
      tilePadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 5),
      childrenPadding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
      shape: const Border(),
      collapsedShape: const Border(),
      leading: Icon(icon, size: 18),
      title: Text(
        plazaCopy(context, title),
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
      children: children,
    ),
  );

  String? _openPlazaSection;

  Widget _plazaSidebar({required bool compact}) {
    final stats = mapOf(_extra['stats']);
    final recent = rowsOf(_payload['data']).toList()
      ..sort(
        (a, b) =>
            _plazaTime(b['created_at']).compareTo(_plazaTime(a['created_at'])),
      );
    final sections = <_PlazaSection>[
      _PlazaSection(
        title: '热门话题',
        icon: Icons.chat_bubble_outline,
        expanded: !compact,
        id: 'plaza-topics',
        children: [
          for (final topic in rowsOf(_extra['topics']))
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text('#${topic['topic'] ?? topic['name'] ?? ''}'),
              subtitle: Text(
                '${topic['count'] ?? 0} ${plazaCopy(context, '条留言')}',
              ),
              selected:
                  _search.text == '#${topic['topic'] ?? topic['name'] ?? ''}',
              trailing: const Icon(Icons.chevron_right, size: 18),
              onTap: () =>
                  _selectPlazaTopic('${topic['topic'] ?? topic['name'] ?? ''}'),
            ),
          if (rowsOf(_extra['topics']).isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                plazaCopy(context, '还没有话题，试试发布 #月读茶会#'),
                style: const TextStyle(fontSize: 12, height: 1.6),
              ),
            ),
        ],
      ),
      _PlazaSection(
        title: '广场周边',
        icon: Icons.explore_outlined,
        expanded: !compact,
        id: 'plaza-around',
        children: [
          for (final item in const [
            (
              '月读空间官方',
              '项目仓库与更新记录',
              'https://github.com/redchenk/tsukuyomi-space',
              Icons.code,
            ),
            ('辉夜姬博客', '文章、公告与创作手记', '/stage', Icons.book_outlined),
            ('月光像素工坊', '画像素画并分享到公开画廊', '/pixel/', Icons.image_outlined),
          ])
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(item.$4, size: 22),
              title: SiteText(item.$1, style: const TextStyle(fontSize: 13)),
              subtitle: Text(
                plazaCopy(context, item.$2),
                style: const TextStyle(fontSize: 11),
              ),
              trailing: const Icon(Icons.chevron_right, size: 16),
              onTap: () => _go(item.$3),
            ),
          const Divider(height: 24),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                key: const Key('plaza-friend-links'),
                onPressed: () => _go('/friend-links'),
                child: Text(plazaCopy(context, '浏览友链')),
              ),
              OutlinedButton(
                onPressed: () => _go('/friend-links/apply'),
                child: Text(plazaCopy(context, '申请友链')),
              ),
            ],
          ),
        ],
      ),
      _PlazaSection(
        title: '关于广场',
        icon: Icons.info_outline,
        expanded: false,
        id: 'plaza-info',
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              plazaCopy(context, '最近活动'),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          for (final item in recent.take(4))
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.chat_bubble_outline, size: 16),
              title: Text(userDisplayName(item, prefix: 'author')),
              subtitle: Text(dateText(item['created_at'])),
              onTap: () {
                _search.clear();
                _sort = 'latest';
                _go('#msg-${item['id']}');
              },
            ),
          const Divider(height: 24),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              plazaCopy(context, '留言约定'),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 10),
          const SiteText(
            '保持友好，避免刷屏和敏感信息。\n\n友链申请请使用上方独立入口，审核状态可随时查看。\n\n反馈问题时尽量写清页面、操作和现象。',
            style: TextStyle(fontSize: 12, height: 1.7),
          ),
          const Divider(height: 24),
          for (final item in {
            '站内文章': stats['articles'],
            '注册访客': stats['users'],
            '广场留言': stats['messages'],
            '服务运行': '${((stats['uptime'] as num? ?? 0) / 3600).floor()} h',
          }.entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      plazaCopy(context, item.key),
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  Text('${item.value ?? 0}'),
                ],
              ),
            ),
        ],
      ),
    ];
    if (!compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final section in sections) ...[
            _plazaDisclosure(
              title: section.title,
              icon: section.icon,
              expanded: section.expanded,
              id: section.id,
              children: section.children,
            ),
            const SizedBox(height: 14),
          ],
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, box) => Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final section in sections)
                SizedBox(
                  width: MediaQuery.textScalerOf(context).scale(12) > 18
                      ? box.maxWidth
                      : (box.maxWidth - 16) / 3,
                  child: OutlinedButton(
                    key: ValueKey(section.id),
                    onPressed: () => setState(
                      () => _openPlazaSection = _openPlazaSection == section.id
                          ? null
                          : section.id,
                    ),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: RoomStyle(context).surface,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 12,
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            plazaCopy(context, section.title),
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        Icon(
                          _openPlazaSection == section.id
                              ? Icons.expand_less
                              : Icons.expand_more,
                          size: 16,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        for (final section in sections)
          if (_openPlazaSection == section.id)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: SiteCard(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: section.children,
                ),
              ),
            ),
      ],
    );
  }

  Widget _article() {
    final a = mapOf(_payload['data']);
    final bookmarked = mapOf(_extra['bookmark'])['bookmarked'] == true;
    final liked = mapOf(_extra['like'])['liked'] == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => _go(_articleReturnPath),
            icon: const Icon(CupertinoIcons.back),
            label: const SiteText('返回主舞台'),
          ),
        ),
        SiteCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                textOf(a, 'category'),
                style: TextStyle(color: RoomStyle(context).accent),
              ),
              _heading(textOf(a, 'title'), ''),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TextButton(
                    key: const Key('article-author-profile'),
                    onPressed: () => _go(
                      '/users/${Uri.encodeComponent(textOf(a, 'author_username', 'admin'))}',
                    ),
                    child: Text(
                      userDisplayName(a, prefix: 'author', fallback: 'admin'),
                    ),
                  ),
                  Text(
                    dateText(
                      a['published_at'] ?? a['created_at'] ?? a['publish_date'],
                    ),
                  ),
                  Text(
                    '${a['views'] ?? a['view_count'] ?? 0} ${siteTranslate(context, '阅读')}',
                  ),
                  if (textOf(a, 'read_time').isNotEmpty)
                    Text('${a['read_time']} ${siteTranslate(context, '分钟')}'),
                ],
              ),
              if (textOf(a, 'excerpt').isNotEmpty) ...[
                const SizedBox(height: 12),
                SiteCard(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SiteText('摘要', style: TextStyle(fontSize: 12)),
                      const SizedBox(height: 6),
                      Text(
                        textOf(a, 'excerpt'),
                        style: const TextStyle(height: 1.7),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                children: [
                  OutlinedButton.icon(
                    onPressed: () async {
                      if (await _write(
                            liked ? 'DELETE' : 'POST',
                            '/api/user/article-likes/$articleId',
                          ) !=
                          null) {
                        await _load();
                      }
                    },
                    icon: SiteLikeIcon(liked),
                    label: Text(
                      '${siteTranslate(context, liked ? '已点赞' : '点赞')} ${mapOf(_extra['like'])['count'] ?? a['like_count'] ?? 0}',
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      if (await _write(
                            bookmarked ? 'DELETE' : 'POST',
                            '/api/user/bookmarks/$articleId',
                          ) !=
                          null) {
                        await _load();
                      }
                    },
                    icon: Icon(
                      bookmarked
                          ? CupertinoIcons.bookmark_fill
                          : CupertinoIcons.bookmark,
                    ),
                    label: Text(
                      '${siteTranslate(context, bookmarked ? '已收藏' : '收藏')} ${mapOf(_extra['bookmark'])['count'] ?? a['bookmark_count'] ?? 0}',
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _copying
                        ? null
                        : () => _copyLink(
                            '/articles/${Uri.encodeComponent(articleId)}',
                            '文章链接已复制',
                          ),
                    icon: const Icon(CupertinoIcons.link),
                    label: const SiteText('复制链接'),
                  ),
                ],
              ),
              if (textOf(a, 'cover_image').isNotEmpty) ...[
                const SizedBox(height: 20),
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: nativeSiteImage(
                    c.settings.siteUrl,
                    textOf(a, 'cover_image'),
                    width: double.infinity,
                    height: 300,
                  ),
                ),
              ],
              const Divider(height: 36),
              ArticleBody(
                content: textOf(a, 'content'),
                format: textOf(a, 'content_format', 'html'),
                site: c.settings.siteUrl,
                onNavigate: _go,
                initialAnchor: Uri.parse(widget.path).fragment,
                headers: {if (c.site.cookie != null) 'Cookie': c.site.cookie!},
              ),
            ],
          ),
        ),
        _heading('评论', '写下阅读后的想法'),
        _postComposer(),
        const SizedBox(height: 18),
        for (final m in messageThreads(rowsOf(_extra['comments']))) _message(m),
      ],
    );
  }

  Future<void> _copyInvite() async {
    final invite = textOf(
      mapOf(mapOf(_payload['data'])['referral']),
      'inviteCode',
    );
    if (invite.isEmpty) return;
    await _copyLink(
      '/register?invite=${Uri.encodeQueryComponent(invite)}&redirect=%2Fgrowth',
      '邀请链接已复制',
      reloadGrowth: true,
    );
  }

  Future<void> _captureGrowthInvite() async {
    final origin = endpointUri(c.settings.siteUrl).origin;
    final code = (Uri.parse(pagePath).queryParameters['invite'] ?? '')
        .trim()
        .toUpperCase();
    if (!RegExp(r'^[A-F0-9]{10}$').hasMatch(code)) return;
    final source = '$origin:$code';
    if (_growthInviteSource == source) return;
    await c.storage.saveDraft('pending-referral:$origin', code);
    _growthInviteSource = source;
  }

  Future<Map<String, dynamic>?> _claimGrowthInvite() async {
    if (c.loading || c.account == null || c.sessionExpired) return null;
    final owner = repo.scope;
    final key = 'pending-referral:${endpointUri(c.settings.siteUrl).origin}';
    final code = await c.storage.draft(key);
    if (!mounted ||
        owner != repo.scope ||
        c.sessionExpired ||
        !RegExp(r'^[A-F0-9]{10}$').hasMatch(code)) {
      return null;
    }
    try {
      final result = await repo.write('POST', '/api/growth/referrals/claim', {
        'code': code,
      });
      if (!mounted || owner != repo.scope || c.sessionExpired) return null;
      if (await c.storage.draft(key) == code &&
          mounted &&
          owner == repo.scope) {
        await c.storage.saveDraft(key, '');
      }
      final state = mapOf(mapOf(result['data'])['state']);
      return state.isEmpty ? null : state;
    } on ApiFailure catch (e) {
      if (mounted &&
          owner == repo.scope &&
          e.status != null &&
          e.status! >= 400 &&
          e.status! < 500 &&
          await c.storage.draft(key) == code) {
        await c.storage.saveDraft(key, '');
      }
      rethrow;
    }
  }

  Future<void> _checkGrowthIn() async {
    if (_working || _loading) return;
    final result = await _write('POST', '/api/growth/check-in');
    if (result == null || !mounted) return;
    final award = mapOf(mapOf(result['data'])['award']);
    _toast(
      award['awarded'] == true
          ? '+${award['xp'] ?? 0} 经验${(award['bonusXp'] as num? ?? 0) > 0 ? '，连续七日 +${award['bonusXp']}' : ''}'
          : '签到成功',
    );
    await _load();
  }

  Future<void> _shareInvite() async {
    if (_copying || _working) return;
    final invite = textOf(
      mapOf(mapOf(_payload['data'])['referral']),
      'inviteCode',
    );
    if (invite.isEmpty) return;
    final url = endpointUri(c.settings.siteUrl)
        .resolve(
          '/register?invite=${Uri.encodeQueryComponent(invite)}&redirect=%2Fgrowth',
        )
        .toString();
    final owner = repo.scope;
    setState(() => _copying = true);
    try {
      final box = context.findRenderObject() as RenderBox?;
      ShareResultStatus status;
      try {
        status = (await SharePlus.instance.share(
          ShareParams(
            title: siteTranslate(context, '邀请同行者'),
            text:
                '${siteTranslate(context, '好友首次和八千代完成一轮聊天后，双方获得成长经验。')}\n$url',
            sharePositionOrigin: box == null
                ? null
                : box.localToGlobal(Offset.zero) & box.size,
          ),
        )).status;
      } catch (_) {
        status = ShareResultStatus.unavailable;
      }
      if (!mounted ||
          owner != repo.scope ||
          status == ShareResultStatus.dismissed) {
        return;
      }
      var recorded = false;
      if (status == ShareResultStatus.unavailable) {
        final copied = await _shares.copyLink(
          url,
          onCopied: () => _toast('邀请链接已复制'),
        );
        recorded = copied.growthRecorded;
      } else if (c.account != null && !c.sessionExpired) {
        try {
          await repo.write('POST', '/api/growth/actions/share', {
            'platform': 'native',
          });
          recorded = true;
        } catch (_) {
          /* A share succeeds independently of the optional XP side effect. */
        }
      }
      if (mounted && owner == repo.scope && recorded) await _load();
    } catch (_) {
      if (mounted && owner == repo.scope) _toast('分享失败，请重试');
    } finally {
      if (mounted) setState(() => _copying = false);
    }
  }

  Future<void> _copyLink(
    String path,
    String message, {
    bool reloadGrowth = false,
    bool recordGrowth = true,
  }) async {
    if (_copying) return;
    final owner = repo.scope;
    setState(() => _copying = true);
    try {
      final result = await _shares.copyLink(
        endpointUri(c.settings.siteUrl).resolve(path).toString(),
        recordGrowth: recordGrowth,
        onCopied: () {
          if (mounted && owner == repo.scope) _toast(message);
        },
      );
      if (!mounted || owner != repo.scope) return;
      if (reloadGrowth && result.growthRecorded) await _load();
    } catch (_) {
      if (mounted && owner == repo.scope) _toast('复制失败，请重试');
    } finally {
      if (mounted) setState(() => _copying = false);
    }
  }

  Widget _growth() {
    String copy(String key) => siteTr(context, 'growth.$key');
    final state = mapOf(_payload['data']),
        level = mapOf(mapOf(_payload['data'])['level']);
    final streak = mapOf(state['streak']), today = mapOf(state['today']);
    final tasks = rowsOf(today['tasks']),
        articles = mapOf(state['articles']),
        referral = mapOf(state['referral']);
    final checked = tasks.any(
      (t) => t['key'] == 'checkin' && t['completed'] == true,
    );
    Widget metric(String value, String label) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w600),
        ),
        SiteText(label),
      ],
    );
    final progress = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Lv.${level['level'] ?? 1}',
          style: TextStyle(
            color: RoomStyle(context).accent,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 4),
        SiteText(
          copy(
            'levels.${((level['level'] as num? ?? 1).toInt() - 1).clamp(0, 8)}',
          ),
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 14),
        LinearProgressIndicator(
          value: ((level['progressPercent'] as num? ?? 0) / 100).clamp(0, 1),
          minHeight: 6,
          borderRadius: BorderRadius.circular(5),
        ),
        const SizedBox(height: 10),
        Text(
          level['nextLevel'] == null
              ? '${level['totalXp'] ?? 0} ${copy('xp')}'
              : '${level['progressXp'] ?? 0} / ${level['requiredXp'] ?? 0} ${copy('xp')}',
        ),
      ],
    );
    final streaks = Wrap(
      spacing: 22,
      runSpacing: 12,
      children: [
        metric(
          '${streak['current'] ?? 0}',
          '${copy('streak')} / ${copy('days')}',
        ),
        metric(
          '${streak['longest'] ?? 0}',
          '${copy('best')} / ${copy('days')}',
        ),
      ],
    );
    final checkin = FilledButton.icon(
      key: const Key('growth-check-in'),
      onPressed: checked || _working ? null : _checkGrowthIn,
      icon: Icon(checked ? Icons.check : Icons.calendar_today_outlined),
      label: SiteText(checked ? copy('checked') : copy('checkin')),
    );
    final invite = NativeSiteSection(
      title: '邀请同行者',
      subtitle: '好友首次和八千代完成一轮聊天后，双方获得成长经验。',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${referral['inviteCode'] ?? ''}   +60 / +30',
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              FilledButton(
                key: const Key('growth-share-invite'),
                onPressed: _working || _copying ? null : _shareInvite,
                child: const SiteText('直接分享'),
              ),
              OutlinedButton(
                onPressed: _working || _copying ? null : _copyInvite,
                child: const SiteText('复制邀请链接'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            '${copy('pending')} ${referral['pendingCount'] ?? 0} · ${copy('qualified')} ${referral['qualifiedCount'] ?? 0} · ${copy('rewarded')} ${referral['rewardedCount'] ?? 0}',
          ),
        ],
      ),
    );
    final history = NativeSiteSection(
      title: '最近记录',
      child: Column(
        children: [
          if (rowsOf(state['recentEvents']).isEmpty)
            const SiteText('第一条共同记录，就从今天开始。'),
          for (final event in rowsOf(state['recentEvents']))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  const Icon(Icons.history, size: 18),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          siteTr(
                            context,
                            'growth.events.${event['key']}',
                            fallback: textOf(event, 'label'),
                          ),
                        ),
                        Text(
                          textOf(
                            event,
                            'date',
                            dateText(event['createdAt'] ?? event['created_at']),
                          ),
                          style: TextStyle(
                            color: RoomStyle(context).muted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text('+${event['xp']}'),
                ],
              ),
            ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SitePageHero(
          title: copy('title'),
          kicker: 'MOON BOND',
          subtitle: copy('subtitle'),
        ),
        SiteCard(
          child: LayoutBuilder(
            builder: (context, box) {
              final wide =
                  box.maxWidth >=
                  780 * (MediaQuery.textScalerOf(context).scale(14) / 14);
              return wide
                  ? Row(
                      children: [
                        Icon(
                          Icons.workspace_premium_outlined,
                          color: RoomStyle(context).accent,
                          size: 42,
                        ),
                        const SizedBox(width: 22),
                        Expanded(child: progress),
                        const SizedBox(width: 30),
                        streaks,
                        const SizedBox(width: 24),
                        checkin,
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        progress,
                        const SizedBox(height: 18),
                        streaks,
                        const SizedBox(height: 16),
                        Align(alignment: Alignment.centerLeft, child: checkin),
                      ],
                    );
            },
          ),
        ),
        const SizedBox(height: 24),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const SiteText(
              '今日约定',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600),
            ),
            Text(
              '${today['completed'] ?? 0} / ${today['total'] ?? tasks.length}',
            ),
          ],
        ),
        const SizedBox(height: 16),
        SiteResponsiveGrid(
          children: [
            for (final task in tasks)
              SiteCard(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          task['completed'] == true
                              ? CupertinoIcons.checkmark_circle_fill
                              : CupertinoIcons.circle,
                          color: RoomStyle(context).accent,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SiteText(
                                siteTr(
                                  context,
                                  'growth.tasks.${task['key']}',
                                  fallback: textOf(task, 'label'),
                                ),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text('+${task['xp'] ?? 0} ${copy('xp')}'),
                            ],
                          ),
                        ),
                      ],
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: task['completed'] == true
                          ? const SiteText('已完成')
                          : TextButton(
                              key: Key('growth-task-${task['key']}'),
                              onPressed: _working || _copying
                                  ? null
                                  : () {
                                      if (task['key'] == 'checkin') {
                                        _checkGrowthIn();
                                      } else if (task['key'] == 'daily_share') {
                                        _shareInvite();
                                      } else {
                                        _go(textOf(task, 'path'));
                                      }
                                    },
                              child: const SiteText('去完成'),
                            ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 24),
        NativeSiteSection(
          title: '让创作持续获得回应',
          subtitle: '每位读者有效阅读 +1、首次点赞 +2、首次收藏 +5。阅读需前台停留 12 秒，按账号与设备去重；自己的阅读与互动、取消后再次点赞或收藏不重复获得经验。',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${copy('article.total')} +${articles['totalXp'] ?? 0} ${copy('xp')}',
                style: TextStyle(color: RoomStyle(context).accent),
              ),
              const SizedBox(height: 14),
              SiteResponsiveGrid(
                minWidth: 200,
                children: [
                  for (final reward in [
                    ('有效阅读', 'viewXp', 1, Icons.visibility_outlined),
                    ('收到点赞', 'likeXp', 2, Icons.favorite_border),
                    ('收到收藏', 'bookmarkXp', 5, Icons.bookmark_border),
                  ])
                    Row(
                      children: [
                        Icon(reward.$4, size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${siteTranslate(context, reward.$1)} +${reward.$3}',
                              ),
                              Text('${articles[reward.$2] ?? 0} ${copy('xp')}'),
                            ],
                          ),
                        ),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                '${copy('article.history')} +${articles['historyXp'] ?? 0} ${copy('xp')}',
              ),
            ],
          ),
        ),
        SiteResponsiveGrid(
          minWidth: 450,
          maxColumns: 2,
          children: [invite, history],
        ),
        NativeSiteSection(
          title: '成长路径',
          child: SiteResponsiveGrid(
            minWidth: 130,
            maxColumns: 9,
            spacing: 12,
            children: [
              for (final item in rowsOf(state['levels']))
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Lv.${item['level']}',
                      style: TextStyle(
                        color: item['reached'] == true
                            ? RoomStyle(context).accent
                            : RoomStyle(context).muted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SiteText(
                      copy(
                        'levels.${((item['level'] as num? ?? 1).toInt() - 1).clamp(0, 8)}',
                      ),
                    ),
                    Text('${item['minXp']} ${copy('xp')}'),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _memoryEditor([Map? memory]) async {
    var initial = '';
    if (memory != null) {
      try {
        final doc = await repo.read(
          '/api/room/memory/${memory['id']}',
          private: true,
        );
        initial = textOf(mapOf(doc.data), 'content');
      } catch (e) {
        _toast('$e');
        return;
      }
    }
    if (!mounted) return;
    await _editText(
      heading: memory == null ? '添加记忆' : '编辑记忆',
      initial: initial,
      draftId: 'memory:${memory?['id'] ?? 'new'}',
      save: (text) async =>
          await _write(
            memory == null ? 'POST' : 'PUT',
            '/api/room/memory${memory == null ? '' : '/${memory['id']}'}',
            {
              'content': text,
              'summary': text.substring(0, text.length.clamp(0, 120)),
              'type': memory?['type'] ?? 'fact',
              'captureChat': false,
            },
          ) !=
          null,
    );
  }

  Widget _conversations() {
    final data = _payload['data'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading('会话与记忆', '与你在网站上的私人居所保持同步。'),
        Wrap(
          children: [
            for (final tab in ['会话', '记忆', '日记'])
              _pill(tab, _tab == tab, () {
                setState(() {
                  _tab = tab;
                  _diaryCursors
                    ..clear()
                    ..add('');
                  _page = 1;
                  _payload = {};
                });
                _load();
              }),
          ],
        ),
        if (_tab == '会话') ...[
          SiteCard(
            child: Row(
              children: [
                Expanded(
                  child: Text('${c.pendingCount} 轮等待同步 · ${c.syncStatus}'),
                ),
                TextButton(
                  onPressed: () async {
                    await c.sync();
                    await _load();
                  },
                  child: const SiteText('立即同步'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          for (final m in rowsOf(data))
            SiteCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    m['role'] == 'user'
                        ? c.account?.displayName ?? '你'
                        : '月见八千代',
                    style: TextStyle(color: RoomStyle(context).accent),
                  ),
                  const SizedBox(height: 10),
                  SelectableText(
                    textOf(m, 'content'),
                    style: const TextStyle(height: 1.7),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    dateText(m['createdAt']),
                    style: const TextStyle(fontSize: 11),
                  ),
                ],
              ),
            ),
          if (rowsOf(data).isEmpty) _empty('还没有会话，去房间和八千代聊聊吧。'),
        ] else if (_tab == '记忆') ...[
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _searchBox('检索记忆…'),
              FilledButton.icon(
                onPressed: _memoryEditor,
                icon: const Icon(CupertinoIcons.add),
                label: const SiteText('添加记忆'),
              ),
            ],
          ),
          const SizedBox(height: 20),
          for (final m in rowsOf(mapOf(data)['items']))
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: SiteCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      textOf(m, 'summary'),
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SelectableText(
                      textOf(m, 'content'),
                      style: const TextStyle(height: 1.7),
                    ),
                    Wrap(
                      children: [
                        TextButton(
                          onPressed: () => _memoryEditor(m),
                          child: const SiteText('编辑'),
                        ),
                        TextButton(
                          onPressed: () async {
                            if (await _confirm('删除这条记忆会同步到网站，无法撤销。')) {
                              if (await _write(
                                    'DELETE',
                                    '/api/room/memory/${m['id']}',
                                  ) !=
                                  null) {
                                await _load();
                              }
                            }
                          },
                          child: const SiteText('删除'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          _pager(
            (((mapOf(data)['total'] as num? ?? 0) / 30).ceil()).clamp(1, 99999),
          ),
        ] else ...[
          for (final row in rowsOf(
            mapOf(data)['entries'],
          ).where((e) => e['deleted'] != true))
            SiteCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    textOf(mapOf(row['entry']), 'title', '八千代的日记'),
                    style: const TextStyle(fontSize: 22),
                  ),
                  const SizedBox(height: 14),
                  ArticleBody(
                    content: textOf(
                      mapOf(row['entry']),
                      'content',
                      textOf(mapOf(row['entry']), 'text'),
                    ),
                    format: 'markdown',
                    site: c.settings.siteUrl,
                    onNavigate: _go,
                  ),
                ],
              ),
            ),
          Wrap(
            spacing: 12,
            children: [
              if (_diaryCursors.length > 1)
                TextButton(
                  onPressed: () {
                    _diaryCursors.removeLast();
                    _load();
                  },
                  child: const SiteText('上一页'),
                ),
              if (mapOf(data)['nextCursor'] != null &&
                  '${mapOf(data)['nextCursor']}'.isNotEmpty)
                TextButton(
                  onPressed: () {
                    _diaryCursors.add('${mapOf(data)['nextCursor']}');
                    _load();
                  },
                  child: const SiteText('下一页'),
                ),
            ],
          ),
          if (rowsOf(mapOf(data)['entries']).isEmpty) _empty('云端还没有日记。'),
        ],
      ],
    );
  }

  Widget _profile() {
    final profile = mapOf(_payload['data']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading('个人中心', '你的资料、收藏与创作', kicker: 'USER CENTER'),
        SiteCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SiteAvatar(
                value: textOf(profile, 'avatar'),
                name: userDisplayName(profile),
                site: c.settings.siteUrl,
                size: 88,
              ),
              const SizedBox(height: 18),
              Text(
                userDisplayName(
                  profile,
                  fallback: c.account?.displayName ?? '',
                ),
                style: const TextStyle(fontSize: 28),
              ),
              const SizedBox(height: 8),
              Text(textOf(profile, 'email')),
              const SizedBox(height: 16),
              Text(
                textOf(profile, 'bio', '写一句话介绍自己吧。'),
                style: const TextStyle(height: 1.7),
              ),
              const SizedBox(height: 20),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  OutlinedButton(
                    onPressed: () => _editText(
                      heading: '编辑个人简介',
                      initial: textOf(profile, 'bio'),
                      draftId: 'profile-bio',
                      maxLength: 500,
                      save: (text) async =>
                          await _write('PUT', '/api/user/profile', {
                            'bio': text,
                          }) !=
                          null,
                    ),
                    child: const SiteText('编辑资料'),
                  ),
                  OutlinedButton(
                    onPressed: () => showRoomSettings(context, c),
                    child: const SiteText('模型与语音设置'),
                  ),
                  OutlinedButton(
                    onPressed: () =>
                        Navigator.pushNamed(context, '/notifications'),
                    child: const SiteText('通知'),
                  ),
                  TextButton(
                    onPressed: () async {
                      if (await _confirm('退出当前账号？未同步内容仍保留在本机原账号下。')) {
                        await c.logout();
                        if (mounted) _go('/stage');
                      }
                    },
                    child: const SiteText('退出登录'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        Wrap(
          children: [
            for (final tab in ['个人资料', '我的文章', '我的留言', '我的收藏'])
              _pill(
                tab,
                tab == _profileTab,
                () => setState(() => _profileTab = tab),
              ),
          ],
        ),
        const SizedBox(height: 20),
        if (_profileTab == '个人资料')
          SiteCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SiteText(
                  '个人资料',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 20),
                Text('用户名  ${textOf(profile, 'username')}'),
                const SizedBox(height: 16),
                Text('邮箱  ${textOf(profile, 'email', '未绑定邮箱')}'),
                const SizedBox(height: 16),
                Text('加入时间  ${dateText(profile['created_at'])}'),
                const SizedBox(height: 16),
                Text(textOf(profile, 'bio', '写一句话介绍自己吧。')),
              ],
            ),
          ),
        if (_profileTab == '我的收藏') ...[
          for (final a in rowsOf(
            _extra['bookmarks'] is List
                ? _extra['bookmarks']
                : mapOf(_extra['bookmarks'])['items'],
          ))
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _articleCard(a),
            ),
          if (rowsOf(_extra['bookmarks']).isEmpty) _empty('还没有收藏的文章。'),
        ],
        if (_profileTab == '我的文章') ...[
          for (final a in rowsOf(_extra['articles']))
            SiteCard(
              child: ListTile(
                title: Text(textOf(a, 'title')),
                subtitle: Text(textOf(a, 'status')),
                onTap: a['status'] == 'published'
                    ? () => Navigator.pushNamed(context, '/articles/${a['id']}')
                    : null,
              ),
            ),
          if (rowsOf(_extra['articles']).isEmpty) _empty('还没有发布文章。'),
        ],
        if (_profileTab == '我的留言') ...[
          for (final m in rowsOf(
            _extra['messages'] is List
                ? _extra['messages']
                : mapOf(_extra['messages'])['items'],
          ))
            _message(m),
          if (rowsOf(_extra['messages']).isEmpty) _empty('还没有留言。'),
        ],
      ],
    );
  }

  String _notificationPath(int page) =>
      '/api/user/notifications?limit=12&page=$page';

  List<SiteNotification> _notificationItems(Map<String, dynamic> payload) {
    final data = payload['data'];
    return rowsOf(data is List ? data : mapOf(data)['items'])
        .map((item) => SiteNotification(Map<String, dynamic>.from(item)))
        .toList();
  }

  Future<bool> _markNotificationRead(SiteNotification item) async {
    if (!item.unread) return true;
    if (_working || _notificationBusy || item.id.isEmpty) return false;
    final owner = repo.scope;
    setState(() => _notificationBusy = true);
    try {
      final result = await _write(
        'POST',
        '/api/user/notifications/${Uri.encodeComponent(item.id)}/read',
      );
      if (result == null || !mounted || owner != repo.scope) return false;
      await _applyNotificationRead(result, owner: owner, item: item);
      return mounted && owner == repo.scope;
    } finally {
      if (mounted && owner == repo.scope) {
        setState(() => _notificationBusy = false);
      }
    }
  }

  Future<void> _openNotification(SiteNotification item) async {
    final owner = repo.scope;
    if (await _markNotificationRead(item) &&
        mounted &&
        owner == repo.scope &&
        ModalRoute.of(context)?.isCurrent == true &&
        item.link.isNotEmpty) {
      _go(item.link);
    }
  }

  Future<void> _markAllNotificationsRead() async {
    if (_working || _notificationBusy) return;
    final owner = repo.scope;
    setState(() => _notificationBusy = true);
    try {
      final result = await _write('POST', '/api/user/notifications/read-all');
      if (result == null || !mounted || owner != repo.scope) return;
      await _applyNotificationRead(result, owner: owner);
    } finally {
      if (mounted && owner == repo.scope) {
        setState(() => _notificationBusy = false);
      }
    }
  }

  Future<void> _applyNotificationRead(
    Map<String, dynamic> result, {
    required String owner,
    SiteNotification? item,
  }) async {
    final items = _notificationItems(_payload);
    final all = item == null;
    final unread = all
        ? notificationUnreadCount(mapOf(result['data'])['count'] ?? 0, [])
        : notificationUnreadCount(
            result['unread'] ??
                (notificationUnreadCount(_payload['unread'], items) - 1),
            [],
          );
    publishSiteUnread(context, unread);
    Map<String, dynamic> update(Map<String, dynamic> payload) => {
      ...payload,
      'unread': unread,
      'data': [
        for (final row in _notificationItems(payload))
          if (all || row.id == item.id)
            row.read(response: all ? null : mapOf(result['data']))
          else
            row.data,
      ],
    };
    // Ignore a GET started before the mutation; it can contain the old state.
    _request++;
    setState(() {
      _payload = update(_payload);
      _loading = false;
    });
    final snapshot = Map<String, dynamic>.from(_payload), page = _page;
    final totalPages =
        (mapOf(snapshot['pagination'])['totalPages'] as num? ?? 1).toInt();
    try {
      await c.storage.saveDraft(
        'site-cache:$owner:${_notificationPath(page)}',
        jsonEncode(snapshot),
      );
      // Keep already visited pages consistent if a later refresh is offline.
      for (var otherPage = 1; otherPage <= totalPages; otherPage++) {
        if (owner != repo.scope) return;
        if (otherPage == page) continue;
        final path = _notificationPath(otherPage);
        final saved = await repo.cached(path, private: true);
        if (saved == null || owner != repo.scope) continue;
        await c.storage.saveDraft(
          'site-cache:$owner:$path',
          jsonEncode(update(saved.payload)),
        );
      }
    } catch (_) {
      if (mounted && owner == repo.scope) {
        setState(() => _notice = '已读状态已同步，本机缓存暂未保存');
      }
    }
  }

  Widget _notifications() {
    final rows = _notificationItems(_payload);
    final unread = notificationUnreadCount(_payload['unread'], rows);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SitePageHero(
          title: '站内信',
          kicker: 'INBOX',
          subtitle: '这里会收纳你收到的回复、点赞和互动提醒。',
          actions: Wrap(
            spacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('未读 $unread', key: const ValueKey('notification-count')),
              OutlinedButton(
                onPressed: unread > 0 && !_working && !_notificationBusy
                    ? _markAllNotificationsRead
                    : null,
                child: const SiteText('全部已读'),
              ),
              TextButton(
                onPressed: _loading || _working || _notificationBusy
                    ? null
                    : _load,
                child: const SiteText('刷新'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        for (final item in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: SiteCard(
              child: InkWell(
                key: ValueKey('notification-${item.id}'),
                onTap: _working || _notificationBusy
                    ? null
                    : () => _openNotification(item),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.title,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (item.unread)
                          Semantics(
                            label: '未读',
                            child: Icon(
                              CupertinoIcons.circle_fill,
                              key: ValueKey('notification-unread-${item.id}'),
                              size: 8,
                              color: RoomStyle(context).accent,
                            ),
                          ),
                      ],
                    ),
                    if (item.data['created_at'] != null)
                      Text(
                        dateText(item.data['created_at']),
                        style: TextStyle(color: RoomStyle(context).muted),
                      ),
                    const SizedBox(height: 8),
                    Text(item.content),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (item.link.isNotEmpty)
                          TextButton(
                            onPressed: _working || _notificationBusy
                                ? null
                                : () => _openNotification(item),
                            child: const SiteText('查看'),
                          ),
                        if (item.unread)
                          TextButton(
                            key: ValueKey('notification-mark-${item.id}'),
                            onPressed: _working || _notificationBusy
                                ? null
                                : () => _markNotificationRead(item),
                            child: const SiteText('标为已读'),
                          )
                        else
                          const SiteText('已读'),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        _pager(
          (mapOf(_payload['pagination'])['totalPages'] as num? ?? 1).toInt(),
        ),
        if (rows.isEmpty) _empty('暂时没有通知。'),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => NativeSiteShell(
    controller: c,
    title: title,
    onGo: _go,
    onTheme: widget.onTheme,
    onRefresh: () {
      if (route == '/stage') _page = _stageStart;
      return _load();
    },
    scrollController: _scroll,
    maxWidth: article
        ? 940
        : route == '/stage'
        ? 1056
        : route == '/plaza'
        ? 1176
        : 1216,
    footer: SiteBeianFooter(path: widget.path),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (c.sessionExpired)
          MaterialBanner(
            content: const SiteText('登录已过期，草稿和缓存仍在。重新登录后继续同步。'),
            actions: [
              TextButton(onPressed: _login, child: const SiteText('重新登录')),
            ],
          ),
        if (_notice.isNotEmpty)
          Row(
            children: [
              Expanded(child: Text(_notice)),
              TextButton(
                onPressed: _loading ? null : _load,
                child: const SiteText('重试'),
              ),
            ],
          ),
        if (_loading) const LinearProgressIndicator(minHeight: 2),
        if (_error.isNotEmpty)
          SiteCard(
            child: Column(
              children: [
                Text(_error),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  children: [
                    FilledButton(
                      onPressed: () => _load(append: _stageMoreFailed),
                      child: const SiteText('重试'),
                    ),
                    if (privatePage || c.sessionExpired)
                      OutlinedButton(
                        onPressed: _login,
                        child: const SiteText('登录'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        if (_payload.isNotEmpty)
          article
              ? _article()
              : switch (route) {
                  '/plaza' => _plaza(),
                  '/growth' => _growth(),
                  '/user' => _profile(),
                  '/conversations' => _conversations(),
                  '/notifications' => _notifications(),
                  _ => _articles(),
                },
      ],
    ),
  );
}

class _PlazaSection {
  const _PlazaSection({
    required this.title,
    required this.icon,
    required this.expanded,
    required this.id,
    required this.children,
  });
  final String title, id;
  final IconData icon;
  final bool expanded;
  final List<Widget> children;
}
