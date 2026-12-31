part of 'wiki_page.dart';

/// Localise only the packaged editorial copy. Identifiers, HTML, attribution
/// links and third-party source articles must remain byte-for-byte stable.
Map<String, dynamic> _wikiLocale(BuildContext context, String language) {
  final wiki = SiteArchive.wiki;
  if (language == 'zh') return wiki;
  const passthrough = {
    'id',
    'slug',
    'kind',
    'target',
    'route',
    'url',
    'image',
    'file',
    'sourceArticle',
    'original',
    'keywords',
    'relatedCharacters',
    'relatedTerms',
    'groups',
    'category',
    'imageTarget',
    'source',
    'english',
    'sectionProse',
    'englishProse',
  };
  final english = mapOf(wiki['english']);
  dynamic translate(dynamic value, [String key = '']) {
    if (passthrough.contains(key)) return value;
    if (value is String) {
      if (language == 'en') {
        final translated =
            english[value.trim().replaceAll(RegExp(r'\s+'), ' ')];
        if (translated is String) return translated;
      }
      return siteTranslate(context, value);
    }
    if (value is List) return [for (final item in value) translate(item)];
    if (value is Map) {
      return {
        for (final entry in value.entries)
          '${entry.key}': translate(entry.value, '${entry.key}'),
      };
    }
    return value;
  }

  return {
    ...mapOf(translate(wiki)),
    if (language == 'en') 'sectionProse': wiki['englishProse'],
  };
}

bool _wikiMatch(Iterable<dynamic> fields, String query) {
  final space = RegExp(r'\s+');
  final value = fields.join(' ').toLowerCase().replaceAll(space, '');
  return query.toLowerCase().trim().split(space).every(value.contains);
}

extension _WikiDirectory on _WikiPageState {
  List<Map<String, dynamic>> get _chapters => [
    ...rowsOf(data['tocEntries']),
    {'id': 'walk', 'index': '09', 'label': siteTranslate(context, '世界漫游')},
  ];
  String get _chapter {
    final id = _uri.queryParameters['chapter'];
    if (_chapters.any((c) => c['id'] == id)) return id!;
    return id == 'full' ||
            _uri.fragment.isNotEmpty && _uri.fragment != 'wiki-article'
        ? 'full'
        : '';
  }

  bool _shows(String id) => _chapter == 'full' || _chapter == id;
  void _visit(String id) => widget.onGo('/wiki?chapter=$id');
  List<Map<String, dynamic>> get _songs => rowsOf(data['music'])
      .where(
        (s) =>
            (_musicGroup == 'all' || s['category'] == _musicGroup) &&
            _wikiMatch(s.values, _song.text),
      )
      .toList();
  List<Map<String, dynamic>> get _people => rowsOf(data['characters'])
      .where(
        (item) =>
            _characterGroup == 'all' ||
            (item['groups'] as List).contains(_characterGroup),
      )
      .toList();
  List<Map<String, dynamic>> get _results {
    final raw = SiteArchive.wiki;
    final originals = rowsOf(raw['quickEntries']);
    final songs = rowsOf(raw['music']);
    final list = [
      for (final (i, e) in rowsOf(data['quickEntries']).indexed)
        {
          ...e,
          'keywords': [
            ...e['keywords'],
            ...originals[i]['keywords'],
            originals[i]['label'],
          ],
        },
      for (final (i, s) in rowsOf(data['music']).indexed)
        {
          'id': s['id'],
          'label': s['title'],
          'meta': "${s['type']} · ${s['performer']}",
          'keywords': [...s.values, ...songs[i].values],
          'icon': 'music',
          'route': '/wiki?chapter=music#${s['id']}',
        },
      for (final c in _chapters)
        {
          ...c,
          'meta': "${siteTranslate(context, '百科目录')} · ${c['index']}",
          'keywords': [c['id'], if (c['id'] == 'staff-cast') data['staff']],
          'icon': 'list',
          'route': '/wiki?chapter=${c['id']}',
        },
      for (final place in _stops)
        {
          'id': place['slug'],
          'label': place['name'],
          'meta': siteTranslate(context, '世界漫游'),
          'keywords': [place['description']],
          'route': '/wiki?chapter=walk&stop=${place['slug']}',
          'icon': 'compass',
        },
    ];
    return list
        .where(
          (e) => _wikiMatch([
            e['label'],
            e['meta'],
            ...(e['keywords'] as List),
          ], _search.text),
        )
        .toList();
  }

