part of 'pixel_page.dart';

class _DotBoard extends CustomPainter {
  const _DotBoard(this.dark);
  final bool dark;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = dark ? const Color(0xff101521) : const Color(0xffe9ecf2);
    canvas.drawRect(Offset.zero & size, paint);
    paint.color = dark ? const Color(0x755b6974) : const Color(0x77afb7c3);
    for (double y = 1; y < size.height; y += 9) {
      for (double x = 1; x < size.width; x += 9) {
        canvas.drawCircle(Offset(x, y), .76, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DotBoard oldDelegate) => oldDelegate.dark != dark;
}

extension _Studio on _PixelPageState {
  SitePalette get _p => SitePalette.of(context);
  String get _dimensions => '${doc.width} × ${doc.height} ${label('pixels')}';
  String get _saveLabel => session.initialArt
      ? siteTranslate(context, '可直接绘制')
      : label(
          session.draftSaveFailed
              ? 'saveFailed'
              : session.draftSaved
              ? 'saved'
              : 'saving',
        );
  String get _hint => label('${doc.tool.name}Hint');
  Widget get _saveDot => Tooltip(
    message: _saveLabel,
    child: Container(
      width: 7,
      height: 7,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: session.draftSaveFailed
            ? _p.coral
            : session.draftSaved
            ? _p.success
            : _p.warning,
      ),
    ),
  );
  Widget get _docTitle => Text(
    session.title.isEmpty ? label('draftTitle') : session.title,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(color: _p.ink, fontSize: 14, fontWeight: FontWeight.w600),
  );

  Widget _workbench(BoxConstraints box) {
    _workbenchWidth = box.maxWidth;
    final mobile = box.maxWidth <= 760;
    final sidebar = box.maxWidth > 1100 && !_focusMode && _controlsOpen;
    final framed = !mobile && !_focusMode;
    return Padding(
      padding: EdgeInsets.all(framed ? (box.maxWidth * .014).clamp(12, 24) : 0),
      child: Material(
        color: _p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(framed ? 16 : 0),
          side: framed ? BorderSide(color: _p.line) : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: DefaultTextStyle.merge(
          style: TextStyle(fontSize: 13, color: _p.muted),
          child: IconTheme.merge(
            data: IconThemeData(color: _p.ink, size: 18),
            child: Column(
              children: [
                if (!_focusMode) _bar(mobile, box.maxWidth),
                if (session.error.isNotEmpty || session.draftSaveFailed)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Text(
                      session.error.isNotEmpty ? session.error : _saveLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: _p.coral),
                    ),
                  ),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!mobile) _rail(false),
                      Expanded(
                        child: Column(
                          children: [
                            if (!mobile && !_focusMode) _tab(sidebar),
                            Expanded(child: _stage(mobile)),
                            if (!mobile && !_focusMode) _status(),
                          ],
                        ),
                      ),
                      if (sidebar)
                        Container(
                          width: (box.maxWidth * .21).clamp(276, 342),
                          decoration: BoxDecoration(
                            border: Border(left: BorderSide(color: _p.line)),
                          ),
                          child: SingleChildScrollView(child: _panels()),
                        ),
                    ],
                  ),
                ),
                if (mobile && box.maxHeight > 485 && !_focusMode)
                  _quickColors(),
                if (mobile) _rail(true),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _button(
    IconData icon,
    String title,
    VoidCallback? callback, {
    double size = 36,
    bool selected = false,
    double glyph = 18,
  }) {
    return SizedBox.square(
      dimension: size,
      child: IconButton(
        tooltip: title,
        onPressed: callback,
        icon: Icon(icon, size: glyph),
        padding: EdgeInsets.zero,
        style: IconButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(11),
          ),
          foregroundColor: selected ? _p.accent : _p.ink,
          backgroundColor: selected ? _p.selected : Colors.transparent,
        ),
      ),
    );
  }

