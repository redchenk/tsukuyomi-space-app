import 'package:flutter/material.dart';

import '../../core/site_localization.dart';
import '../../core/site_theme.dart';
import 'edition_actions.dart';
import 'edition_discovery_bar.dart';
import 'edition_widgets.dart';
import 'site_icon.dart';
import 'site_widgets.dart';

class EditionToolbar extends StatelessWidget {
  const EditionToolbar({
    super.key,
    required this.categories,
    required this.orders,
    required this.category,
    required this.order,
    required this.onCategory,
    required this.onOrder,
    required this.search,
    required this.hint,
    required this.onSearch,
    required this.onSubmit,
    this.plaza = false,
  });
  final Map<String, String> categories, orders;
  final String category, order, hint;
  final ValueChanged<String> onCategory, onOrder, onSearch;
  final VoidCallback onSubmit;
  final TextEditingController search;
  final bool plaza;
  @override
  Widget build(BuildContext context) {
    final p = SitePalette.of(context);
    final id = plaza ? 'plaza' : 'stage';
    return LayoutBuilder(
      builder: (ctx, box) {
        final scale = MediaQuery.textScalerOf(ctx).scale(14);
        final tabs = EditionTabs<String>(
          labels: categories,
          keys: {for (final k in categories.keys) k: Key('$id-category-$k')},
          value: category,
          onChanged: onCategory,
        );
        return EditionDiscoveryBar(
          id: id,
          tabs: tabs,
          search: search,
          hint: hint,
          onChanged: onSearch,
          onSubmit: onSubmit,
          sort: PopupMenuButton<String>(
            key: Key('$id-sort'),
            tooltip: siteTranslate(ctx, plaza ? '动态排序' : '文章排序'),
            position: PopupMenuPosition.under,
            onSelected: onOrder,
            itemBuilder: (ctx) => [
              for (final e in orders.entries)
                CheckedPopupMenuItem(
                  value: e.key,
                  key: Key('$id-sort-${e.key}'),
                  checked: e.key == order,
                  child: SiteText(e.value),
                ),
            ],
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: box.maxWidth < 390 ? box.maxWidth * .40 : 178,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 4,
                  vertical: 10,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SiteIcon('listFilter', size: 16, color: p.muted),
                    if (scale < 22 && box.maxWidth >= 270) ...[
                      const SizedBox(width: 6),
                      Flexible(
                        child: SiteText(
                          order == 'latest' ? '默认排序' : orders[order] ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: p.muted,
                            fontSize: box.maxWidth < 460 ? 13 : 14,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class EditionColumns extends StatelessWidget {
  const EditionColumns({
    super.key,
    required this.main,
    required this.sidebar,
    this.below = false,
  });
  final Widget main, sidebar;
  final bool below;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (box.maxWidth < 888 ||
          MediaQuery.textScalerOf(context).scale(14) > 20) {
        return below
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [main, const SizedBox(height: 24), sidebar],
              )
            : main;
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: main),
          SizedBox(width: box.maxWidth > 1090 ? 48 : 30),
          SizedBox(
            width: (box.maxWidth * .268).clamp(260.0, 336.0),
            child: sidebar,
          ),
        ],
      );
    },
  );
}

class EditionRanking extends StatelessWidget {
  const EditionRanking({super.key, required this.stories, required this.onGo});
  final List<Map<String, dynamic>> stories;
  final ValueChanged<String> onGo;
  @override
  Widget build(BuildContext context) {
    final p = SitePalette.of(context);
    int score(Map a) => editionInt(a['featured_score'] ?? a['like_count']);
    int pinned(Map a) => a['pinned_at'] == null || a['pinned_at'] == '' ? 0 : 1;
    final sorted = stories.indexed.toList()
      ..sort((a, b) {
        final top = pinned(b.$2).compareTo(pinned(a.$2));
        if (top != 0) return top;
        final rank = score(b.$2).compareTo(score(a.$2));
        return rank != 0 ? rank : a.$1.compareTo(b.$1);
      });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const EditionLabel('推荐阅读', 'sparkles'),
        const SizedBox(height: 12),
        if (stories.isNotEmpty)
          Material(
            color: p.surface,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(17),
              side: BorderSide(color: p.line),
            ),
            child: Column(
              children: [
                for (final (index, item) in sorted.take(3).indexed) ...[
                  if (index > 0)
                    Divider(
                      height: 1,
                      indent: 16,
                      endIndent: 16,
                      color: p.line,
                    ),
                  InkWell(
                    onTap: () => onGo(editionArticlePath(item.$2)),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 18,
                      ),
                      child: Row(
                        children: [
                          Text(
                            '0${index + 1}',
                            style: TextStyle(
                              color: index == 0 ? p.coral : p.cyan,
                              fontFamily: 'Outfit',
                              fontWeight: FontWeight.w700,
                              fontSize: 17,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              textOf(item.$2, 'title'),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: p.ink,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          SiteIcon('arrowUpRight', size: 15, color: p.muted),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        const SizedBox(height: 20),
        EditionLinkCard(
          art: Image.asset(
            'assets/images/navigation/wiki-study.webp',
            fit: BoxFit.cover,
            cacheWidth: 680,
          ),
          title: '月读百科',
          kicker: 'World guide',
          height: 146,
          onTap: () => onGo('/wiki'),
        ),
      ],
    );
  }
}
