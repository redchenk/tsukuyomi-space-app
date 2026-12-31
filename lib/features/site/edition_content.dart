import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/season_theme.dart';
import '../../core/site_localization.dart';
import '../../core/site_theme.dart';
import 'edition_actions.dart';
import 'native_gallery_details.dart';
import 'reader_photo.dart';
import 'site_icon.dart';
import 'site_widgets.dart';

/// Follow utils/reading.js. Excerpts and word_count are not reading times.
int? editionReadingMinutes(Map article, {String? text}) {
  if (text != null && text.trim().isNotEmpty) {
    final cjk = RegExp(r'[\u3040-\u30ff\u3400-\u9fff]');
    final count = cjk.allMatches(text).length;
    final words = RegExp(
      r'[\p{L}\p{N}]+',
      unicode: true,
    ).allMatches(text.replaceAll(cjk, ' ')).length;
    return math.max(1, (count / 350 + words / 220).ceil());
  }
  final match = RegExp(
    r'^(\d+(?:\.\d+)?)\s*(?:min(?:ute)?s?|分钟|分)?$',
    caseSensitive: false,
  ).firstMatch(textOf(article, 'read_time').trim());
  final minutes = double.tryParse(match?.group(1) ?? '');
  return minutes != null && minutes.isFinite && minutes > 0
      ? minutes.ceil()
      : null;
}

String editionReadingTime(BuildContext context, Map article, {String? text}) {
  final minutes = editionReadingMinutes(article, text: text);
  if (minutes == null) return '';
  return switch (SiteLocaleScope.maybeOf(context)?.language) {
    'en' => '$minutes min read',
    'ja' => '約 $minutes 分',
    _ => '约 $minutes 分钟',
  };
}

const editionImageCategories = {
  'illustration': '插画',
  'scene': '场景',
  'still': '剧照',
};
String editionImageCategory(Map row) {
  final meta = mapOf(row['metadata']);
  final key = textOf(meta, 'category');
  if (editionImageCategories.containsKey(key)) {
    return editionImageCategories[key]!;
  }
  final tags = meta['tags'];
  final words = '$key $tags ${meta["title"]} ${meta["fileName"]}'.toLowerCase();
  if (RegExp(r'剧照|截图|截屏|screenshot|\bstill\b').hasMatch(words)) return '剧照';
  if (RegExp('场景|风景|背景|夜景|scene').hasMatch(words)) return '场景';
  if (RegExp('插画|绘画|同人绘|立绘|illustration').hasMatch(words)) return '插画';
  if (RegExp('壁纸|wallpaper').hasMatch(words)) return '壁纸';
  return tags is List && tags.isNotEmpty ? '${tags.first}' : '图片';
}

Map<String, dynamic> editionHighlight(Map<String, dynamic> row) => {
  ...row,
  'metadata': {
    for (final key in ['title', 'category', 'tags'])
      if (row[key] != null) key: row[key],
    ...mapOf(row['metadata']),
  },
  'owner_username': row['owner_username'] ?? row['username'],
  'owner_nickname': row['owner_nickname'] ?? row['author'],
  'owner_avatar_url': row['owner_avatar_url'] ?? row['avatar'],
};

class EditionArtwork extends StatelessWidget {
  const EditionArtwork({
    super.key,
    required this.site,
    required this.fallback,
    this.url = '',
    this.alignment = Alignment.center,
    this.fit = BoxFit.cover,
  });
  final String site, url, fallback;
  final Alignment alignment;
  final BoxFit fit;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final width = (box.maxWidth.isFinite
          ? box.maxWidth
          : MediaQuery.sizeOf(context).width);
      // A landscape cover loses its sides in a square thumbnail.
      // Decode enough vertical detail for the cropped image.
      final decodeWidth = fit == BoxFit.cover && box.hasBoundedHeight
          ? math.max(width, box.maxHeight * 16 / 9)
          : width;
      final cache = (decodeWidth * MediaQuery.devicePixelRatioOf(context))
          .ceil()
          .clamp(1, 1920);
      Widget local() => Image.asset(
        fallback,
        fit: fit,
        alignment: alignment,
        cacheWidth: cache,
        width: double.infinity,
        excludeFromSemantics: true,
      );
      if (url.trim().isEmpty) return local();
      final preview = artworkPreview(url.trim(), cache, large: true);
      final relative = Uri.tryParse(preview);
      final target = relative == null
          ? null
          : endpointUri(site).resolveUri(relative);
      if (target == null ||
          !['https', 'http'].contains(target.scheme) ||
          target.host.isEmpty ||
          target.userInfo.isNotEmpty) {
        return local();
      }
      return Image.network(
        '$target',
        fit: fit,
        alignment: alignment,
        cacheWidth: cache,
        width: double.infinity,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => preview == url.trim()
            ? local()
            : Image.network(
                '${endpointUri(site).resolve(url.trim())}',
                fit: fit,
                alignment: alignment,
                cacheWidth: cache,
                width: double.infinity,
                excludeFromSemantics: true,
                errorBuilder: (_, _, _) => local(),
              ),
      );
    },
  );
}

