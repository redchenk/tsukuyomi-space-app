import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/site_localization.dart';
import '../../core/site_theme.dart';
import '../room/room_controller.dart';
import 'edition_actions.dart';
import 'edition_content.dart';
import 'edition_widgets.dart';
import 'native_site_shell.dart';
import 'site_icon.dart';
import 'site_widgets.dart';

List<({Map<String, dynamic> row, bool image})> arrangeSpotlight(
  List<Map<String, dynamic>> articles,
  List<Map<String, dynamic>> art,
  String selection,
) {
  const positions = [0, 0, 1, 2, 4];
  final stories = articles.take(positions.length).toList();
  if (selection == 'stories' || art.isEmpty && selection != 'art') {
    return [for (final row in stories) (row: row, image: false)];
  }
  return [
    for (var i = 0; i < art.length; i++) ...[
      (row: art[i], image: true),
      if (selection == 'mix')
        for (var j = 0; j < stories.length; j++)
          if (math.min(positions[j], art.length - 1) == i)
            (row: stories[j], image: false),
    ],
  ];
}

class EditionLibraryPage extends StatefulWidget {
  const EditionLibraryPage({
    super.key,
    required this.controller,
    required this.path,
    required this.onGo,
    this.onTheme,
  });
  final RoomController controller;
  final String path;
  final ValueChanged<String> onGo;
  final VoidCallback? onTheme;
  @override
  State<EditionLibraryPage> createState() => _EditionLibraryPageState();
}

