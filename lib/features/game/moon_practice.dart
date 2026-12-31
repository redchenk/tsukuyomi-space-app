import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../core/site_localization.dart';
import '../room/room_controller.dart';
import '../site/native_site_shell.dart';
import '../site/site_icon.dart';
import 'arcade_art.dart';

enum MoonPhase { ready, running, paused, finished }

/// Same percentages on a track of any width. No wall clock or network input.
class MoonRound {
  MoonPhase phase = MoonPhase.ready;
  bool slow = false;
  int completed = 0, score = 0, streak = 0;
  String feedback = '';
  Duration _start = Duration.zero, _saved = Duration.zero;
  bool get playing => phase == MoonPhase.running;
  double position(Duration now) =>
      1 - (_saved + now - _start).inMicroseconds / (slow ? 2100000 : 1450000);
  void begin() {
    if (playing) return;
    if (phase != MoonPhase.paused) {
      _saved = Duration.zero;
      score = completed = streak = 0;
      feedback = '';
    }
    _start = Duration.zero;
    phase = MoonPhase.running;
  }

  void pause(Duration now) {
    if (!playing) return;
    _saved += now - _start;
    phase = MoonPhase.paused;
  }

  bool advance(Duration now, {bool tap = false}) {
    if (!playing || (!tap && position(now) >= .165)) return false;
    final delta = position(now) - .265;
    final points = !tap || delta.abs() > .10
        ? 0
        : delta.abs() < .047
        ? 100
        : 60;
    feedback = points == 100
        ? '正中'
        : points == 60
        ? '接住了'
        : tap && delta > 0
        ? '早了一点'
        : '错过了';
    score += points;
    streak = points == 0 ? 0 : streak + 1;
    completed++;
    _saved = Duration.zero;
    _start = now;
    if (completed == 12) phase = MoonPhase.finished;
    return true;
  }
}

class MoonPracticePage extends StatefulWidget {
  const MoonPracticePage({
    super.key,
    required this.controller,
    required this.onGo,
    this.onTheme,
  });
  final RoomController controller;
  final ValueChanged<String> onGo;
  final VoidCallback? onTheme;
  static const bestKey = 'tsukuyomi.practice.best';
  @override
  State<MoonPracticePage> createState() => _MoonPracticePageState();
}

