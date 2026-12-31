import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/site_localization.dart';
import '../../core/site_theme.dart';
import '../room/room_controller.dart';
import 'edition_actions.dart';
import 'search_copy.dart';
import 'site_icon.dart';
import 'site_widgets.dart' show textOf, rowsOf, mapOf;

typedef _Option = ({String path, String label, String icon, String section});
const _covers = {
  '/stage': 'star-study',
  '/gallery': 'gallery-yachiyo',
  '/wiki': 'wiki-study',
  '/plaza': 'plaza-gathering',
};

List<_Option> _destinations(
  String query, {
  required bool authenticated,
  required String language,
}) {
  final terms = query
      .toLowerCase()
      .trim()
      .split(RegExp(r'\s+'))
      .where((e) => e.isNotEmpty);
  final result = <_Option>[];
  for (final item in authenticated ? signedSearch : publicSearch) {
    final raw = switch (language) {
      'en' => item.labels.$2,
      'ja' => item.labels.$3,
      _ => item.labels.$1,
    };
    final title = raw.startsWith('@')
        ? siteMessage(language, raw.substring(1), fallback: item.name)
        : raw;
    final haystack = '$title ${item.path} ${searchAliases[item.name] ?? ''}'
        .toLowerCase();
    if (terms.every(haystack.contains)) {
      result.add((
        path: item.path,
        label: title,
        icon: item.icon,
        section: query.trim().isEmpty && _covers.containsKey(item.path)
            ? 'discover'
            : 'shortcuts',
      ));
    }
  }
  return result;
}

List<MapEntry<String, String>> searchSitePages(
  String query, {
  required bool authenticated,
  String language = 'zh',
}) => _destinations(
  query,
  authenticated: authenticated,
  language: language,
).map((v) => MapEntry(v.path, v.label)).toList();

class SiteControllerScope extends InheritedWidget {
  const SiteControllerScope({
    super.key,
    required this.controller,
    required super.child,
  });
  final RoomController controller;
  static RoomController? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SiteControllerScope>()?.controller;
  @override
  bool updateShouldNotify(SiteControllerScope oldWidget) =>
      oldWidget.controller != controller;
}

final _searchDialogs = Expando<Future<void>>('site-search');
Future<void> showSiteSearch(
  BuildContext context,
  RoomController controller,
  ValueChanged<String> onGo,
) {
  final navigator = Navigator.of(context, rootNavigator: true);
  final previous = _searchDialogs[navigator];
  if (previous != null) return previous;
  final next = showDialog<void>(
    context: context,
    builder: (_) => _SiteSearch(controller: controller, onGo: onGo),
  );
  _searchDialogs[navigator] = next;
  return next.whenComplete(() => _searchDialogs[navigator] = null);
}

class _SiteSearch extends StatefulWidget {
  const _SiteSearch({required this.controller, required this.onGo});
  final RoomController controller;
  final ValueChanged<String> onGo;
  @override
  State<_SiteSearch> createState() => _SiteSearchState();
}

class _SiteSearchState extends State<_SiteSearch> {
  final _input = TextEditingController();
  final inputKey = GlobalKey();
  final focus = FocusNode();
  final list = ScrollController();
  final anchors = <String, GlobalKey>{};
  Timer? _debounce;
  int _run = 0;
  bool loading = false, failed = false;
  List<Map<String, dynamic>> articles = [];
  late EditionSession owner;
  String language = 'zh', highlight = '';
  String get query => _input.text.trim();
  RoomController get c => widget.controller;
  String t(String key) => searchCopy[language]?[key] ?? searchCopy['zh']![key]!;
  bool get composing =>
      _input.value.composing.isValid && !_input.value.composing.isCollapsed;

  @override
  void initState() {
    super.initState();
    owner = EditionSession(c);
    c.addListener(_changedAccount);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = SiteLocaleScope.maybeOf(context)?.language ?? 'zh';
    if (next != language) {
      language = next;
      if (query.isNotEmpty) _reset();
    }
  }

