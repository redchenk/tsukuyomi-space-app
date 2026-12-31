import 'dart:async';

import 'package:flutter/services.dart';

import '../../core/site_localization.dart';
import '../../core/site_theme.dart';
import 'edition_widgets.dart';
import 'edition_exhibit.dart';
import 'edition_content.dart';
import 'edition_reader.dart';
import 'edition_rail.dart';
import 'edition_data.dart';
import 'site_icon.dart';

import 'package:flutter/material.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';

import '../../core/models.dart';
import '../room/room_controller.dart';
import '../room/room_style.dart';
import 'native_site_shell.dart';
import 'site_widgets.dart';

part 'wiki_index.dart';
part 'wiki_walk.dart';

class WikiPage extends StatefulWidget {
  const WikiPage({
    super.key,
    required this.controller,
    this.path = '/wiki',
    required this.onGo,
    this.onTheme,
  });
  final RoomController controller;
  final String path;
  final ValueChanged<String> onGo;
  final VoidCallback? onTheme;
  @override
  State<WikiPage> createState() => _WikiPageState();
}

class _WikiSpoiler extends StatefulWidget {
  const _WikiSpoiler({super.key, required this.child});
  final Widget child;
  @override
  State<_WikiSpoiler> createState() => _WikiSpoilerState();
}

class _WikiSpoilerState extends State<_WikiSpoiler> {
  bool _revealed = false;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () => setState(() => _revealed = !_revealed),
    borderRadius: BorderRadius.circular(4),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: _revealed
            ? Theme.of(context).colorScheme.surfaceContainerHighest
            : Colors.black87,
        borderRadius: BorderRadius.circular(4),
      ),
      child: _revealed
          ? widget.child
          : const SiteText(
              '点击显示剧透',
              style: TextStyle(color: Colors.white, fontSize: 12),
            ),
    ),
  );
}

class _WikiPageState extends State<WikiPage> {
  final _scroll = ScrollController();
  final _search = TextEditingController();
  final _anchors = <String, GlobalKey>{};
  String _characterGroup = 'all', _musicGroup = 'all', _variant = '';
  Map<String, dynamic> _localized = SiteArchive.wiki;
  String? _locale;
  final _song = TextEditingController();
  ReadingType _type = readerDefaults;
  bool _away = false;
  Map<String, dynamic> get data => _localized;
  Uri get _uri => Uri.parse(widget.path);
  void _change(VoidCallback f) => setState(f);
  void _onScroll() {
    final next = _scroll.hasClients && _scroll.offset > 400;
    if (next != _away) setState(() => _away = next);
  }

  Future<void> _loadSize() async {
    final value = await readerPreferences(widget.controller.storage);
    if (mounted && value != _type) setState(() => _type = value);
  }

  void _adjust(int step) {
    setState(
      () =>
          _type = (size: (_type.size + step).clamp(15, 23), serif: _type.serif),
    );
    unawaited(
      saveReaderPreferences(widget.controller.storage, _type).catchError((_) {
        if (mounted) {
          ScaffoldMessenger.maybeOf(context)
              ?.showSnackBar(const SnackBar(content: SiteText('阅读设置未保存')));
        }
      }),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final lang = SiteLocaleScope.maybeOf(context)?.language ?? 'zh';
    if (lang != _locale) {
      _locale = lang;
      _localized = _wikiLocale(context, lang);
    }
  }

  Map<String, dynamic>? _find(String kind, String slug) =>
      rowsOf(data['entries'])
          .where((i) => i['kind'] == kind && i['slug'] == slug)
          .firstOrNull;
  String get site => widget.controller.settings.siteUrl;
  Map<String, dynamic>? get entry {
    final parts = Uri.parse(widget.path).pathSegments;
    return parts.length == 3
        ? _find(parts[1] == 'characters' ? 'character' : 'term', parts[2])
        : null;
  }

  bool get isEntry => Uri.parse(widget.path).pathSegments.length > 1;
  GlobalKey _key(String id) => _anchors.putIfAbsent(id, GlobalKey.new);
  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    unawaited(_loadSize());
    WidgetsBinding.instance.addPostFrameCallback((_) => _initialAnchor());
  }

