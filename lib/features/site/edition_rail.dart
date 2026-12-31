import 'package:flutter/material.dart';

/// A pinned contents column inside NativeSiteShell's document scroll view.
/// The smaller layout keeps the index in normal flow above the document.
class EditionRail extends StatefulWidget {
  const EditionRail({
    super.key,
    required this.scroll,
    required this.contents,
    required this.page,
    this.trailing,
    this.width = 238,
    this.gap = 44,
    this.breakpoint = 895,
  });
  final ScrollController scroll;
  final Widget Function(bool compact) contents;
  final Widget page;

  /// A second independent pinned region keeps article text centered.
  final Widget? trailing;
  final double width, gap, breakpoint;
  @override
  State<EditionRail> createState() => _RailState();
}

class _RailState extends State<EditionRail> {
  final column = GlobalKey(), trailing = GlobalKey();
  final page = GlobalKey();
  final offset = ValueNotifier<double>(0),
      rightOffset = ValueNotifier<double>(0);
  bool pending = false;
  @override
  void initState() {
    super.initState();
    widget.scroll.addListener(_position);
  }

  @override
  void didUpdateWidget(EditionRail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.scroll != oldWidget.scroll) {
      oldWidget.scroll.removeListener(_position);
      widget.scroll.addListener(_position);
    }
  }

  @override
  void dispose() {
    widget.scroll.removeListener(_position);
    offset.dispose();
    rightOffset.dispose();
    super.dispose();
  }

  void _position() {
    if (pending) return;
    pending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      pending = false;
      if (!mounted) return;
      final box = page.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.hasSize) return;
      final top = box.localToGlobal(Offset.zero).dy;
      final pin = 96 + MediaQuery.paddingOf(context).top - top;
      void move(GlobalKey key, ValueNotifier<double> offset) {
        final item = key.currentContext?.findRenderObject();
        if (item is! RenderBox || !item.hasSize) return;
        final max = box.size.height - item.size.height;
        offset.value = max <= 0 ? 0 : pin.clamp(0.0, max);
      }

      move(column, offset);
      if (widget.trailing != null) move(trailing, rightOffset);
    });
  }

  Widget _side(Widget child, {bool right = false}) => Positioned(
    top: 0,
    bottom: 0,
    left: right ? null : 0,
    right: right ? 0 : null,
    width: widget.width,
    child: ValueListenableBuilder<double>(
      valueListenable: right ? rightOffset : offset,
      builder: (_, dy, child) =>
          Transform.translate(offset: Offset(0, dy), child: child),
      child: Align(
        alignment: right ? Alignment.topRight : Alignment.topCenter,
        child: ConstrainedBox(
          key: right ? trailing : column,
          constraints: BoxConstraints(
            maxHeight: (MediaQuery.sizeOf(context).height - 130).clamp(
              130,
              double.infinity,
            ),
          ),
          child: SizeChangedLayoutNotifier(child: child),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    _position();
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < widget.breakpoint ||
            MediaQuery.textScalerOf(context).scale(14) > 20) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              widget.contents(true),
              const SizedBox(height: 24),
              widget.page,
            ],
          );
        }
        return NotificationListener<SizeChangedLayoutNotification>(
          onNotification: (_) {
            _position();
            return false;
          },
          child: Stack(
            children: [
              Padding(
                padding: EdgeInsets.only(
                  left: widget.width + widget.gap,
                  right: widget.trailing == null
                      ? 0
                      : widget.width + widget.gap,
                ),
                child: SizedBox(
                  key: page,
                  width: double.infinity,
                  child: SizeChangedLayoutNotifier(child: widget.page),
                ),
              ),
              _side(widget.contents(false)),
              if (widget.trailing != null) _side(widget.trailing!, right: true),
            ],
          ),
        );
      },
    );
  }
}