  void _changedAccount() {
    if (!mounted || owner.current) return;
    setState(() {
      owner = EditionSession(c);
      _reset();
    });
  }

  void _reset() {
    ++_run;
    _debounce?.cancel();
    failed = false;
    loading = query.isNotEmpty;
    articles = [];
    highlight = '';
    anchors.clear();
    if (list.hasClients) list.jumpTo(0);
    if (loading) _debounce = Timer(const Duration(milliseconds: 300), _search);
  }

  Future<void> _search() async {
    final run = ++_run, session = owner, term = query;
    if (term.isEmpty || !session.current) return;
    setState(() {
      failed = false;
      loading = true;
    });
    try {
      final uri = Uri(
        path: '/api/live/${DateTime.now().microsecondsSinceEpoch}/articles',
        queryParameters: {'search': term, 'limit': '4'},
      );
      final data = await session.get('$uri');
      if (!mounted || run != _run || !session.current) return;
      final rows = rowsOf(
        data is List ? data : mapOf(data)['articles'] ?? mapOf(data)['items'],
      );
      final ids = <String>{};
      setState(
        () => articles = rows
            .where(
              (r) => textOf(r, 'id').isNotEmpty && ids.add(textOf(r, 'id')),
            )
            .take(4)
            .toList(),
      );
    } catch (_) {
      if (mounted && run == _run && session.current) {
        setState(() => failed = true);
      }
    } finally {
      if (mounted && run == _run && session.current) {
        setState(() => loading = false);
      }
    }
  }

  String get all => '/stage?q=${Uri.encodeQueryComponent(query)}';
  List<_Option> get options {
    final rows = _destinations(
      query,
      authenticated: c.account != null && !c.sessionExpired,
      language: language,
    );
    return [
      if (query.isEmpty)
        for (final path in _covers.keys)
          ...rows.where((row) => row.path == path),
      for (final row in rows)
        if (query.isNotEmpty || !_covers.containsKey(row.path)) row,
      for (final article in articles)
        (
          path: editionArticlePath(article),
          label: textOf(article, 'title'),
          icon: 'book',
          section: 'articles',
        ),
      if (articles.isNotEmpty)
        (path: all, label: t('allArticles'), icon: '', section: 'articles'),
    ];
  }

  void _go(String path) {
    if (!owner.current || !mounted) return;
    Navigator.pop(context);
    widget.onGo(path);
  }

