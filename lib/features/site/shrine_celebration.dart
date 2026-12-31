import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'edition_widgets.dart';

const _gold = Color(0xffffb34c),
    _pearl = Color(0xfffff2b9),
    _rose = Color(0xffff506a),
    _aqua = Color(0xff50dcff),
    _iris = Color(0xffb180ff);
double _ease(double a, double b, double t) {
  final f = ((t - a) / (b - a)).clamp(0.0, 1.0);
  return f * f * (3 - 2 * f);
}

/// Matches the site's 4.48-second New Year score. The seeded directions,
/// texture glows and calligraphic outlines are prepared once per screening.
class ShrineCelebration extends StatefulWidget {
  const ShrineCelebration({
    super.key,
    required this.progress,
    required this.still,
  });
  final Animation<double> progress;
  final bool still;
  static const duration = Duration(milliseconds: 4480);
  @override
  State<ShrineCelebration> createState() => _ShrineCelebrationState();
}

class _ShrineCelebrationState extends State<ShrineCelebration> {
  late final _score = _Score();
  @override
  void dispose() {
    _score.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: LayoutBuilder(
      builder: (ctx, box) {
        final w = box.maxWidth, h = box.maxHeight;
        final size = math.min(h * .0325, w * .045).clamp(14.0, 42.0);
        final text = editionText(context, ('元旦快乐', 'Happy New Year', '謹賀新年'));
        final year = Text(
          '──   $text   ──',
          style: TextStyle(
            fontSize: size,
            fontWeight: FontWeight.w700,
            color: const Color(0xfffff1cb),
            letterSpacing: size * (text.contains(' ') ? .16 : .5),
            shadows: const [
              Shadow(color: Color(0x8cff9a47), blurRadius: 14),
              Shadow(color: Color(0xff100b2c), blurRadius: 4),
            ],
          ),
        );
        final geometry = _writingBox(box.biggest, widget.still);
        return RepaintBoundary(
          child: AnimatedBuilder(
            animation: widget.progress,
            builder: (ctx, _) {
              final t = widget.progress.value * 4.48;
              final opacity = _ease(2.90, 3.42, t);
              final y =
                  geometry.$1 +
                  146 * geometry.$2 +
                  math.max(18, h * .043) +
                  9 * (1 - opacity);
              return Stack(
                fit: StackFit.expand,
                children: [
                  CustomPaint(painter: _Fireworks(_score, t, widget.still)),
                  if (opacity > 0)
                    Positioned(
                      top: y - size * .65,
                      left: 12,
                      right: 12,
                      child: Opacity(
                        opacity: opacity,
                        child: FittedBox(fit: BoxFit.scaleDown, child: year),
                      ),
                    ),
                ],
              );
            },
          ),
        );
      },
    ),
  );
}

(double, double) _writingBox(Size size, bool still) {
  final w = size.width, h = size.height;
  final scale = math.min(w * .61, h * (still ? .39 : .47)) / 366;
  final narrow = w < h * .75;
  final center = still && !narrow
      ? .145
      : narrow
      ? .183
      : .197;
  return (math.max(narrow ? 66.0 : 0.0, h * center - scale * 61), scale);
}

typedef _Shell = (double, double, double, double, Color, Color, double, double);
typedef _Spark = ({
  double x,
  double y,
  double z,
  double life,
  double seed,
  Color color,
});
const _shells = <_Shell>[
  (1.27, .23, .32, .16, _gold, _rose, .16, .32),
  (1.52, .785, .25, .205, _rose, _gold, .82, .26),
  (1.93, .112, .45, .09, _iris, _pearl, .08, .435),
  (2.16, .87, .415, .10, _aqua, _pearl, .92, .42),
  (2.43, .175, .245, .23, _gold, _aqua, .11, .368),
  (2.89, .745, .435, .105, _iris, _rose, .81, .44),
  (3.08, .30, .43, .095, _rose, _pearl, .19, .457),
  (3.24, .837, .266, .232, _gold, _rose, .888, .385),
  (3.59, .078, .382, .142, _rose, _pearl, .072, .395),
  (3.83, .236, .207, .177, _gold, _iris, .148, .332),
  (3.97, .736, .375, .135, _rose, _pearl, .83, .427),
  (4.11, .91, .29, .094, _aqua, _pearl, .928, .32),
];

class _Score {
  int seed = 20270101;
  double random() =>
      (seed = (seed * 1664525 + 1013904223) & 0xffffffff) / 4294967296;
  late final stars = [for (final shell in _shells) _sparks(shell)];
  List<_Spark> _sparks(_Shell shell) {
    final count = (680 * shell.$4).round();
    return List.generate(count, (i) {
      final ring = i % 4 == 0, small = i % 4 == 1;
      final theta =
          (ring ? i * math.pi * 2 / count : i * 2.39996) + random() * .038;
      final z = ring ? 0.0 : 1 - 2 * i / count;
      final speed =
          math.sqrt(1 - z * z) * (.87 + .145 * random()) * (small ? .47 : 1);
      return (
        x: math.cos(theta) * speed,
        y: math.sin(theta) * speed,
        z: z,
        life: (.86 + random() * .57) * (small ? .72 : 1),
        seed: random(),
        color: small
            ? shell.$6
            : ring && shell.$5 != _gold
            ? _pearl
            : shell.$5,
      );
    });
  }