class EditionTopic extends StatelessWidget {
  const EditionTopic(
    this.label, {
    super.key,
    this.sea = false,
    this.neutral = false,
    this.gold = false,
    this.onTap,
  });
  final String label;
  final bool sea, gold, neutral;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final p = SitePalette.of(context),
        color = neutral
            ? p.muted
            : sea
            ? p.cyan
            : gold
            ? p.warning
            : p.coral;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 108),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          color: color.withValues(alpha: .075),
        ),
        child: SiteText(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11,
            height: 1.45,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ),
    );
  }
}

class EditionGrid extends StatelessWidget {
  const EditionGrid({super.key, required this.children, this.columns});
  final List<Widget> children;
  final int? columns;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final gap = box.maxWidth < 700 ? 12.0 : 20.0;
      final count =
          columns ??
          (box.maxWidth < 260
              ? 1
              : box.maxWidth < 680
              ? 2
              : box.maxWidth < 930
              ? 3
              : 4);
      final width = (box.maxWidth - gap * (count - 1)) / count;
      return Wrap(
        spacing: gap,
        runSpacing: gap + 8,
        children: [
          for (final item in children) SizedBox(width: width, child: item),
        ],
      );
    },
  );
}

class EditionActionButton extends StatelessWidget {
  const EditionActionButton(
    this.icon,
    this.label, {
    super.key,
    this.onTap,
    this.text = '',
    this.active = false,
    this.overlay = false,
    this.size = 16,
  });
  final String icon, label, text;
  final double size;
  final VoidCallback? onTap;
  final bool active, overlay;
  @override
  Widget build(BuildContext context) {
    final p = SitePalette.of(context);
    final color = overlay
        ? (active ? p.ink : Colors.white)
        : active
        ? p.coral
        : p.muted;
    return Tooltip(
      message: siteTranslate(context, label),
      child: Semantics(
        button: true,
        selected: active,
        child: Material(
          color: overlay
              ? active
                    ? p.surface
                    : const Color(0xa0172035)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(28),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Container(
              constraints: BoxConstraints(
                minWidth: overlay
                    ? 44
                    : text.isEmpty
                    ? 34
                    : 30,
                minHeight: overlay ? 44 : 34,
              ),
              alignment: Alignment.center,
              padding: EdgeInsets.symmetric(horizontal: overlay ? 6 : 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (active && ['heart', 'bookmark'].contains(icon))
                    Icon(
                      icon == 'heart' ? Icons.favorite : Icons.bookmark_rounded,
                      size: size,
                      color: color,
                    )
                  else
                    SiteIcon(icon, size: size, color: color),
                  if (text.isNotEmpty) ...[
                    const SizedBox(width: 4),
                    Text(
                      text,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: color,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String editionCount(dynamic count) {
  final n = editionInt(count);
  return n < 1000
      ? '$n'
      : n < 1000000
      ? '${(n / 1000).toStringAsFixed(n < 10000 ? 1 : 0)}k'
      : '${(n / 1000000).toStringAsFixed(1)}m';
}

class EditionReaction extends StatelessWidget {
  const EditionReaction(
    this.item, {
    super.key,
    this.image = false,
    this.save = false,
    this.overlay = false,
    this.onChanged,
  });
  final Map item;
  final bool image, save, overlay;
  final ValueChanged<bool>? onChanged;
  @override
  Widget build(BuildContext context) {
    final feed = EditionFeed.of(context);
    final key = (image: image, id: textOf(item, 'id'));
    final state = feed.entry(key, item);
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final active = save ? state.saved : state.liked;
        return EditionActionButton(
          save ? 'bookmark' : 'heart',
          save
              ? (active
                    ? '取消收藏'
                    : image
                    ? '收藏图片'
                    : '收藏文章')
              : (active ? '取消点赞' : '点赞'),
          text: save ? '' : editionCount(state.likes),
          active: active,
          overlay: overlay,
          size: save ? 17 : 16,
          onTap: state.pending
              ? null
              : () => feed.toggle(
                  context,
                  key,
                  save: save,
                  destination: image
                      ? '/gallery?image=${Uri.encodeComponent(key.id)}'
                      : editionArticlePath(item),
                  onChanged: onChanged,
                ),
        );
      },
    );
  }
}

Future<void> editionStoryPeek(BuildContext context, Map row) async {
  final actions = EditionFeed.of(context), p = SitePalette.of(context);
  final read = await showDialog<bool>(
    context: context,
    builder: (context) => Dialog(
      backgroundColor: p.surface,
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.all(18),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 630),
        child: Stack(
          children: [
            SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (textOf(row, 'cover_image').isNotEmpty)
                    AspectRatio(
                      aspectRatio: 2.05,
                      child: EditionArtwork(
                        site: actions.session.site,
                        url: textOf(row, 'cover_image'),
                        fallback: SeasonalArt(p.season).article,
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        EditionTopic(textOf(row, 'category', '文章')),
                        const SizedBox(height: 12),
                        Text(
                          textOf(row, 'title'),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 24,
                            color: p.ink,
                          ),
                        ),
                        if (textOf(row, 'excerpt').isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Text(
                            plainText(textOf(row, 'excerpt')),
                            style: TextStyle(height: 1.8, color: p.muted),
                          ),
                        ],
                        const SizedBox(height: 22),
                        FilledButton.icon(
                          onPressed: () => Navigator.pop(context, true),
                          label: const SiteText('阅读全文'),
                          icon: const SiteIcon('arrowRight', size: 16),
                          iconAlignment: IconAlignment.end,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              top: 10,
              right: 10,
              child: EditionActionButton(
                'x',
                '关闭',
                overlay: true,
                onTap: () => Navigator.pop(context),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  if (read == true && context.mounted && actions.current) {
    actions.onGo(editionArticlePath(row));
  }
}

class EditionTile extends StatelessWidget {
  const EditionTile(
    this.row, {
    super.key,
    this.image = false,
    this.onOpen,
    this.previewKey,
    this.onComment,
    this.onSaved,
    this.onLiked,
    this.tools,
    this.onTag,
  });
  final Map<String, dynamic> row;
  final bool image;
  final VoidCallback? onOpen, onComment;
  final Key? previewKey;
  final ValueChanged<bool>? onSaved, onLiked;
  final ValueChanged<String>? onTag;
  final Widget? tools;
  @override
  Widget build(BuildContext context) {
    final actions = EditionFeed.of(context),
        p = SitePalette.of(context),
        c = actions.c;
    final id = Uri.encodeComponent(textOf(row, 'id'));
    final path = image ? '/gallery?image=$id' : editionArticlePath(row);
    final open = onOpen ?? () => actions.onGo(path);
    final meta = mapOf(row['metadata']);
    final hidden = image && meta['galleryListing'] == 'hidden';
    final title = image ? galleryImageTitle(row) : textOf(row, 'title');
    final author = image
        ? galleryUploaderName(row)
        : userDisplayName(row, prefix: 'author', fallback: '月下旅人');
    final username = textOf(row, image ? 'owner_username' : 'author_username');
    final tag = image
        ? editionImageCategory(row)
        : textOf(row, 'category', '文章');
    final compact = MediaQuery.sizeOf(context).width < 768;
    final canReact = !hidden && id.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Focus(
          key: previewKey,
          skipTraversal: true,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(compact ? 10 : 16),
            child: AspectRatio(
              aspectRatio: 1.235,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(
                    color: p.soft,
                    child: InkWell(
                      onTap: open,
                      child: Semantics(
                        label: title,
                        child:
                            image &&
                                galleryImageUrls(
                                  row,
                                  c.settings.siteUrl,
                                ).isNotEmpty
                            ? NativeGalleryImage(
                                asset: row,
                                site: c.settings.siteUrl,
                                cookie: c.site.cookie,
                                fit: BoxFit.cover,
                                height: null,
                              )
                            : EditionArtwork(
                                site: c.settings.siteUrl,
                                url: image ? '' : textOf(row, 'cover_image'),
                                fallback: image
                                    ? SeasonalArt(p.season).gallery
                                    : SeasonalArt(p.season).article,
                              ),
                      ),
                    ),
                  ),
                  if (canReact)
                    Positioned(
                      top: 8,
                      right: 8,
                      child: EditionReaction(
                        row,
                        image: image,
                        save: true,
                        overlay: true,
                        onChanged: onSaved,
                      ),
                    ),
                  if (!image)
                    Positioned(
                      bottom: compact ? 6 : 12,
                      right: compact ? 6 : 12,
                      child: EditionActionButton(
                        'eye',
                        '快速预览',
                        text: compact ? '' : siteTranslate(context, '快速预览'),
                        overlay: true,
                        onTap: () => editionStoryPeek(context, row),
                      ),
                    ),
                  if (hidden)
                    Positioned(
                      top: 8,
                      left: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: p.surface,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const SiteText(
                          '已隐藏',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        InkWell(
          onTap: open,
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: compact ? 14 : 16,
              height: 1.5,
              color: p.ink,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        LayoutBuilder(
          builder: (context, box) {
            final tight =
                box.maxWidth < 162 ||
                MediaQuery.textScalerOf(context).scale(13) > 16;
            final credits = Row(
              children: [
                if (tag.isNotEmpty) ...[
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: box.maxWidth * .38),
                    child: EditionTopic(
                      tag,
                      sea: ['场景', '图片', '壁纸'].contains(tag),
                      gold: tag == '剧照',
                      onTap: onTag == null ? null : () => onTag!(tag),
                    ),
                  ),
                  const SizedBox(width: 5),
                ],
                Expanded(
                  flex: 1,
                  child: InkWell(
                    onTap: username.isEmpty
                        ? null
                        : () => actions.onGo(
                            '/users/${Uri.encodeComponent(username)}',
                          ),
                    child: Text(
                      author,
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                      style: TextStyle(fontSize: 12, color: p.muted),
                    ),
                  ),
                ),
              ],
            );
            final actionsRow = Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (canReact) ...[
                  EditionReaction(row, image: image, onChanged: onLiked),
                  EditionActionButton(
                    'message',
                    '评论',
                    size: 15,
                    text: editionCount(row['comment_count']),
                    onTap:
                        onComment ??
                        () => actions.onGo(
                          image
                              ? '$path&discussion=1'
                              : '$path#article-comments',
                        ),
                  ),
                ],
              ],
            );
            if (tight) {
              return Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [credits, actionsRow],
                ),
              );
            }
            return Row(
              children: [
                Expanded(child: credits),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: box.maxWidth * .5),
                  child: FittedBox(fit: BoxFit.scaleDown, child: actionsRow),
                ),
              ],
            );
          },
        ),
        ?tools,
      ],
    );
  }
}

class EditionStoryRow extends StatelessWidget {
  const EditionStoryRow(
    this.article, {
    super.key,
    this.home = false,
    this.level = 0,
    this.featured = false,
    this.trailing,
    this.onCategory,
    this.onSaved,
    this.onLiked,
  });
  final Map<String, dynamic> article;
  final bool home, featured;
  final int level;
  final Widget? trailing;
  final ValueChanged<String>? onCategory;
  final ValueChanged<bool>? onSaved, onLiked;
  @override
  Widget build(BuildContext context) {
    final actions = EditionFeed.of(context), p = SitePalette.of(context);
    final path = editionArticlePath(article);
    final user = userDisplayName(article, prefix: 'author', fallback: '月下旅人');
    final username = textOf(article, 'author_username');
    final tag = textOf(article, 'category');
    final excerpt = plainText(textOf(article, 'excerpt'));
    final cover = textOf(article, 'cover_image');
    final date = dateText(
      article['published_at'] ??
          article['created_at'] ??
          article['publish_date'],
    );
    final userLevel = level > 0 ? level : editionInt(article['author_level']);
    void go() => actions.onGo(path);
    return LayoutBuilder(
      builder: (context, box) {
        final compact = box.maxWidth < 590;
        final size = compact
            ? math.min(100.0, box.maxWidth * .28)
            : math.min(226.0, box.maxWidth * .26);
        final photo = cover.isEmpty
            ? null
            : InkWell(
                onTap: go,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: size,
                    height: compact ? size * .96 : size * .66,
                    child: EditionArtwork(
                      site: actions.session.site,
                      url: cover,
                      fallback: SeasonalArt(p.season).article,
                    ),
                  ),
                ),
              );
        final byline = DefaultTextStyle.merge(
          style: TextStyle(fontSize: 12, height: 1.5, color: p.muted),
          child: Wrap(
            spacing: 9,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              InkWell(
                onTap: username.isEmpty
                    ? null
                    : () => actions.onGo(
                        '/users/${Uri.encodeComponent(username)}',
                      ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SiteAvatar(
                      value: textOf(article, 'author_avatar'),
                      name: user,
                      site: actions.session.site,
                      size: 26,
                      journal: true,
                    ),
                    const SizedBox(width: 6),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: compact ? 97 : 178),
                      child: Text(
                        user,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: p.ink,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (userLevel > 0 && MediaQuery.sizeOf(context).width >= 768)
                NativeUserLevelBadge(
                  level: userLevel,
                  compact: true,
                  showTitle: false,
                ),
              if (tag.isNotEmpty)
                EditionTopic(
                  tag,
                  sea: RegExp('评论|考察|分析|设定').hasMatch(tag),
                  onTap: onCategory == null ? null : () => onCategory!(tag),
                ),
              if (article['pinned_at'] != null)
                const EditionTopic('精选', gold: true),
              if (date.isNotEmpty && MediaQuery.sizeOf(context).width >= 768)
                Text(date),
              if (!home && !compact && editionReadingMinutes(article) != null)
                Text(editionReadingTime(context, article)),
            ],
          ),
        );
        final text = InkWell(
          onTap: go,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                textOf(article, 'title'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: p.ink,
                  fontSize: compact
                      ? 16.6
                      : featured
                      ? 24
                      : 21,
                  height: compact ? 1.55 : 1.4,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (excerpt.isNotEmpty) ...[
                SizedBox(height: compact ? 5 : 6),
                Text(
                  excerpt,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    height: 1.64,
                    fontSize: compact ? 13 : 15,
                    color: p.muted,
                  ),
                ),
              ],
            ],
          ),
        );
        final copy = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            byline,
            SizedBox(height: compact ? 9 : 10),
            text,
          ],
        );
        final reactions = Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  spacing: compact ? 9 : 15,
                  children: [
                    EditionReaction(article, onChanged: onLiked),
                    EditionActionButton(
                      'message',
                      '评论',
                      text: editionCount(article['comment_count']),
                      onTap: () => actions.onGo('$path#article-comments'),
                    ),
                    EditionActionButton(
                      'eye',
                      '快速预览',
                      text: box.maxWidth < 310
                          ? ''
                          : siteTranslate(context, '快速预览'),
                      onTap: () => editionStoryPeek(context, article),
                    ),
                    if (!home && !compact)
                      EditionActionButton(
                        'book',
                        '阅读',
                        text: editionCount(article['view_count']),
                        onTap: go,
                      ),
                  ],
                ),
              ),
            ),
            EditionReaction(article, save: true, onChanged: onSaved),
            ?trailing,
          ],
        );
        return Container(
          padding: EdgeInsets.symmetric(vertical: compact ? 16 : 22),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: p.line)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (compact && photo != null)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: copy),
                          const SizedBox(width: 13),
                          photo,
                        ],
                      )
                    else
                      copy,
                    const SizedBox(height: 8),
                    reactions,
                  ],
                ),
              ),
              if (!compact && photo != null) ...[
                const SizedBox(width: 24),
                photo,
              ],
            ],
          ),
        );
      },
    );
  }
}