class _MoonPracticePageState extends State<MoonPracticePage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final round = MoonRound();
  late final Ticker ticker;
  final orb = ValueNotifier<double>(1);
  final keyboard = FocusNode(), startFocus = FocusNode();
  int best = 0;
  Duration now = Duration.zero;
  bool foreground = true;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ticker = createTicker((elapsed) {
      now = elapsed;
      _advance();
    });
    unawaited(_loadBest());
  }

  Future<void> _loadBest() async {
    try {
      final value =
          int.tryParse(
            await widget.controller.storage.draft(MoonPracticePage.bestKey),
          ) ??
          0;
      if (mounted && value > best) setState(() => best = value.clamp(0, 1200));
    } catch (_) {}
  }

  Future<void> _record() async {
    try {
      await widget.controller.storage.saveDraft(
        MoonPracticePage.bestKey,
        '$best',
      );
    } catch (_) {}
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.isCurrentOf(context) == false) _pause();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (!foreground) _pause();
  }

  @override
  void didChangeViewFocus(ui.ViewFocusEvent event) {
    if (event.state == ui.ViewFocusState.unfocused &&
        event.viewId == View.of(context).viewId) {
      _pause();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ticker.dispose();
    orb.dispose();
    keyboard.dispose();
    startFocus.dispose();
    super.dispose();
  }

  void _begin() {
    if (round.playing || !foreground) return;
    setState(round.begin);
    now = Duration.zero;
    orb.value = round.position(now);
    ticker.start();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && round.playing) keyboard.requestFocus();
    });
  }

  void _stop() {
    ticker.stop();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && foreground && ModalRoute.isCurrentOf(context) == true) {
        startFocus.requestFocus();
      }
    });
  }

  void _pause() {
    if (!round.playing) return;
    setState(() => round.pause(now));
    _stop();
  }

  void _advance({bool tap = false}) {
    if (!round.playing) return;
    if (round.advance(now, tap: tap)) {
      if (round.phase == MoonPhase.finished) {
        _stop();
        if (round.score > best) {
          best = round.score;
          unawaited(_record());
        }
      }
      setState(() {});
    }
    orb.value = round.position(now);
  }

  KeyEventResult _key(FocusNode node, KeyEvent e) {
    if (!round.playing ||
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed ||
        HardwareKeyboard.instance.isAltPressed) {
      return KeyEventResult.ignored;
    }
    if (e.logicalKey == LogicalKeyboardKey.escape) {
      if (e is KeyDownEvent) _pause();
      return KeyEventResult.handled;
    }
    if (e.logicalKey != LogicalKeyboardKey.space) return KeyEventResult.ignored;
    if (e is KeyDownEvent) _advance(tap: true);
    return KeyEventResult.handled;
  }

  Widget _track(double width, double height) {
    return Focus(
      focusNode: keyboard,
      onKeyEvent: _key,
      canRequestFocus: round.playing,
      child: Semantics(
        label: siteTranslate(context, '轻触轨道接住光点'),
        button: true,
        enabled: round.playing,
        onTap: round.playing ? () => _advance(tap: true) : null,
        child: Listener(
          key: const Key('practice-track'),
          behavior: HitTestBehavior.opaque,
          onPointerDown: (event) {
            if (event.buttons == kPrimaryButton) _advance(tap: true);
          },
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _TrackPainter(orb, round.playing, width, height),
            ),
          ),
        ),
      ),
    );
  }

  TextStyle _type(double size, {FontWeight weight = FontWeight.w500}) =>
      TextStyle(
        color: Colors.white,
        fontSize: size,
        fontWeight: weight,
        height: 1.3,
        shadows: const [Shadow(color: Color(0x6618163d), blurRadius: 14)],
      );
  Widget _intro(double w, double h) {
    final small = h < 495,
        paused = round.phase == MoonPhase.paused,
        finished = round.phase == MoonPhase.finished;
    final title = arcadeCopy(context, 'runner');
    final display = small
        ? (h < 340 ? 28.0 : 36.0)
        : (w * .066).clamp(48.0, 106.0);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (round.playing) ...[
          Text(
            '${round.completed + 1} / 12　·　${siteTranslate(context, "连击")} ${round.streak}',
            style: _type(16),
          ),
          const SizedBox(height: 10),
          Text(
            '${round.score}',
            style: _type(display, weight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Semantics(
            liveRegion: true,
            child: Text(
              '${siteTranslate(context, round.feedback)}${round.feedback == "正中"
                  ? "  +100"
                  : round.feedback == "接住了"
                  ? "  +60"
                  : ""}',
              style: _type(22, weight: FontWeight.w600),
            ),
          ),
        ] else ...[
          if (h > 360)
            Text(
              '${siteTranslate(context, "月光轨迹")}　/　${siteTranslate(context, "静音练习")}',
              style: _type(
                12,
                weight: FontWeight.w600,
              ).copyWith(letterSpacing: 1.6),
            ),
          Padding(
            padding: EdgeInsets.symmetric(vertical: small ? 4 : 10),
            child: Text(
              paused
                  ? siteTranslate(context, '已暂停')
                  : finished
                  ? '${round.score} ${siteTranslate(context, "分")}'
                  : title,
              style: _type(display, weight: FontWeight.w700),
            ),
          ),
          SiteText(
            finished ? '本轮完成 · 12 道月光' : '光点进入圆环时，轻触轨道或按空格。',
            style: _type(w <= 690 ? 14 : 16),
          ),
          SizedBox(
            height: small
                ? 6
                : w <= 690
                ? 18
                : 28,
          ),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (!paused)
                Semantics(
                  toggled: round.slow,
                  child: OutlinedButton.icon(
                    key: const Key('practice-speed'),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: const Color(0xab211f44),
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white60),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                    onPressed: () => setState(() => round.slow = !round.slow),
                    icon: const Icon(Icons.schedule, size: 17),
                    label: SiteText(round.slow ? '慢速' : '标准速度'),
                  ),
                ),
              FilledButton.icon(
                key: const Key('practice-start'),
                focusNode: startFocus,
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xff241e40),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                ),
                onPressed: _begin,
                icon: const Icon(Icons.play_arrow_rounded, size: 19),
                label: SiteText(
                  paused
                      ? '继续练习'
                      : finished
                      ? '再来一次'
                      : '开始练习',
                ),
              ),
              if (small) _full(),
            ],
          ),
          if (!small) ...[const SizedBox(height: 7), _full()],
        ],
      ],
    );
  }

  Widget _full() => TextButton.icon(
    key: const Key('practice-full'),
    style: _link,
    onPressed: () => widget.onGo('/game/kaguya-run?play=1'),
    iconAlignment: IconAlignment.end,
    icon: const Icon(Icons.north_east, size: 15),
    label: const SiteText('进入完整版'),
  );
  ButtonStyle get _link => TextButton.styleFrom(
    foregroundColor: Colors.white,
    padding: const EdgeInsets.symmetric(horizontal: 3),
  );
  @override
  Widget build(BuildContext context) => NativeSiteShell(
    controller: widget.controller,
    onGo: widget.onGo,
    onTheme: widget.onTheme,
    title: arcadeCopy(context, 'runner'),
    fixedViewport: true,
    child: LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth,
            h = box.maxHeight,
            mobile = w <= 690,
            small = h < 495;
        final left = mobile ? w * .07 : math.max((w - 1130) / 2, w * .08);
        return Stack(
          fit: StackFit.expand,
          children: [
            const ArcadeLake(),
            Positioned(
              top: small ? 1 : 10,
              left: w * .045,
              right: w * .045,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: TextButton.icon(
                      style: _link,
                      onPressed: () => widget.onGo('/game'),
                      icon: const SiteIcon(
                        'arrowLeft',
                        size: 17,
                        color: Colors.white,
                      ),
                      label: Text(
                        arcadeCopy(context, 'center'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  Flexible(
                    child: Text(
                      '${siteTranslate(context, "最高分")}　$best',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _type(14),
                    ),
                  ),
                  if (round.playing) ...[
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      key: const Key('practice-pause'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        backgroundColor: Colors.black26,
                        side: const BorderSide(color: Colors.white54),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      onPressed: _pause,
                      icon: const Icon(Icons.pause, size: 15),
                      label: const SiteText('暂停'),
                    ),
                  ],
                ],
              ),
            ),
            Positioned(
              top: small ? 45 : 66,
              bottom: h * (small ? .19 : .27),
              left: left,
              width: mobile
                  ? w * .88
                  : small
                  ? w * .86
                  : math.min(w * .52, 640.0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: SingleChildScrollView(child: _intro(w, h)),
              ),
            ),
            Positioned(
              left: w * (mobile ? .05 : .10),
              right: w * (mobile ? .05 : .10),
              bottom: h * (small ? .01 : .08),
              height: h * .19,
              child: _track(w, h),
            ),
          ],
        );
      },
    ),
  );
}