  static Path two(double x) => Path()
    ..moveTo(x + 19, 44)
    ..cubicTo(x + 2, 29, x + 61, -7, x + 79, 14)
    ..cubicTo(x + 97, 36, x + 42, 83, x + 4, 111)
    ..cubicTo(x + 29, 94, x + 55, 122, x + 86, 99);
  late final letters = [
    _outline(two(0), [1, 3, 3, 10, 9, 5, 3, 2, 10, 9, 1]),
    _outline(
      Path()
        ..moveTo(155, 12)
        ..cubicTo(126, 3, 77, 104, 109, 111)
        ..cubicTo(145, 121, 200, -8, 146, 13),
      [1, 6, 11, 11, 5, 3, 6, 9, 7, 3, 1],
    ),
    _outline(two(180), [1, 3, 3, 10, 9, 5, 3, 2, 10, 9, 1]),
    _outline(
      Path()
        ..moveTo(281, 34)
        ..cubicTo(301, -1, 332, 30, 366, 7)
        ..cubicTo(339, 40, 303, 90, 295, 121),
      [1, 7, 11, 8, 3, 2, 4, 8, 12, 11, 1],
    ),
    _outline(
      Path()
        ..moveTo(77, 144)
        ..quadraticBezierTo(173, 117, 319, 139)
        ..quadraticBezierTo(367, 147, 386, 125),
      [.2, 2, 4, 3, 1, 1, 1, 1, 2, 1, .2],
    ),
  ];
  List<(Offset, Offset)> _outline(Path stroke, List<double> widths) {
    final metric = stroke.computeMetrics().first;
    return List.generate(161, (i) {
      final tangent = metric.getTangentForOffset(metric.length * i / 160)!;
      final j = math.min(9, i ~/ 16),
          r = (widths[j] + (widths[j + 1] - widths[j]) * (i / 16 - j)) * .5;
      return (
        tangent.position,
        Offset(tangent.vector.dy, -tangent.vector.dx) * r,
      );
    });
  }

  final halos = <Color, ui.Image>{};
  ui.Image glow(Color color) => halos.putIfAbsent(color, () {
    final rec = ui.PictureRecorder(), c = Canvas(rec);
    const box = Rect.fromLTWH(0, 0, 64, 64);
    c.drawRect(
      box,
      Paint()
        ..shader = RadialGradient(
          colors: [
            for (final a in [255, 189, 88, 24, 0]) color.withAlpha(a),
          ],
          stops: const [0, .09, .26, .59, 1],
        ).createShader(box),
    );
    final pic = rec.endRecording();
    final img = pic.toImageSync(64, 64);
    pic.dispose();
    return img;
  });
  void dispose() {
    for (final img in halos.values) {
      img.dispose();
    }
  }
}