  Widget _bar(bool mobile, double width) {
    final compact = width <= 1100, small = width < 359;
    final canSize = doc.tool == PixelTool.brush || doc.tool == PixelTool.eraser;
    Widget action(
      IconData icon,
      String name,
      VoidCallback callback, {
      bool primary = false,
    }) {
      final bg = primary ? _p.primary : _p.surface;
      final fg = primary ? _p.onPrimary : _p.ink;
      final shape = RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(primary ? 24 : 10),
        side: primary ? BorderSide.none : BorderSide(color: _p.line),
      );
      return Padding(
        padding: EdgeInsets.only(left: compact ? 5 : 9),
        child: Material(
          color: bg,
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: callback,
            child: Container(
              constraints: BoxConstraints(
                maxWidth: mobile ? width * .255 : 160,
              ),
              height: primary ? 39 : 37,
              padding: EdgeInsets.symmetric(
                horizontal: mobile && primary
                    ? (small ? 10 : 16)
                    : small
                    ? 9
                    : compact
                    ? 11
                    : primary
                    ? 18
                    : 14,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!mobile || !primary) ...[
                    Icon(icon, size: 16, color: fg),
                    const SizedBox(width: 7),
                  ],
                  Flexible(
                    child: Text(
                      label(name),
                      style: TextStyle(
                        fontSize: mobile ? 13 : 14,
                        fontWeight: FontWeight.w600,
                        color: fg,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      height: mobile ? 54 : 60,
      padding: EdgeInsets.symmetric(
        horizontal: small
            ? 4
            : mobile
            ? 9
            : 15,
      ),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: _p.line)),
      ),
      child: Row(
        children: [
          if (mobile)
            Expanded(
              child: InkWell(
                onTap: () => _sheet(_details),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Flexible(child: _docTitle),
                      const SizedBox(width: 7),
                      _saveDot,
                    ],
                  ),
                ),
              ),
            )
          else ...[
            Container(
              width: 29,
              height: 29,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xffbdeae8), Color(0xffe7f9ec)],
                ),
              ),
              child: const Icon(
                Icons.grid_4x4,
                size: 16,
                color: Color(0xff07555b),
              ),
            ),
            if (!compact) ...[
              const SizedBox(width: 9),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 135),
                child: Text(
                  label('appName'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                    color: _p.ink,
                  ),
                ),
              ),
            ],
            VerticalDivider(
              indent: 16,
              endIndent: 16,
              width: 29,
              color: _p.line,
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, bounds) => Row(
                  children: [
                    if (bounds.maxWidth > 60)
                      Flexible(
                        flex: 1,
                        fit: bounds.maxWidth > 280
                            ? FlexFit.loose
                            : FlexFit.tight,
                        child: Text(
                          label(doc.tool.name),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: _p.ink,
                          ),
                        ),
                      ),
                    if (canSize && bounds.maxWidth > 275) ...[
                      const SizedBox(width: 14),
                      SizedBox(width: 221, child: _sizeControl()),
                    ],
                    if (bounds.maxWidth > (canSize ? 400 : 165)) ...[
                      const SizedBox(width: 15),
                      Expanded(
                        flex: 2,
                        child: Text(
                          _hint,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
          _button(
            Icons.undo_rounded,
            label('undo'),
            doc.canUndo ? doc.undo : null,
            size: mobile ? 38 : 35,
          ),
          _button(
            Icons.redo_rounded,
            label('redo'),
            doc.canRedo ? doc.redo : null,
            size: mobile ? 38 : 35,
          ),
          if (!mobile) ...[
            VerticalDivider(
              indent: 18,
              endIndent: 18,
              width: 13,
              color: _p.line,
            ),
            action(Icons.image_outlined, 'gallery', () => _sheet(_gallery)),
            if (!compact) ...[
              action(Icons.add, 'newCanvas', _newCanvas),
              action(Icons.file_upload_outlined, 'imageImport', _importImage),
            ],
            action(Icons.file_download_outlined, 'download', () => _export()),
          ],
          _button(Icons.more_horiz, label('filePanel'), () => _sheet(_files)),
          action(
            Icons.send_outlined,
            session.editingId == null ? 'share' : 'saveUpdate',
            () => _sheet(_details),
            primary: true,
          ),
        ],
      ),
    );
  }

  Widget _tab(bool visible) => Container(
    height: 43,
    padding: const EdgeInsets.only(right: 6),
    decoration: BoxDecoration(
      color: _p.dark ? const Color(0xff171d28) : const Color(0xfff7f8fa),
      border: Border(bottom: BorderSide(color: _p.line)),
    ),
    child: Row(
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: Material(
              color: _p.surface,
              child: InkWell(
                onTap: () => _sheet(_details),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.image_outlined, size: 15),
                      const SizedBox(width: 8),
                      Flexible(child: _docTitle),
                      if (session.initialArt) ...[
                        const SizedBox(width: 7),
                        const SiteText('示例', style: TextStyle(fontSize: 11)),
                      ],
                      const SizedBox(height: 43),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        _saveDot,
        const SizedBox(width: 7),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 195),
          child: Text(
            _saveLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12),
          ),
        ),
        const SizedBox(width: 6),
        _button(
          Icons.view_sidebar_outlined,
          label(visible ? 'hidePanels' : 'showPanels'),
          () => visible
              ? _redraw(() => _controlsOpen = false)
              : _openPanel('color'),
          size: 34,
        ),
      ],
    ),
  );

  Widget _rail(bool mobile) {
    final list = <Widget>[
      for (final entry in const [
        (PixelTool.brush, 'brush', 'B'),
        (PixelTool.eraser, 'eraser', 'E'),
        (PixelTool.fill, 'paintBucket', 'G'),
        (PixelTool.picker, 'pipette', 'I'),
        (PixelTool.move, 'hand', 'H'),
      ])
        SizedBox.square(
          dimension: 40,
          child: IconButton(
            key: ValueKey('pixel-tool-${entry.$1.name}'),
            tooltip: '${label(entry.$1.name)} · ${entry.$3}',
            onPressed: () => doc.chooseTool(entry.$1),
            isSelected: doc.tool == entry.$1,
            icon: SiteIcon(entry.$2),
            style: IconButton.styleFrom(
              padding: EdgeInsets.zero,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(11),
              ),
              foregroundColor: doc.tool == entry.$1 ? _p.accent : _p.ink,
              backgroundColor: doc.tool == entry.$1
                  ? _p.selected
                  : Colors.transparent,
            ),
          ),
        ),
      if (mobile)
        Tooltip(
          message: label('brushPanel'),
          child: InkWell(
            onTap: () => _openPanel('brush'),
            child: SizedBox.square(
              dimension: 40,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.circle, size: 4 + doc.brushSize * 2.0),
                  const SizedBox(width: 4),
                  Text('${doc.brushSize}'),
                ],
              ),
            ),
          ),
        ),
      if (mobile)
        Tooltip(
          message: label('currentColor'),
          child: Material(
            shape: CircleBorder(side: BorderSide(color: _p.line)),
            color: _p.surface,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => _openPanel('color'),
              child: SizedBox.square(
                dimension: 44,
                child: Center(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: pixelColor(_ink),
                      shape: BoxShape.circle,
                    ),
                    child: const SizedBox.square(dimension: 28),
                  ),
                ),
              ),
            ),
          ),
        )
      else
        SizedBox.square(
          dimension: 40,
          child: Stack(
            children: [
              Positioned(
                right: 1,
                bottom: 1,
                child: _chip(doc.background, 'background', 'canvas'),
              ),
              Positioned(
                top: 1,
                left: 1,
                child: _chip(_ink, 'currentColor', 'color'),
              ),
            ],
          ),
        ),
      if (!mobile)
        _button(
          Icons.grid_on_outlined,
          label('grid'),
          () => _redraw(() => _showGrid = !_showGrid),
          size: 40,
          selected: _showGrid,
        ),
      if (!mobile || _focusMode)
        _button(
          _focusMode ? Icons.fullscreen_exit : Icons.fullscreen,
          label(_focusMode ? 'exitFocus' : 'focus'),
          () => _redraw(() => _focusMode = !_focusMode),
          size: 40,
          glyph: 22,
        ),
      if (!mobile)
        _button(Icons.help_outline, label('shortcuts'), _shortcuts, size: 40),
    ];
    return Container(
      width: mobile ? null : 60,
      height: mobile ? 58 : null,
      decoration: BoxDecoration(
        border: mobile
            ? Border(top: BorderSide(color: _p.line))
            : Border(right: BorderSide(color: _p.line)),
      ),
      child: LayoutBuilder(
        builder: (context, b) {
          if (mobile) {
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: b.maxWidth),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: list,
                ),
              ),
            );
          }
          return SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(
              children: [
                for (final tool in list.take(5))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: tool,
                  ),
                Divider(height: 26, indent: 12, endIndent: 12, color: _p.line),
                list[5],
                SizedBox(height: math.max(14, b.maxHeight - 470)),
                for (final tool in list.skip(6))
                  Padding(padding: const EdgeInsets.only(top: 8), child: tool),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _chip(String color, String hint, String panel) => Tooltip(
    message: label(hint),
    child: GestureDetector(
      onTap: () => _openPanel(panel),
      child: Container(
        width: 25,
        height: 25,
        decoration: BoxDecoration(
          color: pixelColor(color),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: _p.surface, width: 2),
          boxShadow: const [
            BoxShadow(color: Colors.black26, blurRadius: 2, spreadRadius: 1),
          ],
        ),
      ),
    ),
  );
  void _shortcuts() => _sheet(
    () => Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            label('shortcuts'),
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 14),
          for (final item in const [
            ('brush', 'B'),
            ('eraser', 'E'),
            ('fill', 'G'),
            ('picker', 'I'),
            ('move', 'H / Space'),
            ('undo', 'Ctrl / ⌘ + Z'),
            ('redo', 'Ctrl / ⌘ + Shift + Z'),
            ('brushSize', '[ / ]'),
            ('zoom', '− / +'),
            ('actualPixels', 'Ctrl / ⌘ + 1'),
            ('fitCanvas', 'Ctrl / ⌘ + 0'),
            ('grid', "'"),
            ('focus', 'F'),
          ])
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(child: Text(label(item.$1))),
                  Text(item.$2, style: TextStyle(color: _p.accent)),
                ],
              ),
            ),
          const SizedBox(height: 10),
          Text(label('gestureHint')),
        ],
      ),
    ),
  );
  Widget _pill(Widget child) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(30),
      boxShadow: const [
        BoxShadow(
          color: Color(0x10182c46),
          offset: Offset(0, 4),
          blurRadius: 17,
        ),
      ],
    ),
    child: Material(
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      color: _p.surface.withValues(alpha: .94),
      child: child,
    ),
  );
  Widget _stage(bool mobile) => LayoutBuilder(
    builder: (context, b) {
      final small = b.maxWidth < 359, compact = b.maxHeight < 330;
      return Stack(
        fit: StackFit.expand,
        children: [
          _canvasViewport(),
          if (mobile && !_focusMode && b.maxHeight >= 150) ...[
            Positioned(
              top: compact ? 4 : 10,
              left: 14,
              right: 14,
              child: Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _pill(
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 7,
                          ),
                          child: Text(
                            MediaQuery.textScalerOf(context).scale(12) > 16
                                ? '${doc.width} × ${doc.height}'
                                : _dimensions,
                            semanticsLabel: _dimensions,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: _p.ink, fontSize: 12),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  _pill(
                    _button(
                      Icons.add,
                      label('newCanvas'),
                      _newCanvas,
                      size: 38,
                    ),
                  ),
                  const SizedBox(width: 8),
                  _pill(
                    _button(
                      Icons.grid_on_outlined,
                      label('canvasPanel'),
                      () => _openPanel('canvas'),
                      size: 38,
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              bottom: compact ? 4 : 13,
              left: small ? 10 : 14,
              child: _pill(
                InkWell(
                  onTap: () => _openPanel('swatches'),
                  child: Container(
                    height: 44,
                    padding: EdgeInsets.symmetric(horizontal: small ? 12 : 15),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SiteIcon('palette', size: 16, color: _p.ink),
                        if (!small) ...[
                          const SizedBox(width: 7),
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: b.maxWidth - 254,
                            ),
                            child: Text(
                              label('swatchesPanel'),
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                              style: TextStyle(fontSize: 13, color: _p.ink),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              bottom: compact ? 4 : 13,
              right: small ? 10 : 14,
              child: _pill(SizedBox(height: 44, child: _zoomStrip(false))),
            ),
          ],
        ],
      );
    },
  );
  Widget _zoomStrip(bool actual) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      _button(
        Icons.remove,
        '${label('zoom')} −',
        () => _stepZoom(false),
        size: 37,
      ),
      InkWell(
        onTap: _fit,
        child: SizedBox(
          width: 57,
          height: 38,
          child: Center(
            child: ValueListenableBuilder(
              valueListenable: _transform,
              builder: (context, m, _) => Text(
                '${(m.entry(0, 0) * 100).round()}%',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: _p.ink,
                ),
                maxLines: 1,
              ),
            ),
          ),
        ),
      ),
      _button(Icons.add, '${label('zoom')} +', () => _stepZoom(true), size: 37),
      if (actual)
        InkWell(
          onTap: () => _zoomTo(1),
          child: SizedBox(
            width: 38,
            height: 36,
            child: Center(
              child: Text('1:1', style: TextStyle(fontSize: 12, color: _p.ink)),
            ),
          ),
        ),
      _button(Icons.fit_screen, label('fitCanvas'), _fit, size: 38),
    ],
  );
  Widget _status() => Container(
    height: 40,
    padding: const EdgeInsets.symmetric(horizontal: 12),
    decoration: BoxDecoration(
      border: Border(top: BorderSide(color: _p.line)),
    ),
    child: LayoutBuilder(
      builder: (context, box) => DefaultTextStyle.merge(
        style: const TextStyle(fontSize: 12),
        child: Row(
          children: [
            Flexible(
              flex: 2,
              child: Text(
                _dimensions,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 16),
            if (box.maxWidth >
                540 * MediaQuery.textScalerOf(context).scale(12) / 12) ...[
              ValueListenableBuilder(
                valueListenable: _position,
                builder: (context, cell, _) => SizedBox(
                  width: 104,
                  child: Text(
                    'X ${cell?.$1 ?? '–'}    Y ${cell?.$2 ?? '–'}',
                    maxLines: 1,
                  ),
                ),
              ),
              Icon(Icons.circle, size: 13, color: pixelColor(_ink)),
              const SizedBox(width: 5),
              Text(_ink.toUpperCase()),
              const SizedBox(width: 16),
            ],
            Expanded(
              child: Text(_hint, overflow: TextOverflow.ellipsis, maxLines: 1),
            ),
            _zoomStrip(true),
          ],
        ),
      ),
    ),
  );
}