class _TrackPainter extends CustomPainter {
  _TrackPainter(this.position, this.playing, this.width, this.height)
    : super(repaint: position);
  final ValueNotifier<double> position;
  final bool playing;
  final double width, height;
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, mid = size.height * .5;
    final a = playing ? 1.0 : .65;
    final target = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(w * .265, mid),
        width: w * .2,
        height: ((height + 60) * .06).clamp(38.0, 90.0),
      ),
      const Radius.circular(99),
    );
    final track = Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        Offset(w, 0),
        [
          Colors.transparent,
          const Color(0xff91f7fb).withValues(alpha: a),
          Colors.white.withValues(alpha: a),
          const Color(0xffffcfea).withValues(alpha: a),
          Colors.transparent,
        ],
        const [0, .23, .28, .54, 1],
      )
      ..strokeWidth = 3;
    canvas.drawLine(Offset(0, mid), Offset(w, mid), track);
    final glow = Paint()
      ..color = const Color(0x489afff1)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12);
    canvas.drawRRect(target, glow);
    canvas.drawRRect(
      target,
      Paint()
        ..color = const Color(0xffa6fff5).withValues(alpha: a)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    final center = Offset(playing ? w * position.value : width * .55, mid);
    canvas.drawCircle(
      center,
      22,
      glow..color = const Color(0xffff87c5).withValues(alpha: a * .88),
    );
    canvas.drawCircle(
      center,
      17,
      Paint()..color = const Color(0xffffe1fb).withValues(alpha: a * .53),
    );
    canvas.drawCircle(
      center,
      12,
      Paint()..color = Colors.white.withValues(alpha: a),
    );
  }

  @override
  bool shouldRepaint(_TrackPainter old) =>
      old.playing != playing || old.width != width || old.height != height;
}
