import '../../core/site_localization.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models.dart';
import '../room/room_controller.dart';

import 'package:file_selector/file_selector.dart' show openFile, XTypeGroup;

import '../../core/room_files.dart';
import '../../core/site_theme.dart';
import 'edition_data.dart';
import 'gallery_artwork.dart';
import 'native_site_shell.dart';
import 'site_icon.dart';
import 'asset_library_page.dart';
import 'content_page_shell.dart';
import 'login_dialog.dart';
import 'native_article_editor.dart';
import 'native_article_document.dart';
import 'native_rich_text.dart';
import 'native_asset_service.dart';
import 'site_widgets.dart';

part 'editor_desk.dart';

class EditorPage extends StatefulWidget {
  const EditorPage({
    super.key,
    required this.controller,
    required this.path,
    required this.onGo,
    this.onTheme,
    this.editor,
  });
  final RoomController controller;
  final String path;
  final ValueChanged<String> onGo;
  final VoidCallback? onTheme;
  final NativeArticleEditor? editor;
  @override
  State<EditorPage> createState() => _EditorPageState();
}

class _EditorPageState extends State<EditorPage> with WidgetsBindingObserver {
  final _draftScroll = ScrollController(), _proofScroll = ScrollController();
  double _fraction = .465;
  bool _details = false, _preparing = false;
  String _lastOwner = '';
  bool _routeActive = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _routeActive = ModalRoute.isCurrentOf(context) ?? true;
    editor.categoriesVisible =
        _routeActive &&
        (WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed) ==
            AppLifecycleState.resumed;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    editor.categoriesVisible =
        _routeActive && state == AppLifecycleState.resumed;
    if (state != AppLifecycleState.resumed &&
        editor.dirty &&
        !editor.submitting &&
        !editor.loading) {
      unawaited(editor.saveDraft());
    }
  }

  void _update(void Function() action) {
    if (mounted) setState(action);
  }

  late NativeArticleEditor editor;
  final inputs = {
    for (final key in ['title', 'read_time', 'excerpt', 'content'])
      key: TextEditingController(),
  };
  final bodyFocus = FocusNode();
  final _formatScroll = ScrollController();
  String? _view;
  String get view =>
      _view ?? (MediaQuery.sizeOf(context).width > 760 ? 'split' : 'write');
  final _preview = ValueNotifier((
    content: '',
    format: 'markdown',
    site: 'https://yachiyo.hk',
    cookie: null as String?,
  ));
  Widget? _previewPane;
  Timer? _previewTimer;
  bool leaving = false, _syncingInputs = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    editor =
        widget.editor ?? NativeArticleEditor(widget.controller, widget.path);
    for (final entry in inputs.entries) {
      entry.value.addListener(() {
        if (_syncingInputs ||
            editor.loading ||
            editor.submitting ||
            '${editor.fields[entry.key] ?? ''}' == entry.value.text) {
          return;
        }
        editor.change(entry.key, entry.value.text);
      });
    }
    editor.addListener(changed);
    editor.initialize();
  }

  void _updatePreview({bool immediately = false}) {
    _previewTimer?.cancel();
    final next = (
      content: '${editor.fields['content'] ?? ''}',
      format: '${editor.fields['content_format'] ?? 'markdown'}',
      site: widget.controller.settings.siteUrl,
      cookie: widget.controller.site.cookie,
    );
    if (immediately) {
      _preview.value = next;
    } else if (_preview.value != next) {
      _previewTimer = Timer(const Duration(milliseconds: 180), () {
        if (mounted) _preview.value = next;
      });
    }
  }

  void changed() {
    if (!mounted) return;
    _syncingInputs = true;
    for (final entry in inputs.entries) {
      final value = '${editor.fields[entry.key] ?? ''}';
      if (entry.value.text != value) {
        final selection = entry.value.selection;
        entry.value.value = TextEditingValue(
          text: value,
          selection: selection.isValid
              ? TextSelection(
                  baseOffset: selection.baseOffset.clamp(0, value.length),
                  extentOffset: selection.extentOffset.clamp(0, value.length),
                )
              : TextSelection.collapsed(offset: value.length),
        );
      }
    }
    _syncingInputs = false;
    final owner = editor.assets.scope;
    if (_lastOwner != owner) {
      _details = false;
      _preparing = false;
      _lastOwner = owner;
      _updatePreview(immediately: true);
    } else {
      _updatePreview();
    }
    setState(() {});
  }

  @override
  void didUpdateWidget(covariant EditorPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path == widget.path) return;
    editor.categoriesVisible = false;
    editor.removeListener(changed);
    if (oldWidget.editor == null) editor.dispose();
    editor =
        widget.editor ?? NativeArticleEditor(widget.controller, widget.path);
    editor.categoriesVisible = _routeActive;
    editor.addListener(changed);
    editor.initialize();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _draftScroll.dispose();
    _proofScroll.dispose();
    if (editor.dirty && !editor.submitting && !editor.loading) {
      unawaited(editor.saveDraft());
    }
    editor.categoriesVisible = false;
    editor.removeListener(changed);
    if (widget.editor == null) editor.dispose();
    for (final input in inputs.values) {
      input.dispose();
    }
    bodyFocus.dispose();
    _formatScroll.dispose();
    _previewTimer?.cancel();
    _preview.dispose();
    super.dispose();
  }

  Future<void> go(String path) async {
    if (leaving || editor.submitting) return;
    if (editor.dirty) {
      final choice = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const SiteText('离开文章编辑器？'),
          content: const SiteText('未发布的内容会保存到本机草稿。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const SiteText('继续编辑'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const SiteText('保存草稿并离开'),
            ),
          ],
        ),
      );
      if (choice != true || !mounted) return;
      final saved = await editor.saveDraft();
      if (!saved) return;
      if (!mounted) return;
    }
    setState(() => leaving = true);
    widget.onGo(path);
  }

  void insert(
    String value, {
    String before = '',
    String after = '',
    int? selectOffset,
    int? selectLength,
  }) {
    final input = inputs['content']!,
        text = input.text,
        selection = input.selection;
    final start = selection.isValid ? selection.start : text.length,
        end = selection.isValid ? selection.end : text.length;
    final selected = (before.isNotEmpty || after.isNotEmpty) && start != end
        ? text.substring(start, end)
        : value;
    final insertion = '$before$selected$after';
    input.value = TextEditingValue(
      text: text.replaceRange(start, end, insertion),
      selection: selectOffset != null
          ? TextSelection(
              baseOffset: start + selectOffset,
              extentOffset: start + selectOffset + (selectLength ?? 0),
            )
          : before.isNotEmpty || after.isNotEmpty
          ? TextSelection(
              baseOffset: start + before.length,
              extentOffset: start + before.length + selected.length,
            )
          : TextSelection.collapsed(offset: start + insertion.length),
    );
    editor.change('content', input.text);
    if (view == 'preview') setState(() => _view = 'write');
    bodyFocus.requestFocus();
  }

  void insertBlock(String prefix, String placeholder) {
    final input = inputs['content']!,
        text = input.text,
        selection = input.selection;
    final start = selection.isValid ? selection.start : text.length;
    final end = selection.isValid ? selection.end : text.length;
    final selected = start == end ? placeholder : text.substring(start, end);
    final leading = start > 0 && !text.substring(0, start).endsWith('\n')
        ? '\n'
        : '';
    final trailing = text.substring(end).startsWith('\n') ? '' : '\n';
    final body = selected.split('\n').map((line) => '$prefix$line').join('\n');
    insert(
      '$leading$body$trailing',
      selectOffset: leading.length + prefix.length,
      selectLength: body.length - prefix.length,
    );
  }

  void insertSnippet(String name) {
    final input = inputs['content']!,
        text = input.text,
        selection = input.selection;
    final start = selection.isValid ? selection.start : text.length;
    final end = selection.isValid ? selection.end : text.length;
    final selected = text.substring(start, end);
    var snippet = nativeMarkdownTemplates[name];
    if (snippet == null) return;
    if (selected.isNotEmpty && name == '代码块') {
      var length = 3;
      for (final match in RegExp(r'`+').allMatches(selected)) {
        if (match.group(0)!.length >= length) {
          length = match.group(0)!.length + 1;
        }
      }
      final fence = '`' * length;
      snippet = '${fence}text\n$selected\n$fence';
    } else if (selected.isNotEmpty && ['提示框', '折叠内容'].contains(name)) {
      snippet = '${snippet.split('\n').first}\n$selected\n:::';
    }
    if (editor.fields['content_format'] == 'html') {
      snippet = parseNativeArticle(snippet, 'markdown').html;
    }
    insert('${start > 0 ? '\n\n' : ''}$snippet\n\n');
  }

  void format(String action) {
    final html = editor.fields['content_format'] == 'html';
    if (!html) {
      final block = {
        'H2': ('## ', '小标题'),
        'H3': ('### ', '小标题'),
        '引用': ('> ', '引用内容'),
        '列表': ('- ', '列表项'),
        '有序列表': ('1. ', '列表项'),
      }[action];
      if (block != null) {
        insertBlock(block.$1, siteTranslate(context, block.$2));
        return;
      }
      final input = inputs['content']!;
      if (action == '代码' &&
          input.selection.isValid &&
          input.selection.textInside(input.text).contains('\n')) {
        insertSnippet('代码块');
        return;
      }
    }
    final wraps = html
        ? {
            '加粗': ('<strong>', '</strong>'),
            '斜体': ('<em>', '</em>'),
            '删除线': ('<del>', '</del>'),
            '高亮': ('<mark>', '</mark>'),
            '代码': ('<code>', '</code>'),
            '链接': ('<a href="https://example.com">', '</a>'),
            'H2': ('<h2>', '</h2>'),
            'H3': ('<h3>', '</h3>'),
            '引用': ('<blockquote>', '</blockquote>'),
            '列表': ('<ul><li>', '</li></ul>'),
            '有序列表': ('<ol><li>', '</li></ol>'),
          }
        : {
            '加粗': ('**', '**'),
            '斜体': ('*', '*'),
            '删除线': ('~~', '~~'),
            '高亮': ('==', '=='),
            '防剧透': (':spoiler[', ']'),
            '代码': ('`', '`'),
            '链接': ('[', '](https://example.com)'),
          };
    final wrap = wraps[action];
    if (wrap != null) insert('内容', before: wrap.$1, after: wrap.$2);
    if (action == '分隔线') insert(html ? '\n<hr>\n' : '\n---\n');
  }

  Future<void> assetPicker({bool cover = false}) async {
    final owner = editor.assets.scope;
    final asset = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        builder: (context) => AttachmentsPage(
          controller: widget.controller,
          path: '/attachments',
          onGo: (path) {
            Navigator.pop(context);
            go(path);
          },
          onTheme: widget.onTheme,
          imageOnly: cover,
          onSelect: (asset) => Navigator.pop(context, asset),
        ),
      ),
    );
    if (!mounted || owner != editor.assets.scope || asset == null) return;
    if (cover) {
      editor.replaceFields({
        'cover_image': nativeAssetUrl(asset, markdown: true),
        'cover_image_asset_id': asset['id'],
      });
    } else {
      if (editor.fields['content_format'] == 'html') {
        final url = const HtmlEscape(HtmlEscapeMode.attribute)
            .convert(nativeAssetUrl(asset, markdown: true));
        final name = const HtmlEscape().convert(nativeAssetName(asset));
        insert(
          '${asset['mime_type']}'.startsWith('image/')
              ? '\n<img src="$url" alt="$name">\n'
              : '${asset['mime_type']}'.startsWith('video/')
              ? '\n<video src="$url" controls></video>\n'
              : '${asset['mime_type']}'.startsWith('audio/')
              ? '\n<audio src="$url" controls></audio>\n'
              : '\n<a href="$url">$name</a>\n',
        );
      } else {
        insert('\n${nativeAssetMarkdown(asset)}\n');
      }
    }
  }

  Future<void> embed(bool iframe) async {
    final url = TextEditingController(),
        title = TextEditingController(text: iframe ? '嵌入内容' : '媒体卡片');
    final height = TextEditingController(text: '420');
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: SiteText(iframe ? '嵌入 iframe' : '媒体卡片'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: url,
                decoration: InputDecoration(
                  labelText: siteTranslate(context, 'HTTPS 地址'),
                ),
              ),
              TextField(
                controller: title,
                decoration: InputDecoration(
                  labelText: siteTranslate(context, '标题'),
                ),
              ),
              if (iframe)
                TextField(
                  controller: height,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: siteTranslate(context, '高度（220–900）'),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const SiteText('取消'),
          ),
          FilledButton(
            onPressed: () {
              final uri = Uri.tryParse(url.text.trim());
              if (uri == null ||
                  uri.scheme != 'https' ||
                  uri.host.isEmpty ||
                  uri.userInfo.isNotEmpty) {
                return;
              }
              final name = title.text.replaceAll(RegExp(r'[\]\r\n]'), ' '),
                  size = (int.tryParse(height.text) ?? 420).clamp(220, 900);
              Navigator.pop(
                context,
                iframe
                    ? '\n::iframe[$name]($uri "$size")\n'
                    : '\n::media[$name]($uri)\n',
              );
            },
            child: const SiteText('插入'),
          ),
        ],
      ),
    );
    url.dispose();
    title.dispose();
    height.dispose();
    if (value != null && mounted) insert(value);
  }

  Widget _source(int lines) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.keyB, meta: true): () =>
          format('加粗'),
      const SingleActivator(LogicalKeyboardKey.keyB, control: true): () =>
          format('加粗'),
      const SingleActivator(LogicalKeyboardKey.keyI, meta: true): () =>
          format('斜体'),
      const SingleActivator(LogicalKeyboardKey.keyI, control: true): () =>
          format('斜体'),
      const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () =>
          format('链接'),
      const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
          format('链接'),
      const SingleActivator(
        LogicalKeyboardKey.keyC,
        meta: true,
        shift: true,
      ): () =>
          insertSnippet('代码块'),
      const SingleActivator(
        LogicalKeyboardKey.keyC,
        control: true,
        shift: true,
      ): () =>
          insertSnippet('代码块'),
    },
    child: input('content', '文章正文', lines: lines),
  );

  Widget input(String key, String label, {int lines = 1, int? maxLength}) {
    final heading = key == 'title',
        body = key == 'content',
        p = SitePalette.of(context);
    final size = heading ? (_stacked ? 23.0 : 29.0) : 16.0;
    return Semantics(
      label: siteTranslate(context, label),
      child: TextField(
        key: ValueKey('editor-$key'),
        controller: inputs[key],
        focusNode: body ? bodyFocus : null,
        enabled: !editor.loading && !editor.submitting && !editor.published,
        minLines: lines,
        maxLines: body ? null : lines,
        maxLength: maxLength,
        style: TextStyle(
          fontSize: size,
          fontWeight: heading ? FontWeight.w700 : FontWeight.w400,
          height: heading ? 1.4 : 1.8,
          color: p.ink,
        ),
        inputFormatters: body && editor.fields['content_format'] == 'markdown'
            ? [NativeMarkdownListFormatter()]
            : null,
        decoration: heading || body
            ? InputDecoration.collapsed(
                hintText: siteTranslate(context, heading ? '文章标题' : '从第一句话写起…'),
                hintStyle: TextStyle(
                  color: p.muted.withValues(alpha: heading ? .72 : 1),
                  fontWeight: heading ? FontWeight.w700 : FontWeight.w400,
                  fontSize: size,
                ),
              ).copyWith(
                counterText: '',
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                filled: false,
                contentPadding: EdgeInsets.zero,
              )
            : InputDecoration(
                labelText: siteTranslate(context, label),
                alignLabelWithHint: true,
              ),
      ),
    );
  }

  Widget _previewContent() => _previewPane ??= RepaintBoundary(
    key: const Key('article-editor-preview'),
    child: ValueListenableBuilder(
      valueListenable: _preview,
      builder: (ctx, value, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NativeRichText(
            content: value.content,
            format: value.format,
            site: value.site,
            onNavigate: go,
            trackReading: false,
            headers: value.cookie == null ? null : {'Cookie': value.cookie!},
          ),
          if (value.content.trim().isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 30),
              child: SiteText(
                '写下正文后，这里会显示实时预览。',
                textAlign: TextAlign.center,
                style: TextStyle(color: SitePalette.of(ctx).muted),
              ),
            ),
        ],
      ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final writable =
        widget.controller.account != null && !widget.controller.sessionExpired;
    final title = editor.id.isEmpty ? '文章编辑器' : '编辑文章';
    return PopScope(
      canPop: leaving || (!editor.dirty && !editor.submitting),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) go('/stage');
      },
      child:
          !writable ||
              editor.loading ||
              editor.categories.isEmpty && editor.error.isNotEmpty
          ? ContentPageShell(
              controller: widget.controller,
              title: title,
              onGo: go,
              onTheme: widget.onTheme,
              loading: editor.loading,
              error: editor.error,
              onRefresh: editor.initialize,
              child: !writable
                  ? SiteCard(
                      child: Column(
                        children: [
                          const SiteText('登录后可以创作和编辑自己的文章'),
                          FilledButton(
                            onPressed: () async {
                              await showSiteLogin(context, widget.controller);
                              if (mounted &&
                                  widget.controller.account != null &&
                                  !editor.dirty) {
                                await editor.initialize();
                              }
                            },
                            child: const SiteText('去登录'),
                          ),
                        ],
                      ),
                    )
                  : const SizedBox.shrink(),
            )
          : NativeSiteShell(
              controller: widget.controller,
              title: title,
              onGo: go,
              onTheme: widget.onTheme,
              fixedViewport: true,
              child: Focus(
                onKeyEvent: _shortcut,
                child: LayoutBuilder(
                  builder: (ctx, box) {
                    final p = SitePalette.of(ctx);
                    final warnings = [
                      if (editor.error.isNotEmpty) editor.error,
                      if (editor.draftFailed || editor.draftConflict)
                        editor.draftLabel,
                      if (editor.hasPreviousDraft) editor.notice,
                    ];
                    final compact = box.maxHeight < 260;
                    if (box.maxHeight < 95) return const SizedBox.shrink();
                    return Material(
                      color: p.low,
                      child: Column(
                        children: [
                          if (!compact) _deskHead(),
                          if (editor.submitting || _preparing)
                            const LinearProgressIndicator(minHeight: 2),
                          if (warnings.isNotEmpty && !compact)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                              ),
                              color: p.warning.withValues(alpha: .09),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: SiteText(
                                      warnings.join(' · '),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(color: p.warning),
                                    ),
                                  ),
                                  if (editor.hasPreviousDraft)
                                    TextButton(
                                      onPressed: editor.restorePreviousDraft,
                                      child: const SiteText('恢复本机草稿'),
                                    )
                                  else
                                    TextButton(
                                      onPressed: _export,
                                      child: const SiteText('导出草稿'),
                                    ),
                                ],
                              ),
                            ),
                          Expanded(
                            child: AbsorbPointer(
                              absorbing: editor.submitting || editor.published,
                              child: _panes(),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
    );
  }
}
