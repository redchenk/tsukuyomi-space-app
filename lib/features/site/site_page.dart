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
import '../../core/article_categories.dart';
import '../room/room_controller.dart';
import '../room/room_style.dart';
import '../settings/settings_dialog.dart';
import 'login_dialog.dart';
import 'site_message_anchor.dart';
import 'site_notification.dart';
import 'account_frame.dart';
import 'site_chrome.dart';
import 'site_share_actions.dart';
import 'site_social_share.dart';
import 'site_widgets.dart';
import 'native_site_shell.dart';
import 'site_navigation.dart';
import 'native_gallery_details.dart';
import 'plaza_copy.dart';
import 'edition_widgets.dart';
import 'edition_actions.dart';
import 'edition_content.dart';
import 'edition_journal.dart';
import 'stage_discovery.dart';
import 'native_rich_text.dart';
import 'native_article_document.dart';
import 'edition_reader.dart';
import 'reader_photo.dart';
import 'site_icon.dart';
import '../../core/site_theme.dart';
import 'plaza_publication.dart';
import 'plaza_feed.dart';
import 'edition_topics.dart';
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
  late final _categoryWatch = ArticleCategoryWatch((items) {
    if (!mounted || route != '/stage') return;
    setState(() => _extra['categories'] = items);
    if (_category.isNotEmpty &&
        !items.any((item) => item['name'] == _category)) {
      _filterFeed(category: '');
    }
  });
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
  String _inboxScope = 'all';
  bool get _filteredInbox => route == '/notifications' && _inboxScope != 'all';
  bool _notificationBusy = false, _stageMoreFailed = false;
  late PlazaReactions _reactions;
  final _plazaDraft = PlazaPostDraft();
  final _published = PublishedTopics();
  final _threadLoading = <String>{},
      _threadLoaded = <String>{},
      _expandedTags = <String>{};
  final _threadCursor = <String, String>{}, _threadError = <String, String>{};
  String _tag = '';
  int _topicsRevision = 0;
  bool _composing = false;
  bool get _paged => route == '/plaza' && _payload['paged'] == true;
  bool get _personalWall =>
      route == '/plaza' && const ['mine', 'saved'].contains(_sort);
  bool get _signed => c.account != null && !c.sessionExpired;
  PlazaReactions _newReactions() => PlazaReactions(EditionSession(c), () {
    if (mounted) setState(() {});
  });
  int _stageStart = 1;
  bool _stageOnline = false;
  String tr(String zh, String en, String ja) =>
      switch (SiteLocaleScope.maybeOf(context)?.language) {
        'en' => en,
        'ja' => ja,
        _ => zh,
      };
  int _page = 1, _request = 0, _writeRevision = 0;
  Timer? _debounce, _readingTimer;
  final _visibleReading = Stopwatch();
  final _reader = GlobalKey<NativeRichTextState>();
  final _comments = GlobalKey();
  final _progress = ValueNotifier<double>(0);
  ReadingType _type = readerDefaults;
  bool _commentsIntent = false;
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
    _reactions = _newReactions();
    _scope = repo.scope;
    _pendingAnchor = SiteMessageAnchor.parse(
      route,
      Uri.parse(pagePath).fragment,
    );
    _applyRouteQuery();
    _commentsIntent =
        article && Uri.parse(pagePath).fragment == 'article-comments';
    if (article) _restoreReadingType();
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
      _published.clear();
      _debounce?.cancel();
      _composer.clear();
      _plazaDraft.clear();
      _tag = '';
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
      if (article) _restoreReadingType();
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
    if (route == '/plaza') {
      _sort = plazaFilters.containsKey(query['sort'])
          ? query['sort']!
          : 'latest';
      _category = plazaCategories.containsKey(query['category'])
          ? query['category']!
          : '';
      _tag = query['tag'] ?? '';
      _page = editionInt(query['page'], 1).clamp(1, 99999);
      if (query['compose'] == '1' || (_personalWall && !_signed)) {
        final path = pagePath;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && path == pagePath) {
            if (!_signed) {
              _go(editionLoginPath(path));
            } else {
              _composePlaza();
            }
          }
        });
      }
    }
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
    final key = draftKey;
    final value = await c.storage.draft(key);
    if (mounted &&
        owner == repo.scope &&
        key == draftKey &&
        _composer.text.isEmpty) {
      _composer.text = value;
    }
  }

  void _accountChanged() {
    if (!mounted) return;
    if (_scope != repo.scope || !_reactions.owner.current) {
      _categoryWatch.reset();
      _reactions.close();
      _reactions = _newReactions();
      _plazaDraft.clear();
      _published.clear();
      _debounce?.cancel();
      if (_personalWall) _sort = 'latest';
      _resetReading();
      _scope = repo.scope;
      _request++;
      _writeRevision++;
      _working = false;
      _payload = {};
      _extra = {};
      _notificationBusy = false;
      _inboxScope = 'all';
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
    _categoryWatch.visible =
        route == '/stage' &&
        _routeVisible &&
        (WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed) ==
            AppLifecycleState.resumed;
    _scheduleReading();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _categoryWatch.visible =
        route == '/stage' &&
        _routeVisible &&
        state == AppLifecycleState.resumed;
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
    _published.clear();
    _reactions.close();
    _categoryWatch.dispose();
    _readingTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    c.removeListener(_accountChanged);
    _search.dispose();
    _composer.dispose();
    _progress.dispose();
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
    _commentsIntent = article && fragment == 'article-comments';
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
    if (_commentsIntent && article && _anchorDataReady) {
      _commentsIntent = false;
      final revision = _anchorRevision;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && revision == _anchorRevision) _jumpToComments();
      });
      return;
    }
    final anchor = _pendingAnchor;
    if (anchor == null || !_anchorDataReady || !mounted) return;
    final rows = route == '/plaza'
        ? _plazaRows()
        : messageThreads(rowsOf(_extra['comments']));
    final location = findSiteMessageAnchor(rows, anchor.id);
    // Consume the request once, including missing/deleted targets. A later
    // rebuild or a manual page change must not pull the reader back.
    _pendingAnchor = null;
    if (location == null) {
      if (_paged &&
          _payload['anchor_id'] != anchor.id &&
          !_loading &&
          _anchorRequest != anchor.id) {
        _pendingAnchor = anchor;
        _load();
      }
      return;
    }
    setState(() {
      if (route == '/plaza' && !_paged) _page = location.page;
      if (location.reply) _expandedReplies.add(location.rootId);
    });
    if (location.reply && _paged) unawaited(_thread(location.rootId));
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
          alignment: article ? .5 : .25,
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

  String? _anchorRequest;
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
    _anchorRequest = _pendingAnchor?.id;
    if (route == '/plaza') {
      _threadLoading.clear();
      _threadLoaded.clear();
      _threadCursor.clear();
      _threadError.clear();
      if (_personalWall && !_signed) {
        setState(() {
          _payload = {};
          _loading = false;
        });
        return;
      }
    }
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
          '/plaza' => plazaPageUrl(
            page: _page,
            category: _category,
            search: _search.text,
            sort: _sort,
            tag: _tag,
            anchor: _anchorRequest,
          ),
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
      if (_payload.isEmpty && !_personalWall && !_filteredInbox) {
        final saved = await repo.cached(path, private: privatePage);
        if (saved != null && mounted && ticket == _request) {
          setState(() {
            _payload = route == '/plaza'
                ? normalizePlazaPage(saved.payload)
                : saved.payload;
            _notice = saved.notice;
          });
        }
      }
      final doc = _personalWall || _filteredInbox
          ? SiteDocument(await EditionSession(c).request('GET', path))
          : await repo.read(path, private: privatePage);
      if (!mounted || ticket != _request) return;
      var payload = route == '/plaza'
          ? normalizePlazaPage(doc.payload)
          : doc.payload;
      if (route == '/growth' && !doc.cached) {
        final claimed = await _claimGrowthInvite();
        if (!mounted || ticket != _request) return;
        if (claimed != null) payload = {...payload, 'data': claimed};
      }
      setState(() {
        if (route == '/stage') {
          _stageOnline = !doc.cached;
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
        if (route == '/plaza') {
          _anchorDataReady = true;
          if (_paged) {
            _page = editionInt(
              mapOf(payload['pagination'])['page'],
              nextPage,
            ).clamp(1, 999999);
          }
        }
        if (route == '/notifications') {
          final page = mapOf(_payload['pagination'])['page'];
          if (page is num) _page = page.toInt().clamp(1, 0x7fffffff);
        }
        _notice = doc.notice;
        _loading = false;
      });
      if (route == '/notifications' && !doc.cached) {
        final first = _notificationItems(_payload).firstOrNull;
        if (!_filteredInbox &&
            _page == 1 &&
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
      if (route == '/plaza') {
        unawaited(_reactions.hydrate(rowsOf(_payload['data'])));
        _revealPendingAnchor();
      }
      if (article && !doc.cached && _readingToken.isEmpty) {
        final api = repo.api;
        if (api is SiteClient && api.translatesContent(c.settings.siteUrl)) {
          unawaited(_fetchReaderReceipt(ticket));
        } else {
          _beginReading(doc.payload);
        }
      }
      final extras = <String, String>{
        if (article && _signed) 'likedMessages': '/api/messages/liked',
        if (article) 'comments': '/api/articles/$articleId/messages',
        if (article && c.account != null) ...{
          'bookmark': '/api/user/bookmarks/$articleId/status',
          'like': '/api/user/article-likes/$articleId/status',
        },
        if (route == '/plaza') ...{
          'stats': '/api/stats',
          'topics': '/api/messages/topics?limit=8',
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
            final personal =
                route == '/user' ||
                const {'likedMessages', 'like', 'bookmark'}.contains(entry.key);
            final data = personal
                ? SiteDocument(
                    await EditionSession(c).request('GET', entry.value),
                  )
                : await repo.read(entry.value);
            if (mounted && ticket == _request) {
              setState(() {
                _extra[entry.key] = entry.key == 'categories'
                    ? _categoryWatch.seed(repo.api, repo.site(), data.payload)
                    : data.data;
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
        {
          'token': _readingToken,
          if (StageDiscovery.attribution(c, articleId) case final String token)
            'discoveryToken': token,
        },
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
      setState(() {
        _page = 1;
        _tag = '';
      });
      if (!_paged) return;
    }
    _debounce = Timer(
      Duration(
        milliseconds: const ['/stage', '/plaza'].contains(route) ? 250 : 450,
      ),
      () {
        _page = 1;
        _load();
      },
    );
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
                  if (route == '/plaza' && !_paged) {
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
                        if (route != '/plaza' || _paged) _load();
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
                  if (route == '/plaza' && !_paged) {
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

  void _stageGo(String path) {
    final target = Uri.parse(path);
    if (target.path.startsWith('/articles/')) {
      _go(
        target
            .replace(
              queryParameters: {
                ...target.queryParameters,
                'from': _stageReturnPath,
              },
            )
            .toString(),
      );
    } else {
      _go(path);
    }
  }

  void _filterFeed({String? category, String? sort, bool reset = false}) {
    _debounce?.cancel();
    if (reset) {
      _category = '';
      _search.clear();
    }
    if (category != null) _category = category;
    if (sort != null) _sort = sort;
    _page = 1;
    _load();
  }

  Widget _articles() {
    final rows = rowsOf(_payload['data']);
    final pagination = mapOf(_payload['pagination']);
    final pages = editionInt(pagination['totalPages'], 1).clamp(1, 99999);
    final total = editionInt(pagination['total'], rows.length);
    final categories = rowsOf(_extra['categories']);
    final filtered = _category.isNotEmpty || _search.text.trim().isNotEmpty;
    final p = SitePalette.of(context);
    final summary = [
      if (_category.isNotEmpty) _category,
      if (_search.text.trim().isNotEmpty) '“${_search.text.trim()}”',
    ];
    return EditionFeed(
      controller: c,
      onGo: _stageGo,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EditionHeading(
            '主舞台',
            'Main Stage',
            actions: FilledButton.icon(
              key: const Key('stage-new-article'),
              onPressed: () => _go('/editor'),
              icon: const SiteIcon('penLine', size: 16),
              label: const SiteText('写文章'),
            ),
          ),
          EditionToolbar(
            categories: {
              '': '全部',
              for (final item in categories)
                if (textOf(item, 'name').isNotEmpty)
                  textOf(item, 'name'): textOf(item, 'name'),
            },
            orders: const {
              'latest': '最新发布',
              'featured': '编辑精选',
              'daily': '每日推荐',
            },
            category: _category,
            order: _sort,
            onCategory: (v) => _filterFeed(category: v),
            onOrder: (v) => _filterFeed(sort: v),
            search: _search,
            hint: '搜索文章',
            onSearch: _searchChanged,
            onSubmit: _filterFeed,
          ),
          if (filtered)
            Padding(
              padding: const EdgeInsets.only(top: 9),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 10,
                children: [
                  Text(
                    summary.join(' · '),
                    style: TextStyle(fontSize: 13, color: p.muted),
                  ),
                  TextButton.icon(
                    onPressed: () => _filterFeed(reset: true),
                    icon: const SiteIcon('x', size: 15),
                    label: const SiteText('清除筛选'),
                  ),
                  if (!_loading && rows.isNotEmpty)
                    Text(
                      '$total ${tr("篇文字", "stories", "件")}',
                      style: TextStyle(fontSize: 13, color: p.muted),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 16),
          EditionColumns(
            main: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (rows.isEmpty && !_loading && _error.isEmpty)
                  SiteCard(
                    child: Column(
                      children: [
                        SiteIcon(
                          filtered ? 'search' : 'book',
                          size: 28,
                          color: p.muted,
                        ),
                        const SizedBox(height: 14),
                        SiteText(
                          filtered ? '没有找到匹配的文章' : '暂无文章',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 10),
                        if (filtered || _page > 1) ...[
                          const SiteText('试试其他关键词，或回到全部文章。'),
                          TextButton(
                            onPressed: () => _filterFeed(reset: true),
                            child: const SiteText('浏览全部文章'),
                          ),
                        ] else
                          TextButton(
                            onPressed: () => _go('/editor'),
                            child: const SiteText('写点什么'),
                          ),
                      ],
                    ),
                  ),
                StageDiscovery(
                  controller: c,
                  scroll: _scroll,
                  articles: rows,
                  online: _stageOnline && !_loading && _error.isEmpty,
                  query: {
                    'page': _page,
                    'limit': 6,
                    'category': _category,
                    'search': _search.text.trim(),
                    'sort': _sort,
                    'snapshot': textOf(_payload, 'recommendationSnapshot'),
                  },
                  builder: (a) => EditionStoryRow(
                    a,
                    level: _levels.level(a['author_id']),
                    featured: a['pinned_at'] != null,
                    onCategory: (v) => _filterFeed(category: v),
                  ),
                ),
                if (rows.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 19),
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      runSpacing: 12,
                      spacing: 8,
                      children: [
                        Text(
                          '${tr("已读到这里", "You’re here", "ここまで表示")} · ${rows.length} / $total',
                          style: TextStyle(fontSize: 13, color: p.muted),
                        ),
                        if (_page < pages)
                          OutlinedButton.icon(
                            key: const Key('stage-more'),
                            onPressed: _loading
                                ? null
                                : () => _load(append: true),
                            icon: const SiteIcon('arrowDown', size: 16),
                            iconAlignment: IconAlignment.end,
                            label: const SiteText('再读一些'),
                          )
                        else
                          SiteText(
                            '暂时读到这里，新的故事还在路上。',
                            style: TextStyle(fontSize: 13, color: p.muted),
                          ),
                      ],
                    ),
                  ),
                if (pages > 1) _pager(pages),
              ],
            ),
            sidebar: EditionRanking(stories: rows, onGo: _stageGo),
          ),
        ],
      ),
    );
  }

  Widget _postComposer() => SiteCard(
    child: !_signed
        ? Column(
            children: [
              const SiteText('登录后可以发表评论和回复。'),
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
                  child: SiteText(_working ? '提交中…' : '发布评论'),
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
    if (_paged) return rows;
    rows.sort(newest);
    if (_category.isNotEmpty) {
      rows = rows
          .where((a) => textOf(a, 'category', 'chat') == _category)
          .toList();
    }
    if (_tag.isNotEmpty) {
      rows = rows
          .where(
            (a) =>
                a['ai_tags'] is List && (a['ai_tags'] as List).contains(_tag),
          )
          .toList();
    }
    if (_sort == 'saved') {
      rows = rows.where((a) => _reactions.has(a, save: true)).toList();
    }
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
    if (_sort == 'hot') {
      rows.sort((a, b) {
        final count = ((b['like_count'] as num?) ?? 0).compareTo(
          (a['like_count'] as num?) ?? 0,
        );
        return count == 0 ? newest(a, b) : count;
      });
    }
    if (_sort == 'replied') {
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

  Future<void> _composePlaza() async {
    if (_composing || !mounted) return;
    if (!_signed) {
      _go(editionLoginPath('/plaza?compose=1'));
      return;
    }
    final owner = EditionSession(c), key = draftKey;
    _composing = true;
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => PlazaPublication(
          owner: owner,
          draft: _plazaDraft,
          text: _composer,
          onChanged: (v) {
            if (mounted && owner.current) {
              unawaited(c.storage.saveDraft(key, v));
            }
          },
          onPublished: (result) {
            if (!mounted || !owner.current) return;
            final item = mapOf(result['data']);
            if (mapOf(result['moderation'])['status'] == 'pending' ||
                textOf(item, 'status', 'approved') != 'approved') {
              return;
            }
            _toast(textOf(result, 'message', '留言已提交'));
            _cancelAnchor();
            _page = 1;
            _load();
            final id = textOf(item, 'id');
            _published.follow(c, 'plaza', id, (info) {
              if (!mounted || !owner.current) return;
              setState(() {
                final rows = rowsOf(_payload['data']);
                for (final row in rows) {
                  if (textOf(row, 'id') == id) {
                    row['ai_tags'] = info['tags'];
                    if (textOf(info, 'current').isNotEmpty) {
                      row['category'] = info['current'];
                    }
                  }
                }
                _payload = {..._payload, 'data': rows};
                _topicsRevision++;
              });
            });
          },
        ),
      );
    } finally {
      _composing = false;
    }
  }

  void _changePlaza({
    String? category,
    String? sort,
    String? tag,
    String? topic,
    bool clear = false,
  }) {
    if ((sort == 'mine' || sort == 'saved') && !_signed) {
      _login();
      return;
    }
    _debounce?.cancel();
    _cancelAnchor();
    final shouldLoad =
        _paged || _personalWall || const {'mine', 'saved'}.contains(sort);
    setState(() {
      _expandedReplies.clear();
      _expandedTags.clear();
      _page = 1;
      if (category != null) {
        _category = category;
        _tag = '';
      }
      if (sort != null) _sort = sort;
      if (topic != null) {
        _tag = '';
        _search.text = topic.isEmpty ? '' : '#$topic';
        _sort = 'latest';
      }
      if (tag != null) {
        _tag = tag;
        _category = '';
        _search.clear();
      }
      if (clear) {
        _sort = 'latest';
        _category = _tag = '';
        _search.clear();
      }
    });
    if (shouldLoad) _load();
  }

  void _selectPlazaTopic(String topic) => _changePlaza(topic: topic);

  Future<void> _thread(String root, {bool more = false}) async {
    if (!_paged ||
        (!more && _threadLoaded.contains(root)) ||
        !_threadLoading.add(root)) {
      return;
    }
    final ticket = _request, current = _reactions;
    setState(() => _threadError.remove(root));
    try {
      final query = Uri(
        queryParameters: {
          'view': 'thread',
          'thread_id': root,
          'limit': '20',
          if (more && _threadCursor[root] != null)
            'before_id': _threadCursor[root]!,
        },
      ).query;
      final data = mapOf(await current.owner.get('/api/messages?$query'));
      if (!mounted || ticket != _request || current != _reactions) return;
      if (data['replies'] is! List ||
          (data['root_id'] != null && textOf(data, 'root_id') != root)) {
        throw const ApiFailure('回复暂时无法加载');
      }
      final replies = rowsOf(data['replies']);
      final rows = {
        for (final row in rowsOf(_payload['data'])) textOf(row, 'id'): row,
      };
      for (final item in replies) {
        final id = textOf(item, 'id');
        if (id.isNotEmpty && item['parent_id'] != null) {
          rows[id] = {...?rows[id], ...item};
        }
      }
      setState(() {
        _payload = {..._payload, 'data': rows.values.toList()};
        _threadLoaded.add(root);
        if (data['has_more'] != false && data['next_before_id'] != null) {
          _threadCursor[root] = textOf(data, 'next_before_id');
        } else {
          _threadCursor.remove(root);
        }
      });
      unawaited(current.hydrate(replies));
      await _levels
          .hydrate(replies.map((v) => v['user_id']))
          .catchError((_) {});
    } catch (e) {
      if (mounted && ticket == _request) _threadError[root] = '$e';
    } finally {
      if (mounted && ticket == _request) {
        setState(() => _threadLoading.remove(root));
      }
    }
  }

  void _expandPlaza(String id) {
    setState(() {
      if (!_expandedReplies.add(id)) _expandedReplies.remove(id);
    });
    if (_expandedReplies.contains(id)) _thread(id);
  }

  Future<void> _reactPlaza(Map row, {bool save = false}) async {
    if (!_signed) {
      await _login();
      return;
    }
    final current = _reactions;
    try {
      final result = await current.toggle(row, save: save);
      if (!mounted || current != _reactions || !current.active) return;
      if (result == false && save && _sort == 'saved') await _load();
    } catch (e) {
      if (mounted && current == _reactions) _toast('$e');
    }
  }

  Future<void> _plazaReply(Map m) async {
    if (!_signed) {
      await _login();
      return;
    }
    final id = textOf(m, 'id');
    await _editText(
      heading: '回复 ${userDisplayName(m, prefix: "author")}',
      initial: '',
      draftId: 'reply:$id',
      save: (text) async {
        final result = await _write(
          'POST',
          '/api/messages/${Uri.encodeComponent(id)}/reply',
          {'content': text},
        );
        if (result == null || !mounted) return false;
        if (mapOf(result['moderation'])['status'] == 'pending') {
          _toast('已提交，等待人工审核。');
        }
        return true;
      },
    );
  }

  Future<void> _plazaMore(String id) async {
    final state = _reactions;
    final copy = await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SiteText(
              '留言操作',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            ListTile(
              leading: const SiteIcon('copy', size: 20),
              title: const SiteText('复制链接'),
              onTap: () => Navigator.of(ctx).pop(true),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
    if (mounted &&
        copy == true &&
        state == _reactions &&
        state.active &&
        !_copying) {
      await _copyLink('/plaza#msg-$id', '链接已复制', recordGrowth: false);
    }
  }

  Widget _plazaItem(
    Map<String, dynamic> m, {
    bool first = false,
    bool reply = false,
    bool preview = false,
  }) {
    final p = SitePalette.of(context),
        id = textOf(m, 'id'),
        name = userDisplayName(m, prefix: 'author'),
        author = textOf(m, 'author');
    final narrow = MediaQuery.sizeOf(context).width < 768;
    final content = textOf(m, 'content'),
        split = (m['has_title'] == true || m['has_title'] == 1)
            ? content.indexOf('\n')
            : -1;
    final picture = textOf(m, 'gallery_id');
    final replies = rowsOf(m['replies']),
        expanded = _expandedReplies.contains(id);
    final count = editionInt(m['reply_count'], replies.length);
    final liked = _reactions.has(m),
        saved = _reactions.has(m, save: true, savedPage: _sort == 'saved'),
        pending = _reactions.pending.contains(id);
    final tags =
        (m['ai_tags'] as List?)?.whereType<String>().toList() ?? <String>[];
    final body = split > 0 ? content.substring(split + 1) : content;
    final short = !reply && split <= 0 && content.length <= 44;
    void profile(String name) => _go('/users/${Uri.encodeComponent(name)}');
    Widget social(String content, {bool title = false}) => PlazaSocialText(
      content: content,
      onMention: profile,
      onTopic: _selectPlazaTopic,
      style: TextStyle(
        fontSize: reply
            ? 13.5
            : title
            ? 18
            : short
            ? (narrow
                  ? 16.64
                  : (MediaQuery.sizeOf(context).width * .0138).clamp(17, 21))
            : 15,
        height: title
            ? 1.42
            : short
            ? 1.55
            : 1.7,
        fontWeight: title || short ? FontWeight.w700 : FontWeight.normal,
        color: p.ink,
      ),
    );
    final byline = Row(
      key: _messageAnchorKeys.putIfAbsent(id, GlobalKey.new),
      children: [
        InkWell(
          onTap: author.isEmpty ? null : () => profile(author),
          child: SiteAvatar(
            value: textOf(m, 'avatar', textOf(m, 'author_avatar')),
            name: name,
            site: c.settings.siteUrl,
            size: 26,
            journal: true,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 5,
            children: [
              InkWell(
                onTap: author.isEmpty ? null : () => profile(author),
                child: Text(
                  name,
                  style: TextStyle(
                    color: p.ink,
                    fontSize: narrow ? 12 : 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (m['user_id'] != null && (!narrow || reply))
                NativeUserLevelBadge(
                  level: _levels.level(m['user_id']),
                  compact: true,
                  showTitle: false,
                ),
              if (!reply)
                EditionTopic(
                  textOf(m, 'category') == 'creative' ? '创作' : '闲聊',
                  sea: textOf(m, 'category') == 'creative',
                  neutral: textOf(m, 'category') != 'creative',
                ),
              if (reply && textOf(m, 'reply_to_author').isNotEmpty)
                Text(
                  '${siteTranslate(context, "回复")} ${m["reply_to_nickname"] ?? m["reply_to_author"]}',
                  style: TextStyle(color: p.muted, fontSize: 12),
                ),
              if (!narrow || reply)
                Text(
                  _plazaDate(m['created_at']),
                  style: TextStyle(color: p.muted, fontSize: 11),
                ),
            ],
          ),
        ),
        if (!reply && !narrow)
          Text(
            '#${m["floor_number"] ?? _plazaNumber(m)}',
            style: TextStyle(fontSize: 12, color: p.muted),
          ),
      ],
    );
    return Container(
      key: ValueKey('site-message-$id'),
      decoration: BoxDecoration(
        border: reply ? null : Border(bottom: BorderSide(color: p.line)),
        color: reply ? p.soft : null,
        borderRadius: reply ? BorderRadius.circular(12) : null,
      ),
      padding: reply
          ? const EdgeInsets.all(12)
          : EdgeInsets.only(
              top: first
                  ? 0
                  : narrow
                  ? 16
                  : 20,
              bottom: narrow ? 16 : 20,
            ),
      margin: reply ? const EdgeInsets.only(top: 9) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          byline,
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (ctx, box) {
              final width = math.min(228.0, box.maxWidth * .277);
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (split > 0) ...[
                          social(content.substring(0, split), title: true),
                          const SizedBox(height: 5),
                        ],
                        if (preview)
                          Text(
                            body,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(height: 1.7),
                          )
                        else
                          social(body),
                        if (tags.isNotEmpty)
                          Wrap(
                            spacing: 9,
                            children: [
                              for (final tag in tags.take(
                                _expandedTags.contains(id) ? tags.length : 4,
                              ))
                                InkWell(
                                  onTap: () => _changePlaza(tag: tag),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 6,
                                    ),
                                    child: Text(
                                      '#${siteTranslate(context, tag)}',
                                      style: TextStyle(
                                        color: p.cyan,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                ),
                              if (tags.length > 4)
                                TextButton(
                                  onPressed: () => setState(() {
                                    if (!_expandedTags.add(id)) {
                                      _expandedTags.remove(id);
                                    }
                                  }),
                                  child: SiteText(
                                    _expandedTags.contains(id)
                                        ? '收起'
                                        : '+${tags.length - 4}',
                                  ),
                                ),
                            ],
                          ),
                      ],
                    ),
                  ),
                  if (picture.isNotEmpty) ...[
                    const SizedBox(width: 12),
                    Tooltip(
                      message: siteTranslate(ctx, '查看配图'),
                      child: InkWell(
                        onTap: () => _go(
                          '/gallery?image=${Uri.encodeComponent(picture)}',
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(13),
                          child: SizedBox(
                            width: width,
                            height: width * (box.maxWidth < 600 ? 0.96 : 0.66),
                            child: NativeGalleryImage(
                              asset: {
                                'url':
                                    '/api/assets/proxy/${Uri.encodeComponent(picture)}',
                              },
                              site: c.settings.siteUrl,
                              cookie: c.site.cookie,
                              height: null,
                              fit: BoxFit.cover,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
          const SizedBox(height: 7),
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    spacing: 11,
                    children: [
                      EditionActionButton(
                        'heart',
                        liked ? '取消点赞' : '点赞',
                        key: Key('plaza-like-$id'),
                        active: liked,
                        text: editionCount(
                          _reactions.counts[id] ?? m['like_count'],
                        ),
                        onTap: pending ? null : () => _reactPlaza(m),
                      ),
                      EditionActionButton(
                        'message',
                        '回复',
                        text: reply
                            ? siteTranslate(context, '回复')
                            : editionCount(count),
                        onTap: () => _plazaReply(m),
                      ),
                      if (!reply && MediaQuery.sizeOf(context).width <= 860)
                        EditionActionButton(
                          'ellipsis',
                          '更多留言操作',
                          key: Key('plaza-more-$id'),
                          onTap: _copying ? null : () => _plazaMore(id),
                        )
                      else
                        EditionActionButton(
                          'copy',
                          '复制链接',
                          onTap: _copying
                              ? null
                              : () => _copyLink(
                                  '/plaza#msg-$id',
                                  '链接已复制',
                                  recordGrowth: false,
                                ),
                        ),
                    ],
                  ),
                ),
              ),
              if (!reply)
                EditionActionButton(
                  'bookmark',
                  saved ? '取消收藏' : '收藏动态',
                  key: Key('plaza-bookmark-$id'),
                  active: saved,
                  onTap: pending ? null : () => _reactPlaza(m, save: true),
                ),
            ],
          ),
          if (!reply) ...[
            for (final sub in replies.take(expanded ? replies.length : 1))
              _plazaItem(sub, reply: true, preview: !expanded),
            if (_threadLoading.contains(id))
              const LinearProgressIndicator(minHeight: 2),
            if (expanded && _threadError[id] != null)
              TextButton(
                onPressed: () =>
                    _thread(id, more: _threadCursor.containsKey(id)),
                child: Text(
                  '${_threadError[id]} · ${siteTranslate(context, "重试")}',
                ),
              ),
            if (expanded &&
                _threadCursor.containsKey(id) &&
                !_threadLoading.contains(id))
              TextButton(
                onPressed: () => _thread(id, more: true),
                child: const SiteText('查看更多回复'),
              ),
            if (count > 0 || replies.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  key: Key('plaza-expand-$id'),
                  onPressed: () => _expandPlaza(id),
                  child: Text(
                    expanded
                        ? plazaCopy(context, '收起回复')
                        : count == 1
                        ? plazaCopy(context, '展开完整回复')
                        : '${siteTranslate(context, "查看全部")} $count ${plazaCopy(context, "条回复")}',
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _plaza() {
    final rows = _plazaRows(), paging = mapOf(_payload['pagination']);
    final pages =
        (_paged
                ? editionInt(paging['totalPages'], 1)
                : (rows.length / 8).ceil())
            .clamp(1, 999999);
    if (!_paged && _page > pages) _page = pages;
    final hasFilters =
        _tag.isNotEmpty ||
        _category.isNotEmpty ||
        _search.text.isNotEmpty ||
        _sort != 'latest';
    final compact = MediaQuery.sizeOf(context).width < 995;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EditionHeading(
          '月读广场',
          'Plaza',
          actions: FilledButton.icon(
            key: const Key('plaza-create'),
            onPressed: _composePlaza,
            icon: const SiteIcon('penLine', size: 16),
            label: const SiteText('发动态'),
          ),
        ),
        EditionToolbar(
          plaza: true,
          categories: plazaCategories,
          orders: plazaFilters,
          category: _category,
          order: _sort,
          onCategory: (v) => _changePlaza(category: v),
          onOrder: (v) => _changePlaza(sort: v),
          search: _search,
          hint: '搜索留言、用户或话题',
          onSearch: _searchChanged,
          onSubmit: () {
            _debounce?.cancel();
            _page = 1;
            _cancelAnchor();
            _load();
          },
        ),
        EditionTopicFilter(
          controller: c,
          collection: 'plaza',
          active: _tag,
          revision: _topicsRevision,
          onSelect: (tag) => _changePlaza(tag: tag),
        ),
        const SizedBox(height: 24),
        EditionColumns(
          below: true,
          main: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (hasFilters)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => _changePlaza(clear: true),
                    icon: const SiteIcon('x', size: 15),
                    label: const SiteText('清除筛选'),
                  ),
                ),
              for (final (index, row)
                  in (_paged ? rows : rows.skip((_page - 1) * 8).take(8))
                      .indexed)
                RepaintBoundary(child: _plazaItem(row, first: index == 0)),
              if (rows.isEmpty && !_loading)
                SiteCard(
                  child: Column(
                    children: [
                      _empty(plazaCopy(context, '还没有匹配的留言。')),
                      TextButton(
                        onPressed: () => _changePlaza(clear: true),
                        child: Text(plazaCopy(context, '查看全部留言')),
                      ),
                    ],
                  ),
                ),
              if (pages > 1) _pager(pages),
            ],
          ),
          sidebar: _plazaSidebar(compact: compact),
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

  Widget _plazaSidebar({required bool compact}) {
    final stats = mapOf(_extra['stats']);
    final recent = rowsOf(_payload['activity'] ?? _payload['data']).toList()
      ..sort(
        (a, b) =>
            _plazaTime(b['created_at']).compareTo(_plazaTime(a['created_at'])),
      );
    final sections = <_PlazaSection>[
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
    final p = SitePalette.of(context);
    final topics = rowsOf(_extra['topics']);
    final picks = _plazaRows()
        .skip(_paged ? 0 : (_page - 1) * 8)
        .take(3)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EditionLabel(
          '热门话题',
          'sparkles',
          trailing: IconButton(
            onPressed: _loading ? null : _load,
            tooltip: siteTranslate(context, '刷新留言'),
            icon: const SiteIcon('refresh', size: 16),
          ),
        ),
        const SizedBox(height: 10),
        if (topics.isEmpty && picks.isEmpty)
          const SiteText('还没有话题，试试发布 #月读茶会#')
        else
          Material(
            color: p.surface,
            shape: RoundedRectangleBorder(
              side: BorderSide(color: p.line),
              borderRadius: BorderRadius.circular(16),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final (i, item)
                    in (topics.isNotEmpty ? topics : picks).indexed) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      color: p.line,
                      indent: 15,
                      endIndent: 15,
                    ),
                  InkWell(
                    onTap: () {
                      if (topics.isEmpty) {
                        _go('#msg-${item['id']}');
                        return;
                      }
                      final q = textOf(item, 'topic', textOf(item, 'name'));
                      _selectPlazaTopic(_search.text == '#$q' ? '' : q);
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          Text(
                            '${i + 1}'.padLeft(2, '0'),
                            style: TextStyle(
                              fontSize: 16,
                              color: i == 0 ? p.coral : p.cyan,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Text(
                              topics.isEmpty
                                  ? textOf(item, 'content').split('\n').first
                                  : '#${item["topic"] ?? item["name"]} · ${item["count"]} ${plazaCopy(context, "条留言")}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 6),
                          SiteIcon('arrowUpRight', size: 15, color: p.muted),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        const SizedBox(height: 18),
        EditionLinkCard(
          art: Image.asset(
            'assets/images/navigation/gallery-yachiyo.webp',
            fit: BoxFit.cover,
            cacheWidth: 720,
          ),
          title: '与八千代聊天',
          kicker: 'Yachiyo Room',
          height: 142,
          onTap: () => _go('/room'),
        ),
        const SizedBox(height: 10),
        TextButton.icon(
          onPressed: () => _go('/chatroom'),
          icon: const SiteIcon('message', size: 17),
          label: const SiteText('月读聊天室'),
        ),
        const SizedBox(height: 12),
        for (final section in sections) ...[
          _plazaDisclosure(
            title: section.title,
            icon: section.icon,
            expanded: false,
            id: section.id,
            children: section.children,
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  Future<void> _restoreReadingType() async {
    final value = await readerPreferences(c.storage);
    if (mounted && article && value != _type) setState(() => _type = value);
  }

  void _jumpToComments() {
    final target = _comments.currentContext;
    if (target != null) Scrollable.ensureVisible(target, alignment: .07);
  }

  void _top() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  String get _sharePath => '/articles/${Uri.encodeComponent(articleId)}';
  bool get _liked => mapOf(_extra['like'])['liked'] == true;
  bool get _saved => mapOf(_extra['bookmark'])['bookmarked'] == true;
  Future<void> _reactArticle(bool save) async {
    if (_working) return;
    if (!_signed) {
      _go(editionLoginPath(pagePath));
      return;
    }
    final flag = save ? 'bookmark' : 'like',
        path =
            '/api/user/${save ? "bookmarks" : "article-likes"}/${Uri.encodeComponent(articleId)}';
    if (_extra[flag] == null) {
      final owner = EditionSession(c), source = articleId;
      try {
        final status = await owner.get('$path/status');
        if (!mounted || !owner.current || source != articleId) return;
        if (status is! Map) throw const ApiFailure('状态读取失败，请重试');
        _extra[flag] = status;
      } catch (e) {
        if (mounted && owner.current) _toast('$e');
        return;
      }
    }
    final active = save ? _saved : _liked;
    final result = await _write(active ? 'DELETE' : 'POST', path);
    if (!mounted) return;
    if (result == null) {
      _extra.remove(flag);
      return;
    }
    final data = mapOf(result['data']), key = save ? 'bookmarked' : 'liked';
    if (data[key] is! bool) {
      await _load();
      return;
    }
    setState(() => _extra[flag] = {...mapOf(_extra[flag]), ...data});
  }

  Future<void> _shareStory() async {
    if (_copying) return;
    final article = mapOf(_payload['data']),
        origin = endpointUri(c.settings.siteUrl);
    final cover = textOf(article, 'cover_image').trim();
    setState(() => _copying = true);
    try {
      await showPublicShare(
        context,
        c,
        PublicShare(
          title: textOf(article, 'title', '月读空间文章'),
          text: textOf(article, 'excerpt'),
          url: origin.resolve(_sharePath).toString(),
          imageUrl: origin
              .resolve(cover.isEmpty ? '/assets/icons/icon-512.png' : cover)
              .toString(),
        ),
      );
    } finally {
      if (mounted) setState(() => _copying = false);
    }
  }

  Widget _readerBar() => ReadingBar(
    likes:
        mapOf(_extra['like'])['count'] ??
        mapOf(_payload['data'])['like_count'] ??
        0,
    saves:
        mapOf(_extra['bookmark'])['count'] ??
        mapOf(_payload['data'])['bookmark_count'] ??
        0,
    toc: () => showReaderContents(context, _reader.currentState, _top),
    like: () => _reactArticle(false),
    save: () => _reactArticle(true),
    comment: _jumpToComments,
    share: _shareStory,
    liked: _liked,
    saved: _saved,
  );
  Widget _article() {
    final a = mapOf(_payload['data']), p = SitePalette.of(context);
    final width = MediaQuery.sizeOf(context).width, narrow = width <= 678;
    final title = textOf(a, 'title'),
        content = textOf(a, 'content'),
        format = textOf(a, 'content_format', 'html');
    final category = textOf(a, 'category'),
        author = textOf(a, 'author_username');
    final display = userDisplayName(a, prefix: 'author', fallback: 'admin');
    final summary = textOf(a, 'excerpt').trim();
    final cover = nativeArticleUrl(textOf(a, 'cover_image'), image: true);
    final plain = plainText(parseNativeArticle(content, format).html);
    final comments = rowsOf(_extra['comments']);
    final headers = {if (c.site.cookie != null) 'Cookie': c.site.cookie!};
    final measure = width > 1220 ? 740.0 : 680.0;
    Widget column(Widget child) => Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: measure),
        child: child,
      ),
    );
    final font = narrow
        ? (width * .075).clamp(29.0, 35.0)
        : (width * .034).clamp(36.0, 47.0);
    final meta = TextStyle(color: p.muted, fontSize: narrow ? 12 : 13);
    void settings() => showReaderOptions(
      context,
      c.storage,
      _type,
      plain.isEmpty ? title : plain,
      (type) {
        if (mounted) setState(() => _type = type);
      },
    );
    void copy() => _copyLink(_sharePath, '文章链接已复制');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: 5,
          children: [
            OutlinedButton.icon(
              style: narrow
                  ? OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 13),
                      textStyle: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    )
                  : null,
              onPressed: () => _go(_articleReturnPath),
              icon: const SiteIcon('arrowLeft', size: 16),
              label: const SiteText('返回主舞台'),
            ),
            Wrap(
              spacing: 3,
              children: [
                IconButton(
                  key: const Key('reader-type'),
                  onPressed: settings,
                  tooltip: siteTranslate(context, '阅读设置'),
                  icon: const SiteIcon('type', size: 18),
                ),
                IconButton(
                  onPressed: _copying ? null : copy,
                  tooltip: siteTranslate(context, '复制文章链接'),
                  icon: const SiteIcon('link', size: 18),
                ),
                IconButton(
                  onPressed: () => openSiteLink(c.settings.siteUrl, _sharePath),
                  tooltip: siteTranslate(context, '在新标签页打开文章'),
                  icon: const SiteIcon('external', size: 17),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 17),
        column(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  InkWell(
                    onTap: () => _go(_articleReturnPath),
                    child: SiteText('主舞台', style: meta),
                  ),
                  SiteIcon('chevronRight', size: 14, color: p.muted),
                  InkWell(
                    onTap: category.isEmpty
                        ? null
                        : () => _go(
                            '/stage?category=${Uri.encodeQueryComponent(category)}',
                          ),
                    child: SiteText(
                      category.isEmpty ? '文章' : category,
                      style: meta.copyWith(
                        color: p.cyan,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: narrow ? 11 : 9),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                child: Transform(
                  alignment: Alignment.centerLeft,
                  transform: Matrix4.skewX(title.length > 32 ? 0 : -.19),
                  child: ReaderBalancedText(
                    title,
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: font,
                      height: 1.31,
                      fontStyle: title.length > 32
                          ? FontStyle.italic
                          : FontStyle.normal,
                      color: p.ink,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 11),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 6,
                children: [
                  InkWell(
                    key: const Key('article-author-profile'),
                    onTap: author.isEmpty
                        ? null
                        : () => _go('/users/${Uri.encodeComponent(author)}'),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: narrow ? 36 : 42),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SiteAvatar(
                            value: textOf(a, 'author_avatar'),
                            journal: true,
                            name: display,
                            site: c.settings.siteUrl,
                            size: narrow ? 26 : 29,
                          ),
                          SizedBox(width: narrow ? 7 : 8),
                          Flexible(
                            child: Text(
                              display,
                              style: TextStyle(
                                fontSize: narrow ? 13 : 14,
                                fontWeight: FontWeight.w700,
                                color: p.ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (!narrow &&
                      _levels.level(a['author_id']) > 0 &&
                      a['author_id'] != null)
                    NativeUserLevelBadge(
                      level: _levels.level(a['author_id']),
                      compact: true,
                      showTitle: false,
                    ),
                  Text(
                    '${plain.replaceAll(RegExp(r"\s+"), "").runes.length} ${siteTranslate(context, "字")}',
                    style: meta,
                  ),
                  if (plain.isNotEmpty || editionReadingMinutes(a) != null)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SiteIcon('clock', size: 14, color: p.muted),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            editionReadingTime(context, a, text: plain),
                            style: meta,
                          ),
                        ),
                      ],
                    ),
                  if (!narrow &&
                      (a['published_at'] ??
                              a['created_at'] ??
                              a['publish_date']) !=
                          null)
                    Text(
                      dateText(
                        a['published_at'] ??
                            a['created_at'] ??
                            a['publish_date'],
                      ),
                      style: meta,
                    ),
                  if (!narrow)
                    Text(
                      '${a["view_count"] ?? a["views"] ?? 0} ${siteTranslate(context, "阅读")}',
                      style: meta,
                    ),
                ],
              ),
              EditionAnalysisLine(
                controller: c,
                kind: 'article',
                id: articleId,
                onClassified: (info) {
                  if (mounted && textOf(info, 'current').isNotEmpty) {
                    setState(
                      () => _payload = {
                        ..._payload,
                        'data': {
                          ...mapOf(_payload['data']),
                          'category': info['current'],
                        },
                      },
                    );
                  }
                },
              ),
              if (summary.isNotEmpty && summary != content.trim())
                Padding(
                  padding: EdgeInsets.only(top: narrow ? 14 : 17),
                  child: Stack(
                    children: [
                      Positioned(
                        left: 0,
                        top: 3,
                        bottom: 3,
                        width: 3,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(3),
                            gradient: const LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Color(0xfff18272),
                                Color(0xfff18272),
                                Color(0xfff3bd62),
                                Color(0xfff3bd62),
                                Color(0xff41b5b3),
                                Color(0xff41b5b3),
                              ],
                              stops: [0, .36, .36, .62, .62, 1],
                            ),
                          ),
                        ),
                      ),
                      Padding(
                        padding: EdgeInsets.only(left: narrow ? 14 : 18),
                        child: ReaderBalancedText(
                          summary,
                          style: TextStyle(
                            color: p.muted,
                            height: 1.85,
                            fontSize: narrow ? 16 : 17,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (width > 1080) ...[
                const SizedBox(height: 14),
                Wrap(
                  spacing: 5,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TextButton.icon(
                      onPressed: _working ? null : () => _reactArticle(false),
                      icon: SiteLikeIcon(_liked, size: 17),
                      label: Text(
                        '${siteTranslate(context, _liked ? "已点赞" : "点赞")} ${mapOf(_extra["like"])["count"] ?? a["like_count"] ?? 0}',
                      ),
                    ),
                    TextButton.icon(
                      key: const Key('article-open-comments'),
                      onPressed: _jumpToComments,
                      icon: const SiteIcon('message', size: 16),
                      label: Text(
                        '${siteTranslate(context, "评论")} ${a["comment_count"] ?? comments.length}',
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _copying ? null : _shareStory,
                      icon: const SiteIcon('external', size: 16),
                      label: const SiteText('分享'),
                    ),
                    TextButton.icon(
                      onPressed: _working ? null : () => _reactArticle(true),
                      icon: Icon(
                        _saved
                            ? CupertinoIcons.bookmark_fill
                            : CupertinoIcons.bookmark,
                        size: 16,
                      ),
                      label: Text(
                        '${siteTranslate(context, _saved ? "已收藏" : "收藏")} ${mapOf(_extra["bookmark"])["count"] ?? a["bookmark_count"] ?? 0}',
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _copying ? null : copy,
                      icon: const SiteIcon('copy', size: 16),
                      label: const SiteText('复制链接'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        if (cover.isNotEmpty && !cover.startsWith('data:'))
          Padding(
            padding: EdgeInsets.only(
              top: narrow
                  ? 21
                  : width <= 1080
                  ? 22
                  : 30,
            ),
            child: ReaderPhoto(
              source: cover,
              site: c.settings.siteUrl,
              headers: headers,
              cover: true,
              alt: title,
            ),
          ),
        SizedBox(height: width <= 678 ? 28 : (width * .042).clamp(32, 62)),
        NativeRichText(
          key: _reader,
          readingLayout: (reader, body) => ReaderSpread(
            scroll: _scroll,
            reader: reader,
            body: body,
            measure: measure,
            onSettings: settings,
          ),
          content: content,
          format: format,
          site: c.settings.siteUrl,
          onNavigate: _go,
          initialAnchor: Uri.parse(pagePath).fragment,
          headers: headers,
          readerSize: _type.size.toDouble(),
          serif: _type.serif,
          onProgress: (v) {
            if (mounted) _progress.value = v;
          },
        ),
        const SizedBox(height: 38),
        column(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              EditionLabel(
                '评论',
                'message',
                key: _comments,
                trailing: Text('${comments.length}'),
              ),
              const SizedBox(height: 15),
              _postComposer(),
              const SizedBox(height: 18),
              if (comments.isEmpty && !_loading)
                const SiteText('暂无评论，快来发布第一条吧。'),
              for (final m in messageThreads(comments)) _message(m),
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: _top,
                  icon: const SiteIcon('arrowUp', size: 16),
                  label: const SiteText('回到顶部'),
                ),
              ),
            ],
          ),
        ),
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

  String _growthIcon(String key) => switch (key) {
    'checkin' => 'calendar',
    'daily_share' => 'send',
    'daily_article_engage' => 'heart',
    'daily_stage_visit' => 'eye',
    'daily_article_publish' => 'fileText',
    'daily_plaza_engage' || 'daily_chatroom' => 'message',
    'daily_pixel_engage' => 'palette',
    'daily_gallery_upload' => 'image',
    'daily_kaguya_run' => 'gamepad',
    'daily_drift_prompt' => 'moonStar',
    _ => 'sparkles',
  };

  Widget _growthTask(Map<String, dynamic> task) {
    final p = SitePalette.of(context);
    final key = textOf(task, 'key');
    final done = task['completed'] == true;
    final prompt = mapOf(mapOf(task['prompt'])['text']);
    final language = SiteLocaleScope.maybeOf(context)?.language ?? 'zh';
    final hint = switch (key) {
      'daily_drift_prompt' => textOf(prompt, language, textOf(prompt, 'zh')),
      'daily_article_engage' => siteTr(context, 'growth.articleHint'),
      _ => '',
    };
    return InkWell(
      key: done ? null : Key('growth-task-$key'),
      onTap: done || _working || _copying
          ? null
          : () {
              if (key == 'checkin') {
                _checkGrowthIn();
              } else if (key == 'daily_share') {
                _shareInvite();
              } else {
                final path = textOf(task, 'path');
                _go(path.isEmpty ? '/hub' : path);
              }
            },
      child: Container(
        constraints: const BoxConstraints(minHeight: 70),
        padding: const EdgeInsets.symmetric(vertical: 13),
        child: Row(
          children: [
            SiteIcon(
              done ? 'check' : _growthIcon(key),
              size: 20,
              color: p.accent,
            ),
            const SizedBox(width: 16),
            Expanded(
              flex: 3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    siteTr(
                      context,
                      'growth.tasks.$key',
                      fallback: textOf(task, 'label'),
                    ),
                    style: TextStyle(
                      color: p.ink,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (hint.isNotEmpty)
                    Text(
                      hint,
                      style: TextStyle(
                        color: p.muted,
                        fontSize: 13,
                        height: 1.55,
                      ),
                    ),
                  Text(
                    "+${task['xp'] ?? 0} ${siteTr(context, 'growth.xp')}${task['type'] == 'rotating' ? ' · ${siteTr(context, 'growth.rotating')}' : ''}",
                    style: TextStyle(
                      color: p.muted,
                      fontSize: 13,
                      height: 1.55,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Align(
                alignment: Alignment.centerRight,
                child: Text(
                  siteTr(context, done ? 'growth.done' : 'growth.go'),
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    color: done ? p.muted : p.coral,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _growth() {
    String copy(String key) => siteTr(context, 'growth.$key');
    final state = mapOf(_payload['data']),
        level = mapOf(mapOf(_payload['data'])['level']);
    final streak = mapOf(state['streak']), today = mapOf(state['today']);
    final tasks = rowsOf(today['tasks']), referral = mapOf(state['referral']);
    final checked = tasks.any(
      (t) => t['key'] == 'checkin' && t['completed'] == true,
    );
    final p = SitePalette.of(context);
    final narrow = MediaQuery.sizeOf(context).width < 768;
    final next = mapOf(level['nextLevel']);
    final nextLevel = editionInt(next['level']);
    Widget metric(String value, String label) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: narrow ? 23 : 28,
            fontWeight: FontWeight.w600,
            height: 1.3,
          ),
        ),
        SiteText(label, style: const TextStyle(fontSize: 13, height: 1.6)),
      ],
    );
    final progress = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Lv.${level['level'] ?? 1}',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        SiteText(
          copy(
            'levels.${((level['level'] as num? ?? 1).toInt() - 1).clamp(0, 8)}',
          ),
          style: TextStyle(
            fontSize: narrow ? 25 : 29,
            fontWeight: FontWeight.w600,
            height: 1.38,
          ),
        ),
        const SizedBox(height: 12),
        LinearProgressIndicator(
          color: const Color(0xffe3fefa),
          backgroundColor: Colors.white24,
          value: ((level['progressPercent'] as num? ?? 0) / 100).clamp(0, 1),
          minHeight: 6,
          borderRadius: BorderRadius.circular(5),
        ),
        const SizedBox(height: 10),
        Text(
          level['nextLevel'] == null
              ? (editionInt(level['level']) >= 9
                    ? copy('max')
                    : '${level['totalXp'] ?? 0} ${copy('xp')}')
              : "${level['progressXp'] ?? 0} / ${level['requiredXp'] ?? 0} ${copy('xp')}${nextLevel > 0 ? ' · ${copy('levels.${nextLevel - 1}')}' : ''}",
          style: const TextStyle(fontSize: 13, height: 1.55),
        ),
      ],
    );
    final streaks = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 280),
      child: Wrap(
        spacing: 24,
        runSpacing: 10,
        children: [
          metric(
            '${streak['current'] ?? 0}',
            '${copy('streak')} / ${copy('days')}',
          ),
          metric(
            '${streak['longest'] ?? 0}',
            '${copy('best')} / ${copy('days')}',
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SiteIcon('sparkles', size: 14, color: Colors.white),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  copy('streakReward'),
                  style: const TextStyle(fontSize: 12, height: 1.4),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    final checkin = FilledButton.icon(
      key: const Key('growth-check-in'),
      onPressed: checked || _working ? null : _checkGrowthIn,
      icon: SiteIcon(checked ? 'check' : 'calendar', size: 18),
      style: FilledButton.styleFrom(
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xff182039),
        disabledForegroundColor: Colors.white70,
        disabledBackgroundColor: Colors.white24,
      ),
      label: SiteText(checked ? copy('checked') : copy('checkin')),
    );
    final invite = NativeSiteSection(
      title: '邀请同行者',
      subtitle: '好友首次和八千代完成一轮聊天后，双方获得成长经验。',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${referral['inviteCode'] ?? ''}   +60 / +30 ${copy('xp')}',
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
                  SiteIcon(
                    _growthIcon(textOf(event, 'key')),
                    size: 17,
                    color: p.accent,
                  ),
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
        AccountScenery(
          name: 'sakura',
          child: LayoutBuilder(
            builder: (context, box) {
              final wide =
                  box.maxWidth >=
                  780 * (MediaQuery.textScalerOf(context).scale(14) / 14);
              return wide
                  ? Row(
                      children: [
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
        const SizedBox(height: 14),
        SiteCard(
          padding: EdgeInsets.all(narrow ? 18 : 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const SiteText(
                    '今日约定',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                  ),
                  Text(
                    '${today['completed'] ?? 0}/${today['total'] ?? tasks.length}',
                    style: TextStyle(
                      color: p.coral,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              for (final (index, task) in tasks.indexed) ...[
                if (index > 0) Divider(height: 1, color: p.line),
                _growthTask(task),
              ],
            ],
          ),
        ),
        const SizedBox(height: 24),
        history,
        const SizedBox(height: 22),
        invite,
        const SizedBox(height: 22),
        if (rowsOf(state['levels']).isNotEmpty)
          NativeSiteSection(
            title: '成长路径',
            child: SingleChildScrollView(
              key: const Key('growth-levels'),
              scrollDirection: Axis.horizontal,
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 7,
                  children: [
                    for (final item in rowsOf(state['levels']))
                      _growthLevel(item, level['level']),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _growthLevel(Map<String, dynamic> item, Object? current) {
    final p = SitePalette.of(context);
    final value = editionInt(item['level']);
    final selected = value == editionInt(current);
    return Semantics(
      selected: selected,
      child: Container(
        width: 120 * MediaQuery.textScalerOf(context).scale(14) / 14,
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          border: Border.all(
            color: selected ? p.accent.withValues(alpha: .42) : p.line,
          ),
          borderRadius: BorderRadius.circular(12),
          color: selected ? p.selected : p.soft,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$value',
              style: TextStyle(
                color: p.accent,
                fontWeight: FontWeight.w800,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              siteTr(
                context,
                'growth.levels.${value - 1}',
                fallback: textOf(item, 'title'),
              ),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(
              "${item['minXp']} ${siteTr(context, 'growth.xp')}",
              style: TextStyle(color: p.muted, fontSize: 13),
            ),
          ],
        ),
      ),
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

  String _allNotifications(int page) =>
      '/api/user/notifications?limit=12&page=$page';
  String _notificationPath(int page) =>
      '${_allNotifications(page)}${_filteredInbox ? '&scope=$_inboxScope' : ''}';
  void _filterInbox(String value) {
    if (_notificationBusy || _working || _loading || value == _inboxScope) {
      return;
    }
    setState(() {
      _page = 1;
      _inboxScope = value;
      _notice = '';
    });
    unawaited(_load());
  }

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
    final filtered = _filteredInbox;
    // Only the unfiltered mailbox is available offline. Never merge a scoped
    // server response into the complete mailbox's page.
    try {
      if (!filtered) {
        await c.storage.saveDraft(
          'site-cache:$owner:${_allNotifications(page)}',
          jsonEncode(snapshot),
        );
      }
      final base = filtered
          ? (await repo.cached(_allNotifications(1), private: true))?.payload
          : snapshot;
      final totalPages = (mapOf(base?['pagination'])['totalPages'] as num? ?? 1)
          .toInt()
          .clamp(1, 1000);
      for (int i = 1; i <= totalPages; i++) {
        if (owner != repo.scope) return;
        if (!filtered && i == page) continue;
        final path = _allNotifications(i);
        final previous = await repo.cached(path, private: true);
        if (previous == null || owner != repo.scope) continue;
        await c.storage.saveDraft(
          'site-cache:$owner:$path',
          jsonEncode(update(previous.payload)),
        );
      }
    } catch (_) {
      if (mounted && owner == repo.scope) {
        setState(() => _notice = '已读状态已同步，本机缓存暂未保存');
      }
    }
    if (mounted && owner == repo.scope && _inboxScope == 'unread') {
      if (all) _page = 1;
      await _load();
    }
  }

  Widget _notifications() {
    final rows = _notificationItems(_payload);
    final unread = notificationUnreadCount(_payload['unread'], rows);
    final p = SitePalette.of(context);
    final locked = _working || _notificationBusy || _loading;
    final compact = MediaQuery.sizeOf(context).width <= 740;
    Widget line(SiteNotification item) {
      final icon = switch (item.data['type']) {
        'site_message' || 'mention' => 'mail',
        'like' => 'heart',
        'comment' || 'reply' => 'message',
        'follow' => 'userPlus',
        'bookmark' => 'bookmark',
        _ => 'bell',
      };
      final tools = Wrap(
        spacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (item.link.isNotEmpty)
            TextButton(
              onPressed: locked ? null : () => _openNotification(item),
              child: const SiteText('查看'),
            ),
          if (item.unread)
            TextButton(
              key: ValueKey('notification-mark-${item.id}'),
              onPressed: locked ? null : () => _markNotificationRead(item),
              child: const SiteText('标为已读'),
            )
          else
            SiteText('已读', style: TextStyle(color: p.muted, fontSize: 12)),
        ],
      );
      final info = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 7,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (item.unread)
                Semantics(
                  label: siteTranslate(context, '未读'),
                  child: Icon(
                    CupertinoIcons.circle_fill,
                    key: ValueKey('notification-unread-${item.id}'),
                    size: 8,
                    color: p.accent,
                  ),
                ),
              SiteIcon(icon, size: 16, color: p.accent),
              Text(
                item.title,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: p.ink,
                ),
              ),
              if (item.data['created_at'] != null)
                Text(
                  dateText(item.data['created_at']),
                  style: TextStyle(color: p.muted, fontSize: 12),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            item.content,
            style: TextStyle(fontSize: 14, height: 1.65, color: p.ink),
          ),
        ],
      );
      final avatar = textOf(item.data, 'actor_avatar');
      return InkWell(
        key: ValueKey('notification-${item.id}'),
        onTap: locked ? null : () => _openNotification(item),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (avatar.isEmpty && item.data['type'] == 'site_message')
                CircleAvatar(
                  backgroundColor: p.selected,
                  child: SiteIcon('bell', color: p.accent),
                )
              else
                SiteAvatar(
                  value: avatar,
                  name: textOf(
                    item.data,
                    'actor_nickname',
                    textOf(item.data, 'actor_username', item.title),
                  ),
                  site: c.settings.siteUrl,
                  size: compact ? 38 : 44,
                ),
              const SizedBox(width: 13),
              Expanded(
                child: LayoutBuilder(
                  builder: (_, box) =>
                      box.maxWidth > 540 &&
                          MediaQuery.textScalerOf(context).scale(14) < 18
                      ? Row(
                          children: [
                            Expanded(child: info),
                            const SizedBox(width: 16),
                            tools,
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [info, tools],
                        ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            EditionTabs<String>(
              value: _inboxScope,
              keys: const {
                'unread': Key('scope-unread'),
                'social': Key('scope-social'),
                'all': Key('scope-all'),
              },
              labels: const {
                'all': '全部',
                'unread': '未读',
                'social': '互动',
                'system': '系统',
                'works': '作品',
              },
              onChanged: _filterInbox,
            ),
            SizedBox(
              width: compact ? double.infinity : null,
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    "${siteTranslate(context, '未读')} $unread",
                    key: const ValueKey('notification-count'),
                    style: TextStyle(fontSize: 13, color: p.muted),
                  ),
                  OutlinedButton(
                    onPressed: unread > 0 && !locked
                        ? _markAllNotificationsRead
                        : null,
                    child: const SiteText('全部已读'),
                  ),
                  FilledButton.icon(
                    onPressed: locked ? null : _load,
                    icon: const SiteIcon('refresh', size: 16),
                    label: const SiteText('刷新'),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 26),
        if (rows.isNotEmpty)
          SiteCard(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 14 : 22,
              vertical: 4,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, item) in rows.indexed) ...[
                  if (i > 0) const Divider(height: 1),
                  line(item),
                ],
              ],
            ),
          ),
        if (rows.isEmpty && !_loading)
          SiteCard(
            padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
            child: Column(
              children: [
                SiteIcon('mail', size: 28, color: p.accent),
                const SizedBox(height: 14),
                SiteText(
                  switch (_inboxScope) {
                    'unread' => '消息都读完了',
                    'all' => '还没有站内信',
                    _ => '这里暂时没有消息',
                  },
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 14),
                if (_filteredInbox)
                  OutlinedButton(
                    onPressed: () => _filterInbox('all'),
                    child: const SiteText('查看全部消息'),
                  )
                else ...[
                  const SiteText(
                    '暂时没有新消息。等有人回应你的文字时，这里会亮起来。',
                    textAlign: TextAlign.center,
                    style: TextStyle(height: 1.65),
                  ),
                  const SizedBox(height: 10),
                  TextButton(
                    key: const Key('notifications-to-plaza'),
                    onPressed: () => _go('/plaza'),
                    style: TextButton.styleFrom(foregroundColor: p.coral),
                    child: const SiteText('前往广场'),
                  ),
                ],
              ],
            ),
          ),
        if (editionInt(mapOf(_payload['pagination'])['totalPages']) > 1)
          _pager(
            (mapOf(_payload['pagination'])['totalPages'] as num? ?? 1).toInt(),
          ),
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
    bottomBar:
        article &&
            _payload.isNotEmpty &&
            MediaQuery.sizeOf(context).width <= 1080
        ? _readerBar()
        : null,
    topProgress: article
        ? ValueListenableBuilder<double>(
            valueListenable: _progress,
            builder: (context, v, _) => IgnorePointer(
              child: Semantics(
                label: siteTranslate(context, '阅读进度'),
                value: '${(v * 100).round()}%',
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: v,
                    child: Container(
                      height: 3,
                      decoration: BoxDecoration(
                        gradient: SitePalette.of(context).rainbow,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          )
        : null,
    maxWidth: article
        ? (MediaQuery.sizeOf(context).width <= 1080
                  ? 890.0
                  : MediaQuery.sizeOf(context).width <= 1220
                  ? 1030.0
                  : 1140.0) +
              2 * editionEdge(MediaQuery.sizeOf(context).width).clamp(0, 56)
        : const ['/stage', '/plaza'].contains(route)
        ? 1432
        : 1216,
    child: _frame(
      Column(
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
    ),
  );
  Widget _frame(Widget child) {
    if (!const {'/growth', '/notifications'}.contains(route)) return child;
    return AccountFrame(
      path: route,
      scroll: _scroll,
      onGo: _go,
      actions: route == '/growth'
          ? MediaQuery.sizeOf(context).width < 768
                ? IconButton.outlined(
                    onPressed: () => _go('/room'),
                    icon: const SiteIcon('moon', size: 18),
                    tooltip: siteTr(context, 'growth.room'),
                  )
                : OutlinedButton.icon(
                    onPressed: () => _go('/room'),
                    icon: const SiteIcon('moon', size: 18),
                    label: Text(siteTr(context, 'growth.room')),
                  )
          : null,
      child: child,
    );
  }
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
