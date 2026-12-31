import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/site_localization.dart';
import '../../core/site_theme.dart';
import '../room/room_controller.dart';
import 'edition_data.dart';
import 'edition_widgets.dart';
import 'native_site_shell.dart';
import 'site_icon.dart';

typedef DirectoryLink = (String, String, String);

class EditionDirectoryPage extends StatefulWidget {
  const EditionDirectoryPage({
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
  State<EditionDirectoryPage> createState() => _EditionDirectoryPageState();
}

class _EditionDirectoryPageState extends State<EditionDirectoryPage> {
  final search = TextEditingController();
  String group = 'all';
  bool get compact => widget.path == '/online';
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void reset() {
    setState(() {
      search.clear();
      group = 'all';
    });
  }

  @override
  Widget build(BuildContext context) {
    final about = widget.path == '/about';
    final title = about
        ? '关于月读'
        : compact
        ? '正式站服务'
        : '全部页面';
    return NativeSiteShell(
      controller: widget.controller,
      title: title,
      onGo: widget.onGo,
      onTheme: widget.onTheme,
      child: about
          ? _about(context)
          : ListenableBuilder(
              listenable: widget.controller,
              builder: (context, _) => _directory(context, title),
            ),
    );
  }

  Widget _directory(BuildContext context, String title) {
    final c = widget.controller, p = SitePalette.of(context);
    final user = c.sessionExpired ? null : c.account;
    final entries = <String, List<DirectoryLink>>{};
    final query = search.text.toLowerCase().trim().split(RegExp(r'\s+'));
    for (final section in editionDirectory.entries) {
      if (section.key == '管理区域' && user?.isAdministrator != true) continue;
      final list = <DirectoryLink>[];
      for (final entry in section.value) {
        var item = entry;
        final path = item.$1;
        if (path == '/online' && compact) continue;
        if (path == '/roam/') {
          item = ('https://yachiyo.hk/roam/', item.$2, item.$3);
        }
        if (path == '/login' && user != null) {
          item = (
            '/users/${Uri.encodeComponent(user.username)}',
            'user',
            '个人主页',
          );
        }
        if (path == '/register' && user != null) continue;
        if ([
              '/admin/account-deletions',
              '/admin/play-testing',
            ].contains(path) &&
            user?.role != 'super_admin') {
          continue;
        }
        final words =
            '${siteTranslate(context, section.key)} ${item.$1} ${siteTranslate(context, item.$3)}'
                .toLowerCase();
        if (query.every(words.contains)) list.add(item);
      }
      if (list.isNotEmpty) entries[section.key] = list;
    }
    final visible = group == 'all' || !entries.containsKey(group)
        ? entries
        : {group: entries[group]!};
    final labels = <String, (String, int)>{
      'all': (
        siteTranslate(context, '全部'),
        entries.values.expand((l) => l).length,
      ),
      for (final s in entries.entries)
        s.key: (siteTranslate(context, s.key), s.value.length),
    };
    final width = MediaQuery.sizeOf(context).width;
    final large = MediaQuery.textScalerOf(context).scale(14) > 19;
    final sidebar = width > 920 && !large;
    final field = SizedBox(
      width: width <= 760 ? double.infinity : 310,
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): reset},
        child: Semantics(
          label: siteTranslate(context, '查找页面'),
          child: TextField(
            key: const Key('atlas-find'),
            controller: search,
            maxLength: 120,
            textInputAction: TextInputAction.search,
            style: TextStyle(fontSize: width <= 760 ? 16 : 14),
            decoration: InputDecoration(
              hintText: siteTranslate(context, '页面名称或路径'),
              counterText: '',
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 11),
              border: OutlineInputBorder(
                borderSide: BorderSide(color: p.line),
                borderRadius: BorderRadius.circular(60),
              ),
              enabledBorder: OutlineInputBorder(
                borderSide: BorderSide(color: p.line),
                borderRadius: BorderRadius.circular(60),
              ),
              focusedBorder: OutlineInputBorder(
                borderSide: BorderSide(color: p.accent, width: 2),
                borderRadius: BorderRadius.circular(60),
              ),
              prefixIconConstraints: const BoxConstraints(minWidth: 42),
              prefixIcon: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: SiteIcon('search', size: 17, color: p.muted),
              ),
              suffixIcon: search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: siteTranslate(context, '清空搜索'),
                      onPressed: reset,
                      icon: const SiteIcon('x'),
                    ),
            ),
            onChanged: (_) => setState(() => group = 'all'),
          ),
        ),
      ),
    );
    final nav = _navigation(labels, sidebar);
    final cover = !compact && group == 'all' && search.text.isEmpty;
    final columns = compact
        ? width <= 600 || large
              ? 1
              : width <= 920
              ? 2
              : 3
        : width <= 600 || large
        ? 1
        : width <= 1130
        ? 2
        : 3;
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (cover) _start(context),
        if (compact)
          LayoutBuilder(
            builder: (context, box) {
              final gap = box.maxWidth * .06;
              return Wrap(
                spacing: gap,
                runSpacing: 36,
                children: [
                  for (final section in visible.entries)
                    SizedBox(
                      width: (box.maxWidth - (columns - 1) * gap) / columns,
                      child: _section(context, section, 1),
                    ),
                ],
              );
            },
          )
        else
          for (final section in visible.entries) ...[
            if (cover || section.key != visible.keys.first)
              const SizedBox(height: 34),
            _section(context, section, columns),
          ],
        if (visible.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 48),
            child: Column(
              children: [
                SiteIcon('search', size: 26, color: p.muted),
                const SizedBox(height: 18),
                const SiteText('没有匹配的页面'),
                const SizedBox(height: 18),
                FilledButton(onPressed: reset, child: const SiteText('显示全部')),
              ],
            ),
          ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EditionHeading(
          title,
          compact ? 'Tsukuyomi Links' : 'Space Map',
          stackBelow: width <= 760 ? double.infinity : 500,
          actions: compact ? null : field,
        ),
        if (compact)
          body
        else if (sidebar)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: (width * .168).clamp(202, 242), child: nav),
              SizedBox(width: (width * .045).clamp(32, 66)),
              Expanded(child: body),
            ],
          )
        else ...[
          nav,
          const SizedBox(height: 24),
          body,
        ],
      ],
    );
  }

  Widget _navigation(Map<String, (String, int)> labels, bool sidebar) {
    final p = SitePalette.of(context);
    final current = labels.containsKey(group) ? group : 'all';
    final options = <Widget>[
      for (final option in labels.entries)
        Builder(
          builder: (ctx) {
            final active = option.key == current;
            final (title, count) = option.value;
            final tint = active ? p.onPrimary : p.muted;
            return Semantics(
              button: true,
              selected: active,
              child: Material(
                color: active ? p.primary : Colors.transparent,
                borderRadius: BorderRadius.circular(sidebar ? 12 : 32),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: ValueKey('atlas-group-${option.key}'),
                  onTap: () {
                    setState(() => group = option.key);
                    if (!sidebar) {
                      final scroll = Scrollable.maybeOf(
                        ctx,
                        axis: Axis.horizontal,
                      );
                      final object = ctx.findRenderObject();
                      if (scroll != null && object != null) {
                        scroll.position.ensureVisible(
                          object,
                          alignment: .5,
                          duration: MediaQuery.disableAnimationsOf(ctx)
                              ? Duration.zero
                              : const Duration(milliseconds: 180),
                        );
                      }
                    }
                  },
                  child: Container(
                    constraints: BoxConstraints(minHeight: sidebar ? 49 : 42),
                    padding: EdgeInsets.symmetric(
                      horizontal: sidebar ? 16 : 14,
                      vertical: 8,
                    ),
                    child: Row(
                      mainAxisSize: sidebar
                          ? MainAxisSize.max
                          : MainAxisSize.min,
                      children: [
                        if (sidebar)
                          Expanded(
                            child: Text(
                              title,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: tint,
                              ),
                            ),
                          )
                        else
                          Text(
                            title,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: tint,
                            ),
                          ),
                        const SizedBox(width: 15),
                        Text(
                          '$count',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: tint,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
    ];
    return sidebar
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 4,
            children: options,
          )
        : SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(spacing: 4, children: options),
          );
  }

  Widget _section(
    BuildContext context,
    MapEntry<String, List<DirectoryLink>> section,
    int columns,
  ) {
    final p = SitePalette.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final gap = width <= 1130 ? 20.0 : 32.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SiteText(
          section.key,
          style: TextStyle(
            fontSize: 21,
            height: 1.45,
            color: p.ink,
            fontWeight: FontWeight.w700,
          ),
        ),
        SizedBox(height: compact ? 16 : 9),
        LayoutBuilder(
          builder: (ctx, box) {
            final itemWidth = (box.maxWidth - (columns - 1) * gap) / columns;
            return Wrap(
              spacing: gap,
              children: [
                for (final item in section.value)
                  SizedBox(width: itemWidth, child: _link(context, item)),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _link(BuildContext context, DirectoryLink item) {
    final p = SitePalette.of(context);
    final path = item.$1 == 'https://yachiyo.hk/roam/' ? '/roam/' : item.$1;
    final outside = const {'/rss.xml', '/agent-os', '/roam/'}.contains(path);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: ValueKey('atlas-link-$path'),
        onTap: () => widget.onGo(item.$1),
        child: Container(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: p.line)),
          ),
          padding: EdgeInsets.symmetric(
            vertical: MediaQuery.sizeOf(context).width <= 600 ? 12 : 16,
          ),
          child: Row(
            children: [
              if (!compact) ...[
                SiteIcon(item.$2, size: 18, color: p.muted),
                const SizedBox(width: 14),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SiteText(
                      item.$3,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        height: 1.5,
                        color: p.ink,
                      ),
                    ),
                    if (!compact) ...[
                      const SizedBox(height: 2),
                      Text(
                        path,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w400,
                          letterSpacing: .26,
                          height: 1.48,
                          color: p.muted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 14),
              SiteIcon(
                outside ? 'arrowUpRight' : 'chevronRight',
                color: p.muted,
                size: 16,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _start(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final inset = (width * .025).clamp(20.0, 34.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Stack(
        children: [
          Positioned.fill(
            child: Image.asset(
              'assets/edition/walk/town.webp',
              fit: BoxFit.cover,
              cacheWidth: 1500,
            ),
          ),
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Color(0xd90e162e),
                    Color(0xba15213a),
                    Colors.transparent,
                  ],
                  stops: [0, .28, .88],
                  begin: Alignment(-1, .08),
                  end: Alignment(1, -.08),
                ),
              ),
            ),
          ),
          Container(
            constraints: BoxConstraints(
              minHeight: width <= 760 ? 170 : (width * .15).clamp(180, 220),
            ),
            alignment: Alignment.bottomLeft,
            padding: EdgeInsets.all(inset),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                SiteText(
                  '从这里出发',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: (width * .024).clamp(23, 36),
                    height: 1.45,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: width <= 600 ? 16 : 22,
                  runSpacing: 8,
                  children: [
                    for (final item in const [
                      ('/room/settings', 'settings', '房间设置'),
                      ('/editor', 'penLine', '创作'),
                      ('/download', 'download', '下载'),
                      ('/user', 'user', '我的'),
                    ])
                      InkWell(
                        onTap: () => widget.onGo(item.$1),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 36),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SiteIcon(item.$2, color: Colors.white, size: 16),
                              const SizedBox(width: 9),
                              Flexible(
                                child: SiteText(
                                  item.$3,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w500,
                                    shadows: [
                                      Shadow(
                                        color: Colors.black87,
                                        blurRadius: 3,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _about(BuildContext context) {
    final p = SitePalette.of(context);
    final cover = ClipRRect(
      borderRadius: BorderRadius.circular(15),
      child: Image.asset(
        'assets/edition/walk/gate.webp',
        cacheWidth: 1280,
        fit: BoxFit.cover,
        semanticLabel: siteTranslate(context, '暮色中的鸟居和浅湖上的灯笼'),
      ),
    );
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (heading, copy) in const [
          (
            '灯亮起来的时候，就能找到彼此。',
            '月读空间是《超时空辉夜姬！》的非官方同人社区。你可以在主舞台读一篇故事，在画廊分享一幅画，或是打开八千代的房间，聊聊今天。',
          ),
          (
            '在月读留下什么',
            '写下观影手记，画一间像素小屋，或向星海投递一封信。喜欢的作品可以先收藏，下次从「我的月读」接着看。公开发布前，请检查署名、图片授权和正文里的个人信息。',
          ),
          (
            '资料和图像',
            '感谢原作团队和每一位分享作品、校对资料的读者。作品与角色版权归各自的权利人所有。百科中的出处可在资料索引查阅，房间内的 AI 对话属于生成内容。',
          ),
        ]) ...[
          SiteText(
            heading,
            style: TextStyle(
              fontSize: heading.startsWith('灯')
                  ? (MediaQuery.sizeOf(context).width * .022).clamp(21, 32)
                  : 17,
              color: p.ink,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          SiteText(
            copy,
            style: TextStyle(fontSize: 15, height: 1.9, color: p.muted),
          ),
          const SizedBox(height: 22),
        ],
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            FilledButton.icon(
              icon: const SiteIcon('compass', size: 16),
              onPressed: () => widget.onGo('/reality'),
              label: const SiteText('项目与致谢'),
            ),
            OutlinedButton.icon(
              icon: const SiteIcon('arrowRight', size: 16),
              iconAlignment: IconAlignment.end,
              onPressed: () => widget.onGo('/hub'),
              label: const SiteText('进入中枢大厅'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          children: [
            for (final item in const [
              ('/pages', '全部页面'),
              ('/privacy', '隐私政策'),
              ('/wiki?chapter=references', '资料索引'),
              ('/online', '正式站服务'),
            ])
              TextButton(
                onPressed: () => widget.onGo(item.$1),
                child: SiteText(item.$2),
              ),
          ],
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const EditionHeading('关于月读', 'About Tsukuyomi'),
        LayoutBuilder(
          builder: (context, box) => MediaQuery.sizeOf(context).width <= 760
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AspectRatio(aspectRatio: 1.62, child: cover),
                    const SizedBox(height: 19),
                    body,
                  ],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: SizedBox(height: 540, child: cover)),
                    const SizedBox(width: 42),
                    Expanded(child: body),
                  ],
                ),
        ),
      ],
    );
  }
}
