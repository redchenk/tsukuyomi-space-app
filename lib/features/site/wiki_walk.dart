part of 'wiki_page.dart';

/// Keep distant artwork undecoded until the user approaches it, including in
/// the unbounded scroll view used for the archive's historic section anchors.
class _WikiArtwork extends StatefulWidget {
  const _WikiArtwork(
    this.path, {
    this.alignment = Alignment.center,
    this.label = '',
    this.margin = 100,
  });
  final String path, label;
  final Alignment alignment;
  final double margin;
  @override
  State<_WikiArtwork> createState() => _WikiArtworkState();
}

class _WikiArtworkState extends State<_WikiArtwork> {
  ScrollPosition? scroll;
  bool visible = false, scheduled = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    scroll?.removeListener(_schedule);
    if (visible) return;
    scroll = Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
    scroll?.addListener(_schedule);
    _schedule();
  }

  void _schedule() {
    if (visible || scheduled) return;
    scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      scheduled = false;
      if (!mounted || visible) return;
      final box = context.findRenderObject();
      if (box is! RenderBox || !box.hasSize || !box.attached) return;
      final y = box.localToGlobal(Offset.zero).dy;
      if (y < MediaQuery.sizeOf(context).height + widget.margin &&
          y + box.size.height >= -widget.margin) {
        scroll?.removeListener(_schedule);
        setState(() => visible = true);
      }
    });
  }

  @override
  void dispose() {
    scroll?.removeListener(_schedule);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: SitePalette.of(context).soft,
    child: visible
        ? LayoutBuilder(
            builder: (_, box) => Image.asset(
              widget.path,
              semanticLabel: widget.label,
              fit: BoxFit.cover,
              width: double.infinity,
              height: double.infinity,
              alignment: widget.alignment,
              cacheWidth:
                  (box.maxWidth * MediaQuery.devicePixelRatioOf(context) * 1.24)
                      .ceil()
                      .clamp(120, 920),
            ),
          )
        : const SizedBox.expand(),
  );
}

