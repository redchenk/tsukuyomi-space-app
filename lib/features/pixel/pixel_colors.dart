part of 'pixel_page.dart';

const _sections = [
  'color',
  'swatches',
  'brush',
  'navigator',
  'canvas',
  'notes',
];

extension _ColorDesk on _PixelPageState {
  void _rememberColor(String color) {
    _recent.remove(color);
    _recent.insert(0, color);
    if (_recent.length > 8) _recent.removeLast();
    _colorTick.value++;
  }

  void _chooseColor(String color) {
    _redraw(() {
      _rememberColor(color);
      final i = doc.palette.indexOf(color);
      _pendingInk = i < 0 ? color : null;
      if (i >= 0) doc.chooseColor(i);
    });
  }

  bool _saveColor() {
    try {
      final value = _ink;
      doc.addColor(value);
      _pendingInk = null;
      _rememberColor(value);
      return true;
    } on ApiFailure {
      _toast(label('colorLimit'));
      return false;
    }
  }

  Widget _swatch(String value, String hint, {bool background = false}) {
    final active = value == (background ? doc.background : _ink);
    return Semantics(
      selected: active,
      button: true,
      label: '$hint $value',
      child: Tooltip(
        message: value.toUpperCase(),
        child: InkWell(
          onTap: () =>
              background ? doc.setBackground(value) : _chooseColor(value),
          borderRadius: BorderRadius.circular(8),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: pixelColor(value),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.black.withValues(alpha: .09)),
              boxShadow: active
                  ? [
                      BoxShadow(color: _p.accent, spreadRadius: 3.5),
                      BoxShadow(color: _p.surface, spreadRadius: 2),
                    ]
                  : [],
            ),
          ),
        ),
      ),
    );
  }

  Widget _quickColors() {
    final basics = pixelPresetPalette.take(7);
    final quick = [
      ...basics,
      _recent.firstWhere(
        (color) => !basics.contains(color),
        orElse: () => pixelPresetPalette[7],
      ),
    ];
    return Container(
      height: 53,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: _p.line)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final color in quick)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: _swatch(color, siteTranslate(context, '常用色')),
              ),
            ),
        ],
      ),
    );
  }

  Widget _chips(
    Iterable<String> colors,
    String name, {
    bool background = false,
  }) => LayoutBuilder(
    builder: (ctx, b) {
      final columns = b.maxWidth >= 320 ? 10 : 8;
      final size = (b.maxWidth - (columns - 1) * 8) / columns;
      return Wrap(
        spacing: 8,
        runSpacing: 9,
        children: [
          for (final color in colors)
            SizedBox.square(
              dimension: size,
              child: _swatch(color, label(name), background: background),
            ),
        ],
      );
    },
  );

  Future<void> _openPanel(String key) async {
    if (_workbenchWidth > 1100 && !_focusMode && !_controlsOpen) {
      _redraw(() {
        _controlsOpen = true;
        _folded.remove(key);
      });
      return;
    }
    final tabs = [..._sections, 'file'];
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => DefaultTabController(
        initialIndex: tabs.indexOf(key),
        length: tabs.length,
        child: SizedBox(
          height: MediaQuery.sizeOf(ctx).height * .62,
          child: Column(
            children: [
              TabBar(
                tabAlignment: TabAlignment.start,
                isScrollable: true,
                tabs: [
                  for (final item in tabs) Tab(text: label('${item}Panel')),
                ],
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    for (final item in tabs)
                      ListenableBuilder(
                        listenable: Listenable.merge([session, _colorTick]),
                        builder: (_, _) => SingleChildScrollView(
                          padding: EdgeInsets.fromLTRB(
                            20,
                            15,
                            20,
                            MediaQuery.viewInsetsOf(ctx).bottom + 20,
                          ),
                          child: item == 'file' ? _files() : _panelBody(item),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _panels() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final key in _sections) ...[
        InkWell(
          onTap: () => _redraw(() {
            if (!_folded.remove(key)) _folded.add(key);
            _savePanels();
          }),
          child: SizedBox(
            height: 43,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Icon(
                    _folded.contains(key)
                        ? Icons.chevron_right
                        : Icons.keyboard_arrow_down,
                    size: 18,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      label('${key}Panel'),
                      style: TextStyle(
                        color: _p.ink,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (key == 'color' &&
                      MediaQuery.textScalerOf(context).scale(12) < 18)
                    Text(
                      _ink.toUpperCase(),
                      style: TextStyle(color: _p.muted, fontSize: 12),
                    ),
                  if (key == 'swatches')
                    _button(Icons.add, label('addColor'), _saveColor, size: 30),
                  if (key == 'brush' || key == 'canvas')
                    Flexible(
                      child: Text(
                        key == 'brush'
                            ? '${doc.brushSize} ${label('pixels')}'
                            : _dimensions,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: _p.muted, fontSize: 12),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        if (!_folded.contains(key))
          Padding(
            padding: const EdgeInsets.fromLTRB(15, 2, 15, 15),
            child: _panelBody(key),
          ),
        Divider(height: 1, color: _p.line),
      ],
    ],
  );
  Widget _panelBody(String key) => switch (key) {
    'color' => _InkPicker(
      key: const ValueKey('pixel-picker'),
      color: _ink,
      label: label,
      onChange: _chooseColor,
      onAdd: _saveColor,
    ),
    'swatches' => _swatchPanel(),
    'brush' => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sizeControl(),
        for (final opt in ['pressure', 'stabilizer'])
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            visualDensity: VisualDensity.compact,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(label(opt)),
            value: opt == 'pressure'
                ? doc.pressureEnabled
                : doc.stabilizerEnabled,
            onChanged: (v) => opt == 'pressure'
                ? doc.configureBrush(pressure: v)
                : doc.configureBrush(smoothing: v),
          ),
        Text(
          label('gestureHint'),
          style: TextStyle(color: _p.muted, fontSize: 12),
        ),
      ],
    ),
    'navigator' => _navigator(),
    'canvas' => _canvasSettings(),
    _ => _notesPanel(),
  };
  Widget _swatchPanel() {
    final custom = doc.palette.where((x) => !pixelPresetPalette.contains(x));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _chips([...pixelPresetPalette, ...pixelStudioColors], 'presets'),
        if (custom.isNotEmpty)
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              key: ValueKey(custom.length <= 12),
              initiallyExpanded: custom.length <= 12,
              title: Text(
                '${label('savedColors')}   ${custom.length}',
                style: TextStyle(fontSize: 12, color: _p.muted),
              ),
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 10),
              children: [_chips(custom, 'savedColors')],
            ),
          ),
        if (_recent.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(
              label('recent'),
              style: TextStyle(fontSize: 12, color: _p.muted),
            ),
          ),
          _chips(_recent, 'recent'),
        ],
        if (_workbenchWidth <= 1100)
          TextButton.icon(
            onPressed: _saveColor,
            icon: const Icon(Icons.add),
            label: Text(label('addColor')),
          ),
      ],
    );
  }

  Widget _sizeControl() => Row(
    children: [
      Flexible(
        child: Text(
          label('brushSize'),
          overflow: TextOverflow.ellipsis,
          maxLines: 1,
        ),
      ),
      _button(
        Icons.remove,
        '${label('brushSize')} −',
        doc.brushSize > 1
            ? () => doc.configureBrush(size: doc.brushSize - 1)
            : null,
        size: 27,
        glyph: 15,
      ),
      Expanded(
        flex: 2,
        child: SliderTheme(
          data: SliderTheme.of(context).copyWith(
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
            trackHeight: 3,
            activeTrackColor: _p.accent,
            thumbColor: _p.accent,
          ),
          child: Slider(
            min: 1,
            max: maxPixelBrushSize.toDouble(),
            divisions: maxPixelBrushSize - 1,
            value: doc.brushSize.toDouble(),
            onChanged: (v) => doc.configureBrush(size: v.round()),
          ),
        ),
      ),
      _button(
        Icons.add,
        '${label('brushSize')} +',
        doc.brushSize < maxPixelBrushSize
            ? () => doc.configureBrush(size: doc.brushSize + 1)
            : null,
        size: 27,
        glyph: 15,
      ),
      Text(
        '${doc.brushSize} ${label('pixels')}',
        style: TextStyle(color: _p.ink, fontSize: 12),
      ),
    ],
  );
  Widget _canvasSettings() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      DropdownButton<(int, int)>(
        isExpanded: true,
        value: (doc.width, doc.height),
        items: [
          for (final size in pixelCanvasPresets)
            DropdownMenuItem(
              value: size,
              child: Text('${size.$1} × ${size.$2} ${label('pixels')}'),
            ),
        ],
        onChanged: (v) {
          if (v != null && v != (doc.width, doc.height)) {
            doc.resize(v.$1, v.$2);
            _fit();
          }
        },
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Text(label('background')),
      ),
      _chips(pixelBackgroundPresets, 'background', background: true),
      const SizedBox(height: 12),
      StatefulBuilder(
        builder: (ctx, refresh) => SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text(label('grid')),
          value: _showGrid,
          onChanged: (v) {
            _redraw(() => _showGrid = v);
            refresh(() {});
          },
        ),
      ),
      TextButton.icon(
        onPressed: _newCanvas,
        icon: const Icon(Icons.add),
        label: Text(label('newCanvasAction')),
      ),
      OutlinedButton(onPressed: _draftJson, child: const SiteText('导出画稿')),
      TextButton(onPressed: _restoreJson, child: const SiteText('导入画稿')),
      Text(_saveLabel, style: TextStyle(color: _p.muted, fontSize: 12)),
    ],
  );

  Widget _navigator() => Column(
    children: [
      AspectRatio(
        aspectRatio: doc.width / doc.height,
        child: LayoutBuilder(
          builder: (ctx, box) {
            void move(Offset point) {
              final m = _transform.value.clone();
              final extent = doc.width * 6 * m.entry(0, 0) / box.maxWidth;
              m.setTranslationRaw(
                _viewportSize.width / 2 - point.dx * extent,
                _viewportSize.height / 2 - point.dy * extent,
                0,
              );
              _transform.value = m;
            }

            return GestureDetector(
              onTapDown: (d) => move(d.localPosition),
              onPanUpdate: (d) => move(d.localPosition),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CustomPaint(painter: PixelPainter(doc.snapshot)),
                  ValueListenableBuilder(
                    valueListenable: _transform,
                    builder: (_, m, _) {
                      final factor =
                          box.maxWidth / (doc.width * 6 * m.entry(0, 0));
                      final rect = Rect.fromLTWH(
                        -m.entry(0, 3) * factor,
                        -m.entry(1, 3) * factor,
                        _viewportSize.width * factor,
                        _viewportSize.height * factor,
                      ).intersect(Offset.zero & box.biggest);
                      if (rect.isEmpty) return const SizedBox.shrink();
                      return Positioned.fromRect(
                        rect: rect,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border.all(color: _p.accent, width: 2),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            );
          },
        ),
      ),
      ValueListenableBuilder(
        valueListenable: _transform,
        builder: (_, m, _) => Slider(
          value: (math.log(m.entry(0, 0) / .2) / math.log(60)).clamp(0, 1),
          onChanged: (v) => _zoomTo(.2 * math.pow(60, v)),
        ),
      ),
      _zoomStrip(true),
    ],
  );
}

class _InkPicker extends StatefulWidget {
  const _InkPicker({
    super.key,
    required this.color,
    required this.label,
    required this.onChange,
    required this.onAdd,
  });
  final String color;
  final String Function(String) label;
  final ValueChanged<String> onChange;
  final VoidCallback onAdd;
  @override
  State<_InkPicker> createState() => _InkPickerState();
}

class _InkPickerState extends State<_InkPicker> {
  late HSVColor hsv;
  final hex = TextEditingController();
  String get value =>
      '#${(hsv.toColor().toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}';
  @override
  void initState() {
    super.initState();
    _read();
  }

  void _read() {
    hsv = HSVColor.fromColor(pixelColor(widget.color));
    hex.text = widget.color.toUpperCase();
  }

  @override
  void didUpdateWidget(_InkPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.color != value && widget.color != oldWidget.color) _read();
  }

  @override
  void dispose() {
    hex.dispose();
    super.dispose();
  }

  void pick(HSVColor next) {
    setState(() => hsv = next);
    hex.text = value.toUpperCase();
    widget.onChange(value);
  }

  Widget handle(double x, double y) => Positioned(
    left: x - 7,
    top: y - 7,
    child: IgnorePointer(
      child: Container(
        width: 14,
        height: 14,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 2)],
        ),
      ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final hue = hsv.withSaturation(1).withValue(1).toColor();
    final p = SitePalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (ctx, b) {
            final width = b.maxWidth,
                height = (width * .53).clamp(108.0, 186.0);
            void update(Offset point) => pick(
              hsv
                  .withSaturation((point.dx / width).clamp(0, 1))
                  .withValue((1 - point.dy / height).clamp(0, 1)),
            );
            return Semantics(
              label: widget.label('freeColor'),
              value: value,
              child: GestureDetector(
                onTapDown: (d) => update(d.localPosition),
                onPanUpdate: (d) => update(d.localPosition),
                child: SizedBox(
                  height: height,
                  child: Stack(
                    clipBehavior: Clip.none,
                    fit: StackFit.expand,
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(7),
                          gradient: LinearGradient(colors: [Colors.white, hue]),
                        ),
                      ),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(7),
                          gradient: const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0x00000000), Colors.black],
                          ),
                        ),
                      ),
                      handle(width * hsv.saturation, height * (1 - hsv.value)),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (ctx, b) {
            void update(Offset point) => pick(
              hsv.withHue((point.dx / b.maxWidth * 360).clamp(0, 359.99)),
            );
            return Semantics(
              label: widget.label('pickerHelp.colorChannelHue'),
              value: '${hsv.hue.round()}°',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => update(d.localPosition),
                onHorizontalDragUpdate: (d) => update(d.localPosition),
                child: SizedBox(
                  height: 30,
                  child: Stack(
                    clipBehavior: Clip.none,
                    fit: StackFit.expand,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            gradient: LinearGradient(
                              colors: [
                                for (
                                  var degree = 0;
                                  degree <= 360;
                                  degree += 60
                                )
                                  HSVColor.fromAHSV(
                                    1,
                                    degree.toDouble(),
                                    1,
                                    1,
                                  ).toColor(),
                              ],
                            ),
                          ),
                        ),
                      ),
                      handle(b.maxWidth * hsv.hue / 360, 15),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 3),
        Row(
          children: [
            Container(
              width: 31,
              height: 31,
              decoration: BoxDecoration(
                color: hsv.toColor(),
                border: Border.all(color: p.line),
                borderRadius: BorderRadius.circular(7),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: hex,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp('[#a-fA-F0-9]')),
                  LengthLimitingTextInputFormatter(7),
                ],
                decoration: const InputDecoration(
                  hintText: '#RRGGBB',
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                ),
                style: const TextStyle(fontSize: 13, letterSpacing: 1),
                onChanged: (text) {
                  if (RegExp(r'^#?[0-9A-Fa-f]{6}$').hasMatch(text)) {
                    final normalized = text.startsWith('#') ? text : '#$text';
                    setState(
                      () => hsv = HSVColor.fromColor(pixelColor(normalized)),
                    );
                    widget.onChange(normalized.toLowerCase());
                  }
                },
                onEditingComplete: () {
                  hex.text = value.toUpperCase();
                  FocusScope.of(context).unfocus();
                },
              ),
            ),
            IconButton(
              tooltip: widget.label('addColor'),
              onPressed: widget.onAdd,
              icon: const Icon(Icons.add, size: 18),
            ),
          ],
        ),
      ],
    );
  }
}
