import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/site_localization.dart';
import '../../core/site_theme.dart';
import '../../core/storage.dart';
import 'edition_rail.dart';
import 'edition_widgets.dart';
import 'native_rich_text.dart';
import 'site_icon.dart';

typedef ReadingType = ({int size, bool serif});
const ReadingType readerDefaults = (size: 17, serif: true);
const _key = 'edition.reading.v1';
Future<ReadingType> readerPreferences(RoomStorage storage) async {
  try {
    final result = jsonDecode(await storage.draft(_key)) as Map;
    return (
      size: const [15, 17, 19, 21, 23].contains(result['size'])
          ? result['size'] as int
          : 17,
      serif: result['serif'] != false,
    );
  } catch (_) {
    return readerDefaults;
  }
}

Future<void> saveReaderPreferences(RoomStorage storage, ReadingType current) =>
    storage.saveDraft(
      _key,
      jsonEncode({'size': current.size, 'serif': current.serif}),
    );

Future<void> showReaderOptions(
  BuildContext context,
  RoomStorage storage,
  ReadingType value,
  String sample,
  ValueChanged<ReadingType> onChanged,
) async {
  var current = value;
  await showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    isScrollControlled: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, rebuild) {
        void change({int? size, bool? serif}) {
          rebuild(
            () => current = (
              size: size ?? current.size,
              serif: serif ?? current.serif,
            ),
          );
          onChanged(current);
        }

        final p = SitePalette.of(ctx);
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 26),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              EditionLabel(
                '阅读设置',
                'type',
                trailing: IconButton(
                  tooltip: siteTranslate(ctx, '关闭'),
                  onPressed: () => Navigator.pop(ctx),
                  icon: const SiteIcon('x'),
                ),
              ),
              const SizedBox(height: 18),
              const SiteText(
                '字体与字号',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  EditionTabs<bool>(
                    value: current.serif,
                    labels: const {true: '宋体', false: '黑体'},
                    onChanged: (v) => change(serif: v),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: siteTranslate(ctx, '缩小字号'),
                        onPressed: current.size > 15
                            ? () => change(size: current.size - 2)
                            : null,
                        icon: const SiteIcon('minus', size: 17),
                      ),
                      Text(
                        '${current.size}',
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      IconButton(
                        tooltip: siteTranslate(ctx, '增大字号'),
                        onPressed: current.size < 23
                            ? () => change(size: current.size + 2)
                            : null,
                        icon: const SiteIcon('plus', size: 17),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: p.soft,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(
                  String.fromCharCodes(sample.trim().runes.take(76)),
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: current.size.toDouble(),
                    height: 1.8,
                    color: p.ink,
                    fontFamily: current.serif ? 'Songti SC' : null,
                    fontFamilyFallback: current.serif
                        ? const [
                            'STSong',
                            'SimSun',
                            'Noto Serif CJK SC',
                            'serif',
                          ]
                        : null,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => change(size: 17, serif: true),
                  icon: const SiteIcon('refresh', size: 15),
                  label: const SiteText('恢复默认'),
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
  if (current != value) {
    try {
      await saveReaderPreferences(storage, current);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(const SnackBar(content: SiteText('阅读设置未保存')));
      }
    }
  }
}

Future<void> showReaderContents(
  BuildContext context,
  NativeRichTextState? reader,
  VoidCallback top,
) async {
  if (reader == null || !reader.mounted) return;
  final headings = reader.document.headings;
  final id = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    constraints: const BoxConstraints(maxWidth: 600),
    builder: (ctx) => ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(ctx).height * .66,
      ),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 30),
        children: [
          EditionLabel(
            '文章目录',
            'list',
            trailing: TextButton.icon(
              onPressed: () => Navigator.pop(ctx, 'article-top'),
              icon: const SiteIcon('arrowUp', size: 16),
              label: const SiteText('回到顶部'),
            ),
          ),
          if (headings.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 22),
              child: SiteText('这篇故事没有分节标题，可以直接阅读。'),
            ),
          for (final h in headings)
            ListTile(
              selected: reader.activeHeading.value == h.id,
              contentPadding: EdgeInsets.only(
                left: h.level == 3 ? 32 : 10,
                right: 8,
              ),
              title: Text(h.text),
              onTap: () => Navigator.pop(ctx, h.id),
            ),
        ],
      ),
    ),
  );
  if (!context.mounted || !reader.mounted || id == null) return;
  if (id == 'article-top') {
    top();
  } else {
    await reader.jump(id);
  }
}

