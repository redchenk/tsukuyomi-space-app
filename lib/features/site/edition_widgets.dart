import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../core/site_localization.dart';
import '../../core/site_theme.dart';
import 'site_icon.dart';

double editionEdge(double width) => width < 360
    ? 14
    : width < 768
    ? 18
    : math.max((width - 1320) / 2, (width * .045).clamp(24, 56));
String editionText(BuildContext context, (String, String, String) names) =>
    switch (SiteLocaleScope.maybeOf(context)?.language) {
      'en' => names.$2,
      'ja' => names.$3,
      _ => names.$1,
    };

class EditionBrand extends StatelessWidget {
  const EditionBrand({
    super.key,
    this.inverse = false,
    this.small = false,
    this.seal = true,
    this.emblem = true,
  });
  final bool inverse, small, seal, emblem;
  @override
  Widget build(BuildContext context) {
    final p = SitePalette.of(context);
    final color = inverse || p.dark ? const Color(0xfffffaf4) : p.ink;
    return Semantics(
      label: siteTr(context, 'title'),
      image: true,
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (emblem)
              Image.asset(
                'assets/images/sakura/sakura-moon-logo.webp',
                width: small ? 31 : 43,
                height: small ? 31 : 43,
                cacheWidth: 128,
              ),
            if (emblem) SizedBox(width: small ? 3 : 7),
            SvgPicture.asset(
              'assets/edition/portraits/wordmark.svg',
              width: small ? 105 : 114,
              colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
            ),
            if (seal && p.newYear && !small) ...[
              const SizedBox(width: 7),
              Transform.rotate(
                angle: .12,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 3,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: p.coral,
                    borderRadius: BorderRadius.circular(3),
                  ),
                  child: Text(
                    '元\n旦',
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      height: 1.1,
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                      color: p.onPrimary,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// The same cubic segments as portraits/spectrum-wave.svg, fitted to 115%.
class _SpectrumClip extends CustomClipper<Path> {
  const _SpectrumClip();
  @override
  Path getClip(Size size) {
    double x(num n) => size.width * (n * 1.15 / 250 - .075);
    double y(num n) => size.height * n / 64;
    return Path()
      ..moveTo(x(-10), y(31))
      ..cubicTo(x(45), y(41), x(85), y(45), x(125), y(33))
      ..cubicTo(x(165), y(21), x(205), y(17), x(264), y(25))
      ..lineTo(x(264), y(42))
      ..cubicTo(x(200), y(34), x(155), y(38), x(120), y(48))
      ..cubicTo(x(85), y(58), x(40), y(56), x(-10), y(47))
      ..close();
  }

  @override
  bool shouldReclip(_SpectrumClip oldClipper) => false;
}

class EditionTitle extends StatelessWidget {
  const EditionTitle(
    this.title,
    this.imprint, {
    super.key,
    this.size,
    this.translate = true,
    this.reverse = false,
  });
  final String title, imprint;
  final bool translate, reverse;
  final double? size;
  @override
  Widget build(BuildContext context) {
    final p = SitePalette.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 768;
    final font =
        size ??
        (wide
            ? (width * .031625).clamp(32, 43)
            : width < 360
            ? 26.0
            : 30.0);
    final label = translate ? siteTranslate(context, title) : title;
    final stamp = imprint.trim().toUpperCase();
    final parts = switch (stamp) {
      'SIGN IN' || 'SIGN UP' => ['TSUKUYOMI', stamp],
      'GOOGLE PLAY ANDROID' => ['GOOGLE PLAY', 'ANDROID'],
      _ when !stamp.contains(' ') => ['TSUKUYOMI', stamp],
      _ => stamp.split(' '),
    };
    final lettering = Text(
      label,
      style: TextStyle(
        fontWeight: FontWeight.w800,
        height: 1.39,
        fontSize: font,
        letterSpacing: font * .06,
        color: p.ink,
      ),
    );
    final signature = Semantics(
      header: true,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: font * .2),
        child: Transform(
          transform: Matrix4.skewX(-.158),
          alignment: Alignment.center,
          child: Stack(
            children: [
              lettering,
              Positioned.fill(
                child: ExcludeSemantics(
                  child: ClipPath(
                    clipper: const _SpectrumClip(),
                    child: ShaderMask(
                      blendMode: BlendMode.srcIn,
                      shaderCallback: p.rainbow.createShader,
                      child: lettering,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final caption = ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.only(left: 2),
        child: DefaultTextStyle.merge(
          style: TextStyle(
            fontSize: wide ? 11 : 10,
            height: 1.65,
            fontWeight: FontWeight.w700,
            color: p.muted,
            letterSpacing: wide ? 2.6 : 1.7,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(parts.first),
              if (parts.length > 1) ...[
                Container(
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  width: wide ? 15 : 12,
                  height: wide ? 15 : 12,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: p.coral,
                  ),
                  child: Icon(
                    Icons.play_arrow_rounded,
                    size: wide ? 12 : 10,
                    color: p.onPrimary,
                  ),
                ),
                Text(parts.skip(1).join(' ')),
              ],
            ],
          ),
        ),
      ),
    );
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (reverse && imprint.isNotEmpty) caption,
          if (reverse) const SizedBox(height: 6),
          signature,
          if (!reverse && imprint.isNotEmpty) ...[
            const SizedBox(height: 6),
            caption,
          ],
        ],
      ),
    );
  }
}

class EditionHeading extends StatelessWidget {
  const EditionHeading(
    this.title,
    this.imprint, {
    super.key,
    this.actions,
    this.stackBelow = 0,
    this.reverse = false,
    this.translate = true,
    this.rule = true,
  });
  final String title, imprint;
  final Widget? actions;
  final double stackBelow;
  final bool reverse, translate, rule;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final heading = EditionTitle(
        title,
        imprint,
        reverse: reverse,
        translate: translate,
      );
      final stack =
          box.maxWidth < stackBelow ||
          (actions != null &&
              (box.maxWidth < 280 ||
                  MediaQuery.textScalerOf(context).scale(14) > 19));
      return Padding(
        padding: const EdgeInsets.only(bottom: 20),
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: !rule
                ? null
                : Border(
                    bottom: BorderSide(color: SitePalette.of(context).line),
                  ),
          ),
          child: Padding(
            padding: EdgeInsets.only(bottom: rule ? 16 : 0),
            child: stack
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      heading,
                      if (actions != null) ...[
                        const SizedBox(height: 12),
                        actions!,
                      ],
                    ],
                  )
                : Row(
                    crossAxisAlignment: box.maxWidth < 730
                        ? CrossAxisAlignment.center
                        : CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: heading,
                        ),
                      ),
                      if (actions != null) ...[
                        const SizedBox(width: 12),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: box.maxWidth * .56,
                          ),
                          child: actions!,
                        ),
                      ],
                    ],
                  ),
          ),
        ),
      );
    },
  );
}

