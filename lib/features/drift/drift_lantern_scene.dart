import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/site_localization.dart';
import '../site/site_icon.dart';

class DriftPier extends StatelessWidget {
  const DriftPier({super.key, this.pick, this.write});
  final VoidCallback? pick, write;
  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final small = width <= 720;
    final pad = (width * .05).clamp(28.0, 82.0);
    return Container(
      constraints: BoxConstraints(
        minHeight: small ? 365 : (width * .3).clamp(310, 480),
      ),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0xff151630),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: Image.asset(
              'assets/edition/drift/night-pier.webp',
              alignment: small
                  ? const Alignment(.44, -.1)
                  : const Alignment(0, .16),
              fit: BoxFit.cover,
              semanticLabel: siteTranslate(context, '夜樱下的湖畔，水面映着月光'),
            ),
          ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: small
                    ? const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.transparent, Color(0xe810142c)],
                      )
                    : const LinearGradient(
                        colors: [
                          Color(0xeb100f28),
                          Color(0x83151738),
                          Colors.transparent,
                        ],
                        stops: [0, .41, .82],
                      ),
              ),
            ),
          ),
          Container(
            alignment: small ? Alignment.bottomLeft : Alignment.centerLeft,
            constraints: BoxConstraints(
              minHeight: small ? 365 : (width * .3).clamp(310, 480),
            ),
            padding: small
                ? EdgeInsets.symmetric(
                    horizontal: width <= 370 ? 17 : 21,
                    vertical: 24,
                  )
                : EdgeInsets.all(pad),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'TSUKUYOMI　/　LETTERS',
                  style: TextStyle(
                    fontSize: 12,
                    letterSpacing: 2.16,
                    height: 1.6,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 12),
                SiteText(
                  '星海来信',
                  style: TextStyle(
                    fontSize: (width * .04).clamp(40, 66),
                    height: 1.4,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2.5,
                    color: Colors.white,
                  ),
                ),
                SizedBox(height: small ? 4 : 10),
                SiteText(
                  '把想说的话，写给还没遇见的人。',
                  style: TextStyle(
                    height: 1.7,
                    fontSize: small ? 14 : 16,
                    color: Colors.white,
                  ),
                ),
                SizedBox(height: small ? 23 : 36),
                Wrap(
                  spacing: small ? 9 : 12,
                  runSpacing: 8,
                  children: [
                    for (final action in [
                      (pick, 'mailOpen', '拾一封', true),
                      (write, 'feather', '写一封', false),
                    ])
                      FilledButton.icon(
                        onPressed: action.$1,
                        style: FilledButton.styleFrom(
                          backgroundColor: action.$4
                              ? Colors.white
                              : const Color(0x70161730),
                          side: const BorderSide(color: Color(0x82ffffff)),
                          foregroundColor: action.$4
                              ? const Color(0xff221f31)
                              : Colors.white,
                          disabledForegroundColor: Colors.white70,
                          disabledBackgroundColor: Colors.white24,
                          shape: const StadiumBorder(),
                          minimumSize: const Size(0, 45),
                          padding: EdgeInsets.symmetric(
                            horizontal: width <= 370
                                ? 12
                                : small
                                ? 16
                                : 22,
                            vertical: 9,
                          ),
                        ),
                        icon: SiteIcon(action.$2, size: 17),
                        label: SiteText(action.$3),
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
}

/// The same lake coordinates and timing curve as driftLanternMotion.js.
/// Mounted only once the server acknowledges a letter.
class DriftLanternScene extends StatefulWidget {
  const DriftLanternScene({super.key, required this.finish});
  final VoidCallback finish;
  @override
  State<DriftLanternScene> createState() => _LanternFilmState();
}

class _LanternFilmState extends State<DriftLanternScene>
    with SingleTickerProviderStateMixin {
  late final clock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4050),
  );
  @override
  void initState() {
    super.initState();
    clock.forward().then((_) {
      if (mounted) widget.finish();
    });
  }

  @override
  void dispose() {
    clock.dispose();
    super.dispose();
  }

  static const dir = 'assets/images/drift/lantern';
  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final vertical = size.aspectRatio < 1.06;
    final source = vertical ? const Size(760, 1324) : const Size(1600, 770);
    final draw =
        source *
        math.max(size.width / source.width, size.height / source.height);
    final corner = Offset(
      (size.width - draw.width) * (vertical ? .87 : .70),
      0,
    );
    final moon =
        corner +
        Offset(
          draw.width * (vertical ? .882 : .736),
          draw.height * (vertical ? .233 : .119),
        );
    final radius = draw.width * (vertical ? .083 : .0475);
    final start = Offset(size.width * .48, size.height * .81);
    final shore = Offset(
      (moon.dx - size.width * .009).clamp(14, size.width - 14),
      math.min(
        start.dy - 14,
        draw.height * (vertical ? .462 : .444) + (vertical ? 8 : 12),
      ),
    );
    final sway = math.min(size.width * .041, 56.0);
    final base = (size.width * .2).clamp(84.0, 156.0);
    return Material(
      color: Colors.transparent,
      child: AnimatedBuilder(
        animation: clock,
        builder: (context, child) {
          final ms = clock.value * 4050;
          double fraction(double a, double b) =>
              ((ms - a) / (b - a)).clamp(0, 1);
          double ease(double t) => t * t * (3 - 2 * t);
          final raw = fraction(400, 1890),
              depth = 1 / (1 + 4.6 * ease(raw)),
              u = (1 - depth) / (1 - 1 / 5.6);
          final roll = math.sin(raw * math.pi * 4.5) * math.sin(raw * math.pi);
          final lantern =
              Offset.lerp(start, shore, u)! +
              Offset(math.sin(u * math.pi * 2) * sway * .29, roll * depth * 3);
          final zoom = fraction(2820, 3630),
              scale = math
                  .pow(
                    1.13 *
                        size.longestSide *
                        math.sqrt(
                          1 + math.pow(size.shortestSide / size.longestSide, 2),
                        ) /
                        (radius * 2),
                    zoom * zoom * (2 - zoom),
                  )
                  .toDouble();
          final point = Offset.lerp(
            moon,
            size.center(Offset.zero),
            ease((zoom * 1.32).clamp(0, 1)),
          )!;
          final light = ease(fraction(1810, 2760)), inv = 1 - light;
          final path =
              shore * (inv * inv * inv) +
              (Offset.lerp(shore, moon, .27)!.translate(-sway * 2.5, 0)) *
                  (3 * inv * inv * light) +
              (Offset.lerp(shore, moon, .74)!.translate(sway * 1.18, 0)) *
                  (3 * inv * light * light) +
              moon * (light * light * light);
          final veil = ms < 3630
              ? ease(fraction(3200, 3630))
              : 1 - ease(fraction(3675, 4050));
          return Stack(
            fit: StackFit.expand,
            children: [
              if (ms < 3630) ...[
                Positioned.fromRect(
                  rect: (point + (corner - moon) * scale) & (draw * scale),
                  child: child!,
                ),
                if (zoom > 0)
                  Positioned.fromRect(
                    rect: Rect.fromCircle(
                      center: point,
                      radius: radius * scale * 1.1,
                    ),
                    child: Opacity(
                      opacity: ease(fraction(2820, 3180)),
                      child: Image.asset(
                        '$dir/moon-closeup.webp',
                        fit: BoxFit.contain,
                      ),
                    ),
                  ),
                if (ms < 2300)
                  Positioned.fromRect(
                    rect: Rect.fromCenter(
                      center: lantern,
                      width: base * depth,
                      height: base * depth * 1.22,
                    ),
                    child: Opacity(
                      opacity: 1 - ease(fraction(1860, 2300)),
                      child: Transform.rotate(
                        angle: roll * .061,
                        child: Image.asset(
                          '$dir/paper-lantern.webp',
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                  ),
                if (ms < 400 || ms > 1810)
                  Positioned.fromRect(
                    rect: Rect.fromCircle(
                      center: ms < 400 ? lantern : path,
                      radius: ms < 400 ? base : 18 + light * 29,
                    ),
                    child: Opacity(
                      opacity: ms < 400
                          ? math.sin(math.pi * fraction(0, 400))
                          : 1 - ease(fraction(2760, 3000)),
                      child: const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: RadialGradient(
                            colors: [
                              Color(0xfffffff3),
                              Color(0xaaffda72),
                              Color(0x00ff933d),
                            ],
                            stops: [0, .2, 1],
                          ),
                        ),
                      ),
                    ),
                  ),
                SafeArea(
                  child: Align(
                    alignment: Alignment.topRight,
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: TextButton(
                        onPressed: widget.finish,
                        style: TextButton.styleFrom(
                          backgroundColor: Colors.black38,
                          foregroundColor: Colors.white,
                        ),
                        child: const SiteText('跳过'),
                      ),
                    ),
                  ),
                ),
              ],
              IgnorePointer(
                child: ColoredBox(
                  color: const Color(0xfffffcf1).withValues(alpha: veil),
                ),
              ),
            ],
          );
        },
        child: Image.asset(
          '$dir/lake-${vertical ? 'portrait' : 'wide'}.webp',
          fit: BoxFit.fill,
        ),
      ),
    );
  }
}
