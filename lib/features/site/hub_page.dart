import 'hub_hero.dart';
import '../../core/season_theme.dart';
import '../../core/site_localization.dart';

import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/site_client.dart';
import '../../core/site_repository.dart';
import '../room/room_controller.dart';
import '../room/room_style.dart';
import 'hub_pixel_preview.dart';

import 'native_site_shell.dart';
import 'site_widgets.dart';

import 'dart:math' as math;

import 'package:flutter/services.dart';

import '../../core/site_theme.dart';
import 'edition_actions.dart';
import 'edition_content.dart';
import 'edition_data.dart';
import 'edition_widgets.dart';
import 'site_icon.dart';
import 'site_notice.dart';

/// Native counterpart of the website HubPage and its aggregated preview API.
class HubPage extends StatefulWidget {
  const HubPage({
    super.key,
    required this.controller,
    required this.onGo,
    this.onTheme,
  });
  final RoomController controller;
  final ValueChanged<String> onGo;
  final VoidCallback? onTheme;

  @override
  State<HubPage> createState() => _HubPageState();
}

class _HubPageState extends State<HubPage> with WidgetsBindingObserver {
  late final SiteRepository _repo;
  final _greeting = TextEditingController();
  Map<String, dynamic> _data = {}, _settings = {};
  String _scope = '', _siteUrl = '', _error = '', _notice = '';
  final _journal = GlobalKey(), _feed = GlobalKey();
  final _quick = TextEditingController();
  final _scroll = ScrollController();
  static int _previous = -1;
  int _tide = 0, _artRequest = 0;
  bool _sending = false, _artLoading = false;
  bool? _visible;
  String _selection = 'mix', _flow = 'all', _feedback = '', _artError = '';
  List<Map<String, dynamic>> _art = [];
  void _chooseTide() {
    final count = tideTitles.length;
    final skip = _previous >= 0 && _previous < count && count > 1;
    final draw = math.Random().nextInt(skip ? count - 1 : count);
    _previous = _tide = skip && draw >= _previous ? draw + 1 : draw;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final current = ModalRoute.isCurrentOf(context) ?? true;
    if (current && _visible == false) {
      _chooseTide();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load();
      });
    } else if (current && _visible == null) {
      final name = ModalRoute.of(context)?.settings.name ?? '';
      final fragment = Uri.tryParse(name)?.fragment;
      if (['picks', 'under-the-moon'].contains(fragment)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _jump(fragment == 'picks' ? _journal : _feed);
        });
      }
    }
    _visible = current;
  }

  void _jump(GlobalKey key) {
    final target = key.currentContext;
    if (target != null) {
      Scrollable.ensureVisible(
        target,
        alignment: .09,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 300),
      );
    }
  }

  List<Map<String, dynamic>> _articles = [];
  bool _loading = true;
  int _request = 0;
  RoomController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    _chooseTide();
    WidgetsBinding.instance.addObserver(this);
    _repo = SiteRepository(
      api: c.site as SiteDataService,
      storage: c.storage,
      site: () => c.settings.siteUrl,
      accountId: () => c.account?.id,
    );
    _scope = _repo.scope;
    _siteUrl = c.settings.siteUrl;
    c.addListener(_accountChanged);

    _load();
  }

  void _accountChanged() {
    if (!mounted) return;
    if (_scope != _repo.scope || _siteUrl != c.settings.siteUrl) {
      _scope = _repo.scope;
      _siteUrl = c.settings.siteUrl;
      _request++;
      _data = {};
      _settings = {};
      _greeting.clear();
      _quick.clear();
      _artRequest++;
      _art = [];
      _artError = _feedback = '';
      _artLoading = _sending = false;
      _articles = [];

      _load();
    }
    // Chat/workspace/voice changes are unrelated to this public preview. The
    // shell observes account details itself; only a different scope reloads it.
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        mounted &&
        ModalRoute.of(context)?.isCurrent == true) {
      _chooseTide();
      _load();
    }
  }

  @override
  void dispose() {
    _request++;

    c.removeListener(_accountChanged);
    WidgetsBinding.instance.removeObserver(this);
    _quick.dispose();
    _scroll.dispose();
    _greeting.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final ticket = ++_request;
    setState(() {
      _loading = true;
      _error = '';
    });
    final secondary = Future.wait([
      _loadSettings(ticket),
      _loadArticles(ticket),
    ]);
    try {
      if (_data.isEmpty) {
        final cached = await _repo.cached('/api/hub-preview?view=home');
        if (cached != null && mounted && ticket == _request) {
          setState(() {
            _data = mapOf(cached.data);
            _notice = cached.notice;
          });
        }
      }
      final result = await _repo
          .read('/api/hub-preview?view=home')
          .timeout(
            const Duration(seconds: 8),
            onTimeout: () => throw const ApiFailure('内容读取超时，请重试'),
          );
      if (!mounted || ticket != _request) return;
      if (result.data is! Map) throw const ApiFailure('中枢响应缺少预览数据');
      setState(() {
        _data = mapOf(result.data);
        _notice = result.notice;
      });
      await _loadArt();
    } catch (e) {
      if (mounted && ticket == _request) setState(() => _error = '$e');
    } finally {
      if (mounted && ticket == _request) setState(() => _loading = false);
    }
    await secondary;
  }

  Future<void> _loadSettings(int ticket) async {
    try {
      final result = await _repo
          .read('/api/settings')
          .timeout(const Duration(seconds: 8));
      if (mounted && ticket == _request) {
        setState(() => _settings = mapOf(result.data));
      }
    } catch (_) {
      if (mounted && ticket == _request && _settings.isEmpty) {
        setState(() {
          _settings = {'visitPopupContent': '弹窗内容暂时无法读取。'};
        });
      }
    }
  }

  Future<void> _loadArticles(int ticket) async {
    try {
      final doc = await _repo.read('/api/articles?page=1&limit=6&sort=latest');
      if (mounted && ticket == _request) {
        setState(() => _articles = rowsOf(doc.data));
      }
    } catch (_) {
      // The featured story remains available through the independent preview.
    }
  }

  Future<void> _enter(String value) async {
    final text = value.trim(), owner = c.scope;
    if (text.isNotEmpty) {
      if (c.loading || c.busy || c.generating) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: SiteText('房间正忙，请稍后重试')));
        return;
      }
      try {
        await c.saveComposerDraft(text, notify: true);
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: SiteText('草稿保存失败，请重试')));
        }
        return;
      }
    }
    if (mounted && c.scope == owner) widget.onGo('/room');
  }

  String tr(String zh, String en, String ja) =>
      switch (SiteLocaleScope.maybeOf(context)?.language) {
        'en' => en,
        'ja' => ja,
        _ => zh,
      };
  Future<void> _loadArt() async {
    final ticket = ++_artRequest;
    final category = _selection;
    final highlights = rowsOf(_data['highlights'])
        .map(editionHighlight)
        .toList();
    final gallery = mapOf(_data['gallery']);
    final defaults = category == 'mix';
    setState(() {
      _artError = '';
      _art = defaults ? highlights : [];
      _artLoading = false;
    });
    if (category == 'articles' ||
        (defaults && (highlights.isNotEmpty || gallery.isEmpty))) {
      return;
    }
    setState(() => _artLoading = true);
    try {
      final doc = await _repo.read(
        '/api/assets/gallery?page=1&limit=${defaults ? 3 : 4}&search=&category=${defaults ? "" : category}&sort=latest',
      );
      if (!mounted || ticket != _artRequest) return;
      final items = rowsOf(mapOf(doc.data)['assets']);
      setState(
        () => _art = items.isEmpty && defaults && gallery.isNotEmpty
            ? [editionHighlight(gallery)]
            : items,
      );
    } catch (e) {
      if (mounted && ticket == _artRequest) {
        setState(() {
          if (defaults && gallery.isNotEmpty) {
            _art = [editionHighlight(gallery)];
          } else {
            _artError = '$e';
          }
        });
      }
    } finally {
      if (mounted && ticket == _artRequest) setState(() => _artLoading = false);
    }
  }

  Future<void> _publish() async {
    final text = _quick.text.trim();
    if (text.isEmpty || _sending || c.account == null) return;
    final session = EditionSession(c);
    setState(() {
      _sending = true;
      _feedback = '';
    });
    try {
      final result = await session.request('POST', '/api/messages', {
        'content': text,
        'category': 'auto',
      });
      if (!mounted || !session.current) return;
      final pending =
          mapOf(result['moderation'])['status'] == 'pending' ||
          mapOf(result['data'])['status'] == 'pending';
      setState(() {
        _quick.clear();
        _feedback = pending ? '已提交，等待审核' : '已发布到月读广场';
        if (!pending) _flow = 'messages';
      });
      if (!pending) unawaited(_load());
    } catch (e) {
      if (mounted && session.current) setState(() => _feedback = '$e');
    } finally {
      if (mounted && session.current) setState(() => _sending = false);
    }
  }

  List<Map<String, dynamic>> get stories {
    final first = mapOf(_data['article']);
    final list = [..._articles];
    if (first.isEmpty) return list;
    final id = textOf(first, 'id');
    final match = list.where((e) => textOf(e, 'id') == id).firstOrNull;
    return [
      {...?match, ...first},
      ...list.where((e) => textOf(e, 'id') != id),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 980;
    final edge = editionEdge(width).clamp(0.0, 56.0);
    return NativeSiteShell(
      controller: c,
      title: '大厅',
      onGo: widget.onGo,
      onTheme: widget.onTheme,
      scrollController: _scroll,
      onRefresh: _load,
      fullBleed: true,
      child: EditionFeed(
        controller: c,
        onGo: widget.onGo,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            RepaintBoundary(
              child: HubHero(
                onGo: widget.onGo,
                onEnter: _enter,
                onDiscover: () => _jump(_journal),
              ),
            ),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1432),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(edge, wide ? 38 : 18, edge, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_notice.isNotEmpty) _status(_notice),
                      if (_error.isNotEmpty) _status(_error, error: true),
                      _selectionView(),
                      SizedBox(height: wide ? 50 : 34),
                      if (wide)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 2, child: _flowView()),
                            const SizedBox(width: 42),
                            Expanded(child: _places()),
                          ],
                        )
                      else ...[
                        _flowView(),
                        const SizedBox(height: 30),
                        _places(),
                      ],
                      EditionFooter(onGo: widget.onGo, scroll: _scroll),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _selectionView() {
    final items = stories;
    final link = switch (_selection) {
      'mix' => '/picks',
      'articles' => '/stage',
      _ => '/gallery?category=$_selection',
    };
    final more = TextButton.icon(
      style: TextButton.styleFrom(
        foregroundColor: SitePalette.of(context).muted,
        padding: EdgeInsets.zero,
      ),
      onPressed: () => widget.onGo(link),
      label: const SiteText(
        '查看全部',
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
      icon: const SiteIcon('arrowRight', size: 15),
      iconAlignment: IconAlignment.end,
    );
    final tabs = EditionTabs(
      labels: const {'mix': '推荐', 'articles': '文章', ...editionImageCategories},
      value: _selection,
      onChanged: (choice) {
        if (_selection != choice) {
          _selection = choice;
          _loadArt();
        }
      },
    );
    final tiles = <Widget>[
      if (_selection == 'mix' && _art.isNotEmpty && items.isNotEmpty)
        EditionTile(items.first),
      for (final image in _art.take(_selection == 'mix' ? 3 : 4))
        EditionTile(image, image: true),
      if (_art.isEmpty && ['mix', 'articles'].contains(_selection))
        for (final row in items.take(4)) EditionTile(row),
    ];
    return Column(
      key: _journal,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, box) => box.maxWidth < 820
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: EditionLabel(
                            '月下精选',
                            'sparkles',
                            color: SitePalette.of(context).coral,
                          ),
                        ),
                        more,
                      ],
                    ),
                    const SizedBox(height: 6),
                    tabs,
                  ],
                )
              : Row(
                  children: [
                    SizedBox(
                      width: 172,
                      child: EditionLabel(
                        '月下精选',
                        'sparkles',
                        color: SitePalette.of(context).coral,
                      ),
                    ),
                    Expanded(child: tabs),
                    more,
                  ],
                ),
        ),
        const SizedBox(height: 18),
        if (_artLoading || (_loading && tiles.isEmpty))
          const LinearProgressIndicator(minHeight: 2),
        if (_artError.isNotEmpty)
          _status(_artError, error: true)
        else if (tiles.isNotEmpty)
          EditionGrid(children: tiles)
        else if (!_artLoading && !_loading)
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              onPressed: () => widget.onGo(link),
              child: SiteText(_selection == 'articles' ? '主舞台' : '月读画廊'),
            ),
          ),
      ],
    );
  }

  Widget _quickPost() {
    final p = SitePalette.of(context);
    final signed = c.account != null && !c.sessionExpired;
    final hint = siteTranslate(context, '在月读广场分享近况…');
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.line),
      ),
      child: signed
          ? CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.enter, control: true):
                    _publish,
                const SingleActivator(LogicalKeyboardKey.enter, meta: true):
                    _publish,
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    key: const Key('hub-quick-post'),
                    controller: _quick,
                    enabled: !_sending,
                    decoration: InputDecoration.collapsed(hintText: hint)
                        .copyWith(counterText: ''),
                    maxLines: 2,
                    maxLength: 300,
                    onChanged: (_) {
                      if (_feedback.isNotEmpty) setState(() => _feedback = '');
                    },
                  ),
                  const SizedBox(height: 8),
                  ValueListenableBuilder(
                    valueListenable: _quick,
                    builder: (context, value, _) => Wrap(
                      spacing: 10,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      alignment: WrapAlignment.end,
                      children: [
                        Text(
                          '${value.text.characters.length} / 300',
                          style: TextStyle(fontSize: 12, color: p.muted),
                        ),
                        if (value.text.isEmpty)
                          TextButton.icon(
                            icon: const SiteIcon('image', size: 16),
                            onPressed: () => widget.onGo('/plaza?compose=1'),
                            label: const SiteText('发动态'),
                          ),
                        FilledButton.icon(
                          onPressed: _sending || value.text.trim().isEmpty
                              ? null
                              : _publish,
                          icon: const SiteIcon('send', size: 15),
                          label: const SiteText('快速留言'),
                        ),
                      ],
                    ),
                  ),
                  if (_feedback.isNotEmpty)
                    Semantics(liveRegion: true, child: SiteText(_feedback)),
                ],
              ),
            )
          : Row(
              children: [
                const SiteIcon('message', size: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(hint, style: TextStyle(color: p.muted)),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: FilledButton(
                    onPressed: () =>
                        widget.onGo(editionLoginPath('/hub#under-the-moon')),
                    child: const SiteText('快速留言'),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _flowView() {
    final p = SitePalette.of(context);
    final messages = rowsOf(_data['messages']);
    final tabs = EditionTabs(
      labels: const {'all': '全部', 'articles': '文章', 'messages': '广场'},
      value: _flow,
      onChanged: (f) => setState(() => _flow = f),
    );
    final articles = stories;
    return Column(
      key: _feed,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, box) => box.maxWidth < 330
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const EditionLabel('月读动态', 'message'),
                    const SizedBox(height: 10),
                    tabs,
                  ],
                )
              : Row(
                  children: [
                    const Expanded(child: EditionLabel('月读动态', 'message')),
                    Flexible(flex: 2, child: tabs),
                  ],
                ),
        ),
        const SizedBox(height: 16),
        if (_flow != 'articles') _quickPost(),
        if (_flow != 'messages') ...[
          for (final article in articles.take(_flow == 'all' ? 2 : 5))
            EditionStoryRow(article, home: true),
          if (!_loading && articles.isEmpty)
            TextButton(
              onPressed: () => widget.onGo('/editor'),
              child: const SiteText('写文章'),
            ),
        ],
        if (_flow != 'articles')
          for (final message in messages.take(_flow == 'all' ? 2 : 3))
            InkWell(
              onTap: () => widget.onGo('/plaza#msg-${message["id"]}'),
              child: Container(
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: p.line)),
                ),
                padding: const EdgeInsets.symmetric(vertical: 18),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SiteAvatar(
                      value: textOf(message, 'avatar'),
                      site: c.settings.siteUrl,
                      name: userDisplayName(message, prefix: 'author'),
                      size: 34,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  userDisplayName(message, prefix: 'author'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Text(
                                dateText(message['created_at']),
                                style: TextStyle(fontSize: 12, color: p.muted),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            textOf(message, 'content'),
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(height: 1.65, color: p.ink),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () =>
              widget.onGo(_flow == 'articles' ? '/stage' : '/plaza'),
          label: SiteText(_flow == 'articles' ? '全部文章' : '前往月读广场'),
          icon: const SiteIcon('arrowRight', size: 17),
          iconAlignment: IconAlignment.end,
        ),
      ],
    );
  }

  Widget _places() {
    final p = SitePalette.of(context);
    final pixel = mapOf(_data['pixel']);
    final art = SeasonalArt(p.season);
    final id = _tide + 1, pixelId = Uri.encodeComponent(textOf(pixel, 'id'));
    final version = Uri.encodeComponent(
      '${pixel["updated_at"] ?? pixel["created_at"] ?? pixel["id"]}',
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EditionLabel('漫游月读', 'compass', color: p.warning),
        const SizedBox(height: 20),
        EditionLinkCard(
          key: const Key('hub-tide'),
          title: editionText(context, tideTitles[_tide]),
          kicker:
              '${siteTranslate(context, "潮镜漫游")} · ${id.toString().padLeft(2, "0")}',
          art: Image.asset(
            'assets/edition/tide/tide-stop-$id.webp',
            fit: BoxFit.cover,
            cacheWidth: 840,
          ),
          onTap: () async {
            try {
              if (await openSiteLink(
                c.settings.siteUrl,
                'https://yachiyo.hk/roam/#$id',
              )) {
                return;
              }
            } catch (_) {}
            if (mounted) editionMessage(context, '链接打开失败');
          },
        ),
        const SizedBox(height: 14),
        EditionLinkCard(
          title: siteTranslate(context, '月光像素工坊'),
          kicker: 'Pixel studio',
          onTap: () => widget.onGo('/pixel'),
          art: pixel['pixels_base64'] != null || pixel['pixels'] != null
              ? HubPixelPreview(artwork: pixel)
              : EditionArtwork(
                  site: c.settings.siteUrl,
                  fallback: art.pixel,
                  url: pixelId.isEmpty
                      ? ''
                      : '/api/pixel-art/$pixelId/image.png?v=$version',
                ),
        ),
        const SizedBox(height: 26),
        const EditionLabel('与八千代聊天', 'moon'),
        const SizedBox(height: 14),
        TextField(
          key: const Key('hub-room-draft'),
          controller: _greeting,
          maxLength: 2000,
          textInputAction: TextInputAction.go,
          onSubmitted: _enter,
          decoration: InputDecoration(
            counterText: '',
            hintText: tr(
              '和八千代说点什么…',
              'Say something to Yachiyo…',
              '八千代に話しかけて…',
            ),
            prefixIcon: const Padding(
              padding: EdgeInsets.all(14),
              child: SiteIcon('message', size: 20),
            ),
            suffixIcon: Padding(
              padding: const EdgeInsets.all(5),
              child: IconButton.filled(
                onPressed: () => _enter(_greeting.text),
                tooltip: tr(
                  '带着这句话进入房间',
                  'Enter the room with your message',
                  'メッセージを持って部屋へ',
                ),
                icon: const SiteIcon('arrowRight', size: 20),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final text in [
              tr('今天好吗？', 'How are you?', '今日はどう？'),
              tr('聊聊天吧', 'Let’s chat', 'お話ししよう'),
              tr('鼓励我吧', 'Cheer me on', '応援して'),
            ])
              OutlinedButton.icon(
                onPressed: () => _enter(text),
                label: Text(text, style: const TextStyle(fontSize: 12)),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                ),
                icon: const SiteIcon('arrowUpRight', size: 13),
                iconAlignment: IconAlignment.end,
              ),
          ],
        ),
        if (announcementContent(_settings).isNotEmpty) ...[
          const SizedBox(height: 18),
          _announcement(),
        ],
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final item in const [
              ('/gallery', '图库'),
              ('/game', '游戏中心'),
              ('/drift', '星海来信'),
            ])
              TextButton.icon(
                key: item.$1 == '/drift' ? const Key('hub-letter') : null,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                ),
                onPressed: () => widget.onGo(item.$1),
                iconAlignment: IconAlignment.end,
                icon: const SiteIcon('arrowUpRight', size: 15),
                label: SiteText(item.$2),
              ),
          ],
        ),
      ],
    );
  }

  Widget _announcement() => Material(
    color: RoomStyle(context).surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: BorderSide(color: RoomStyle(context).line),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        leading: const Icon(CupertinoIcons.bell, size: 18),
        title: Row(
          children: [
            Flexible(
              child: SiteText(
                '月读公告',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: RoomStyle(context).muted),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                announcementContent(_settings) ==
                        textOf(_settings, 'siteAnnouncement').trim()
                    ? noticeSummary(announcementContent(_settings))
                    : textOf(_settings, 'visitPopupTitle'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        minTileHeight: 52,
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        enabled: _settings.isNotEmpty,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(left: 30, bottom: 20),
              child: SiteNotice(
                content: announcementContent(_settings),
                site: c.settings.siteUrl,
                onGo: widget.onGo,
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _status(String text, {bool error = false}) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: SiteCard(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Icon(
            error ? Icons.error_outline : Icons.cloud_off_outlined,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(text)),
          TextButton(onPressed: _load, child: const SiteText('重试')),
        ],
      ),
    ),
  );
}