  Widget _searchBox(TextEditingController input, {bool music = false}) {
    final label = siteTranslate(context, music ? '搜索曲目' : '词条速查');
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            _change(input.clear),
      },
      child: Semantics(
        label: label,
        child: TextField(
          key: Key(music ? 'wiki-music-search' : 'wiki-search'),
          controller: input,
          autocorrect: false,
          onChanged: (_) => _change(() {}),
          textInputAction: TextInputAction.search,
          onSubmitted: (_) {
            if (!music && input.text.trim().isNotEmpty && _results.isNotEmpty) {
              widget.onGo(textOf(_results.first, 'route'));
            }
          },
          decoration: InputDecoration(
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              vertical: 11,
              horizontal: 10,
            ),
            prefixIconColor: SitePalette.of(context).muted,
            prefixIconConstraints: const BoxConstraints(minWidth: 44),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(32),
              borderSide: BorderSide(color: SitePalette.of(context).line),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(32),
              borderSide: BorderSide(
                color: SitePalette.of(context).accent,
                width: 2,
              ),
            ),
            hintText: siteTranslate(
              context,
              music ? '歌名、作者或演唱角色' : '搜角色、声优、术语或歌曲',
            ),
            prefixIcon: const Padding(
              padding: EdgeInsets.all(14),
              child: SiteIcon('search', size: 18),
            ),
            suffixIcon: input.text.isEmpty
                ? null
                : IconButton(
                    tooltip: siteTranslate(context, '清空输入'),
                    onPressed: () => _change(input.clear),
                    icon: const SiteIcon('x', size: 16),
                  ),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(32)),
          ),
        ),
      ),
    );
  }

  Widget _index() {
    final p = SitePalette.of(context);
    final narrow = MediaQuery.sizeOf(context).width < 768;
    final active = _search.text.trim().isNotEmpty;
    final result = active ? _results : <Map<String, dynamic>>[];
    final groups = EditionTabs<String>(
      value: _characterGroup,
      labels: {
        for (final g in rowsOf(data['characterGroups']))
          textOf(g, 'id'): textOf(g, 'label'),
      },
      onChanged: (v) => _change(() => _characterGroup = v),
    );
    Widget row(String title, {int? count, Widget? actions}) {
      final heading = Wrap(
        spacing: 9,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SiteText(
            title,
            style: TextStyle(
              fontSize: narrow ? 20 : 25,
              fontWeight: FontWeight.w700,
              color: p.ink,
            ),
          ),
          if (count != null)
            Text(
              count.toString().padLeft(2, '0'),
              style: TextStyle(
                fontSize: 13,
                color: p.muted,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
        ],
      );
      return Padding(
        padding: EdgeInsets.only(
          top: narrow ? 29 : 46,
          bottom: narrow ? 15 : 22,
        ),
        child: Wrap(
          spacing: 14,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [heading, ?actions],
        ),
      );
    }

    Widget go(String id, String label) => TextButton.icon(
      onPressed: () => _visit(id),
      iconAlignment: IconAlignment.end,
      icon: const SiteIcon('arrowRight', size: 16),
      label: SiteText(label),
    );
    return Column(
      key: _key('wiki-article'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EditionHeading(
          '月读百科',
          'ARCHIVE',
          stackBelow: 760,
          rule: false,
          actions: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 388),
            child: Padding(
              padding: EdgeInsets.only(top: narrow ? 10 : 0),
              child: _searchBox(_search),
            ),
          ),
        ),
        if (!narrow) const SizedBox(height: 8),
        if (active) ...[
          row(
            siteTranslate(
              context,
              '找到 {0} 项',
            ).replaceAll('{0}', '${result.length}'),
            actions: TextButton(
              onPressed: () => _change(_search.clear),
              child: const SiteText('返回目录'),
            ),
          ),
          if (result.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Column(
                children: [
                  SiteText(
                    '未找到匹配词条',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 20),
                  ),
                  SizedBox(height: 8),
                  SiteText('试试「彩 P」「早见沙织」或「八千代杯」。'),
                ],
              ),
            ),
          EditionGrid(
            columns: narrow ? 1 : 2,
            children: [for (final r in result) _item(r)],
          ),
        ] else ...[
          _guide(),
          row('登场人物', count: _people.length, actions: groups),
          EditionGrid(
            children: [
              for (final item in _people)
                InkWell(
                  key: ValueKey(item['id']),
                  onTap: () => widget.onGo('/wiki/characters/${_slug(item)}'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _portrait(item),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              textOf(item, 'name'),
                              style: TextStyle(
                                fontSize: narrow ? 16 : 18,
                                fontWeight: FontWeight.w700,
                                color: p.ink,
                              ),
                            ),
                          ),
                          SiteIcon('arrowUpRight', size: 16, color: p.muted),
                        ],
                      ),
                      Text(
                        "CV　${item['cv']}",
                        style: TextStyle(
                          fontSize: 12,
                          color: p.muted,
                          height: 1.6,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          row(
            '世界观与术语',
            count: rowsOf(data['terms']).length,
            actions: go('world', '词条列表'),
          ),
          EditionGrid(
            columns: narrow ? 1 : 2,
            children: [
              for (final term in rowsOf(data['terms']))
                _item({
                  'id': "quick-${term['id']}",
                  'label': term['label'],
                  'meta': (term['aliases'] as List).join(' / '),
                  'route': "/wiki/terms/${term['id']}",
                }, peek: true),
            ],
          ),
          row('世界漫游', actions: go('walk', '从第一站出发')),
          _strip(),
          const SizedBox(height: 30),
          Center(
            child: OutlinedButton.icon(
              onPressed: () => _visit('full'),
              icon: const SiteIcon('book', size: 17),
              label: const SiteText('完整百科'),
            ),
          ),
        ],
      ],
    );
  }

  String _slug(Map item) => textOf(item, 'id').replaceFirst('entry-', '');
  Widget _portrait(Map item) {
    final slug = _slug(item);
    final person = editionCast.where((s) => s.slug == slug).firstOrNull;
    return AspectRatio(
      aspectRatio: MediaQuery.sizeOf(context).width < 768 ? 1.48 : 1.69,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: person != null
            ? _WikiArtwork(
                'assets/edition/portraits/still-$slug.webp',
                alignment: Alignment(person.face, 0),
                label: textOf(item, 'name'),
                margin: 480,
              )
            : nativeSiteImage(site, textOf(item, 'image')),
      ),
    );
  }

  Widget _item(Map r, {bool peek = false}) {
    final id = textOf(r, 'id'), p = SitePalette.of(context);
    final slug = id.replaceFirst(RegExp('^(entry|quick)-'), '');
    final term = id.startsWith('quick-') ? _find('term', slug) : null;
    final image = term == null
        ? null
        : SiteArchive.imageAsset(textOf(term, 'image'));
    final source = id.startsWith('entry-')
        ? 'assets/edition/portraits/still-$slug.webp'
        : image ??
              (r['icon'] == 'compass'
                  ? 'assets/edition/walk/$slug.webp'
                  : null);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: p.line)),
      ),
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        leading: SizedBox.square(
          dimension: 46,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(11),
            child: source == null
                ? ColoredBox(
                    color: p.soft,
                    child: Center(
                      child: SiteIcon(
                        textOf(r, 'icon', 'book'),
                        color: p.accent,
                      ),
                    ),
                  )
                : _WikiArtwork(source),
          ),
        ),
        title: Text(
          textOf(r, 'label'),
          style: TextStyle(fontWeight: FontWeight.w600, color: p.ink),
        ),
        subtitle: Text(
          textOf(r, 'meta'),
          style: TextStyle(fontSize: 13, height: 1.55, color: p.muted),
        ),
        onTap: () => widget.onGo(textOf(r, 'route')),
        trailing: peek
            ? IconButton(
                tooltip: siteTranslate(
                  context,
                  '快速查看{0}',
                ).replaceFirst('{0}', textOf(r, 'label')),
                onPressed: () => _termQuick(slug),
                icon: const SiteIcon('eye', size: 17),
              )
            : const SiteIcon('arrowUpRight', size: 15),
      ),
    );
  }

  Widget _guide() {
    final p = SitePalette.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final narrow = width < 768;
    const colors = [Color(0xe60d1225), Color(0xa4121738), Colors.transparent];
    final scene = Container(
      alignment: Alignment.centerLeft,
      constraints: BoxConstraints(minHeight: narrow ? 200 : 284),

      decoration: const BoxDecoration(
        image: DecorationImage(
          image: AssetImage('assets/images/wiki_wiki-hero-original.webp'),
          alignment: Alignment(.3, 0),
          fit: BoxFit.cover,
        ),
        color: Color(0xff14152b),
      ),
      child: Container(
        width: double.infinity,
        constraints: BoxConstraints(minHeight: narrow ? 200 : 284),
        alignment: Alignment.centerLeft,
        decoration: const BoxDecoration(
          gradient: LinearGradient(colors: colors, stops: [0, .35, .85]),
        ),
        padding: narrow
            ? const EdgeInsets.symmetric(vertical: 20, horizontal: 21)
            : EdgeInsets.all((width * .031).clamp(26, 48)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '超かぐや姫！',
              style: TextStyle(
                height: 1.65,
                color: Color(0xff9de7e4),
                letterSpacing: 1.6,
                fontWeight: FontWeight.w600,
              ),
            ),
            SizedBox(height: narrow ? 6 : 10),
            SiteText(
              '从东京到月读',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: narrow ? 24 : (width * .025).clamp(29, 40),
                color: Colors.white,
                letterSpacing: 1.3,
                height: 1.37,
              ),
            ),
            SizedBox(height: narrow ? 8 : 12),
            for (final line in ['彩叶拾起辉夜的那一晚，', '一个古老的故事有了新的开头。'])
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: narrow ? 155 : double.infinity,
                ),
                child: SiteText(
                  line,
                  style: TextStyle(
                    fontSize: narrow ? 13 : 15,
                    height: narrow ? 1.75 : 1.85,
                    color: const Color(0xfff3f4ff),
                  ),
                ),
              ),
            SizedBox(height: narrow ? 6 : 22),
            TextButton.icon(
              onPressed: () => _visit('story'),
              icon: const SiteIcon('arrowRight', size: 17),
              iconAlignment: IconAlignment.end,
              style: TextButton.styleFrom(
                foregroundColor: Colors.white,
                padding: EdgeInsets.zero,
                minimumSize: Size(44, narrow ? 36 : 40),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              label: const SiteText('读故事简介'),
            ),
          ],
        ),
      ),
    );
    final links = LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final n = box.maxWidth / scale < 170
            ? 1
            : box.maxWidth / scale < 290
            ? 2
            : 3;
        final chapters = _chapters;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (int i = 0; i < chapters.length; i += n)
              Row(
                children: [
                  for (int j = 0; j < n; j++)
                    Expanded(
                      child: i + j >= chapters.length
                          ? const SizedBox()
                          : InkWell(
                              onTap: () =>
                                  _visit(textOf(chapters[i + j], 'id')),
                              child: Container(
                                constraints: BoxConstraints(
                                  minHeight: narrow ? 52 : 80,
                                ),
                                decoration: BoxDecoration(
                                  border: i + n >= chapters.length
                                      ? null
                                      : Border(
                                          bottom: BorderSide(color: p.line),
                                        ),
                                ),
                                padding: EdgeInsets.symmetric(
                                  horizontal: narrow ? 3 : 8,
                                  vertical: 10,
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      textOf(chapters[i + j], 'index'),
                                      style: TextStyle(
                                        fontSize: narrow ? 10 : 12,
                                        color: switch (i + j) {
                                          0 => p.coral,
                                          4 => p.accent,
                                          _ => p.muted,
                                        },
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    SizedBox(width: narrow ? 4 : 10),
                                    Flexible(
                                      child: SiteText(
                                        textOf(chapters[i + j], 'label'),
                                        style: TextStyle(
                                          fontSize: narrow ? 13 : 15,
                                          color: p.ink,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    if (!narrow && box.maxWidth > 510) ...[
                                      const SizedBox(width: 6),
                                      SiteIcon(
                                        'chevronRight',
                                        size: 14,
                                        color: p.muted,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                    ),
                ],
              ),
          ],
        );
      },
    );
    final toc = Padding(
      padding: narrow
          ? const EdgeInsets.symmetric(vertical: 5, horizontal: 8)
          : const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: links,
    );
    return Material(
      color: p.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: p.line),
      ),
      child: LayoutBuilder(
        builder: (_, box) =>
            box.maxWidth < 965 ||
                MediaQuery.textScalerOf(context).scale(14) > 20
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [scene, toc],
              )
            : Row(
                children: [
                  Expanded(flex: 53, child: scene),
                  Expanded(flex: 50, child: toc),
                ],
              ),
      ),
    );
  }

  Widget _entryScale() {
    final p = SitePalette.of(context);
    return Material(
      shape: const StadiumBorder(),
      color: p.soft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: siteTranslate(context, '缩小字号'),
            onPressed: _type.size > 15 ? () => _adjust(-2) : null,
            icon: const SiteIcon('minus', size: 15),
          ),
          Semantics(
            liveRegion: true,
            child: Text(
              '${_type.size}',
              style: TextStyle(fontSize: 14, color: p.ink),
            ),
          ),
          IconButton(
            tooltip: siteTranslate(context, '增大字号'),
            onPressed: _type.size < 23 ? () => _adjust(2) : null,
            icon: const SiteIcon('plus', size: 15),
          ),
        ],
      ),
    );
  }

  Widget _crumbs(String label, {bool? character}) {
    final p = SitePalette.of(context);
    final size = MediaQuery.sizeOf(context);
    final showParent =
        character != null &&
        size.width > 360 &&
        MediaQuery.textScalerOf(context).scale(14) < 19;
    final crumb = TextStyle(
      color: p.ink,
      fontSize: 14,
      fontWeight: FontWeight.w500,
    );
    const edge = EdgeInsets.symmetric(horizontal: 3);
    final arrow = SiteIcon('chevronRight', size: 13, color: p.muted);
    return Padding(
      padding: EdgeInsets.only(
        bottom: size.width <= 880 ? (character == null ? 10 : 5) : 32,
      ),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                Flexible(
                  flex: 7,
                  child: InkWell(
                    onTap: () => widget.onGo('/wiki'),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SiteIcon('arrowLeft', size: 16, color: p.ink),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              siteTranslate(context, '月读百科'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: crumb,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (showParent) ...[
                  Padding(padding: edge, child: arrow),
                  Flexible(
                    flex: 5,
                    child: InkWell(
                      key: const Key('entry-chapter-link'),
                      onTap: () => _visit(character ? 'characters' : 'world'),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: Align(
                          widthFactor: 1,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            siteTranslate(
                              context,
                              character ? '登场人物' : '世界观与术语',
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: crumb,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
                Padding(padding: edge, child: arrow),
                Flexible(
                  flex: showParent ? 6 : 15,
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: crumb.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: siteTranslate(context, '复制链接'),
            onPressed: () async {
              final url = endpointUri(site).resolve(widget.path).toString();
              try {
                await Clipboard.setData(ClipboardData(text: url));
                if (mounted) {
                  ScaffoldMessenger.maybeOf(
                    context,
                  )?.showSnackBar(const SnackBar(content: SiteText('链接已复制')));
                }
              } catch (_) {
                if (mounted) {
                  showDialog<void>(
                    context: context,
                    builder: (_) => AlertDialog(
                      title: const SiteText('复制链接'),
                      content: SelectableText(url),
                    ),
                  );
                }
              }
            },
            icon: const SiteIcon('link', size: 17),
          ),
          IconButton(
            tooltip: siteTranslate(context, '新标签打开'),
            onPressed: () => openSiteLink(site, widget.path),
            icon: const SiteIcon('external', size: 17),
          ),
        ],
      ),
    );
  }

  Widget _chaptersPage() {
    final current = _chapter;
    final list = _chapters;
    final i = list.indexWhere((c) => c['id'] == current);
    final complete = current == 'full';
    final p = SitePalette.of(context);
    final next = list[(i + 1) % list.length];
    final contents = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final item in list)
          if (!complete || item['id'] != 'walk')
            ListTile(
              selected: item['id'] == current,
              selectedTileColor: p.selected,
              dense: true,
              leading: Text(textOf(item, 'index')),
              title: Text(textOf(item, 'label')),
              onTap: () => complete
                  ? _jump(textOf(item, 'id'))
                  : _visit(textOf(item, 'id')),
            ),
        if (!complete)
          TextButton.icon(
            onPressed: () => _visit('full'),
            icon: const SiteIcon('book', size: 16),
            label: const SiteText('完整百科'),
          ),
      ],
    );
    final page = current == 'walk' ? _walk() : _overviewBody(showFacts: true);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _crumbs(
          complete ? siteTranslate(context, '完整百科') : textOf(list[i], 'label'),
        ),
        LayoutBuilder(
          builder: (_, box) =>
              box.maxWidth > 970 &&
                  MediaQuery.textScalerOf(context).scale(14) < 21
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 206,
                      child: SiteCard(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: contents,
                      ),
                    ),
                    const SizedBox(width: 32),
                    Expanded(child: page),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Material(
                      type: MaterialType.transparency,
                      child: ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        minTileHeight: 46,
                        shape: Border(bottom: BorderSide(color: p.line)),
                        collapsedShape: Border(
                          bottom: BorderSide(color: p.line),
                        ),
                        title: Row(
                          children: [
                            const SiteIcon('list', size: 18),
                            const SizedBox(width: 8),
                            const Flexible(child: SiteText('页面目录')),
                            const Spacer(),
                            if (i >= 0)
                              Flexible(
                                child: Text(
                                  textOf(list[i], 'label'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: p.muted,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        children: [contents],
                      ),
                    ),
                    const SizedBox(height: 24),
                    page,
                  ],
                ),
        ),
        if (!complete)
          Padding(
            padding: const EdgeInsets.only(top: 24),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              children: [
                TextButton.icon(
                  onPressed: () => widget.onGo('/wiki'),
                  icon: const SiteIcon('arrowLeft', size: 16),
                  label: const SiteText('返回目录'),
                ),
                TextButton.icon(
                  onPressed: () => _visit(textOf(next, 'id')),
                  iconAlignment: IconAlignment.end,
                  icon: const SiteIcon('arrowRight', size: 16),
                  label: Text("${next['index']}　${next['label']}"),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