extension _WorldWalk on _WikiPageState {
  List<Map<String, dynamic>> get _stops => rowsOf(data['walk']);
  int get _stop => _stops
      .indexWhere((s) => s['slug'] == _uri.queryParameters['stop'])
      .clamp(0, _stops.length - 1);
  void _visitStop(int index) => widget.onGo(
    '/wiki?chapter=walk&stop=${_stops[index % _stops.length]['slug']}',
  );
  Widget _strip({bool selected = false}) {
    final p = SitePalette.of(context);
    final places = _stops;
    return LayoutBuilder(
      builder: (context, box) {
        final mobile = MediaQuery.sizeOf(context).width < 768;
        final gap = mobile ? 12.0 : 15.0;
        final w = mobile
            ? box.maxWidth * .42
            : ((box.maxWidth - 4 * gap) / 5).clamp(128.0, 380.0);
        final initial = selected
            ? (_stop * (w + gap) + (w - box.maxWidth) / 2).clamp(
                0.0,
                (places.length * (w + gap) - gap - box.maxWidth).clamp(
                  0.0,
                  double.infinity,
                ),
              )
            : 0.0;
        return _WalkStrip(
          key: ValueKey(initial),
          initial: initial,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, s) in places.indexed) ...[
                if (i > 0) SizedBox(width: gap),
                SizedBox(
                  width: w,
                  child: InkWell(
                    key: ValueKey('walk-${s['slug']}'),
                    onTap: () => _visitStop(i),
                    child: Semantics(
                      selected: selected && i == _stop,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          AspectRatio(
                            aspectRatio: 1.6,
                            child: Container(
                              clipBehavior: Clip.antiAlias,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(
                                  mobile ? 10 : 13,
                                ),
                              ),
                              foregroundDecoration: BoxDecoration(
                                border: Border.all(
                                  color: selected && i == _stop
                                      ? p.accent
                                      : Colors.transparent,
                                  width: 3,
                                ),
                                borderRadius: BorderRadius.circular(
                                  mobile ? 10 : 13,
                                ),
                              ),
                              child: _WikiArtwork(
                                'assets/edition/walk/${s['slug']}.webp',
                              ),
                            ),
                          ),
                          const SizedBox(height: 9),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Text(
                                (i + 1).toString().padLeft(2, '0'),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.accent,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Text(
                                  textOf(s, 'name'),
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: p.ink,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _walk() {
    final p = SitePalette.of(context);
    final index = _stop;
    final stop = _stops[index];
    final path = 'assets/edition/walk/${stop['slug']}.webp';
    final title = textOf(stop, 'name');
    final viewport = MediaQuery.sizeOf(context).width;
    final mobile = viewport < 768;
    final zoom = siteTranslate(context, '欣赏场景大图');
    const glass = Color(0x9e111629);
    const edge = BorderSide(color: Color(0x70ffffff));
    final arrows = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final step in [-1, 1]) ...[
          if (step == 1) const SizedBox(width: 10),
          IconButton(
            tooltip: siteTranslate(context, step < 0 ? '上一站' : '下一站'),
            key: ValueKey('walk-step-$step'),
            onPressed: () => _visitStop(index + step),
            style: IconButton.styleFrom(
              backgroundColor: glass,
              foregroundColor: Colors.white,
              side: edge,
              minimumSize: const Size.square(40),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            icon: SiteIcon(step < 0 ? 'chevronLeft' : 'chevronRight', size: 19),
          ),
        ],
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              '09',
              style: TextStyle(
                color: p.accent,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            SizedBox(width: mobile ? 10 : 16),
            Expanded(
              child: SiteText(
                '世界漫游',
                style: TextStyle(
                  color: p.ink,
                  height: 1.4,
                  fontSize: mobile ? 24 : (viewport * .025).clamp(28, 36),
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: mobile ? 16 : 30),
        LayoutBuilder(
          builder: (context, box) {
            final stacked =
                mobile ||
                box.maxWidth < 570 ||
                MediaQuery.textScalerOf(context).scale(14) > 20;
            final height = viewport <= 1080
                ? (box.maxWidth / 1.82).clamp(360.0, double.infinity)
                : box.maxWidth / 1.82;
            return ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Stack(
                children: [
                  Tooltip(
                    message: zoom,
                    child: InkWell(
                      key: const ValueKey('walk-landscape'),
                      onTap: () => showEditionExhibit(context, path, title),
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: Image.asset(
                              path,
                              fit: BoxFit.cover,
                              excludeFromSemantics: true,
                            ),
                          ),
                          Container(
                            width: double.infinity,
                            constraints: BoxConstraints(minHeight: height),
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: const [
                                  Colors.transparent,
                                  Color(0x22101022),
                                  Color(0xef0b1225),
                                ],
                                stops:
                                    MediaQuery.textScalerOf(context).scale(14) >
                                        18
                                    ? const [0, .18, 1]
                                    : const [.36, .48, 1],
                              ),
                            ),
                            padding: stacked
                                ? const EdgeInsets.fromLTRB(19, 76, 19, 20)
                                : const EdgeInsets.fromLTRB(32, 76, 140, 32),
                            alignment: Alignment.bottomLeft,
                            child: DefaultTextStyle.merge(
                              style: TextStyle(
                                color: Colors.white,
                                height: 1.65,
                                fontSize: mobile ? 14 : 15,
                                shadows: const [
                                  Shadow(color: Colors.black54, blurRadius: 4),
                                ],
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    "${(index + 1).toString().padLeft(2, '0')} / ${_stops.length.toString().padLeft(2, '0')}",
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: .56,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    title,
                                    style: const TextStyle(
                                      fontSize: 26,
                                      height: 1.28,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(textOf(stop, 'description')),
                                ],
                              ),
                            ),
                          ),
                          const Positioned(
                            right: 18,
                            top: 18,
                            child: DecoratedBox(
                              decoration: ShapeDecoration(
                                color: glass,
                                shape: CircleBorder(side: edge),
                              ),
                              child: SizedBox.square(
                                dimension: 40,
                                child: Center(
                                  child: SiteIcon(
                                    'maximize',
                                    size: 19,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (stacked)
                    Positioned(top: 16, left: 16, child: arrows)
                  else
                    Positioned(right: 24, bottom: 30, child: arrows),
                ],
              ),
            );
          },
        ),
        SizedBox(height: mobile ? 20 : 26),
        _strip(selected: true),
      ],
    );
  }
}

class _WalkStrip extends StatefulWidget {
  const _WalkStrip({super.key, required this.initial, required this.child});
  final double initial;
  final Widget child;
  @override
  State<_WalkStrip> createState() => _WalkStripState();
}

class _WalkStripState extends State<_WalkStrip> {
  late final controller = ScrollController(
    initialScrollOffset: widget.initial,
    keepScrollOffset: false,
  );
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scrollbar(
    controller: controller,
    child: SingleChildScrollView(
      controller: controller,
      scrollDirection: Axis.horizontal,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: widget.child,
      ),
    ),
  );
}