  @override
  void didUpdateWidget(covariant WikiPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _variant = '';
      _song.clear();
      _musicGroup = 'all';
      _characterGroup = 'all';
      _search.clear();
      _anchors.clear();
      if (_scroll.hasClients) _scroll.jumpTo(0);
      WidgetsBinding.instance.addPostFrameCallback((_) => _initialAnchor());
    }
  }

  @override
  void dispose() {
    _search.dispose();
    _song.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _initialAnchor() {
    final fragment = Uri.parse(widget.path).fragment;
    if (mounted && fragment.isNotEmpty) _jump(fragment);
  }

  Future<void> _jump(String id) async {
    final target = _anchors[id]?.currentContext;
    if (target == null) {
      if (!isEntry &&
          _chapter != 'full' &&
          RegExp(r'^[a-z][a-z0-9-]{0,96}$').hasMatch(id)) {
        final chapter = id.startsWith('ref-')
            ? 'references'
            : id.startsWith('song-')
            ? 'music'
            : id.startsWith('term-')
            ? 'world'
            : 'full';
        widget.onGo('/wiki?chapter=$chapter#$id');
      }
      return;
    }
    await Scrollable.ensureVisible(
      target,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 240),
      alignment: .04,
    );
  }

  Future<bool> _link(String value) async {
    final url = Uri.tryParse(value);
    if (url != null &&
        url.hasFragment &&
        (!url.hasScheme ||
            (['https', 'http'].contains(url.scheme) &&
                url.origin == endpointUri(site).origin)) &&
        (url.path == '/' || url.path == _uri.path || url.path.isEmpty)) {
      await _jump(url.fragment);
    } else if (value.startsWith('#')) {
      await _jump(Uri.decodeComponent(value.substring(1)));
    } else {
      widget.onGo(value);
    }
    return true;
  }

  Widget _html(String html) => HtmlWidget(
    html,
    buildAsync: false,
    baseUrl: endpointUri(site),
    textStyle: TextStyle(fontSize: _type.size.toDouble(), height: 1.85),
    onTapUrl: _link,
    customWidgetBuilder: (element) {
      if (element.localName == 'span' &&
          element.classes.contains('wiki-source-blackout')) {
        return _WikiSpoiler(
          key: ValueKey(element.innerHtml),
          child: _html(element.innerHtml),
        );
      }
      if (element.localName == 'img') {
        final value = element.attributes['src'] ?? '';
        if (SiteArchive.imageAsset(value) != null) {
          return nativeSiteImage(
            site,
            value,
            fit: BoxFit.contain,
            label: element.attributes['alt'] ?? '',
          );
        }
      }
      if (element.localName == 'details') {
        final summary = element.querySelector('summary');
        final title = summary?.text ?? '展开详细内容';
        final clone = element.clone(true)..querySelector('summary')?.remove();
        return ExpansionTile(
          title: Text(title),
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: _html(clone.innerHtml),
            ),
          ],
        );
      }
      return null;
    },
  );
  Widget _section(
    String id,
    String title,
    Widget content, {
    String subtitle = '',
  }) => isEntry
      ? Padding(
          key: _key(id),
          padding: const EdgeInsets.only(top: 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SiteText(
                title,
                style: TextStyle(
                  fontSize: _type.size + 5.0,
                  fontWeight: FontWeight.w700,
                  height: 1.45,
                ),
              ),
              if (subtitle.isNotEmpty) SiteText(subtitle),
              const SizedBox(height: 15),
              content,
            ],
          ),
        )
      : NativeSiteSection(
          key: _key(id),
          title: title,
          subtitle: subtitle,
          child: content,
        );
  Widget _prose(String id) => _html(textOf(mapOf(data['sectionProse']), id));
  List<List<dynamic>> _pairs(dynamic value) => value is List
      ? value.whereType<List>().map((item) => List<dynamic>.from(item)).toList()
      : [];
  Widget _facts(dynamic values, {bool html = false}) => LayoutBuilder(
    builder: (context, box) => Column(
      children: [
        for (final pair in _pairs(values))
          if (pair.length >= 2)
            Container(
              padding: EdgeInsets.symmetric(vertical: isEntry ? 13 : 8),
              decoration: isEntry
                  ? BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: SitePalette.of(context).line),
                      ),
                    )
                  : null,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: box.maxWidth < 320 ? 65 : 120,
                    child: Text(
                      '${pair[0]}',
                      style: TextStyle(color: RoomStyle(context).muted),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: html
                        ? _html('${pair[1]}')
                        : SelectableText(
                            '${pair[1]}',
                            style: const TextStyle(height: 1.6),
                          ),
                  ),
                ],
              ),
            ),
      ],
    ),
  );
  Widget _chips(
    List<Map<String, dynamic>> groups,
    String selected,
    ValueChanged<String> update,
  ) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final group in groups)
        ChoiceChip(
          label: Text(textOf(group, 'label')),
          selected: group['id'] == selected,
          onSelected: (_) => setState(() => update(textOf(group, 'id'))),
        ),
    ],
  );
  Widget _grid(List<Widget> children, {double minWidth = 330}) => LayoutBuilder(
    builder: (context, box) {
      final columns = (box.maxWidth / minWidth).floor().clamp(1, 3);
      final width = (box.maxWidth - 14 * (columns - 1)) / columns;
      return Wrap(
        spacing: 14,
        runSpacing: 14,
        children: [
          for (final child in children) SizedBox(width: width, child: child),
        ],
      );
    },
  );
  @override
  Widget build(BuildContext context) => NativeSiteShell(
    controller: widget.controller,
    title: '超辉夜姬！Wiki',
    onGo: widget.onGo,
    onTheme: widget.onTheme,
    scrollController: _scroll,
    maxWidth: isEntry ? 1342 : 1432,
    floatingActionButton: !_away
        ? null
        : FloatingActionButton.small(
            tooltip: '返回页面顶部',
            onPressed: () => _scroll.animateTo(
              0,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOut,
            ),
            child: const Icon(Icons.arrow_upward),
          ),
    child: isEntry
        ? _entry()
        : _chapter.isEmpty
        ? _index()
        : _chaptersPage(),
  );
  Widget _overviewBody({required bool showFacts}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_chapter == 'full')
        nativeSiteFeedback(
          context,
          '非官方网站。正文依据公开资料整理，完整结局默认折叠；角色中文名以本站通行译法为准，日文原名为准。资料核验至 ${data['verifiedAt']}。',
        ),
      if (_shows('overview'))
        _section(
          'overview',
          '本作介绍',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _prose('overview'),
              if (showFacts) _facts(data['infoRows']),
              const SizedBox(height: 16),
              for (final item in rowsOf(data['timeline']))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.timeline),
                  title: Text('${item['date']} · ${item['label']}'),
                  subtitle: Text(textOf(item, 'detail')),
                ),
            ],
          ),
        ),
      if (_shows('story'))
        _section(
          'story',
          '故事简介',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _prose('story'),
              ExpansionTile(
                title: const SiteText('展开完整剧情与结局剧透'),
                children: [
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: SiteText('严重剧透警告：以下内容揭示角色身份、离别、时间循环与最终结局。'),
                  ),
                  for (final item in _pairs(data['spoilerSteps']))
                    ListTile(
                      title: Text('${item[0]}'),
                      subtitle: Text(
                        '${item[1]}',
                        style: const TextStyle(height: 1.75),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      if (_shows('characters'))
        _section(
          'characters',
          '登场人物',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _chips(
                rowsOf(data['characterGroups']),
                _characterGroup,
                (v) => _characterGroup = v,
              ),
              const SizedBox(height: 16),
              _grid([
                for (final item in rowsOf(data['characters']).where(
                  (item) =>
                      _characterGroup == 'all' ||
                      (item['groups'] as List).contains(_characterGroup),
                ))
                  InkWell(
                    key: _key(textOf(item, 'id')),
                    onTap: () => widget.onGo(
                      '/wiki/characters/${textOf(item, 'id').replaceFirst('entry-', '')}',
                    ),
                    child: SiteCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _portrait(item),
                          const SizedBox(height: 12),
                          Text(
                            textOf(item, 'name'),
                            style: const TextStyle(fontSize: 22),
                          ),
                          Text(
                            '${item['original']} · CV ${item['cv']}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            textOf(item, 'description'),
                            style: const TextStyle(height: 1.8),
                          ),
                          Wrap(
                            children: [
                              for (final id in item['relatedTerms'] as List)
                                TextButton(
                                  onPressed: () => _termQuick('$id'),
                                  child: Text(
                                    textOf(
                                      _find('term', '$id') ?? {},
                                      'title',
                                      '$id',
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
              ]),
            ],
          ),
        ),
      if (_shows('world'))
        _section(
          'world',
          '世界观与术语',
          Column(
            children: [
              _prose('world'),
              _grid([
                for (final item in rowsOf(data['terms']))
                  SiteCard(
                    key: _key('term-${item['id']}'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          textOf(item, 'label'),
                          style: const TextStyle(fontSize: 22),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          textOf(item, 'summary'),
                          style: const TextStyle(height: 1.8),
                        ),
                        const SizedBox(height: 10),
                        Text((item['aliases'] as List).join(' · ')),
                        TextButton(
                          onPressed: () =>
                              widget.onGo('/wiki/terms/${item['id']}'),
                          child: const SiteText('查看独立词条'),
                        ),
                      ],
                    ),
                  ),
              ]),
            ],
          ),
        ),
      if (_shows('music'))
        _section(
          'music',
          '相关音乐',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _prose('music'),
              _searchBox(_song, music: true),
              const SizedBox(height: 12),
              _chips(
                rowsOf(data['musicGroups']),
                _musicGroup,
                (v) => _musicGroup = v,
              ),
              const SizedBox(height: 14),
              if (_songs.isEmpty) const SiteText('没有找到曲目'),
              for (final song in _songs)
                Padding(
                  key: _key(textOf(song, 'id')),
                  padding: const EdgeInsets.only(bottom: 16),
                  child: SiteCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${song['type']} · ${song['category']}',
                          style: TextStyle(
                            color: RoomStyle(context).muted,
                            fontSize: 11,
                          ),
                        ),
                        Text(
                          textOf(song, 'title'),
                          style: const TextStyle(fontSize: 21),
                        ),
                        _facts([
                          ['创作', song['creator']],
                          ['演唱', song['performer']],
                        ]),
                        Text(textOf(song, 'note')),
                      ],
                    ),
                  ),
                ),
              OutlinedButton(
                onPressed: () =>
                    widget.onGo('https://www.cho-kaguyahime.com/music/'),
                child: const SiteText('官方 Music 页面'),
              ),
            ],
          ),
        ),
      if (_shows('staff-cast'))
        _section(
          'staff-cast',
          '制作与配音',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SiteText('制作人员', style: TextStyle(fontSize: 20)),
              _facts(data['staff']),
              const SizedBox(height: 18),
              const SiteText('声优阵容', style: TextStyle(fontSize: 20)),
              _facts(data['cast']),
            ],
          ),
        ),
      if (_shows('release'))
        _section(
          'release',
          '上映、票房与衍生作品',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _prose('release'),
              for (final row in rowsOf(data['boxOfficeMilestones']))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: Text(textOf(row, 'day'))),
                      const SizedBox(width: 12),
                      Flexible(
                        child: Text(
                          textOf(row, 'gross'),
                          textAlign: TextAlign.right,
                        ),
                      ),
                    ],
                  ),
                ),
              _grid([
                for (final work in rowsOf(data['derivativeWorks']))
                  SiteCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        nativeSiteImage(
                          site,
                          textOf(work, 'image'),
                          height: 220,
                          width: double.infinity,
                          fit: BoxFit.contain,
                          label: textOf(work, 'imageAlt'),
                        ),
                        const SizedBox(height: 14),
                        Text(textOf(work, 'type')),
                        Text(
                          textOf(work, 'title'),
                          style: const TextStyle(fontSize: 20),
                        ),
                        Text(
                          textOf(work, 'detail'),
                          style: const TextStyle(height: 1.7),
                        ),
                        _facts([
                          ['制作', work['credits']],
                          ['出版', work['publisher']],
                          ['发行', work['release']],
                          ['ISBN', work['isbn']],
                        ]),
                      ],
                    ),
                  ),
              ]),
            ],
          ),
        ),
      if (_shows('references'))
        _section(
          'references',
          '资料与版权说明',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _prose('references'),
              for (final reference in rowsOf(data['references']))
                ListTile(
                  key: _key(textOf(reference, 'id')),
                  contentPadding: EdgeInsets.zero,
                  title: Text(textOf(reference, 'label')),
                  subtitle: Text(
                    '${reference['scope']}（核验：${data['verifiedAt']}）',
                  ),
                  trailing: const Icon(Icons.open_in_new),
                  onTap: () => widget.onGo(textOf(reference, 'url')),
                ),
            ],
          ),
        ),
      if (_chapter == 'full')
        NativeSiteSection(
          title: '相关词条索引',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final group in rowsOf(data['navigationGroups'])) ...[
                Text(textOf(group, 'title')),
                Wrap(
                  children: [
                    for (final link in rowsOf(group['links']))
                      TextButton(
                        onPressed: () => link['route'] == null
                            ? _jump(textOf(link, 'target'))
                            : widget.onGo(textOf(link, 'route')),
                        child: Text(textOf(link, 'label')),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
    ],
  );
  void _termQuick(String slug) {
    final term = _find('term', slug);
    if (term == null) return;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(textOf(term, 'title'), style: const TextStyle(fontSize: 26)),
              const SizedBox(height: 16),
              Text(
                textOf(term, 'summary'),
                style: const TextStyle(height: 1.8),
              ),
              const SizedBox(height: 14),
              Text((term['aliases'] as List).join(' · ')),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  widget.onGo(SiteArchive.entryPath(term));
                },
                child: const SiteText('打开独立词条'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _entryArt({
    required String art,
    required String title,
    required String slug,
    required bool character,
    required bool frame,
    required bool cutout,
    required bool wide,
  }) {
    final view = MediaQuery.sizeOf(context);
    final colors = switch (slug) {
      'iroha' || 'noi' => const [Color(0xff25203d), Color(0xff514873)],
      'kaguya' || 'roka' => const [Color(0xff381f38), Color(0xff8e4955)],
      'mami' || 'akira' => const [Color(0xff2e2333), Color(0xff93413b)],
      _ => null,
    };
    final p = SitePalette.of(context);
    final heroHeight = !wide
        ? (view.width * .76).clamp(
            235.0,
            (view.height * .37).clamp(235.0, 342.0),
          )
        : view.width <= 940
        ? (view.width * .39).clamp(280.0, 619.0)
        : (view.width * .51).clamp(
            310.0,
            (view.height - 284).clamp(310.0, 619.0),
          );
    final image = ClipRRect(
      borderRadius: BorderRadius.circular(wide ? 22 : 16),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (cutout) ...[
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: colors == null
                    ? const RadialGradient(
                        center: Alignment(0, .72),
                        radius: .88,
                        colors: [
                          Color(0xff1a5367),
                          Color(0xff172a49),
                          Color(0xff101c36),
                        ],
                        stops: [0, .56, 1],
                      )
                    : LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: colors,
                      ),
              ),
            ),
            const CustomPaint(painter: EditionHempPattern(Color(0x07ffffff))),
            LayoutBuilder(
              builder: (_, box) => Center(
                child: OverflowBox(
                  maxWidth: box.maxWidth * .8,
                  maxHeight: box.maxWidth * .8,
                  child: Container(
                    width: box.maxWidth * .8,
                    height: box.maxWidth * .8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: const Color(0x24ffffff)),
                      boxShadow: const [
                        BoxShadow(color: Color(0x06ffffff), spreadRadius: 12),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ] else
            ColoredBox(color: character ? Colors.white : p.soft),
          Padding(
            padding: !character || frame
                ? EdgeInsets.zero
                : !cutout
                ? const EdgeInsets.all(7)
                : !wide
                ? const EdgeInsets.all(4)
                : slug == 'yachiyo'
                ? const EdgeInsets.symmetric(vertical: 6)
                : const EdgeInsets.symmetric(vertical: 16, horizontal: 3),
            child: Transform.scale(
              scale:
                  cutout &&
                      const [
                        'rai',
                        'noi',
                        'roka',
                        'mami',
                        'akira',
                      ].contains(slug)
                  ? 1.13
                  : 1,
              child: Image.asset(
                art,
                key: const ValueKey('entry-art'),
                fit: BoxFit.contain,
                semanticLabel: title,
              ),
            ),
          ),
          Positioned(
            right: 10,
            bottom: 10,
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: const Color(0x6609152a),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white30),
              ),
              child: const Center(
                child: SiteIcon('maximize', color: Colors.white, size: 17),
              ),
            ),
          ),
        ],
      ),
    );
    if (frame || !character) {
      return AspectRatio(aspectRatio: frame ? 16 / 9 : 1.54, child: image);
    }
    return SizedBox(height: heroHeight.toDouble(), child: image);
  }

  Widget _entry() {
    final item = entry;
    if (item == null) {
      return NativeSiteSection(
        title: '词条未找到',
        child: FilledButton(
          onPressed: () => widget.onGo('/wiki'),
          child: const SiteText('返回 Wiki 总览'),
        ),
      );
    }
    final character = item['kind'] == 'character', slug = item['slug'];
    final scene = character
        ? 'assets/edition/portraits/still-$slug.webp'
        : null;
    final variants = [
      ...rowsOf(item['imageVariants']),
      if (scene != null)
        {
          'id': 'frame',
          'label': siteTranslate(context, '剧照'),
          'imageAlt': item['title'],
        },
      if ((scene != null || rowsOf(item['imageVariants']).isNotEmpty) &&
          item['guide'] != null)
        {
          ...mapOf(item['guide']),
          'id': 'guide',
          'label': siteTranslate(context, '设定图'),
          'imageAlt': item['title'],
        },
    ];
    final image =
        variants.where((v) => v['id'] == _variant).firstOrNull ??
        variants.where((v) => v['id'] == 'tsukuyomi').firstOrNull ??
        variants.firstOrNull ??
        item;
    final art = image['id'] == 'frame'
        ? scene
        : SiteArchive.imageAsset(textOf(image, 'image'));
    final credit = mapOf(image['imageSource']);
    final p = SitePalette.of(context);
    final source = mapOf(item['source']);
    final sections = rowsOf(source['sections'])
        .where((s) => s['id'] != 'source-notes')
        .toList();
    final links = [
      if (source.isEmpty) {'id': 'basic-profile', 'label': '基本资料'},
      if (source.isNotEmpty) {'id': 'source-profile', 'label': '基本资料（源条目）'},
      if (source.isNotEmpty)
        ...sections.map((s) => {'id': s['id'], 'label': s['title']})
      else
        ..._pairs(item['sections'])
            .asMap()
            .entries
            .map((s) => {'id': 'section-${s.key + 1}', 'label': s.value[0]}),
      if ((item['spoiler'] as List).isNotEmpty && source.isEmpty)
        {'id': 'spoiler', 'label': '剧透经历'},
      {'id': 'related', 'label': '关联词条'},
      {'id': 'sources', 'label': '资料来源'},
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _crumbs(textOf(item, 'title'), character: character),
        LayoutBuilder(
          builder: (context, box) {
            final viewport = MediaQuery.sizeOf(context);
            final wide = viewport.width >= 768 && box.maxWidth > 612;
            final frame = image['id'] == 'frame';
            final copy = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        "${item['kindLabel']}　/　${item['original']}",
                        style: TextStyle(
                          color: p.accent,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    _entryScale(),
                  ],
                ),
                const SizedBox(height: 8),
                SelectableText(
                  textOf(item, 'title'),
                  style: TextStyle(
                    fontSize: (viewport.width * .03).clamp(32, 44).toDouble(),
                    fontWeight: FontWeight.bold,
                    color: p.ink,
                    height: 1.26,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  children: [
                    if (item['cv'] != null)
                      Text(
                        "CV　${item['cv']}",
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: p.ink,
                        ),
                      ),
                    Text(
                      (item['tags'] as List).join(' ／ '),
                      style: TextStyle(color: p.muted),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                SelectableText(
                  textOf(item, 'summary', textOf(item, 'headline')),
                  style: TextStyle(
                    fontSize: _type.size.toDouble(),
                    color: p.ink,
                    height: 1.85,
                  ),
                ),
              ],
            );
            final title = textOf(image, 'imageAlt', textOf(item, 'title'));
            final visual = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (art != null)
                  Semantics(
                    button: true,
                    label: siteTranslate(
                      context,
                      '放大查看{0}',
                    ).replaceFirst('{0}', title),
                    child: InkWell(
                      onTap: () => showEditionExhibit(context, art, title),
                      child: _entryArt(
                        art: art,
                        title: title,
                        slug: '$slug',
                        character: character,
                        frame: frame,
                        wide: wide,
                        cutout: const [
                          'reality',
                          'tsukuyomi',
                        ].contains(image['id']),
                      ),
                    ),
                  ),
                if (variants.length > 1)
                  Padding(
                    padding: const EdgeInsets.only(top: 10, bottom: 5),
                    child: Center(
                      child: EditionTabs<String>(
                        value: textOf(image, 'id'),
                        labels: {
                          for (final v in variants)
                            textOf(v, 'id'): v['id'] == 'tsukuyomi'
                                ? '月读'
                                : textOf(v, 'label'),
                        },
                        keys: {
                          for (final v in variants)
                            textOf(v, 'id'): ValueKey('variant-${v['id']}'),
                        },
                        onChanged: (value) => setState(() => _variant = value),
                      ),
                    ),
                  ),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 4,
                  children: [
                    if (slug == 'yachiyo')
                      TextButton.icon(
                        style: TextButton.styleFrom(foregroundColor: p.ink),
                        onPressed: () => widget.onGo('/room'),
                        icon: const SiteIcon('message', size: 15),
                        label: const SiteText('进入八千代房间'),
                      ),
                    if (scene != null)
                      TextButton.icon(
                        style: TextButton.styleFrom(foregroundColor: p.ink),
                        onPressed: () => showEditionExhibit(
                          context,
                          scene,
                          textOf(item, 'title'),
                        ),
                        icon: const SiteIcon('image', size: 16),
                        label: const SiteText('查看主视觉'),
                      )
                    else
                      TextButton.icon(
                        style: TextButton.styleFrom(foregroundColor: p.ink),
                        onPressed: () =>
                            _visit(character ? 'characters' : 'world'),
                        icon: const SiteIcon('list', size: 16),
                        label: SiteText(character ? '登场人物' : '全部术语'),
                      ),
                  ],
                ),
                if (credit.isNotEmpty && source.isEmpty)
                  Text(
                    "图源　${credit['title'] ?? ''} ${credit['page'] ?? ''}",
                    style: TextStyle(fontSize: 12, color: p.muted),
                  ),
              ],
            );
            final article = Column(
              key: const Key('wiki-entry-article'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                copy,
                const SizedBox(height: 28),
                if (MediaQuery.sizeOf(context).width <= 860)
                  ExpansionTile(
                    key: ValueKey('contents:${widget.path}'),
                    title: const SiteText('本页目录'),
                    children: [
                      Builder(
                        builder: (ctx) => Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final link in links)
                              OutlinedButton(
                                onPressed: () {
                                  ExpansibleController.of(ctx).collapse();
                                  _jump('${link['id']}');
                                },
                                child: Text('${link['label']}'),
                              ),
                          ],
                        ),
                      ),
                    ],
                  )
                else
                  Container(
                    key: const Key('wiki-entry-index'),
                    decoration: BoxDecoration(
                      border: Border.symmetric(
                        horizontal: BorderSide(color: p.line),
                      ),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Wrap(
                      spacing: 20,
                      runSpacing: 4,
                      children: [
                        for (final link in links)
                          TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: p.ink,
                              padding: EdgeInsets.zero,
                              minimumSize: const Size(36, 42),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: () => _jump('${link['id']}'),
                            child: SiteText('${link['label']}'),
                          ),
                      ],
                    ),
                  ),
                if (source.isEmpty)
                  _section(
                    'basic-profile',
                    '基本资料',
                    _facts([
                      ['名称', item['title']],
                      ['原名／别名', (item['aliases'] as List).join('／')],
                      ..._pairs(item['facts']),
                    ]),
                  ),
                if (source.isNotEmpty) ...[
                  _section(
                    'source-profile',
                    '基本资料（源条目）',
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final row in rowsOf(source['profileRows']))
                          row['group'] == true
                              ? Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 12,
                                  ),
                                  child: Text(
                                    textOf(row, 'label'),
                                    style: const TextStyle(fontSize: 20),
                                  ),
                                )
                              : _facts([
                                  [row['label'], row['valueHtml']],
                                ], html: true),
                      ],
                    ),
                  ),
                  for (final section in sections)
                    _section(
                      textOf(section, 'id'),
                      textOf(section, 'title'),
                      _html(textOf(section, 'html')),
                    ),
                ] else ...[
                  for (final row in _pairs(item['sections']).asMap().entries)
                    _section(
                      'section-${row.key + 1}',
                      '${row.value[0]}',
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final paragraph in row.value[1] as List)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 14),
                              child: SelectableText(
                                '$paragraph',
                                style: TextStyle(
                                  fontSize: _type.size.toDouble(),
                                  height: 1.85,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  if ((item['spoiler'] as List).isNotEmpty)
                    _section(
                      'spoiler',
                      '剧透经历',
                      ExpansionTile(
                        title: const SiteText('展开身份与结局相关内容'),
                        children: [
                          for (final paragraph in item['spoiler'] as List)
                            Padding(
                              padding: const EdgeInsets.all(12),
                              child: Text(
                                '$paragraph',
                                style: const TextStyle(height: 1.85),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
                _section(
                  'related',
                  '关联词条',
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final related in rowsOf(item['related']))
                            OutlinedButton(
                              onPressed: () =>
                                  widget.onGo(SiteArchive.entryPath(related)),
                              child: Text(textOf(related, 'label')),
                            ),
                        ],
                      ),
                      for (final song in rowsOf(item['songs']))
                        ListTile(
                          title: Text(textOf(song, 'title')),
                          subtitle: Text(textOf(song, 'creator')),
                          onTap: () =>
                              widget.onGo('/wiki?chapter=music#${song['id']}'),
                        ),
                    ],
                  ),
                ),
                _section(
                  'sources',
                  '资料来源',
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (mapOf(item['moegirl'])['url'] != null)
                        OutlinedButton.icon(
                          onPressed: () => widget.onGo(
                            textOf(mapOf(item['moegirl']), 'url'),
                          ),
                          icon: const Icon(Icons.open_in_new),
                          label: const SiteText('跳转至萌娘百科'),
                        ),
                      for (final link in rowsOf(item['sourceLinks']))
                        ListTile(
                          title: Text(textOf(link, 'label')),
                          subtitle: Text(textOf(link, 'url')),
                          trailing: const Icon(Icons.open_in_new),
                          onTap: () => widget.onGo(textOf(link, 'url')),
                        ),
                      Text(
                        '资料核验至 ${item['verifiedAt']}。正文与图片来源沿用原站档案。',
                        style: TextStyle(
                          color: RoomStyle(context).muted,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
            if (!wide) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [visual, const SizedBox(height: 19), article],
              );
            }
            final gap = viewport.width <= 940
                ? 32.0
                : (viewport.width * .057).clamp(38, 90).toDouble();
            final pictureWidth =
                (box.maxWidth - gap) * (viewport.width <= 940 ? 34 : 39) / 96;
            if (viewport.height <= 650) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: pictureWidth, child: visual),
                  SizedBox(width: gap),
                  Expanded(child: article),
                ],
              );
            }
            return EditionRail(
              scroll: _scroll,
              breakpoint: 0,
              width: pictureWidth,
              gap: gap,
              contents: (compact) => compact
                  ? visual
                  : SingleChildScrollView(primary: false, child: visual),
              page: article,
            );
          },
        ),
      ],
    );
  }
}
