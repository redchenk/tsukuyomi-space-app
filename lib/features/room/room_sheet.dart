import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/site_localization.dart';
import 'room_display.dart';
import 'room_style.dart';

/// The panorama stays put. Only the conversational layer follows gestures,
/// the keyboard and transitions between the three mobile panel heights.
class RoomSheet extends StatefulWidget {
  const RoomSheet({
    super.key,
    required this.mobile,
    required this.hasUser,
    required this.chatWidth,
    required this.rail,
    required this.keyboard,
    required this.header,
    required this.body,
    required this.display,
  });
  final bool mobile, hasUser;
  final RoomDisplay display;
  final double chatWidth, rail, keyboard;
  final Widget header;
  final Widget Function(bool compact) body;
  @override
  State<RoomSheet> createState() => _RoomSheetState();
}

class _RoomSheetState extends State<RoomSheet> {
  int _position = 0;
  double? _drag;
  @override
  void initState() {
    super.initState();
    if (widget.hasUser) _position = 1;
  }

  @override
  void didUpdateWidget(RoomSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.hasUser && !oldWidget.hasUser && _position == 0) _position = 1;
    if (widget.mobile != oldWidget.mobile ||
        widget.keyboard != oldWidget.keyboard) {
      _drag = null;
    }
  }

  void choose(int i) => setState(() {
    _position = i.clamp(0, 2);
    _drag = null;
  });
  Widget _handle(double top, double height) {
    void cycle() => choose((_position + 1) % 3);
    return Semantics(
      button: true,
      label:
          '${siteTranslate(context, '调整聊天面板高度')} · ${const ['peek', 'half', 'full'][_position]}',
      onTap: cycle,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
              choose(_position + 1),
          const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
              choose(_position - 1),
          const SingleActivator(LogicalKeyboardKey.home): () => choose(0),
          const SingleActivator(LogicalKeyboardKey.end): () => choose(2),
          const SingleActivator(LogicalKeyboardKey.space): cycle,
          const SingleActivator(LogicalKeyboardKey.enter): cycle,
        },
        child: Focus(
          child: GestureDetector(
            key: const Key('room-sheet-handle'),
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: cycle,
            onVerticalDragStart: (_) => setState(() => _drag = top),
            onVerticalDragUpdate: (details) => setState(
              () => _drag = ((_drag ?? top) + details.delta.dy).clamp(
                68.0,
                math.max(68.0, height - 220),
              ),
            ),
            onVerticalDragCancel: () => setState(() => _drag = null),
            onVerticalDragEnd: (_) {
              final value = (_drag ?? top) / height;
              choose(
                value < .2
                    ? 2
                    : value < .42
                    ? 1
                    : 0,
              );
            },
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Align(
                alignment: Alignment.topCenter,
                child: Container(
                  width: 28,
                  height: 3,
                  decoration: BoxDecoration(
                    color: RoomStyle(context).muted.withValues(alpha: .45),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (ctx, box) {
      final p = RoomStyle(ctx), config = widget.display;
      final h = box.maxHeight,
          w = box.maxWidth,
          mobile = widget.mobile,
          keyboard = widget.keyboard;
      final available = math.max(0.0, h - keyboard);
      final compactIme = available < 275;
      final landscape = mobile && h < 500 && keyboard == 0 && w > 540;
      final level = switch (_position) {
        1 => math.min(h * .29, h - 300),
        2 => 68.0,
        _ => math.max(118.0, math.min(h * .404, h - 352)),
      };
      final rail = widget.rail;
      final desktopHeight = math.max(0.0, math.min(720.0, available - 128));
      final desktopTop =
          72.0 + math.max(0.0, available - 72 - desktopHeight) / 2;
      final top = compactIme
          ? 0.0
          : keyboard > 0
          ? 68.0
          : mobile
          ? (_drag ?? level).clamp(68.0, math.max(68.0, h - 252)).toDouble()
          : desktopTop;
      final bottom = compactIme || mobile || keyboard > 0
          ? keyboard
          : math.max(0.0, available - desktopHeight - desktopTop);
      final radius = mobile
          ? const BorderRadius.vertical(top: Radius.circular(22))
          : BorderRadius.circular(22);
      final color = p.dark ? const Color(0xff0e1526) : const Color(0xfffafcff);
      final reduce = MediaQuery.disableAnimationsOf(ctx);
      return Stack(
        fit: StackFit.expand,
        children: [
          AnimatedPositioned(
            duration: reduce || !mobile || keyboard > 0 || _drag != null
                ? Duration.zero
                : const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
            left: mobile
                ? (landscape ? w * .34 : 0)
                : config.right
                ? rail
                : null,
            right: mobile
                ? 0
                : config.right
                ? null
                : rail,
            width: mobile ? null : widget.chatWidth,
            top: top,
            bottom: bottom,
            child: DecoratedBox(
              key: Key(mobile ? 'mobile-conversation' : 'desktop-workspace'),
              decoration: BoxDecoration(
                borderRadius: radius,
                boxShadow: [
                  BoxShadow(
                    blurRadius: 48,
                    offset: const Offset(0, 16),
                    color: Colors.black.withValues(alpha: p.dark ? .21 : .09),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: radius,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Positioned.fill(
                      child: IgnorePointer(
                        child: BackdropFilter(
                          enabled: !reduce && config.glass < 100,
                          filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: color.withValues(
                                alpha: reduce ? 1 : config.glass / 100,
                              ),
                              borderRadius: radius,
                              border: mobile ? null : Border.all(color: p.line),
                            ),
                          ),
                        ),
                      ),
                    ),
                    LayoutBuilder(
                      builder: (context, inner) {
                        final compact =
                            inner.maxHeight < 332 ||
                            keyboard > 0 && inner.maxHeight < 355;
                        final inset = mobile
                            ? 16.0
                            : w < 1100
                            ? 18.0
                            : 24.0;
                        return Column(
                          children: [
                            const SizedBox(height: 3),
                            if (!compact)
                              Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: inset,
                                ),
                                child: widget.header,
                              ),
                            Expanded(
                              child: Padding(
                                padding: EdgeInsets.fromLTRB(
                                  mobile ? 0 : inset,
                                  0,
                                  mobile ? 0 : inset,
                                  compact
                                      ? 2
                                      : mobile
                                      ? 12
                                      : 8,
                                ),
                                child: widget.body(compact),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                    const Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      height: 3,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Color(0xffed747b),
                              Color(0xfff5be57),
                              Color(0xff7cddad),
                              Color(0xff4496dd),
                            ],
                            stops: [0, .33, .75, 1],
                          ),
                        ),
                      ),
                    ),
                    if (mobile && keyboard == 0 && h - top > 262)
                      Align(
                        alignment: Alignment.topCenter,
                        child: SizedBox(
                          width: 74,
                          height: w < 370 ? 15 : 20,
                          child: _handle(top, h),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}