class EditionLabel extends StatelessWidget {
  const EditionLabel(
    this.title,
    this.icon, {
    super.key,
    this.trailing,
    this.color,
  });
  final String title, icon;
  final Widget? trailing;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final p = SitePalette.of(context), tint = color ?? p.cyan;
    return Row(
      children: [
        Container(
          width: 32,
          height: 32,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            color: tint.withValues(alpha: .09),
          ),
          child: SiteIcon(icon, size: 18, color: tint),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: SiteText(
            title,
            style: TextStyle(
              fontSize: MediaQuery.sizeOf(context).width >= 768 ? 22 : 20,
              fontWeight: FontWeight.w700,
              height: 1.35,
              color: p.ink,
            ),
          ),
        ),
        if (trailing != null) ...[const Spacer(), trailing!],
      ],
    );
  }
}

class EditionTabs<T> extends StatelessWidget {
  const EditionTabs({
    super.key,
    required this.labels,
    required this.value,
    required this.onChanged,
    this.translate = true,
    this.solid = false,
    this.keys = const {},
  });
  final Map<T, String> labels;
  final Map<T, Key> keys;
  final T value;
  final ValueChanged<T> onChanged;
  final bool translate, solid;
  @override
  Widget build(BuildContext context) {
    final p = SitePalette.of(context);
    final narrow = MediaQuery.sizeOf(context).width < 768;
    return Align(
      alignment: Alignment.centerLeft,
      widthFactor: 1,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(solid ? 0 : 60),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Material(
            color: solid ? Colors.transparent : p.soft,
            shape: const StadiumBorder(),
            child: Padding(
              padding: EdgeInsets.all(solid ? 0 : 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final entry in labels.entries)
                    Semantics(
                      selected: value == entry.key,
                      button: true,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 1),
                        child: Material(
                          color: value == entry.key
                              ? (solid ? p.primary : p.surface)
                              : Colors.transparent,
                          shape: const StadiumBorder(),
                          elevation: !solid && value == entry.key ? 1 : 0,
                          shadowColor: Colors.black26,
                          child: InkWell(
                            key: keys[entry.key],
                            customBorder: const StadiumBorder(),
                            onTap: () => onChanged(entry.key),
                            child: Container(
                              constraints: BoxConstraints(
                                minHeight: solid ? 40 : 36,
                              ),
                              alignment: Alignment.center,
                              padding: EdgeInsets.symmetric(
                                horizontal: narrow ? 10 : 15,
                                vertical: 6,
                              ),
                              child: SiteText(
                                entry.value,
                                translate: translate,
                                style: TextStyle(
                                  fontSize: narrow ? 13 : 14,
                                  fontWeight: value == entry.key
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: value == entry.key && solid
                                      ? p.onPrimary
                                      : p.ink,
                                ),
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

class EditionLinkCard extends StatelessWidget {
  const EditionLinkCard({
    super.key,
    required this.art,
    required this.title,
    required this.kicker,
    required this.onTap,
    this.height = 160,
  });
  final String title, kicker;
  final Widget art;
  final VoidCallback onTap;
  final double height;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(16),
    child: SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          art,
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x100f1122), Color(0xb7101226)],
              ),
            ),
          ),
          Positioned(
            left: 18,
            bottom: 16,
            right: 16,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        kicker,
                        style: const TextStyle(
                          fontSize: 10,
                          color: Color(0xffadf3e9),
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1.7,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        title,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white12,
                    border: Border.all(color: Colors.white38),
                  ),
                  child: const SiteIcon(
                    'arrowUpRight',
                    size: 18,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
          Material(
            type: MaterialType.transparency,
            child: InkWell(key: ValueKey('edition-open-$kicker'), onTap: onTap),
          ),
        ],
      ),
    ),
  );
}

Future<void> showCreationMenu(
  BuildContext context,
  ValueChanged<String> onGo, {
  required bool signedIn,
}) async {
  final destination = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 12, 12),
              child: SiteText(
                '选择创作方式',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
            ),
            for (final item in const [
              ('/editor', 'penLine', '写文章', '主舞台'),
              ('/plaza?compose=1', 'message', '发留言', '月读广场'),
              ('/gallery?upload=1', 'image', '上传图片', '月读画廊'),
              ('/pixel', 'palette', '画像素画', '像素画工坊'),
              ('/drift', 'mail', '写一封信', '星海来信'),
            ])
              ListTile(
                key: ValueKey('create-${item.$1}'),
                leading: SiteIcon(item.$2),
                title: SiteText(item.$3),
                subtitle: SiteText(item.$4),
                trailing: const SiteIcon('arrowRight', size: 17),
                onTap: () => Navigator.pop(context, item.$1),
              ),
          ],
        ),
      ),
    ),
  );
  if (!context.mounted || destination == null) return;
  onGo(
    signedIn || ['/pixel', '/drift'].contains(destination)
        ? destination
        : Uri(
            path: '/login',
            queryParameters: {'redirect': destination},
          ).toString(),
  );
}