class ReadingBar extends StatelessWidget {
  const ReadingBar({
    super.key,
    required this.toc,
    required this.like,
    required this.save,
    required this.comment,
    required this.share,
    required this.liked,
    required this.saved,
    this.likes = 0,
    this.saves = 0,
  });
  final Object likes, saves;
  final VoidCallback toc, like, save, comment, share;
  final bool liked, saved;
  @override
  Widget build(BuildContext context) {
    final p = SitePalette.of(context);
    final totals = MediaQuery.sizeOf(context).width >= 768;
    String action(String name, Object count) => totals
        ? '${siteTranslate(context, name)} $count'
        : siteTranslate(context, name);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Align(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440, minHeight: 64),
          child: Material(
            key: const Key('reading-bar'),
            elevation: 8,
            shadowColor: Colors.black26,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
              side: BorderSide(color: p.line),
            ),
            color: p.surface,
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Row(
                children: [
                  for (final item in [
                    ('list', '目录', toc, false),
                    ('heart', action(liked ? '已点赞' : '点赞', likes), like, liked),
                    (
                      'bookmark',
                      action(saved ? '已收藏' : '收藏', saves),
                      save,
                      saved,
                    ),
                    ('message', '评论', comment, false),
                    ('external', '分享', share, false),
                  ])
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: item.$4,
                        child: Ink(
                          decoration: BoxDecoration(
                            color: item.$4 ? p.soft : Colors.transparent,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: InkWell(
                            key: item.$1 == 'message'
                                ? const Key('article-open-comments')
                                : ValueKey('reader-${item.$1}'),
                            borderRadius: BorderRadius.circular(16),
                            onTap: item.$3,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 6,
                                horizontal: 3,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SiteIcon(
                                    item.$1,
                                    size: 20,
                                    color: item.$4 ? p.accent : p.ink,
                                  ),
                                  const SizedBox(height: 4),
                                  SiteText(
                                    item.$2,
                                    translate:
                                        item.$1 != 'bookmark' &&
                                        item.$1 != 'heart',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      height: 1.3,
                                      color: item.$4 ? p.accent : p.ink,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Approximate CSS text-wrap: balance for short headlines and standfirsts.
/// The same text widget remains selectable and visible to assistive technology.
class ReaderBalancedText extends StatelessWidget {
  const ReaderBalancedText(this.text, {super.key, required this.style});
  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final width = box.maxWidth;
      final line = Text(text, style: style);
      if (!width.isFinite || text.length > 280 || width <= 0) return line;
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: DefaultTextStyle.of(context).style.merge(style),
        ),
        textDirection: Directionality.of(context),
        locale: Localizations.maybeLocaleOf(context),
        textScaler: MediaQuery.textScalerOf(context),
      );
      try {
        painter.layout(maxWidth: width);
        final lines = painter.computeLineMetrics().length;
        if (lines < 2 || lines > 5) return line;
        double low = width * .48, high = width;
        // Use actual glyph runs so punctuation and Latin words never split
        // at arbitrary code-unit offsets.
        for (int i = 0; i < 9 && high - low > 1; i++) {
          final candidate = (high + low) / 2;
          painter.layout(maxWidth: candidate);
          if (painter.computeLineMetrics().length <= lines) {
            high = candidate;
          } else {
            low = candidate;
          }
        }
        return Align(
          alignment: Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: (high + 1).clamp(0, width)),
            child: line,
          ),
        );
      } finally {
        painter.dispose();
      }
    },
  );
}

/// On large screens the website keeps navigation in the margins while the
/// prose stays centered, even for a story with no sections.
class ReaderSpread extends StatelessWidget {
  const ReaderSpread({
    super.key,
    required this.reader,
    required this.scroll,
    required this.body,
    required this.measure,
    required this.onSettings,
  });
  final NativeRichTextState reader;
  final ScrollController scroll;
  final Widget body;
  final double measure;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final single = Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: measure),
        child: SizedBox(width: double.infinity, child: body),
      ),
    );
    // The mobile reading bar owns the outline at the exact same breakpoint.
    if (width <= 1080) return single;
    return LayoutBuilder(
      builder: (context, box) {
        final gap = width <= 1220 ? 22.0 : 32.0;
        final inset = (box.maxWidth - measure) / 2;
        final hasSections = reader.document.headings.length > 1;
        if (inset - gap < 118 ||
            MediaQuery.textScalerOf(context).scale(14) > 20) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (hasSections)
                Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: measure),
                    child: _ReadingIndex(reader: reader, compact: true),
                  ),
                ),
              single,
            ],
          );
        }
        return EditionRail(
          scroll: scroll,
          breakpoint: 0,
          width: inset - gap,
          gap: gap,
          page: body,
          contents: (_) => hasSections
              ? _ReadingIndex(reader: reader, compact: false)
              : const SizedBox.shrink(),
          trailing: IconButton.outlined(
            key: const Key('reader-margin-type'),
            onPressed: onSettings,
            icon: const SiteIcon('type', size: 18),
            tooltip: siteTranslate(context, '调整正文排版'),
          ),
        );
      },
    );
  }
}