class _Fireworks extends CustomPainter {
  const _Fireworks(this.score, this.t, this.still);
  final _Score score;
  final double t;
  final bool still;
  @override
  void paint(Canvas c, Size size) {
    final w = size.width, h = size.height;
    if (w < 2 || h < 2) return;
    final paint = Paint()..blendMode = BlendMode.plus;
    void glow(Color color, Offset p, double r, double alpha) {
      if (alpha <= 0 || r <= 0) return;
      paint.color = Colors.white.withValues(alpha: alpha.clamp(0.0, 1.0));
      c.drawImageRect(
        score.glow(color),
        const Rect.fromLTWH(0, 0, 64, 64),
        Rect.fromCircle(center: p, radius: r),
        paint,
      );
    }

    void glint(Offset p, double r, double opacity) {
      glow(_pearl, p, r, opacity);
      paint
        ..color = _pearl.withValues(alpha: opacity * .85)
        ..strokeWidth = .8;
      c.drawLine(p.translate(-r, 0), p.translate(r, 0), paint);
      c.drawLine(p.translate(0, -r * .75), p.translate(0, r * .75), paint);
    }

    final narrow = 1 - _ease(.72, 1.42, w / h),
        unit = math.max(.72, math.min(w, h) / 740);
    final pull = _ease(.76, 1.91, t);
    final horizon =
        h *
        (.5 +
            (.061 + (still ? 0 : .12 * pull)) * _ease(.25, 1.32, w / h) +
            .044 * narrow);
    c.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(0xff120a27)
                .withValues(alpha: .43 * _ease(.77, 1.62, t)),
            Colors.transparent,
          ],
        ).createShader(Offset.zero & size),
    );
    for (final (index, s) in _shells.indexed) {
      final age = t - s.$1, flight = .46 + s.$4 * 1.6;
      if (age < -flight || age >= 1.45) continue;
      final x = w * (s.$2 + (s.$7 - s.$2) * narrow),
          y = h * (s.$3 + (s.$8 - s.$3) * narrow);
      final center = Offset(x, y);
      final radius =
          s.$4 * math.min(h, math.min(w * .76, h * (1 - .57 * narrow)));
      if (age < .19) {
        final u = (1 + age / flight).clamp(0.0, 1.0),
            bend = (x < w / 2 ? 1 : -1) * radius * .46;
        for (var i = 28; i >= 0; i--) {
          final f = u - i / 48;
          if (f < 0) continue;
          final p = Offset(
            x + bend * (1 - f) + math.sin(i * 8) * i * .12 * unit,
            y + (horizon - y) * (1 - f) * (1 - .46 * f) + math.max(age, 0) * i,
          );
          final a = (1 - i / 29) * (1 - i / 29) * (1 - _ease(0, .19, age));
          glow(_gold, p, (i == 0 ? 24 : 5) * unit, a);
          c.drawRect(
            Rect.fromLTWH(p.dx - unit, p.dy, 1.5 * unit, 3 * unit),
            paint..color = _pearl.withValues(alpha: a),
          );
          if (i == 0) glint(p, 12 * unit, a);
        }
        if (age < 0) continue;
      }
      final flash = 1 - _ease(.01, .32, age);
      glow(
        s.$5,
        center,
        radius * 1.85,
        .26 * (1 - _ease(.12, 1.25, age)) + .58 * flash,
      );
      if (flash > 0) glint(center, radius * .39, flash);
      for (final star in score.stars[index]) {
        if (age >= star.life) continue;
        final fade = 1 - _ease(star.life * .46, star.life, age);
        final wave = math.sin(star.seed * 99 + age * 22);
        final a = fade * (.62 + .38 * wave * wave);
        final tail = math.min(
          age,
          (.18 + .39 * star.seed) * (s.$5 == _gold ? 1.18 : .72),
        );
        Offset point(double u) {
          final d = 1 - math.exp(-2.65 * u), front = d / (1 - star.z * d * .16);
          return Offset(
            x + (star.x * front + u * u * .068) * radius,
            y + (star.y * front + (u - d / 2.65) * .38) * radius,
          );
        }

        final pos = point(age);
        var prev = pos;
        paint.strokeWidth = (.58 + star.seed * .7) * unit;
        for (var j = 1; j <= 4; j++) {
          final next = point(age - tail * j / 4);
          paint.color = star.color.withValues(alpha: a * (.9 - j * .2));
          c.drawLine(prev, next, paint);
          prev = next;
        }
        glow(star.color, pos, unit * (4.1 + star.seed * 5), a);
        c.drawCircle(
          pos,
          unit * (.5 + star.seed * .8),
          paint..color = _pearl.withValues(alpha: a),
        );
        if (star.seed > .945 && wave * wave > .34) {
          glint(pos, unit * 9, a * wave * wave);
        }
        // Reflected sparks scatter along the moving horizontal ripples.
        final ry = 2 * horizon - pos.dy;
        if (ry < h && ry > horizon) {
          final rx = pos.dx + 8 * math.sin(ry * 1.6 + t * 6);
          paint
            ..color = star.color.withValues(alpha: a * .32)
            ..strokeWidth = unit * 1.45;
          c.drawLine(Offset(rx - 6, ry), Offset(rx + 5, ry), paint);
        }
      }
    }
    if (t < 1.61) return;
    final (top, scale) = _writingBox(size, still);
    c.save();
    c.translate(w / 2 - 183 * scale, top);
    c.scale(scale);
    final gilt = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: [0, .32, .6, .77, 1],
        colors: [
          Color(0xffffe499),
          Color(0xfffffde5),
          Color(0xffffca67),
          Color(0xfffff5ce),
          Color(0xfff9ac54),
        ],
      ).createShader(const Rect.fromLTWH(0, 0, 366, 143));
    for (final (i, points) in score.letters.indexed) {
      final f = ((t - 1.61 - i * .286) / .45).clamp(0.0, 1.0);
      if (f == 0) continue;
      final end = ((1 - math.pow(1 - f, 1.37)) * 160).floor();
      final path = Path()
        ..addPolygon([
          for (int j = 0; j <= end; j++) points[j].$1 + points[j].$2,
          for (int j = end; j >= 0; j--) points[j].$1 - points[j].$2,
        ], true);
      c.drawPath(
        path,
        Paint()
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6)
          ..color = const Color(0xbaff8d28),
      );
      c.drawPath(path, gilt);
      if (f < 1) glint(points[end].$1, 18, 1);
      for (int j = 0; j < end; j += 4) {
        final age = t - 1.61 - i * .286 - j / 400;
        if (age < 0 || age > 1.1) continue;
        glow(
          _pearl,
          points[j].$1.translate(
            math.sin(j * 2) * 34 * age,
            -math.cos(j) * 44 * age + 29 * age * age,
          ),
          2.7,
          .8 * (1 - age / 1.1),
        );
      }
    }
    c.restore();
  }

  @override
  bool shouldRepaint(_Fireworks old) => old.t != t || old.still != still;
}