class _EditionLibraryPageState extends State<EditionLibraryPage> {
  RoomController get c => widget.controller;
  late EditionSession _session;
  bool get mine => Uri.parse(widget.path).path == '/mine';
  bool get signed => c.account != null && !c.sessionExpired;
  static const tabs = {'saved': '我的收藏', 'liked': '喜欢过的', 'works': '我的作品'};
  static const choices = {'mix': '全部', 'stories': '文章', 'art': '画作'};
  String tab = 'mix', error = '', artError = '';
  List<Map<String, dynamic>> articles = [], art = [], items = [];
  Map<String, dynamic> totals = {};
  bool loading = false;
  bool? _current;
  final scroll = ScrollController();
  int page = 1, pages = 1, ticket = 0;
  @override
  void initState() {
    super.initState();
    final q = Uri.parse(widget.path).queryParameters;
    if (mine) {
      tab = tabs.containsKey(q['tab']) ? q['tab']! : 'saved';
      page = editionInt(q['page'], 1).clamp(1, 100000);
    }
    c.addListener(_account);
    _reload();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final current = ModalRoute.isCurrentOf(context) ?? true;
    if (current && _current == false && mine) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _reload();
      });
    }
    _current = current;
  }

  void _account() {
    if (!_session.current ||
        (mine && !signed && (items.isNotEmpty || totals.isNotEmpty))) {
      totals = {};
      items = [];
      page = pages = 1;
      _reload();
    }
  }

  @override
  void dispose() {
    ticket++;
    c.removeListener(_account);
    scroll.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final request = ++ticket;
    final session = _session = EditionSession(c);
    bool valid() => mounted && request == ticket && session.current;
    setState(() {
      error = artError = '';
      loading = !mine || signed;
      if (mine) items = [];
    });
    if (mine && !signed) return;
    Future<void> readArt() async {
      try {
        final data = mapOf(
          await session.get(
            '/api/assets/gallery?page=1&limit=7&search=&category=&sort=latest',
          ),
        );
        if (valid()) setState(() => art = rowsOf(data['assets']));
      } catch (e) {
        if (valid()) setState(() => artError = '$e');
      }
    }

    Future<void> readStories() async {
      try {
        final data = await session.get(
          '/api/articles?limit=5&page=1&sort=featured',
        );
        if (valid()) setState(() => articles = rowsOf(data).take(5).toList());
      } catch (e) {
        if (valid()) setState(() => error = '$e');
      }
    }

    try {
      if (mine) {
        final data = mapOf(
          await session.get('/api/user/library?tab=$tab&page=$page'),
        );
        if (data['items'] is! List) throw const ApiFailure('作品暂时无法读取');
        if (valid()) {
          setState(() {
            items = rowsOf(data['items']);
            totals = mapOf(data['totals']);
            pages = math.max(1, editionInt(data['pages']));
            page = editionInt(data['page'], page).clamp(1, pages);
          });
        }
      } else {
        await Future.wait([readStories(), readArt()]);
      }
    } catch (e) {
      if (valid()) setState(() => error = '$e');
    } finally {
      if (valid()) setState(() => loading = false);
    }
  }

  void _select(String next, [int number = 1]) {
    if (tab == next && page == number) return;
    setState(() {
      tab = next;
      page = number;
    });
    if (mine) _reload();
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  Widget _blank(
    String heading,
    String detail,
    String label,
    VoidCallback act, {
    bool failed = false,
  }) => CustomPaint(
    foregroundPainter: mine
        ? EditionDashedOutline(SitePalette.of(context).line)
        : null,
    child: Container(
      constraints: BoxConstraints(minHeight: mine ? 315 : 0),
      decoration: mine
          ? BoxDecoration(
              color: SitePalette.of(context).surface,
              borderRadius: BorderRadius.circular(13),
            )
          : null,
      padding: EdgeInsets.symmetric(
        horizontal: 20,
        vertical: MediaQuery.sizeOf(context).width <= 680 ? 44 : 38,
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (failed)
            const SiteIcon('cloud', size: 30)
          else
            ClipOval(
              child: Image.asset(
                'assets/edition/portraits/fushi.webp',
                alignment: const Alignment(0, -.78),
                width: 76,
                height: 76,
                fit: BoxFit.cover,
                cacheWidth: 152,
              ),
            ),
          const SizedBox(height: 13),
          SiteText(
            heading,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 17,
              height: 1.5,
              fontWeight: FontWeight.bold,
            ),
          ),
          if (detail.isNotEmpty) ...[
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 344),
              child: SiteText(
                detail,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.8,
                  color: SitePalette.of(context).muted,
                ),
              ),
            ),
          ],
          const SizedBox(height: 18),
          if (mine && tab == 'works' && !failed)
            FilledButton.icon(
              onPressed: act,
              icon: const SiteIcon('penLine', size: 16),
              label: SiteText(label),
            )
          else
            OutlinedButton.icon(
              onPressed: act,
              iconAlignment: failed ? IconAlignment.start : IconAlignment.end,
              icon: SiteIcon(failed ? 'refresh' : 'arrowRight', size: 16),
              label: SiteText(label),
            ),
        ],
      ),
    ),
  );
  Widget _profile() {
    final p = SitePalette.of(context);
    final user = signed ? c.account : null;
    final width = MediaQuery.sizeOf(context).width;
    final compact =
        width <= 680 || MediaQuery.textScalerOf(context).scale(14) > 20;
    final avatar = SiteAvatar(
      key: const Key('library-avatar'),
      site: c.settings.siteUrl,
      value: user?.avatar ?? '',
      name: user?.displayName ?? '',
      fushiFallback: true,
      size: 56,
    );
    final identity = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          user?.displayName ?? siteTranslate(context, '月读旅人'),
          key: const Key('library-identity'),
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: p.ink,
            fontSize: 17,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 3),
        SiteText(
          signed ? '收藏、喜欢和公开发布的文章与图片' : '登录后即可同步收藏、喜欢与作品',
          style: TextStyle(color: p.muted, fontSize: 13.5, height: 1.8),
        ),
      ],
    );
    final counts = Wrap(
      spacing: width <= 375
          ? 6
          : compact
          ? 10
          : 12,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        TextButton.icon(
          style: TextButton.styleFrom(padding: EdgeInsets.zero),
          onPressed: () => widget.onGo(
            signed ? '/user' : editionLoginPath('/mine?tab=$tab&page=$page'),
          ),
          icon: SiteIcon(signed ? 'user' : 'arrowRight', size: 16),
          label: SiteText(signed ? '账号中心' : '登录'),
        ),
        for (final choice in const {
          'saved': '收藏',
          'liked': '喜欢',
          'works': '我的作品',
        }.entries)
          TextButton(
            key: ValueKey('library-count-${choice.key}'),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              minimumSize: const Size(42, 54),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: () => _select(choice.key),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${totals[choice.key] ?? (loading || error.isNotEmpty ? "—" : 0)}',
                  style: TextStyle(
                    color: p.ink,
                    fontSize: 20,
                    height: 1.4,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SiteText(
                  choice.value,
                  style: TextStyle(fontSize: 12, color: p.muted),
                ),
              ],
            ),
          ),
      ],
    );
    return Container(
      padding: compact
          ? EdgeInsets.all(width <= 375 ? 16 : 22)
          : const EdgeInsets.symmetric(horizontal: 24, vertical: 21),
      margin: const EdgeInsets.only(bottom: 24),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: p.line),
      ),
      child: compact
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                avatar,
                const SizedBox(height: 16),
                identity,
                const SizedBox(height: 16),
                Divider(height: 1, color: p.line),
                const SizedBox(height: 14),
                counts,
              ],
            )
          : Row(
              children: [
                avatar,
                const SizedBox(width: 16),
                Expanded(child: identity),
                const SizedBox(width: 16),
                Flexible(child: counts),
              ],
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = mine ? '我的月读' : '月下精选';
    final selection = arrangeSpotlight(articles, art, tab);
    final works = tab == 'works';
    final empty = switch (tab) {
      'liked' => ('还没有点过喜欢', '为喜欢的同人创作点亮爱心，它们会自动归档到这里。'),
      'works' => ('还没有发布作品', '在主舞台发布文章，或把画作上传到画廊。'),
      _ => ('还没有收藏任何作品', '点击作品卡片右上角的书签图标，即可把心仪的文章或画作留在这里。'),
    };
    return NativeSiteShell(
      controller: c,
      title: title,
      onGo: widget.onGo,
      onTheme: widget.onTheme,
      onRefresh: _reload,
      scrollController: scroll,
      child: EditionFeed(
        key: ValueKey((_session.owner, ticket)),
        controller: c,
        onGo: widget.onGo,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            EditionHeading(
              title,
              mine ? 'Personal Archive' : 'Curated Spotlight',
              actions: mine
                  ? FilledButton.icon(
                      onPressed: () => widget.onGo('/editor'),
                      icon: const SiteIcon('penLine', size: 16),
                      label: const SiteText('发起创作'),
                    )
                  : null,
            ),
            if (mine) _profile(),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 10,
              children: [
                EditionTabs(
                  labels: mine ? tabs : choices,
                  value: tab,
                  onChanged: _select,
                ),
                if (works && signed) ...[
                  TextButton(
                    onPressed: () => widget.onGo('/user?tab=articles'),
                    child: const SiteText('我的文章'),
                  ),
                  TextButton(
                    onPressed: () => widget.onGo('/gallery/manage'),
                    child: const SiteText('画廊管理'),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 20),
            if (loading) const LinearProgressIndicator(minHeight: 2),
            if (error.isNotEmpty && tab != 'art')
              _blank(
                mine ? '作品暂时无法读取' : '文章暂时没能加载',
                error,
                '重试',
                _reload,
                failed: true,
              ),
            if (artError.isNotEmpty && tab != 'stories')
              _blank('画作暂时无法读取', artError, '重试', _reload, failed: true),
            if (mine) ...[
              if (items.isNotEmpty && signed)
                EditionGrid(
                  children: [
                    for (final item in items)
                      EditionTile(
                        item['kind'] == 'image' ? editionHighlight(item) : item,
                        image: item['kind'] == 'image',
                        onLiked: (liked) {
                          if (!liked && tab == 'liked') _reload();
                        },
                        onSaved: (saved) {
                          if (!saved && tab == 'saved') _reload();
                        },
                      ),
                  ],
                )
              else if (!loading && error.isEmpty)
                _blank(
                  empty.$1,
                  empty.$2,
                  works ? '开始创作' : '去看看精选',
                  () => widget.onGo(works ? '/editor' : '/hub#picks'),
                ),
              if (signed && pages > 1)
                Padding(
                  padding: const EdgeInsets.only(top: 24),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        tooltip: siteTranslate(context, '上一页'),
                        onPressed: page > 1 && !loading
                            ? () => _select(tab, page - 1)
                            : null,
                        icon: const SiteIcon('chevronLeft'),
                      ),
                      Text('$page / $pages'),
                      IconButton(
                        tooltip: siteTranslate(context, '下一页'),
                        onPressed: page < pages && !loading
                            ? () => _select(tab, page + 1)
                            : null,
                        icon: const SiteIcon('chevronRight'),
                      ),
                    ],
                  ),
                ),
            ] else if (selection.isNotEmpty)
              EditionGrid(
                children: [
                  for (final tile in selection)
                    EditionTile(tile.row, image: tile.image),
                ],
              )
            else if (!loading && error.isEmpty && artError.isEmpty)
              _blank(
                tab == 'stories' ? '暂无精选文章' : '暂无精选画作',
                '',
                tab == 'stories' ? '阅读更多文章' : '浏览画廊',
                () => widget.onGo(tab == 'stories' ? '/stage' : '/gallery'),
              ),
          ],
        ),
      ),
    );
  }
}
