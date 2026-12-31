import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/site_localization.dart';
import 'room_display.dart';

/// The scene loads underneath the two doors. A failed image, route change or
/// explicit skip must never keep the room or its keyboard locked.
class RoomEntrance extends StatefulWidget {
  const RoomEntrance({
    super.key,
    required this.display,
    required this.child,
    this.enabled = true,
    this.onPreviewEnd,
  });
  final RoomDisplayController display;
  final bool enabled;
  final Widget child;
  final VoidCallback? onPreviewEnd;

  static Future<void> preview(
    BuildContext context,
    RoomDisplayController display,
  ) => showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).closeButtonLabel,
    transitionDuration: const Duration(milliseconds: 150),
    pageBuilder: (ctx, _, _) => RoomEntrance(
      display: display,
      onPreviewEnd: () => Navigator.of(ctx).maybePop(),
      child: const SizedBox.expand(),
    ),
  );
  @override
  State<RoomEntrance> createState() => _RoomEntranceState();
}

class _RoomEntranceState extends State<RoomEntrance>
    with SingleTickerProviderStateMixin {
  static const _corridor = AssetImage(
    'assets/edition/entry/moonlight-corridor.webp',
  );
  static const _portrait = AssetImage(roomIllustration);
  late final _clock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2938),
  );
  bool _checked = false, _visible = false, _started = false, _claimed = false;
  bool get _preview => widget.onPreviewEnd != null;
  Timer? _deadline;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disabled = MediaQuery.disableAnimationsOf(context);
    if (_checked) {
      if (_visible &&
          (disabled && !_preview ||
              MediaQuery.viewInsetsOf(context).bottom > 0 ||
              !TickerMode.valuesOf(context).enabled)) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _close());
      }
      return;
    }
    _checked = true;
    if (!widget.enabled ||
        !TickerMode.valuesOf(context).enabled ||
        MediaQuery.viewInsetsOf(context).bottom > 0) {
      return;
    }
    if (!_preview) {
      _claimed = widget.display.claimWelcome(reducedMotion: disabled);
      if (!_claimed) return;
    }
    _visible = true;
    unawaited(_prepare(disabled));
  }

  Future<void> _prepare(bool reduced) async {
    _deadline = Timer(const Duration(milliseconds: 1800), _close);
    var failed = false;
    try {
      await Future.wait([
        for (final image in [_corridor, _portrait])
          precacheImage(image, context, onError: (_, _) => failed = true),
      ]);
    } catch (_) {
      failed = true;
    }
    if (!mounted || !_visible) return;
    if (failed || ModalRoute.of(context)?.isCurrent == false) {
      _close();
      return;
    }
    _deadline?.cancel();
    if (_claimed) {
      widget.display.finishWelcome();
      _claimed = false;
    }
    setState(() => _started = true);
    if (reduced) {
      _clock.value = 2100 / 2938;
    } else {
      _clock.forward().whenCompleteOrCancel(_close);
    }
  }

  void _close() {
    if (!mounted || !_visible) return;
    _visible = false;
    _deadline?.cancel();
    if (_claimed) {
      widget.display.finishWelcome(shown: false);
      _claimed = false;
    }
    _clock.stop();
    setState(() {});
    if (ModalRoute.of(context)?.isCurrent != false) widget.onPreviewEnd?.call();
  }

  @override
  void dispose() {
    _visible = false;
    if (_claimed) widget.display.finishWelcome(shown: false);
    _deadline?.cancel();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (
      name,
      greeting,
      invitation,
      title,
      skip,
    ) = switch (SiteLocaleScope.maybeOf(context)?.language) {
      'ja' => ('月見ヤチヨ', '来てくれたんだ。', 'こっち、空いてるよ。', 'プライベートルーム', 'スキップ'),
      'en' => (
        'Yachiyo Runami',
        'Come on in.',
        'I saved you a seat.',
        'Private Room',
        'Skip intro',
      ),
      _ => ('月见八千代', '来啦？', '给你留了个位子。', '私人居所', '跳过开场'),
    };
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeFocus(
          excluding: _visible,
          child: IgnorePointer(ignoring: _visible, child: widget.child),
        ),
        if (_visible)
          BlockSemantics(
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape): _close,
              },
              child: Material(
                type: MaterialType.transparency,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ExcludeSemantics(
                      child: RepaintBoundary(
                        child: LayoutBuilder(
                          builder: (ctx, box) {
                            final w = box.maxWidth,
                                h = box.maxHeight,
                                narrow = w <= h;
                            final inner = math.min(w, 1400) * .88;
                            final width = narrow
                                ? math.min(
                                    inner,
                                    math.min(
                                      h * .51,
                                      math.max(0.0, (h - 235) * .8),
                                    ),
                                  )
                                : math.min(h * .74, inner * 5 / 9);
                            final center = Offset(
                              narrow ? w / 2 : w / 2 + inner * 2 / 9,
                              narrow ? h / 2 - 43 : h / 2,
                            );
                            final rect = Rect.fromCenter(
                              center: center,
                              width: width,
                              height: width * 1.25,
                            );
                            final hand = Offset(
                              rect.left + rect.width * .21,
                              rect.top + rect.height * .34,
                            );
                            final textW = narrow ? inner : inner * .42;
                            final size = narrow
                                ? (w * .059).clamp(22.0, 40.0)
                                : (w * .033).clamp(22.0, 52.0);
                            final copy = Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: narrow
                                  ? CrossAxisAlignment.center
                                  : CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '——   $name${narrow ? '   ——' : ''}',
                                  style: TextStyle(
                                    color: const Color(0xffb9eddf),
                                    letterSpacing: 1.7,
                                    fontSize: (w * .0115).clamp(12.0, 16.0),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                SizedBox(height: size * .35),
                                Text(
                                  '$greeting${narrow ? ' ' : '\n'}$invitation',
                                  textAlign: narrow
                                      ? TextAlign.center
                                      : TextAlign.left,
                                  style: TextStyle(
                                    fontSize: size,
                                    height: 1.35,
                                    fontFamily: 'Georgia',
                                    fontWeight: FontWeight.w500,
                                    letterSpacing: size * .025,
                                    color: const Color(0xfffff5e7),
                                    shadows: const [
                                      Shadow(
                                        color: Color(0xff11162d),
                                        blurRadius: 14,
                                        offset: Offset(0, 2),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            );
                            final backdrop = Stack(
                              fit: StackFit.expand,
                              children: [
                                const Image(
                                  image: _corridor,
                                  fit: BoxFit.cover,
                                ),
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: narrow
                                          ? Alignment.bottomCenter
                                          : Alignment.centerLeft,
                                      end: narrow
                                          ? Alignment.topCenter
                                          : Alignment.centerRight,
                                      colors: const [
                                        Color(0xee101629),
                                        Color(0x30191e34),
                                        Colors.transparent,
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            );
                            return AnimatedBuilder(
                              animation: _clock,
                              builder: (context, _) {
                                final t = _clock.value * 2938;
                                double progress(
                                  double delay,
                                  double duration, [
                                  Curve easing = const Cubic(.2, .6, .35, 1),
                                ]) => easing.transform(
                                  ((t - delay) / duration).clamp(0.0, 1.0),
                                );
                                final alpha = progress(893, 440),
                                    reveal = progress(
                                      2360,
                                      578,
                                      Curves.easeInOutCubic,
                                    );
                                final lamp = hand.translate(
                                  0,
                                  -(h * .042).clamp(20, 47) / 1.72 -
                                      4 -
                                      15 *
                                          progress(1130, 950, Curves.easeInOut),
                                );
                                final door = progress(
                                  245,
                                  940,
                                  const Cubic(.65, 0, .27, 1),
                                );
                                return ClipPath(
                                  clipper: _Reveal(lamp, reveal),
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      const ColoredBox(
                                        color: Color(0xff18192c),
                                      ),
                                      if (_started) ...[
                                        backdrop,
                                        Positioned.fromRect(
                                          rect: rect,
                                          child: Opacity(
                                            opacity: progress(485, 440),
                                            child: const Image(
                                              image: _portrait,
                                            ),
                                          ),
                                        ),
                                        Positioned(
                                          left: narrow
                                              ? (w - inner) / 2
                                              : w / 2 - inner * .48,
                                          width: textW,
                                          top:
                                              (narrow
                                                  ? rect.bottom + 8
                                                  : h / 2 - size * 1.45) +
                                              8 * (1 - alpha),
                                          height: narrow
                                              ? math.max(
                                                  1,
                                                  h - rect.bottom - 22,
                                                )
                                              : size * 4.3,
                                          child: Opacity(
                                            opacity: alpha,
                                            child: FittedBox(
                                              fit: BoxFit.scaleDown,
                                              alignment: narrow
                                                  ? Alignment.topCenter
                                                  : Alignment.centerLeft,
                                              child: SizedBox(
                                                width: textW,
                                                child: copy,
                                              ),
                                            ),
                                          ),
                                        ),
                                        CustomPaint(
                                          painter: _Lantern(t, lamp, hand),
                                        ),
                                      ],
                                      if (door < 1) ...[
                                        for (final side in [-1, 1])
                                          Positioned(
                                            left:
                                                w / 2 +
                                                side * w * .515 * door -
                                                (side < 0 ? w / 2 : 0),
                                            top: 0,
                                            bottom: 0,
                                            width: w / 2 + .5,
                                            child: Transform.flip(
                                              flipX: side > 0,
                                              child: const RepaintBoundary(
                                                child: CustomPaint(
                                                  painter: _Door(),
                                                ),
                                              ),
                                            ),
                                          ),
                                        if (t < 480)
                                          Center(
                                            child: Container(
                                              width: 2,
                                              height: h * (.08 + .92 * t / 480),
                                              color: Colors.white.withValues(
                                                alpha: math
                                                    .sin(math.pi * t / 480)
                                                    .abs(),
                                              ),
                                            ),
                                          ),
                                        Positioned(
                                          left: 12,
                                          right: 12,
                                          top: h * .76 + 9 * progress(170, 285),
                                          child: Opacity(
                                            opacity: 1 - progress(170, 285),
                                            child: FittedBox(
                                              fit: BoxFit.scaleDown,
                                              child: Column(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Text(
                                                    title,
                                                    style: TextStyle(
                                                      fontSize: (h * .03).clamp(
                                                        18,
                                                        26,
                                                      ),
                                                      fontFamily: 'Georgia',
                                                      letterSpacing: 4,
                                                      color: Colors.white,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 8),
                                                  const Text(
                                                    'TSUKUYOMI SPACE',
                                                    style: TextStyle(
                                                      color: Color(0xfff8d9b1),
                                                      fontSize: 10.4,
                                                      letterSpacing: 3.6,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                      if (reveal > 0)
                                        ColoredBox(
                                          color: const Color(0xfffffbea)
                                              .withValues(
                                                alpha:
                                                    .62 *
                                                    math
                                                        .sin(math.pi * reveal)
                                                        .abs(),
                                              ),
                                        ),
                                    ],
                                  ),
                                );
                              },
                            );
                          },
                        ),
                      ),
                    ),
                    SafeArea(
                      child: Align(
                        alignment: Alignment.topRight,
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: TextButton(
                            key: const Key('skip-moonlight-entry'),
                            autofocus: true,
                            style: TextButton.styleFrom(
                              foregroundColor: Colors.white,
                              backgroundColor: Colors.black38,
                              side: const BorderSide(color: Colors.white30),
                            ),
                            onPressed: _close,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(skip),
                                const SizedBox(width: 8),
                                const Icon(
                                  Icons.fast_forward_outlined,
                                  size: 16,
                                ),
                              ],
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
      ],
    );
  }
}

class _Reveal extends CustomClipper<Path> {
  const _Reveal(this.center, this.amount);
  final Offset center;
  final double amount;
  @override
  Path getClip(Size size) {
    final radius = Offset(
      math.max(center.dx, size.width - center.dx),
      math.max(center.dy, size.height - center.dy),
    ).distance;
    final clip = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size);
    if (amount > 0) {
      clip.addOval(Rect.fromCircle(center: center, radius: radius * amount));
    }
    return clip;
  }

  @override
  bool shouldReclip(_Reveal oldClipper) =>
      oldClipper.amount != amount || oldClipper.center != center;
}

class _Door extends CustomPainter {
  const _Door();
  @override
  void paint(Canvas c, Size size) {
    final w = size.width, h = size.height, frame = Offset.zero & size;
    c.save();
    c.clipRect(frame);
    final center = Offset(w, h * .44), r = math.min(w * .65, h * .255);
    const wood = Color(0xff18192c), cream = Color(0xffeed3a2);
    final dark = Paint()..color = wood;
    c.drawRect(
      frame,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(1, -.1),
          radius: 1.45,
          colors: [Color(0xff393950), wood],
        ).createShader(frame),
    );
    final col = (w - 10) / 3;
    if (col > 5) {
      final margin = math.min(h * .13, (h * .06).clamp(30.0, 100.0));
      for (var i = 0; i < 3; i++) {
        final outer = Rect.fromLTWH(i * col, margin, col, h - 2 * margin);
        c.drawRect(outer, dark);
        final inner = outer.deflate(3.5);
        c.drawRect(
          inner,
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xff46405c), Color(0xff323048), Color(0xff201d34)],
            ).createShader(inner),
        );
        for (var x = 1; x < 3; x++) {
          c.drawLine(
            Offset(outer.left + x * col / 3, margin),
            Offset(outer.left + x * col / 3, h - margin),
            dark..strokeWidth = 2,
          );
        }
        for (var y = 1; y < 8; y++) {
          final dy = margin + outer.height * y / 8;
          c.drawLine(
            Offset(outer.left, dy),
            Offset(outer.right, dy),
            dark..strokeWidth = 1.5,
          );
        }
        for (final y in [.025, .975]) {
          final dy = margin + outer.height * y;
          c.drawLine(
            Offset(outer.left + col * .1, dy),
            Offset(outer.right - col * .1, dy),
            Paint()..color = const Color(0x8cfae6b2),
          );
        }
      }
    }
    final moon = Rect.fromCircle(center: center, radius: r);
    c.drawCircle(
      center,
      r + 10,
      Paint()
        ..color = const Color(0x8cfae6b2)
        ..style = PaintingStyle.stroke,
    );
    c.drawCircle(center, r + 4, Paint()..color = const Color(0xff28253b));
    c.drawCircle(
      center,
      r,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-.1, -.3),
          radius: .7,
          colors: [
            Color(0xfffffae3),
            Color(0xfff8d9b1),
            cream,
            Color(0xffae896c),
          ],
        ).createShader(moon),
    );
    c.save();
    c.clipPath(Path()..addOval(moon));
    for (var i = 0; i < 13; i++) {
      c.drawCircle(
        center.translate(0, r * 1.8),
        r * (.9 + i * .16),
        Paint()
          ..style = PaintingStyle.stroke
          ..color = const Color(0x80fff4e1)
          ..strokeWidth = 1,
      );
    }
    const coords = [
      0,
      63,
      33,
      63,
      34,
      51,
      33,
      50,
      33,
      49,
      34,
      49,
      34,
      34,
      27,
      33,
      24,
      32,
      23,
      28,
      27,
      29,
      36,
      30,
      50,
      30,
      50,
      34,
      36,
      34,
      37,
      40,
      50,
      40,
      50,
      42,
      37,
      42,
      38,
      61,
      50,
      61,
      50,
      63,
      41,
      63,
      42,
      64,
      34,
      65,
      32,
      66,
      24,
      64,
      0,
      65,
    ];
    final torii = Path()
      ..addPolygon([
        for (int i = 0; i < coords.length; i += 2)
          Offset(
            moon.left + coords[i] * r / 50,
            moon.top + coords[i + 1] * r / 50,
          ),
      ], true);
    c.drawPath(torii, dark);
    for (var i = 0; i < 10; i++) {
      c.drawRect(
        Rect.fromLTWH(
          moon.left + r * .66,
          moon.top + r * (1.32 + i * .048),
          r * .06,
          r * .022,
        ),
        Paint()..color = wood.withValues(alpha: 1 - i / 10),
      );
    }
    c.restore();
    c.drawRect(Rect.fromLTWH(w - 5, 0, 5, h), dark);
    c.drawRect(Rect.fromLTWH(w - 7, 0, 2, h), Paint()..color = cream);
    c.restore();
  }

  @override
  bool shouldRepaint(_Door oldDelegate) => false;
}

class _Lantern extends CustomPainter {
  const _Lantern(this.t, this.lamp, this.hand);
  final double t;
  final Offset lamp, hand;
  @override
  void paint(Canvas c, Size size) {
    final alpha = ((t - 1110) / 330).clamp(0.0, 1.0);
    if (alpha > 0) {
      final d = (size.height * .042).clamp(20.0, 47.0);
      void glow(Offset pos, double radius, Color color) {
        final box = Rect.fromCircle(center: pos, radius: radius);
        c.drawCircle(
          pos,
          radius,
          Paint()
            ..shader = RadialGradient(
              colors: [
                color.withValues(alpha: .98 * alpha),
                color.withValues(alpha: .36 * alpha),
                color.withValues(alpha: 0),
              ],
            ).createShader(box),
        );
      }

      glow(hand, 11, const Color(0xffbff7ec));
      final ring = ((t - 1310) / 770).clamp(0.0, 1.0);
      if (ring > 0 && ring < 1) {
        c.drawCircle(
          hand,
          15 * (.78 + 1.67 * ring),
          Paint()
            ..color = const Color(0xffc2f7e8)
                .withValues(alpha: .76 * (1 - ring))
            ..style = PaintingStyle.stroke,
        );
      }
      glow(lamp, d * 1.45, const Color(0xffffe7bc));
      c.save();
      c.translate(lamp.dx, lamp.dy);
      c.rotate((-.105 + .175 * ((t - 1130) / 950).clamp(0.0, 1.0)));
      c.scale(.7 + .3 * alpha);
      final shape = Path()
        ..moveTo(-d / 2, -d * .58)
        ..lineTo(d / 2, -d * .58)
        ..lineTo(d * .4, d * .5)
        ..lineTo(0, d * .58)
        ..lineTo(-d * .4, d * .5)
        ..close();
      c.drawPath(
        shape,
        Paint()
          ..shader = RadialGradient(
            radius: .7,
            colors: [
              const Color(0xfffffbea).withValues(alpha: alpha),
              const Color(0xffffe9a6).withValues(alpha: alpha),
              const Color(0xfff8cda3).withValues(alpha: alpha * .2),
            ],
          ).createShader(shape.getBounds()),
      );
      c.drawLine(
        Offset(-d / 2, -d * .58),
        Offset(d / 2, -d * .58),
        Paint()
          ..strokeWidth = 3
          ..color = const Color(0xffeed3a2).withValues(alpha: alpha),
      );
      c.restore();
    }
    if (t > 440 && t < 2320) {
      for (var i = 0; i < 18; i++) {
        final start = 440 + i * 89 % 520;
        if (t <= start) continue;
        final f = (t - start) / (2320 - start);
        final depth = (i % 4) / 3;
        final angle = math.pi / 180 * (i * 65 + 210 * f);
        final x =
            size.width * ((i + 1) * 41 % 102) / 100 - (42 + depth * 76) * f;
        final y =
            size.height * ((i + 1) * 23 % 98) / 100 -
            36 +
            (82 + depth * 148) * f;
        final opacity =
            (.43 + depth * .46) * (math.min(f, 1 - f) * 4).clamp(0, 1);
        c.save();
        c.translate(x, y);
        c.rotate(angle);
        c.scale(.68 + depth * .56, math.cos((i * 8 + 286 * f) * math.pi / 180));
        c.drawPath(
          Path()
            ..moveTo(-7, 0)
            ..quadraticBezierTo(-2, -5, 7, -1)
            ..quadraticBezierTo(1, 5, -7, 0),
          Paint()..color = const Color(0xffffd9e3).withValues(alpha: opacity),
        );
        c.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_Lantern old) => old.t != t || old.hand != hand;
}