  void _submit() {
    if (composing) return;
    final results = options;
    final active = results.where((row) => row.path == highlight).firstOrNull;
    if (results.isNotEmpty) {
      _go((active ?? results.first).path);
    } else if (query.isNotEmpty) {
      _go(all);
    }
  }

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    if (composing || event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      Navigator.pop(context);
      return KeyEventResult.handled;
    }
    if (!focus.hasFocus) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (event is KeyDownEvent) _submit();
      return KeyEventResult.handled;
    }
    if (key != LogicalKeyboardKey.arrowDown &&
        key != LogicalKeyboardKey.arrowUp) {
      return KeyEventResult.ignored;
    }
    final results = options;
    if (results.isEmpty) return KeyEventResult.ignored;
    final index = results.indexWhere((row) => row.path == highlight);
    final next = key == LogicalKeyboardKey.arrowDown
        ? index + 1
        : (index < 0 ? results.length - 1 : index - 1);
    final path = results[next % results.length].path;
    setState(() => highlight = path);
    final anchor = anchors[path]?.currentContext;
    if (anchor != null) {
      Scrollable.ensureVisible(anchor, alignment: .5);
    }
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    _run++;
    _debounce?.cancel();
    c.removeListener(_changedAccount);
    list.dispose();
    focus.dispose();
    _input.dispose();
    super.dispose();
  }

  Widget _row(_Option row, {bool compact = false}) {
    final p = SitePalette.of(context),
        cover = row.section == 'discover' ? _covers[row.path] : null;
    final selected = highlight == row.path;
    return Semantics(
      key: anchors.putIfAbsent(row.path, GlobalKey.new),
      selected: selected,
      button: true,
      child: Material(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: cover == null ? BorderSide.none : BorderSide(color: p.line),
        ),
        color: selected
            ? p.soft
            : cover != null
            ? p.surface
            : Colors.transparent,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('search-option-${row.path}'),
          onTap: () => _go(row.path),
          onHover: (hover) {
            if (hover && highlight != row.path) {
              setState(() => highlight = row.path);
            }
          },
          onFocusChange: (v) {
            if (v && highlight != row.path) {
              setState(() => highlight = row.path);
            }
          },
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  width: 3,
                  color: selected ? p.accent : Colors.transparent,
                ),
              ),
            ),
            padding: cover != null
                ? const EdgeInsets.fromLTRB(3, 4, 8, 4)
                : const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            child: Row(
              children: [
                if (cover != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.asset(
                      'assets/edition/search/$cover.webp',
                      width: 34,
                      height: 34,
                      fit: BoxFit.cover,
                    ),
                  )
                else if (row.icon.isNotEmpty)
                  SiteIcon(
                    row.icon,
                    size: row.section == 'articles' ? 20 : 17,
                    color: p.accent,
                  ),
                if (row.icon.isNotEmpty) const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    row.label,
                    style: TextStyle(
                      fontSize: 14.5,
                      height: 1.4,
                      color: row.path == all ? p.accent : p.ink,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (cover != null && !compact)
                  SiteIcon('arrowUpRight', size: 14, color: p.accent)
                else if (row.section == 'articles')
                  SiteIcon('arrowRight', size: 15, color: p.accent),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _heading(String key) {
    final p = SitePalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: LayoutBuilder(
        builder: (context, b) => Row(
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: b.maxWidth * .8),
              child: Text(
                t(key),
                style: TextStyle(
                  color: p.muted,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: .4,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(child: Divider(height: 1, color: p.line)),
          ],
        ),
      ),
    );
  }

  Widget _section(String key, List<_Option> values) {
    final featured = key == 'discover', p = SitePalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _heading(key),
          if (key == 'articles' && values.isEmpty) ...[
            if (loading) const LinearProgressIndicator(minHeight: 2),
            const SizedBox(height: 10),
            Semantics(
              liveRegion: true,
              child: Text(
                t(
                  loading
                      ? 'loading'
                      : failed
                      ? 'failed'
                      : 'empty',
                ),
                style: TextStyle(color: p.muted),
              ),
            ),
            if (failed)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () {
                    focus.requestFocus();
                    _search();
                  },
                  child: Text(t('retry')),
                ),
              ),
          ] else
            LayoutBuilder(
              builder: (context, b) {
                final compact = MediaQuery.sizeOf(context).width <= 680;
                final width =
                    b.maxWidth / MediaQuery.textScalerOf(context).scale(1);
                final cols = key == 'articles' || width < 245
                    ? 1
                    : compact || width < 530
                    ? 2
                    : featured
                    ? 4
                    : 3;
                final gap = featured ? 8.0 : 10.0;
                return Wrap(
                  spacing: gap,
                  runSpacing: featured ? 8 : 0,
                  children: [
                    for (final row in values)
                      SizedBox(
                        width: (b.maxWidth - (cols - 1) * gap) / cols,
                        child: _row(row, compact: compact),
                      ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = SitePalette.of(context), screen = MediaQuery.sizeOf(context);
    final mobile = screen.width <= 680;
    final inset = (screen.width * .02).clamp(16.0, 28.0);
    final items = options;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final help = switch (language) {
      'en' => '↑ ↓ Choose · Enter Open',
      'ja' => '↑ ↓ 選択 · Enter 開く',
      _ => '↑ ↓ 选择 · Enter 打开',
    };
    return Dialog(
      alignment: mobile ? Alignment.topCenter : Alignment.center,
      insetPadding: EdgeInsets.symmetric(
        horizontal: mobile ? 8 : 16,
        vertical: mobile ? 8 : 18,
      ),
      clipBehavior: Clip.antiAlias,
      backgroundColor: p.surface,
      child: Focus(
        onKeyEvent: _key,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 720,
            maxHeight: screen.height * (mobile ? .90 : .86),
          ),
          child: LayoutBuilder(
            builder: (context, b) {
              final scaled = MediaQuery.textScalerOf(context).scale(1);
              final tiny = b.maxHeight < 220 * scaled,
                  showHelp = b.maxHeight > 420 * scaled && keyboard == 0;
              final close = IconButton(
                tooltip: t('close'),
                onPressed: () => Navigator.pop(context),
                icon: const SiteIcon('x', size: 19),
              );
              final input = TextField(
                key: inputKey,
                focusNode: focus,
                controller: _input,
                autofocus: true,
                maxLength: 120,
                textInputAction: TextInputAction.search,
                autocorrect: false,
                onChanged: (_) => setState(_reset),
                onSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: p.soft,
                  counterText: '',
                  hintText: t('searchHint'),
                  prefixIcon: const Padding(
                    padding: EdgeInsets.all(13),
                    child: SiteIcon('search', size: 20),
                  ),
                  suffixIcon: IconButton(
                    tooltip: t('search'),
                    onPressed: _submit,
                    icon: const SiteIcon('arrowRight', size: 18),
                  ),
                ),
              );
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      inset,
                      tiny ? 6 : 12,
                      inset,
                      6,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: tiny
                                  ? input
                                  : Text(
                                      t('searchTitle'),
                                      style: TextStyle(
                                        fontSize: 21,
                                        fontWeight: FontWeight.w700,
                                        color: p.ink,
                                      ),
                                    ),
                            ),
                            if (!mobile && !tiny)
                              CustomPaint(
                                size: const Size.square(38),
                                painter: _ShelfMoon(p.accent),
                              ),
                            close,
                          ],
                        ),
                        if (!tiny) ...[const SizedBox(height: 8), input],
                      ],
                    ),
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      controller: list,
                      padding: EdgeInsets.fromLTRB(inset, 14, inset, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final key in [
                            'discover',
                            'shortcuts',
                            'articles',
                          ])
                            if (items.any((e) => e.section == key) ||
                                key == 'articles' && query.isNotEmpty)
                              _section(
                                key,
                                items.where((e) => e.section == key).toList(),
                              ),
                        ],
                      ),
                    ),
                  ),
                  if (showHelp) ...[
                    Divider(height: 1, color: p.line),
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: inset,
                        vertical: 10,
                      ),
                      child: DefaultTextStyle.merge(
                        style: TextStyle(color: p.muted, fontSize: 12),
                        child: Row(
                          children: [
                            if (!mobile) Expanded(child: Text(help)),
                            if (mobile) const Spacer(),
                            Text('Esc  ${t('close')}'),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// styles/jingyue/shelf.css uses a 5 px dot pattern and a circular cutout.
class _ShelfMoon extends CustomPainter {
  const _ShelfMoon(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final radius = size.shortestSide / 2;
    final mask = Offset(size.width * .69, size.height * .28);
    final center = size.center(Offset.zero);
    for (double y = 2.5; y < size.height; y += 5) {
      for (double x = 2.5; x < size.width; x += 5) {
        final point = Offset(x, y);
        if ((point - center).distance <= radius - 1 &&
            (point - mask).distance > radius * .78) {
          canvas.drawCircle(point, 1.45, paint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ShelfMoon oldDelegate) =>
      color != oldDelegate.color;
}
