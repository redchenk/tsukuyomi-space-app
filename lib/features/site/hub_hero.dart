import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../core/site_localization.dart';
import '../../core/site_theme.dart';
import 'edition_data.dart';
import 'edition_widgets.dart';
import 'site_icon.dart';

class HubHero extends StatefulWidget {
  const HubHero({
    super.key,
    required this.onEnter,
    required this.onDiscover,
    required this.onGo,
  });
  final ValueChanged<String> onEnter, onGo;
  final VoidCallback onDiscover;
  @override
  State<HubHero> createState() => _HubHeroState();
}

class _HubHeroState extends State<HubHero> {
  int index = 0;
  bool? _special;
  bool _campaign = false;
  final _thumbnails = ScrollController();
  double _pan = 0;
  bool get special => _campaign && (_special ?? true);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = SitePalette.of(context).newYear;
    if (active != _campaign) {
      _special = null;
      _campaign = active;
    }
  }

  @override
  void dispose() {
    _thumbnails.dispose();
    super.dispose();
  }

  void choose(int next) {
    setState(() {
      _special = false;
      index = next % editionCast.length;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_thumbnails.hasClients) return;
      final view = _thumbnails.position;
      final step =
          (view.maxScrollExtent + view.viewportDimension) / editionCast.length;
      final offset = ((index + .5) * step - view.viewportDimension / 2).clamp(
        0.0,
        view.maxScrollExtent,
      );
      if (MediaQuery.disableAnimationsOf(context)) {
        _thumbnails.jumpTo(offset);
      } else {
        _thumbnails.animateTo(
          offset,
          duration: const Duration(milliseconds: 230),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void step(int d) => choose(special ? (d > 0 ? 0 : -1) : index + d);
  String art(SitePalette p) => special
      ? 'assets/edition/new-year-2027/${p.dark ? "midnight" : "first-sun"}.webp'
      : 'assets/edition/portraits/still-${editionCast[index].slug}.webp';
  String name(BuildContext context) =>
      editionText(context, editionCast[special ? 0 : index].names);

  Future<void> expand() async {
    await showDialog<void>(
      context: context,
      useSafeArea: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          void move(int d) {
            if (!mounted) return;
            step(d);
            update(() {});
          }

          return CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
                  move(-1),
              const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
                  move(1),
              const SingleActivator(LogicalKeyboardKey.escape): () =>
                  Navigator.of(ctx).pop(),
            },
            child: Focus(
              autofocus: true,
              child: Material(
                color: const Color(0xff0d101c),
                child: SafeArea(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Positioned.fill(
                        bottom: 62,
                        child: InteractiveViewer(
                          key: ValueKey(art(SitePalette.of(ctx))),
                          minScale: 1,
                          maxScale: 5,
                          child: Image.asset(
                            art(SitePalette.of(ctx)),
                            fit: BoxFit.contain,
                            semanticLabel: name(ctx),
                          ),
                        ),
                      ),
                      Positioned(
                        top: 10,
                        right: 10,
                        child: IconButton.filledTonal(
                          tooltip: siteTranslate(ctx, '关闭'),
                          onPressed: () => Navigator.pop(ctx),
                          icon: const SiteIcon('x'),
                        ),
                      ),
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: Material(
                          color: SitePalette.of(ctx).surface,
                          child: SafeArea(
                            top: false,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                IconButton(
                                  tooltip: siteTranslate(ctx, '上一张图片'),
                                  onPressed: () => move(-1),
                                  icon: const SiteIcon('chevronLeft'),
                                ),
                                Flexible(child: Text(name(ctx))),
                                IconButton(
                                  tooltip: siteTranslate(ctx, '下一张图片'),
                                  onPressed: () => move(1),
                                  icon: const SiteIcon('chevronRight'),
                                ),
                              ],
                            ),
                          ),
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
    );
  }

  Widget picture(
    BuildContext context,
    bool mobile,
    double edge,
    SitePalette p,
  ) {
    final person = editionCast[special ? 0 : index];
    final image = art(p);
    final reduced = MediaQuery.disableAnimationsOf(context);
    const scrim = Color(0xbf0d1225);
    return LayoutBuilder(
      builder: (ctx, b) {
        final aspect = b.maxWidth / b.maxHeight;
        final focus = special
            ? Alignment(
                aspect < 1
                    ? 0.16
                    : aspect < 1.28
                    ? -.02
                    : -.64,
                -.84,
              )
            : Alignment(person.x, person.y);
        return Stack(
          fit: StackFit.expand,
          children: [
            for (final inset in [-5.0, -1.0, 3.0])
              Positioned(
                left: mobile ? 0 : inset,
                top: 0,
                bottom: mobile ? inset : 0,
                right: 0,
                child: ClipPath(
                  clipper: _HeroWindow(mobile),
                  child: inset < 0
                      ? DecoratedBox(
                          decoration: BoxDecoration(
                            color: inset == -1 ? p.surface : null,
                            gradient: inset == -5 ? p.rainbow : null,
                          ),
                        )
                      : GestureDetector(
                          onHorizontalDragStart: (_) => _pan = 0,
                          onHorizontalDragUpdate: (e) => _pan += e.delta.dx,
                          onHorizontalDragEnd: (e) {
                            if (_pan.abs() > 48) step(_pan > 0 ? -1 : 1);
                          },
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              AnimatedSwitcher(
                                duration: Duration(
                                  milliseconds: reduced ? 0 : 360,
                                ),
                                layoutBuilder: (child, previous) => Stack(
                                  fit: StackFit.expand,
                                  children: [...previous, ?child],
                                ),
                                child: Image.asset(
                                  image,
                                  key: ValueKey(image),
                                  fit: BoxFit.cover,
                                  alignment: focus,
                                  gaplessPlayback: true,
                                  semanticLabel: name(context),
                                  cacheWidth:
                                      (math.max(
                                                b.maxWidth,
                                                b.maxHeight * 16 / 9,
                                              ) *
                                              MediaQuery.devicePixelRatioOf(
                                                context,
                                              ))
                                          .ceil()
                                          .clamp(360, 1920),
                                ),
                              ),
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    stops: const [.58, 1],
                                    colors: [
                                      Colors.transparent,
                                      mobile
                                          ? const Color(0x210d132a)
                                          : const Color(0x4414192e),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
              ),
            Positioned(
              top: mobile ? b.maxHeight * .65 : null,
              bottom: mobile ? null : edge * .5,
              left: edge,
              right: edge,
              child: Row(
                mainAxisAlignment: mobile
                    ? MainAxisAlignment.spaceBetween
                    : MainAxisAlignment.end,
                children: [
                  Flexible(
                    child: TextButton(
                      key: const Key('hub-character'),
                      style: TextButton.styleFrom(
                        backgroundColor: scrim,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 36),
                        padding: EdgeInsets.symmetric(
                          horizontal: mobile ? 12 : 15,
                          vertical: mobile ? 6 : 9,
                        ),
                        side: const BorderSide(color: Colors.white24),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () =>
                          widget.onGo('/wiki/characters/${person.slug}'),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  name(context),
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                if (!mobile &&
                                    SiteLocaleScope.maybeOf(context)
                                            ?.language !=
                                        'en')
                                  Text(
                                    person.names.$2.toUpperCase(),
                                    style: const TextStyle(
                                      fontSize: 10,
                                      letterSpacing: 1.2,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          const SiteIcon(
                            'arrowUpRight',
                            color: Colors.white,
                            size: 15,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  IconButton.filled(
                    style: IconButton.styleFrom(
                      backgroundColor: scrim,
                      side: const BorderSide(color: Colors.white24),
                      minimumSize: Size.square(mobile ? 36 : 42),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: expand,
                    tooltip: siteTranslate(context, '全屏欣赏完整主视觉'),
                    icon: const SiteIcon(
                      'maximize',
                      size: 16,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget pager(BuildContext context, double width, SitePalette p) {
    final mobile = width < 768, small = width < 380;
    final stepSize = mobile
        ? 50.0
        : width < 1180
        ? 50.0
        : 56.0;
    final faces = mobile
        ? (small
              ? 3
              : width < 440
              ? 4
              : 5)
        : width <= 960
        ? 3
        : width <= 1180
        ? 4
        : width <= 1240
        ? 5
        : 6;
    final specialName = siteTranslate(context, p.dark ? '跨年花火' : '湖畔初日');
    Widget button(int d) => IconButton(
      onPressed: () => step(d),
      tooltip: editionText(
        context,
        d < 0 ? ('上一位', 'Previous', '前へ') : ('下一位', 'Next', '次へ'),
      ),
      style: IconButton.styleFrom(
        minimumSize: Size(mobile ? 35 : 44, 44),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: SiteIcon(d < 0 ? 'chevronLeft' : 'chevronRight', size: 17),
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => step(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => step(1),
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (_campaign)
            IconButton(
              tooltip: specialName,
              onPressed: () => setState(() => _special = !special),
              icon: SiteIcon(
                'sparkles',
                color: special ? p.onPrimary : p.accent,
              ),
              style: IconButton.styleFrom(
                backgroundColor: special ? p.primary : p.surface,
                minimumSize: const Size.square(38),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          button(-1),
          Flexible(
            child: SizedBox(
              width: faces * stepSize,
              height: 50,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemExtent: stepSize,
                controller: _thumbnails,
                itemCount: editionCast.length,
                itemBuilder: (ctx, i) {
                  final selected = !special && index == i;
                  final c = editionCast[i], label = editionText(ctx, c.names);
                  return Center(
                    child: Semantics(
                      selected: selected,
                      button: true,
                      label: label,
                      child: Tooltip(
                        message: label,
                        excludeFromSemantics: true,
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => choose(i),
                          key: ValueKey('cast-${c.slug}'),
                          child: Container(
                            width: 46,
                            height: 46,
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: selected ? p.rainbow : null,
                              color: selected ? null : p.line,
                            ),
                            child: Container(
                              padding: const EdgeInsets.all(2),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: p.surface,
                              ),
                              child: ClipOval(
                                child: Opacity(
                                  opacity: selected ? 1 : .78,
                                  child: Image.asset(
                                    'assets/edition/portraits/still-${c.slug}.webp',
                                    alignment: Alignment(c.face, -.08),
                                    cacheHeight: 100,
                                    excludeFromSemantics: true,
                                    fit: BoxFit.cover,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          button(1),
          if (!small || !_campaign)
            Container(
              padding: const EdgeInsets.only(left: 10),
              decoration: BoxDecoration(
                border: Border(left: BorderSide(color: p.line)),
              ),
              child: Text(
                special
                    ? specialName
                    : '${(index + 1).toString().padLeft(2, '0')} / ${editionCast.length}',
                style: TextStyle(
                  fontSize: mobile ? 11 : 13,
                  letterSpacing: .7,
                  color: p.ink,
                ),
                textScaler: MediaQuery.textScalerOf(context)
                    .clamp(maxScaleFactor: 1.35),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = SitePalette.of(context);
    final view = MediaQuery.sizeOf(context);
    final width = view.width, edge = editionEdge(width);
    final mobile = width < 768 && (view.height > 520 || view.height > width);
    final short = mobile && view.height <= 700 && width <= 430;
    final frameHeight = mobile
        ? (short && p.newYear
              ? (view.height - 379).clamp(174.0, 255.0)
              : short && view.height <= 640
              ? math.max(207.0, view.height * .49 - 57)
              : math.min(width * .72, view.height * .36).clamp(228.0, 338.0))
        : width <= 960
        ? (width * .47).clamp(394.0, 448.0)
        : width <= 1180
        ? (width * .436).clamp(445.0, 520.0)
        : (width * .402).clamp(482.0, 682.0);
    final titleWidth = mobile
        ? math.min(width * .75, short ? 242.0 : 320.0)
        : math.min(474.0, (width - edge * 2) * .42);
    final copy = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: mobile
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        if (_campaign)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              '2027    ${siteTranslate(context, '元旦快乐')}',
              style: TextStyle(
                color: p.coral,
                fontWeight: FontWeight.w800,
                fontSize: mobile ? 17 : 20,
                letterSpacing: 2,
              ),
            ),
          ),
        Semantics(
          header: true,
          label: siteTr(context, 'title'),
          child: SvgPicture.asset(
            'assets/edition/portraits/title${p.dark ? '-dark' : ''}.svg',
            width: titleWidth,
            height: titleWidth * 896 / 2945,
            excludeFromSemantics: true,
          ),
        ),
        SizedBox(
          height: mobile
              ? short
                    ? 6
                    : 10
              : 21,
        ),
        Text(
          editionText(context, (
            '《超时空辉夜姬！》非官方同人社区',
            'An unofficial Cosmic Princess Kaguya fan community',
            '『超かぐや姫！』非公式ファンコミュニティ',
          )),
          textAlign: mobile ? TextAlign.center : TextAlign.left,
          style: TextStyle(
            color: p.ink,
            fontWeight: FontWeight.w500,
            letterSpacing: mobile ? 0.4 : 1,
            fontSize: mobile ? 14 : 15,
            height: 1.7,
          ),
        ),
        SizedBox(
          height: mobile
              ? short
                    ? 10
                    : 17
              : 28,
        ),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          alignment: mobile ? WrapAlignment.center : WrapAlignment.start,
          children: [
            FilledButton.icon(
              key: const ValueKey('hub-enter-room'),
              onPressed: () => widget.onEnter(''),
              style: FilledButton.styleFrom(
                minimumSize: Size(0, mobile ? 42 : 48),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: EdgeInsets.symmetric(horizontal: mobile ? 16 : 24),
              ),
              icon: SiteIcon('message', size: 18, color: p.onPrimary),
              label: const SiteText('与八千代聊天'),
            ),
            OutlinedButton.icon(
              onPressed: widget.onDiscover,
              iconAlignment: IconAlignment.end,
              style: OutlinedButton.styleFrom(
                backgroundColor: p.surface,
                minimumSize: Size(0, mobile ? 42 : 48),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: EdgeInsets.symmetric(horizontal: mobile ? 16 : 24),
              ),
              icon: const SiteIcon('arrowDown', size: 16),
              label: const SiteText('探索月读'),
            ),
          ],
        ),
      ],
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(bottom: BorderSide(color: p.line)),
      ),
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomLeft,
                  end: Alignment.topCenter,
                  colors: [
                    p.coral.withValues(alpha: .05),
                    Colors.transparent,
                    p.cyan.withValues(alpha: .055),
                  ],
                ),
              ),
              child: CustomPaint(
                painter: EditionHempPattern(p.ink.withValues(alpha: .04)),
              ),
            ),
          ),
          if (_campaign)
            Positioned(
              top: -10,
              left: -10,
              width: width * .14,
              child: Image.asset(
                'assets/edition/new-year-2027/plum-knot.webp',
                cacheWidth: 280,
                excludeFromSemantics: true,
              ),
            ),
          Positioned(
            top: 0,
            left: mobile ? 0 : width * .435,
            right: 0,
            height: mobile ? frameHeight + 6 : null,
            bottom: mobile ? null : 0,
            child: picture(context, mobile, edge, p),
          ),
          if (mobile)
            Padding(
              padding: EdgeInsets.fromLTRB(edge, frameHeight + 12, edge, 14),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: double.infinity,
                  minHeight: short
                      ? 208
                      : (width * .718).clamp(264.0, 304.0) - 26,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    copy,
                    const SizedBox(height: 10),
                    pager(context, width, p),
                  ],
                ),
              ),
            )
          else
            Padding(
              padding: EdgeInsets.only(left: edge),
              child: SizedBox(
                width: (width - 2 * edge) * .44,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: frameHeight),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        constraints: BoxConstraints(
                          minHeight: frameHeight - 86,
                        ),
                        alignment: Alignment.centerLeft,
                        padding: const EdgeInsets.only(top: 34, bottom: 14),
                        child: copy,
                      ),
                      pager(context, width, p),
                      const SizedBox(height: 24),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _HeroWindow extends CustomClipper<Path> {
  const _HeroWindow(this.mobile);
  final bool mobile;
  @override
  Path getClip(Size s) => Path()
    ..addOval(
      Rect.fromCenter(
        center: Offset(
          s.width * (mobile ? 0.5 : .86),
          s.height * (mobile ? 0.06 : .48),
        ),
        width: s.width * (mobile ? 1.68 : 1.64),
        height: s.height * (mobile ? 1.88 : 2.12),
      ),
    );
  @override
  bool shouldReclip(_HeroWindow oldClipper) => mobile != oldClipper.mobile;
}