// Tile the site's 64 × 55.4 hemp.svg paths as a single paint operation.
class EditionHempPattern extends CustomPainter {
  const EditionHempPattern(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path();
    for (double y = 0; y < size.height; y += 55.4) {
      for (double x = 0; x < size.width; x += 64) {
        path
          ..moveTo(x + 32, y)
          ..relativeLineTo(32, 18.5)
          ..relativeLineTo(0, 36.9)
          ..relativeLineTo(-32, -18.5)
          ..relativeLineTo(-32, 18.5)
          ..relativeLineTo(0, -36.9)
          ..close()
          ..moveTo(x + 32, y)
          ..relativeLineTo(0, 55.4)
          ..moveTo(x, y)
          ..relativeLineTo(64, 36.9)
          ..moveTo(x + 64, y)
          ..relativeLineTo(-64, 36.9)
          ..moveTo(x, y + 18.5)
          ..relativeLineTo(64, 36.9)
          ..moveTo(x + 64, y + 18.5)
          ..relativeLineTo(-64, 36.9);
      }
    }
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .75
        ..color = color,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(EditionHempPattern oldDelegate) =>
      oldDelegate.color != color;
}

class EditionDashedOutline extends CustomPainter {
  const EditionDashedOutline(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final border = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(13)),
      );
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final edge in border.computeMetrics()) {
      for (double start = 0; start < edge.length; start += 6) {
        canvas.drawPath(edge.extractPath(start, start + 3), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant EditionDashedOutline oldDelegate) =>
      oldDelegate.color != color;
}
