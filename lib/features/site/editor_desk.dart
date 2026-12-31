part of 'editor_page.dart';

extension _DeskControls on _EditorPageState {
  bool get _stacked => MediaQuery.sizeOf(context).width <= 760;
  bool get _empty =>
      [
        'title',
        'excerpt',
        'content',
        'cover_image',
      ].every((k) => textOf(editor.fields, k).isEmpty) &&
      editor.id.isEmpty;
  String get _cover => textOf(editor.fields, 'cover_image');
  String get _category => textOf(editor.fields, 'category').isNotEmpty
      ? textOf(editor.fields, 'category')
      : editor.automatic
      ? 'AI 自动分类'
      : '选择分类';
  bool get _ready =>
      !editor.submitting &&
      !editor.summarizing &&
      !editor.published &&
      !_preparing &&
      [
        'title',
        'content',
      ].every((k) => textOf(editor.fields, k).trim().isNotEmpty);
  void _viewAs(String name, {bool focus = false}) {
    _updatePreview(immediately: true);
    _update(() => _view = name);
    if (focus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) bodyFocus.requestFocus();
      });
    }
  }

  void _history([bool redo = false]) {
    editor.moveHistory(redo: redo);
    _updatePreview(immediately: true);
  }

  KeyEventResult _shortcut(FocusNode node, KeyEvent e) {
    final kb = HardwareKeyboard.instance;
    if (e is! KeyDownEvent ||
        !(kb.isMetaPressed || kb.isControlPressed) ||
        kb.isAltPressed ||
        inputs.values.any(
          (v) =>
              v.value.isComposingRangeValid && !v.value.composing.isCollapsed,
        )) {
      return KeyEventResult.ignored;
    }
    if (e.logicalKey == LogicalKeyboardKey.keyS) {
      unawaited(editor.saveDraft());
    } else if (e.logicalKey == LogicalKeyboardKey.keyZ ||
        e.logicalKey == LogicalKeyboardKey.keyY) {
      _history(kb.isShiftPressed || e.logicalKey == LogicalKeyboardKey.keyY);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _toast(String text) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: SiteText(text)));
  Future<void> _submit() async {
    if (!_ready) return;
    final result = await editor.submit();
    if (!mounted) return;
    if (result != null) {
      _update(() => leaving = true);
      _toast(editor.notice);
      widget.onGo('/stage');
    } else if (editor.error.isNotEmpty) {
      _update(() {
        _details = true;
        _view = 'write';
      });
    }
  }

  Future<void> _export() async {
    try {
      await exportRoomFile(
        context,
        utf8.encode(editor.exportText),
        editor.exportName,
        'text/markdown',
      );
    } catch (_) {
      if (mounted) _toast('导出草稿失败');
    }
  }

  Future<void> _prepare({bool example = false}) async {
    if (_preparing || editor.submitting || example && !_empty) return;
    final owner = editor.assets.scope, before = _cover, instance = editor;
    bool current() =>
        mounted &&
        editor == instance &&
        owner == editor.assets.scope &&
        !editor.submitting &&
        !editor.published;
    _update(() => _preparing = true);
    try {
      Uint8List bytes;
      if (example) {
        final blob = await rootBundle.load('assets/edition/writing/dusk.webp');
        bytes = blob.buffer.asUint8List(blob.offsetInBytes, blob.lengthInBytes);
      } else {
        final file = await openFile(
          acceptedTypeGroups: const [
            XTypeGroup(
              label: '图片',
              extensions: ['png', 'jpg', 'jpeg', 'webp', 'gif', 'heic', 'avif'],
              uniformTypeIdentifiers: ['public.image'],
              mimeTypes: ['image/*'],
            ),
          ],
        );
        if (file == null || !current()) return;
        bytes = await file.readAsBytes();
      }
      final jpeg = await galleryJpeg(
        bytes,
        maxWidth: 1200,
        maxHeight: 630,
        quality: example ? 82 : 72,
      );
      if (!mounted || !current() || before != _cover || example && !_empty) {
        return;
      }
      editor.replaceFields({
        if (example) ...{
          for (final e in editionExample.entries)
            e.key: siteTranslate(context, e.value),
          'read_time': '1 min',
          'content_format': 'markdown',
        },
        'cover_image': 'data:image/jpeg;base64,${base64Encode(jpeg)}',
        'cover_image_asset_id': null,
      });
      _updatePreview(immediately: true);
      if (example) {
        _viewAs(_stacked ? 'write' : 'split', focus: true);
      } else {
        _update(() => _details = true);
      }
    } catch (_) {
      if (current()) _toast(example ? '无法载入示例文章' : '封面图片处理失败');
    } finally {
      if (current()) _update(() => _preparing = false);
    }
  }

  Future<void> _help() async {
    final name = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 670),
      builder: (ctx) => FractionallySizedBox(
        heightFactor: .74,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 30),
          children: [
            const SiteText(
              'Markdown 语法指南',
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            const SiteText(
              'Ctrl / ⌘ + B 加粗 · I 斜体 · K 链接 · Shift + C 代码块。列表回车自动续行。',
            ),
            for (final entry in nativeMarkdownTemplates.entries)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(vertical: 8),
                title: SiteText(entry.key),
                subtitle: SelectableText(entry.value),
                trailing: TextButton(
                  onPressed: () => Navigator.pop(ctx, entry.key),
                  child: const SiteText('插入示例'),
                ),
              ),
          ],
        ),
      ),
    );
    if (name != null && mounted) {
      if (view == 'preview') _viewAs('write');
      insertSnippet(name);
    }
  }

  Future<void> _tools() async {
    final owner = editor.assets.scope;
    final action = await showModalBottomSheet<VoidCallback>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 540),
      builder: (ctx) {
        Widget item(String icon, String label, VoidCallback? fn) => ListTile(
          leading: SiteIcon(icon, size: 18),
          title: SiteText(label),
          enabled: fn != null,
          onTap: fn == null ? null : () => Navigator.pop(ctx, fn),
        );
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 6,
                ),
                child: SiteText(
                  '草稿与工具',
                  style: TextStyle(
                    color: SitePalette.of(ctx).ink,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
                child: SiteText(
                  editor.draftLabel,
                  style: TextStyle(color: SitePalette.of(ctx).muted),
                ),
              ),
              if (_stacked && view != 'split')
                item('panelRight', '分栏', () => _viewAs('split')),
              if (_empty) item('book', '载入示例文章', () => _prepare(example: true)),
              item('helpCircle', '格式与示例', _help),
              item('paperclip', '上传 / 选择附件', assetPicker),
              item('fileText', '保存本机草稿', editor.saveDraft),
              item('download', '导出草稿', _empty ? null : _export),
              if (editor.hasPreviousDraft)
                item('history', '恢复本机草稿', editor.restorePreviousDraft),
              if (editor.dirty || editor.hasPreviousDraft)
                item('refresh', '恢复站点内容', editor.discardDraft),
              item('trash', '清空草稿', _empty ? null : _clear),
              item('x', '取消', () {}),
            ],
          ),
        );
      },
    );
    if (mounted && owner == editor.assets.scope) action?.call();
  }

  Future<void> _clear() async {
    final owner = editor.assets.scope;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const SiteText('清空草稿'),
        content: const SiteText('不影响已发布的文章。留在本页时可以撤销这次清空。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const SiteText('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const SiteText('清空草稿'),
          ),
        ],
      ),
    );
    if (!mounted || accepted != true || owner != editor.assets.scope) return;
    editor.replaceFields({
      'title': '',
      'content': '',
      'excerpt': '',
      'cover_image': null,
      'cover_image_asset_id': null,
    });
    _viewAs(_stacked ? 'write' : 'split', focus: true);
  }

  Widget _icon(
    String icon,
    String tooltip,
    VoidCallback? action, {
    double size = 17,
    double touch = 38,
    Color? color,
  }) => IconButton(
    tooltip: siteTranslate(context, tooltip),
    style: IconButton.styleFrom(
      minimumSize: Size.square(touch),
      fixedSize: Size.square(touch),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: EdgeInsets.zero,
    ),
    onPressed: action,
    icon: SiteIcon(
      icon,
      size: size,
      color: action == null
          ? SitePalette.of(context).muted.withValues(alpha: .5)
          : color ?? SitePalette.of(context).ink,
    ),
  );
  Widget _deskHead() {
    final p = SitePalette.of(context),
        small = _stacked,
        width = MediaQuery.sizeOf(context).width;
    final tight = width < 930;
    final views = DecoratedBox(
      decoration: BoxDecoration(
        color: p.soft,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: p.line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final e in {
              'write': '撰写',
              if (!small || view == 'split') 'split': '分栏',
              'preview': '预览',
            }.entries)
              ChoiceChip(
                label: SiteText(e.value),
                selected: e.key == view,
                showCheckmark: false,
                padding: EdgeInsets.symmetric(
                  horizontal: small ? 4 : 10,
                  vertical: 3,
                ),
                labelPadding: const EdgeInsets.symmetric(horizontal: 6),
                labelStyle: TextStyle(
                  fontWeight: e.key == view ? FontWeight.w700 : FontWeight.w400,
                  fontSize: small ? 13 : 14,
                  color: e.key == view ? p.ink : p.muted,
                ),
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                side: BorderSide.none,
                shape: const StadiumBorder(),
                backgroundColor: Colors.transparent,
                selectedColor: p.surface,
                onSelected: (_) => _viewAs(e.key),
              ),
          ],
        ),
      ),
    );
    final label = editor.submitting
        ? '正在保存…'
        : editor.id.isEmpty
        ? '发布文章'
        : '保存更新';
    final post = FilledButton(
      style: FilledButton.styleFrom(
        minimumSize: Size(0, small ? 38 : 43),
        padding: EdgeInsets.symmetric(horizontal: small ? 14 : 21),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: _ready ? _submit : null,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!small) ...[
            const SiteIcon('send', size: 16),
            const SizedBox(width: 8),
          ],
          SiteText(
            small && !editor.submitting && editor.id.isEmpty ? '发布' : label,
            style: TextStyle(fontSize: small ? 13 : 14),
          ),
        ],
      ),
    );
    return Container(
      height: small ? 62 : 74,
      padding: EdgeInsets.symmetric(horizontal: small ? 10 : 40),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: p.line)),
      ),
      child: Row(
        children: [
          if (!small)
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Row(
                  children: [
                    _icon('arrowLeft', '返回主舞台', () => go('/stage')),
                    const SizedBox(width: 14),
                    SiteText(
                      editor.id.isEmpty ? '文章编辑器' : '编辑文章',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: p.ink,
                        fontSize: 18,
                      ),
                    ),
                    if (!tight) ...[
                      const SizedBox(width: 15),
                      SiteIcon(
                        editor.notice == '草稿已保存到本机' ? 'check' : 'penLine',
                        size: 14,
                        color: p.muted,
                      ),
                      const SizedBox(width: 6),
                      SiteText(
                        editor.draftLabel,
                        style: TextStyle(fontSize: 12, color: p.muted),
                      ),
                    ],
                  ],
                ),
              ),
            )
          else
            _icon('arrowLeft', '返回主舞台', () => go('/stage')),
          if (small)
            Expanded(
              child: Center(
                child: FittedBox(fit: BoxFit.scaleDown, child: views),
              ),
            )
          else
            views,
          if (!small)
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    children: [
                      _icon('ellipsis', '草稿与工具', _tools),
                      const SizedBox(width: 14),
                      post,
                    ],
                  ),
                ),
              ),
            )
          else ...[
            _icon('ellipsis', '草稿与工具', _tools),
            const SizedBox(width: 3),
            post,
            const SizedBox(width: 7),
          ],
        ],
      ),
    );
  }

  Widget _panes() => LayoutBuilder(
    builder: (ctx, box) {
      if (view == 'write') return _sheet();
      if (view == 'preview') return _proof();
      if (_stacked) {
        if (box.maxHeight < 360) return _sheet();
        return Column(
          children: [
            Expanded(flex: 49, child: _sheet()),
            const Divider(height: 1),
            Expanded(flex: 51, child: _proof()),
          ],
        );
      }
      final p = SitePalette.of(context),
          width = box.maxWidth,
          split = width * _fraction;
      void adjust(double by) =>
          _update(() => _fraction = (_fraction + by).clamp(.30, .70));
      return Stack(
        children: [
          Positioned.fill(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(width: split, child: _sheet()),
                VerticalDivider(width: 1, thickness: 1, color: p.line),
                Expanded(child: _proof()),
              ],
            ),
          ),
          Positioned(
            width: 16,
            top: 0,
            bottom: 0,
            left: split - 8,
            child: Semantics(
              value: '${(_fraction * 100).round()}%',
              increasedValue:
                  '${((_fraction + .05).clamp(.30, .70) * 100).round()}%',
              decreasedValue:
                  '${((_fraction - .05).clamp(.30, .70) * 100).round()}%',
              label: siteTranslate(context, '调整编辑区和预览区宽度'),
              onIncrease: () => adjust(.05),
              onDecrease: () => adjust(-.05),
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
                      adjust(-.05),
                  const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
                      adjust(.05),
                },
                child: Focus(
                  child: MouseRegion(
                    cursor: SystemMouseCursors.resizeColumn,
                    child: GestureDetector(
                      key: const Key('editor-resize'),
                      behavior: HitTestBehavior.opaque,
                      onHorizontalDragUpdate: (e) => adjust(e.delta.dx / width),
                      onDoubleTap: () => _update(() => _fraction = .5),
                      child: Center(
                        child: Container(
                          width: 3,
                          height: 42,
                          decoration: BoxDecoration(
                            color: p.muted.withValues(alpha: .38),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
  Widget _proof() {
    final p = SitePalette.of(context), pad = _stacked ? 20.0 : 43.0;
    final fields = editor.fields;
    return ColoredBox(
      color: p.background,
      child: Scrollbar(
        controller: _proofScroll,
        child: SingleChildScrollView(
          controller: _proofScroll,
          primary: false,
          child: Center(
            child: Container(
              padding: EdgeInsets.fromLTRB(pad, 0, pad, 36),
              constraints: const BoxConstraints(maxWidth: 850),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LayoutBuilder(
                    builder: (context, box) {
                      final scaled =
                          MediaQuery.textScalerOf(context).scale(14) / 14;
                      final wrap = box.maxWidth < 276 * scaled;
                      final title = Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SiteIcon('book', size: 16, color: p.muted),
                          const SizedBox(width: 8),
                          Flexible(
                            child: SiteText(
                              '阅读预览',
                              style: TextStyle(fontSize: 14, color: p.muted),
                            ),
                          ),
                        ],
                      );
                      final action = _empty
                          ? TextButton.icon(
                              onPressed: () => _prepare(example: true),
                              iconAlignment: IconAlignment.end,
                              icon: const SiteIcon('arrowUpRight', size: 14),
                              label: const SiteText('载入示例'),
                            )
                          : view == 'preview'
                          ? TextButton(
                              onPressed: () => _viewAs('write', focus: true),
                              child: const SiteText('直接写正文'),
                            )
                          : Text(
                              '${siteTranslate(context, _category)}　·　${fields['read_time']}',
                              textAlign: TextAlign.end,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: p.muted, fontSize: 12),
                            );
                      return ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: _stacked ? 62 : 72,
                        ),
                        child: wrap
                            ? Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 8,
                                ),
                                child: Wrap(
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  runSpacing: 6,
                                  spacing: 10,
                                  children: [title, action],
                                ),
                              )
                            : Row(
                                children: [
                                  Expanded(child: title),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Align(
                                      alignment: Alignment.centerRight,
                                      child: action,
                                    ),
                                  ),
                                ],
                              ),
                      );
                    },
                  ),
                  Divider(height: 1, color: p.line),
                  const SizedBox(height: 24),
                  if (textOf(fields, 'title').isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Text(
                        textOf(fields, 'title'),
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: p.ink,
                          fontSize: _stacked ? 24 : 31,
                          height: 1.35,
                        ),
                      ),
                    ),
                  if (textOf(fields, 'excerpt').isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 18),
                      child: Text(
                        textOf(fields, 'excerpt'),
                        style: TextStyle(color: p.muted, height: 1.65),
                      ),
                    ),
                  if (_cover.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: _coverView(),
                    ),
                  _previewContent(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _coverView() {
    final cover = _cover,
        base = endpointUri(widget.controller.settings.siteUrl);
    const broken = SiteText('封面暂时无法预览');
    ImageProvider<Object> provider;
    try {
      if (cover.startsWith('data:image/')) {
        final bytes = UriData.parse(cover).contentAsBytes();
        provider = MemoryImage(bytes);
      } else {
        final url = base.resolve(cover);
        if (!['http', 'https'].contains(url.scheme)) return broken;
        provider = NetworkImage(
          '$url',
          headers:
              url.origin == base.origin && widget.controller.site.cookie != null
              ? {'Cookie': widget.controller.site.cookie!}
              : null,
        );
      }
    } catch (_) {
      return broken;
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Image(
        image: provider,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => broken,
      ),
    );
  }

  Widget _metadata(double width) {
    final p = SitePalette.of(context), tight = width < 500;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        input('title', '标题', maxLength: 180),
        SizedBox(height: tight ? 6 : 14),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: tight ? 7 : 14,
          runSpacing: 6,
          children: [
            PopupMenuButton<String>(
              key: const Key('editor-category'),
              initialValue: textOf(editor.fields, 'category'),
              tooltip: siteTranslate(context, '分类'),
              onSelected: (choice) => editor.change('category', choice),
              itemBuilder: (ctx) => [
                if (editor.automatic)
                  const PopupMenuItem(value: '', child: SiteText('AI 自动分类')),
                for (final item in editor.allowedCategories)
                  PopupMenuItem(
                    value: textOf(item, 'name'),
                    child: SiteText(textOf(item, 'name')),
                  ),
              ],
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: tight ? 10 : 7,
                ),
                decoration: BoxDecoration(
                  color: p.selected,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: SiteText(
                        _category,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: p.accent,
                          fontSize: tight ? 14 : 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 7),
                    SiteIcon('chevronDown', size: 12, color: p.accent),
                  ],
                ),
              ),
            ),
            for (final e in [
              ('image', _cover.isEmpty ? '添加封面' : '更换封面', _prepare),
              ('list', '摘要与时长', () => _update(() => _details = !_details)),
            ])
              TextButton(
                key: e.$1 == 'list' ? const Key('article-metadata') : null,
                style: TextButton.styleFrom(
                  padding: EdgeInsets.symmetric(horizontal: tight ? 4 : 8),
                  minimumSize: const Size(0, 36),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  foregroundColor: p.muted,
                ),
                onPressed: e.$3,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SiteIcon(e.$1, size: tight ? 14 : 16, color: p.muted),
                    SizedBox(width: tight ? 5 : 8),
                    Flexible(
                      child: SiteText(
                        e.$2,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: tight ? 12 : 13),
                      ),
                    ),
                    if (e.$1 == 'list') ...[
                      const SizedBox(width: 4),
                      SiteIcon(
                        _details ? 'chevronUp' : 'chevronDown',
                        size: 12,
                        color: p.muted,
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
        if (_details) ...[
          const SizedBox(height: 14),
          if (_cover.isNotEmpty)
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 184),
              child: _coverView(),
            ),
          Wrap(
            children: [
              TextButton.icon(
                onPressed: () => assetPicker(cover: true),
                icon: const SiteIcon('folderOpen', size: 16),
                label: const SiteText('从附件库选择封面'),
              ),
              if (_cover.isNotEmpty)
                TextButton(
                  onPressed: () => editor.replaceFields({
                    'cover_image': null,
                    'cover_image_asset_id': null,
                  }),
                  child: const SiteText('移除封面'),
                ),
            ],
          ),
          const SizedBox(height: 12),
          input('excerpt', '摘要', lines: 3, maxLength: 200),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: editor.summarizing ? null : editor.summarize,
              icon: const SiteIcon('sparkles', size: 15),
              label: SiteText(editor.summarizing ? '正在生成…' : '自动生成摘要'),
            ),
          ),
          if (editor.summaryMessage.isNotEmpty) SiteText(editor.summaryMessage),
          const SizedBox(height: 16),
          Wrap(
            spacing: 14,
            runSpacing: 12,
            children: [
              SizedBox(width: 136, child: input('read_time', '阅读时长')),
              for (final field in [
                'content_format',
                if (editor.moderator && editor.id.isNotEmpty) 'status',
              ])
                SizedBox(
                  width: 148,
                  child: DropdownButtonFormField<String>(
                    key: ValueKey((field, editor.fields[field])),
                    initialValue: textOf(editor.fields, field),
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: siteTranslate(
                        context,
                        field == 'status' ? '状态' : '正文格式',
                      ),
                    ),
                    items: [
                      for (final option
                          in (field == 'status'
                                  ? {'published': '已发布', 'draft': '站点草稿'}
                                  : {'markdown': 'Markdown', 'html': 'HTML'})
                              .entries)
                        DropdownMenuItem(
                          value: option.key,
                          child: SiteText(
                            option.value,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) editor.change(field, value);
                    },
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _formats(double width) {
    final p = SitePalette.of(context), small = width < 500;
    final media = _icon('image', '上传 / 选择附件', assetPicker, touch: 35);
    return Container(
      height: small ? 45 : 53,
      decoration: BoxDecoration(
        border: Border.symmetric(horizontal: BorderSide(color: p.line)),
      ),
      padding: EdgeInsets.symmetric(horizontal: small ? 10 : 32),
      child: Row(
        children: [
          if (small) media,
          Expanded(
            child: SingleChildScrollView(
              controller: _formatScroll,
              scrollDirection: Axis.horizontal,
              primary: false,
              child: Row(
                children: [
                  for (final e in const {
                    'H2': 'heading2',
                    'H3': 'heading3',
                    '加粗': 'bold',
                    '斜体': 'italic',
                    '删除线': 'strikethrough',
                    '高亮': 'highlighter',
                    '防剧透': 'eyeOff',
                    '引用': 'quote',
                    '列表': 'list',
                    '有序列表': 'listOrdered',
                    '代码': 'code',
                    '链接': 'link',
                    '分隔线': 'minus',
                  }.entries)
                    _icon(
                      e.value,
                      e.key,
                      () => format(e.key),
                      touch: 35,
                      size: 16,
                    ),
                  if (!small) media,
                ],
              ),
            ),
          ),
          PopupMenuButton<String>(
            tooltip: siteTranslate(context, '插入内容块'),
            onSelected: (name) {
              if (name == '媒体卡片' || name == 'iframe') {
                embed(name == 'iframe');
              } else {
                insertSnippet(name);
              }
            },
            itemBuilder: (_) => [
              for (final name in [
                ...nativeMarkdownTemplates.keys,
                '媒体卡片',
                'iframe',
              ])
                PopupMenuItem(value: name, child: SiteText(name)),
            ],
            child: SizedBox(
              width: 34,
              height: 42,
              child: Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: p.accent),
                  ),
                  child: SiteIcon('plus', color: p.accent, size: 14),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _status(double width) {
    final p = SitePalette.of(context),
        count = inputs['content']!.text.runes.length;
    final time = (count / 450).ceil().clamp(1, 99999);
    return Container(
      height: 49,
      padding: EdgeInsets.symmetric(horizontal: width < 500 ? 12 : 36),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: p.line)),
      ),
      child: Row(
        children: [
          _icon('undo', '撤销编辑', editor.canUndo ? _history : null, touch: 40),
          _icon(
            'redo',
            '重做编辑',
            editor.canRedo ? () => _history(true) : null,
            touch: 40,
          ),
          if (width < 325)
            _icon('helpCircle', 'Markdown 语法指南', _help)
          else
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: p.muted),
              onPressed: _help,
              icon: const SiteIcon('helpCircle', size: 14),
              label: const Text('Markdown', style: TextStyle(fontSize: 12)),
            ),
          const SizedBox(width: 5),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                '$count ${siteTranslate(context, '字')}　·　$time ${siteTranslate(context, '分钟')}',
                style: TextStyle(color: p.muted, fontSize: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sheet() => LayoutBuilder(
    builder: (ctx, box) {
      final width = box.maxWidth,
          small = width < 500,
          pad = small ? 20.0 : 43.0;
      final status = box.maxHeight > 360;
      final lineHeight = MediaQuery.textScalerOf(context).scale(16) * 1.8;
      final bodyLines =
          ((box.maxHeight - (small ? 182 : 259) - (status ? 49 : 0)) /
                  lineHeight)
              .floor()
              .clamp(4, 48);
      return Column(
        children: [
          Expanded(
            child: Scrollbar(
              controller: _draftScroll,
              child: SingleChildScrollView(
                primary: false,
                controller: _draftScroll,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        pad,
                        small ? 10 : 34,
                        pad,
                        small ? 10 : 20,
                      ),
                      child: _metadata(width),
                    ),
                    _formats(width),
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        pad,
                        small ? 12 : 22,
                        pad,
                        20,
                      ),
                      child: _source(bodyLines),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (status) _status(width),
        ],
      );
    },
  );
}