class _ReadingIndex extends StatefulWidget {
  const _ReadingIndex({required this.reader, required this.compact});
  final NativeRichTextState reader;
  final bool compact;
  @override
  State<_ReadingIndex> createState() => _ReadingIndexState();
}

class _ReadingIndexState extends State<_ReadingIndex> {
  bool? _expanded;
  @override
  Widget build(BuildContext context) {
    final p = SitePalette.of(context), reader = widget.reader;
    final expanded =
        _expanded ??
        (!widget.compact && MediaQuery.sizeOf(context).width >= 1100);
    return SingleChildScrollView(
      key: const Key('reader-contents-rail'),
      primary: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            expanded: expanded,
            button: true,
            child: InkWell(
              key: const Key('reader-contents-toggle'),
              onTap: () => setState(() => _expanded = !expanded),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 42),
                child: Row(
                  children: [
                    SiteIcon('list', size: 16, color: p.ink),
                    const SizedBox(width: 6),
                    Expanded(
                      child: SiteText(
                        '目录',
                        style: TextStyle(
                          color: p.ink,
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    ValueListenableBuilder<double>(
                      valueListenable: reader.readingProgress,
                      builder: (_, v, _) => Text(
                        '${(v * 100).round()}%',
                        style: TextStyle(color: p.muted, fontSize: 12),
                      ),
                    ),
                    const SizedBox(width: 5),
                    RotatedBox(
                      quarterTurns: expanded ? 2 : 0,
                      child: SiteIcon('chevronDown', size: 15, color: p.muted),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (expanded)
            ValueListenableBuilder<String>(
              valueListenable: reader.activeHeading,
              builder: (_, id, _) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final heading in reader.document.headings)
                    Semantics(
                      selected: id == heading.id,
                      button: true,
                      child: InkWell(
                        key: ValueKey('reader-link-${heading.id}'),
                        onTap: () => reader.jump(heading.id),
                        child: Container(
                          margin: const EdgeInsets.only(top: 4),
                          padding: EdgeInsets.fromLTRB(
                            heading.level == 3 ? 24 : 12,
                            7,
                            4,
                            7,
                          ),
                          decoration: BoxDecoration(
                            border: Border(
                              left: BorderSide(
                                color: id == heading.id ? p.accent : p.line,
                              ),
                            ),
                          ),
                          child: Text(
                            heading.text,
                            style: TextStyle(
                              color: id == heading.id ? p.accent : p.muted,
                              fontWeight: id == heading.id
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              fontSize: 14,
                              height: 1.6,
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
}
