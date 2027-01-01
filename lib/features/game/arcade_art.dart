import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../core/distribution.dart';
import '../../core/site_localization.dart';
import 'game_copy.dart';

String arcadeCopy(BuildContext context, String key) {
  final lang = SiteLocaleScope.maybeOf(context)?.language ?? 'zh';
  final value =
      gameTranslations[lang]?[key] ?? gameTranslations['zh']?[key] ?? key;
  return switch (key) {
    'errors.balance' when isGooglePlayBuild => switch (lang) {
      'en' => 'Insufficient balance.',
      'ja' => '残高が不足しています。',
      _ => '余额不足。',
    },
    'saved' || 'unsaved' =>
      value
          .replaceAll('浏览器', '设备')
          .replaceAll('browser', 'device')
          .replaceAll('ブラウザ', '端末'),
    _ => value,
  };
}

/// Shared by the static library tile and the practice view. The interactive
/// track has its own repainter, keeping all of this scenery off its frame loop.
class ArcadeLake extends StatelessWidget {
  const ArcadeLake({super.key, this.mini = false});
  final bool mini;
  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: LayoutBuilder(
      builder: (context, box) {
        final mobile = box.maxWidth <= 690 && !mini;
        return Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(painter: _Sky(mini)),
            Align(
              alignment: Alignment.bottomCenter,
              child: FractionallySizedBox(
                widthFactor: 1,
                heightFactor: mini
                    ? .73
                    : mobile
                    ? .47
                    : .59,
                child: SvgPicture.asset(
                  'assets/edition/commons/arc-hills.svg',
                  fit: BoxFit.fill,
                  excludeFromSemantics: true,
                ),
              ),
            ),
            if (!mini) ...[
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment(mobile ? .92 : .4, 0),
                    colors: [
                      Color(mobile ? 0xbd121733 : 0xa6151232),
                      const Color(0x00151232),
                    ],
                  ),
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment(0, mobile ? -.12 : .3),
                    end: Alignment.bottomCenter,
                    colors: [
                      const Color(0x0015112e),
                      Color(mobile ? 0x70131535 : 0x9415112e),
                    ],
                  ),
                ),
              ),
            ],
          ],
        );
      },
    ),
  );
}

class _Sky extends CustomPainter {
  const _Sky(this.mini);
  final bool mini;
  @override
  void paint(Canvas c, Size s) {
    final w = s.width, h = s.height, mobile = w <= 690 && !mini;
    final rect = Offset.zero & s;
    final brush = Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        Offset(0, h),
        const [
          Color(0xff0c1034),
          Color(0xff5b548d),
          Color(0xffe6a5c5),
          Color(0xff534a89),
          Color(0xff151a45),
        ],
        const [0, .35, .62, .73, 1],
      );
    c.drawRect(rect, brush);
    c.save();
    c.scale(1, h / w);
    brush.shader = ui.Gradient.radial(Offset(w * .72, w * .49), w * .42, const [
      Color(0x79f498bb),
      Color(0x00f498bb),
    ]);
    c.drawRect(Rect.fromLTWH(0, 0, w, w), brush);
    c.restore();
    brush.shader = null;
    for (var i = 0; i < 52; i++) {
      final point = Offset(
        w * (i * 13.31 % 97 + 1) / 100,
        h * (i * i * 7.13 % 53 + 1) / 100,
      );
      brush.color = Colors.white.withValues(alpha: (i % 4 + 1) * .2);
      c.drawCircle(point, 1, brush);
      c.drawCircle(
        point,
        2,
        Paint()
          ..color = brush.color
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      );
    }
    final radius = (mini ? w * .23 : math.min(w * .26, (h + 64) * .34)) / 2;
    final center = Offset(
      w *
          (mini
              ? .68
              : mobile
              ? .83
              : .73),
      h * (mobile ? .20 : .39),
    );
    c.drawCircle(
      center,
      radius,
      Paint()
        ..color = const Color(0x94ffe2c8)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * .45),
    );
    c.drawCircle(
      center,
      radius,
      Paint()
        ..shader = ui.Gradient.radial(
          center + Offset(-.3 * radius, -.62 * radius),
          radius * 1.7,
          const [Color(0xfffffdf7), Color(0xffffdfc7)],
        ),
    );
  }

  @override
  bool shouldRepaint(_Sky old) => mini != old.mini;
}

void paintGomokuStone(Canvas canvas, Offset center, double radius, int color) {
  final white = color == 2;
  canvas.drawCircle(
    center + Offset(radius * .09, radius * .21),
    radius,
    Paint()
      ..color = const Color(0x594e280f)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * .2),
  );
  final highlight = center + Offset(-radius * .3, -radius * .48);
  canvas.drawCircle(
    center,
    radius,
    Paint()
      ..shader = ui.Gradient.radial(
        highlight,
        radius * 1.53,
        white
            ? const [Color(0xffffffff), Color(0xfff7f7f8), Color(0xffcbc9d2)]
            : const [
                Color(0xff687183),
                Color(0xff252936),
                Color(0xff111321),
                Color(0xff06070f),
              ],
        white ? const [0, .48, .84] : const [0, .38, .65, 1],
      ),
  );
  canvas.drawCircle(
    center,
    radius,
    Paint()
      ..color = const Color(0x3313111d)
      ..style = PaintingStyle.stroke
      ..strokeWidth = .8,
  );
}

class ArcadeMaple extends CustomPainter {
  const ArcadeMaple();
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawPaint(
      Paint()
        ..shader = ui.Gradient.linear(Offset.zero, Offset(w, h), const [
          Color(0xffe5ad85),
          Color(0xfff6e1be),
        ]),
    );
    final length = w * .91, step = length / 10;
    canvas.translate(w * .505, h * .5 - length * .04);
    canvas.transform(
      (Matrix4.identity()
            ..setEntry(3, 2, -1 / 630)
            ..rotateX(math.pi / 5)
            ..rotateZ(-math.pi * 19 / 180))
          .storage,
    );
    final line = Paint()
      ..color = const Color(0x91865525)
      ..strokeWidth = 1;
    for (var i = -7; i <= 7; i++) {
      canvas.drawLine(
        Offset(step * i, -length),
        Offset(step * i, length),
        line,
      );
      canvas.drawLine(
        Offset(-length, step * i),
        Offset(length, step * i),
        line,
      );
    }
    const points = [35, 43, 45, 52, 53, 54, 64, 46, 73];
    for (final (i, point) in points.indexed) {
      paintGomokuStone(
        canvas,
        Offset((point % 10 - 5) * step, (point ~/ 10 - 5) * step),
        step * .47,
        i.isEven ? 1 : 2,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(ArcadeMaple old) => false;
}
