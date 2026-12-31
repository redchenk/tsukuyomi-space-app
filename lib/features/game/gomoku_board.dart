import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'arcade_art.dart';
import 'gomoku.dart';

/// One tab stop with keyboard navigation. All intersections are individually
/// addressable to assistive technology, including occupied and suggested cells.
class GomokuBoard extends StatefulWidget {
  const GomokuBoard({
    super.key,
    required this.game,
    required this.onPlay,
    required this.interactive,
    this.hint,
  });
  final Gomoku game;
  final ValueChanged<int> onPlay;
  final bool interactive;
  final int? hint;
  @override
  State<GomokuBoard> createState() => _GomokuBoardState();
}

class _GomokuBoardState extends State<GomokuBoard> {
  final focus = FocusNode();
  late int cursor = widget.game.moves.lastOrNull ?? 112;
  int? hover;
  bool showFocus = false;
  @override
  void didUpdateWidget(GomokuBoard old) {
    super.didUpdateWidget(old);
    if (!identical(widget.game, old.game)) {
      cursor = widget.game.moves.lastOrNull ?? 112;
    }
    if (widget.hint != null && widget.hint != old.hint) cursor = widget.hint!;
  }

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final row = cursor ~/ 15, col = cursor % 15;
    final key = event.logicalKey;
    if ([
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.space,
      LogicalKeyboardKey.numpadEnter,
    ].contains(key)) {
      if (widget.interactive && event is KeyDownEvent) widget.onPlay(cursor);
      return KeyEventResult.handled;
    }
    final next = switch (key) {
      LogicalKeyboardKey.arrowLeft => row * 15 + math.max(0, col - 1),
      LogicalKeyboardKey.arrowRight => row * 15 + math.min(14, col + 1),
      LogicalKeyboardKey.arrowUp => math.max(0, row - 1) * 15 + col,
      LogicalKeyboardKey.arrowDown => math.min(14, row + 1) * 15 + col,
      LogicalKeyboardKey.home => row * 15,
      LogicalKeyboardKey.end => row * 15 + 14,
      _ => null,
    };
    if (next == null) return KeyEventResult.ignored;
    setState(() {
      cursor = next.toInt();
      showFocus = true;
    });
    return KeyEventResult.handled;
  }

  String _label(int i) {
    final color = widget.game.board[i];
    return [
      Gomoku.coordinate(i),
      arcadeCopy(
        context,
        color == 1
            ? 'black'
            : color == 2
            ? 'white'
            : 'empty',
      ),
      if (i == widget.game.moves.lastOrNull) arcadeCopy(context, 'last'),
      if (i == widget.hint) arcadeCopy(context, 'suggested'),
    ].join(' · ');
  }

  void _place(int i) {
    if (!widget.interactive || widget.game.board[i] != 0) return;
    setState(() {
      cursor = i;
      showFocus = false;
    });
    focus.requestFocus();
    widget.onPlay(i);
  }

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 1,
    child: Focus(
      focusNode: focus,
      onKeyEvent: _key,
      onFocusChange: (value) => setState(
        () => showFocus =
            value &&
            FocusManager.instance.highlightMode ==
                FocusHighlightMode.traditional,
      ),
      child: Semantics(
        label: arcadeCopy(context, 'board'),
        container: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: const LinearGradient(
              begin: Alignment(-.45, 1),
              end: Alignment(.45, -1),
              colors: [Color(0xffe7b579), Color(0xfff5d8a8)],
            ),
            border: Border.all(color: const Color(0x2496541c)),
            boxShadow: const [
              BoxShadow(color: Color(0xff9b6131), offset: Offset(0, 4)),
              BoxShadow(
                color: Color(0x2175390d),
                offset: Offset(0, 15),
                blurRadius: 40,
              ),
            ],
          ),
          child: LayoutBuilder(
            builder: (context, box) {
              final step = (box.maxWidth - 28) / 15;
              final last = widget.game.moves.lastOrNull;
              return Stack(
                fit: StackFit.expand,
                children: [
                  const RepaintBoundary(child: CustomPaint(painter: _Maple())),
                  RepaintBoundary(
                    child: CustomPaint(
                      painter: _Pieces(
                        List.of(widget.game.board),
                        last,
                        widget.game.line,
                        widget.hint,
                        showFocus ? cursor : null,
                        widget.interactive ? hover : null,
                      ),
                    ),
                  ),
                  Positioned.fill(
                    left: 14,
                    top: 14,
                    right: 14,
                    bottom: 14,
                    child: Stack(
                      children: [
                        for (int i = 0; i < 225; i++)
                          Positioned(
                            left: step * (i % 15),
                            top: step * (i ~/ 15),
                            width: step,
                            height: step,
                            child: Semantics(
                              key: ValueKey('gomoku-cell-$i'),
                              button: true,
                              label: _label(i),
                              focused: focus.hasFocus && cursor == i,
                              enabled:
                                  widget.interactive &&
                                  widget.game.board[i] == 0,
                              child: MouseRegion(
                                onEnter: (_) {
                                  if (widget.interactive &&
                                      widget.game.board[i] == 0) {
                                    setState(() => hover = i);
                                  }
                                },
                                onExit: (_) {
                                  if (mounted && hover == i) {
                                    setState(() => hover = null);
                                  }
                                },
                                cursor:
                                    widget.interactive &&
                                        widget.game.board[i] == 0
                                    ? SystemMouseCursors.click
                                    : SystemMouseCursors.basic,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap:
                                      widget.interactive &&
                                          widget.game.board[i] == 0
                                      ? () => _place(i)
                                      : null,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );
}

class _Maple extends CustomPainter {
  const _Maple();
  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width,
        step = (width - 28) / 15,
        start = 14 + step / 2,
        last = width - start;
    canvas.save();
    canvas.clipRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(18)),
    );
    final grain = Paint()..color = const Color(0x078e5222);
    for (double i = 0; i < width * 1.07; i += 3) {
      canvas.drawLine(Offset(0, i), Offset(width, i - width * .0524), grain);
    }
    final grid = Paint()
      ..color = const Color(0x9e895424)
      ..strokeWidth = 1;
    void label(String text, Offset pos) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: const TextStyle(
            height: 1,
            fontFamily: 'Outfit',
            fontSize: 9,
            fontWeight: FontWeight.w500,
            color: Color(0xff784c23),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      painter.paint(
        canvas,
        pos - Offset(painter.width / 2, painter.height / 2),
      );
      painter.dispose();
    }

    for (int i = 0; i < 15; i++) {
      final point = start + step * i;
      canvas.drawLine(Offset(point, start), Offset(point, last), grid);
      canvas.drawLine(Offset(start, point), Offset(last, point), grid);
      label(String.fromCharCode(65 + i), Offset(point, 7));
      label('${15 - i}', Offset(7, point));
    }
    for (final i in const [48, 56, 112, 168, 176]) {
      canvas.drawCircle(
        Offset(start + step * (i % 15), start + step * (i ~/ 15)),
        2.5,
        Paint()..color = const Color(0xff703e1e),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Maple old) => false;
}

class _Pieces extends CustomPainter {
  const _Pieces(
    this.board,
    this.last,
    this.line,
    this.hint,
    this.cursor,
    this.hover,
  );
  final List<int> board, line;
  final int? last, hint, cursor, hover;
  @override
  void paint(Canvas c, Size size) {
    final step = (size.width - 28) / 15, start = 14 + step / 2, r = step * .43;
    const accent = Color(0xff007a7d);
    for (int i = 0; i < 225; i++) {
      if (board[i] == 0 && i != hover && i != cursor && i != hint) continue;
      final pos = Offset(start + step * (i % 15), start + step * (i ~/ 15));
      if (hover == i && board[i] == 0) {
        c.drawCircle(pos, r, Paint()..color = const Color(0x77fff4c4));
      }
      if (board[i] != 0) {
        paintGomokuStone(c, pos, r, board[i]);
        if (line.contains(i)) {
          c.drawCircle(
            pos,
            r + 1,
            Paint()
              ..color = const Color(0xffc93833)
              ..strokeWidth = 2.5
              ..style = PaintingStyle.stroke,
          );
        }
        if (last == i) {
          c.drawCircle(pos, r * .29 + 1, Paint()..color = Colors.white70);
          c.drawCircle(pos, r * .29, Paint()..color = accent);
        }
      } else if (hint == i) {
        final mark = Rect.fromCircle(center: pos, radius: step * .34);
        c.drawOval(mark, Paint()..color = accent.withValues(alpha: .14));
        for (int j = 0; j < 8; j++) {
          c.drawArc(
            mark,
            j * math.pi / 4,
            math.pi / 6,
            false,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.7
              ..color = accent,
          );
        }
      }
      if (cursor == i) {
        c.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCircle(center: pos, radius: step * .48),
            const Radius.circular(4),
          ),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = const Color(0xff17576a),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_Pieces old) =>
      old.cursor != cursor ||
      old.hover != hover ||
      old.last != last ||
      old.line != line ||
      old.hint != hint ||
      !listEquals(old.board, board);
}

class StoneSymbol extends StatelessWidget {
  const StoneSymbol(this.color, {super.key, this.size = 19});
  final int color;
  final double size;
  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _Single(color));
}

class _Single extends CustomPainter {
  const _Single(this.color);
  final int color;
  @override
  void paint(Canvas c, Size s) =>
      paintGomokuStone(c, s.center(Offset.zero), s.width * .47, color);
  @override
  bool shouldRepaint(_Single old) => old.color != color;
}
