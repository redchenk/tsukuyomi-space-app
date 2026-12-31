import '../../core/site_localization.dart';

import 'package:flutter/material.dart';

import '../../core/site_client.dart';
import '../../core/models.dart';
import '../../core/site_repository.dart';
import '../room/room_controller.dart';

import 'package:flutter/services.dart';

import '../../core/site_theme.dart';
import 'account_frame.dart';
import 'edition_content.dart';
import 'edition_actions.dart';
import 'edition_journal.dart';
import 'edition_widgets.dart';
import 'login_dialog.dart';
import 'native_site_shell.dart';
import 'native_gallery_details.dart';
import 'site_widgets.dart';
import 'site_icon.dart';

class UserProfilePage extends StatefulWidget {
  const UserProfilePage({
    super.key,
    required this.controller,
    required this.path,
    required this.onGo,
    this.onTheme,
  });
  final RoomController controller;
  final String path;
  final ValueChanged<String> onGo;
  final VoidCallback? onTheme;
  @override
  State<UserProfilePage> createState() => _UserProfilePageState();
}

class _UserProfilePageState extends State<UserProfilePage> {
  late final SiteRepository _repo;
  Map<String, dynamic> _profile = {}, _level = {};
  String _scope = '', _error = '', _notice = '';
  String? _category;
  bool _manualCopy = false, _copied = false;
  bool _loading = true, _following = false;
  int _generation = 0;
  String _query = '';
  bool _popular = false;
  final _search = TextEditingController();
  RoomController get c => widget.controller;
  String get username =>
      Uri.parse(widget.path).pathSegments.elementAtOrNull(1)?.trim() ?? '';
  Map<String, dynamic> get user => mapOf(_profile['user']);
  Map<String, dynamic> get stats => mapOf(_profile['stats']);
  Map<String, dynamic> get viewer => mapOf(_profile['viewer']);
  List<Map<String, dynamic>> get articles => rowsOf(_profile['articles']);
  bool get isSelf =>
      !c.sessionExpired &&
      (viewer['isSelf'] == true || c.account?.id == user['id']?.toString());
  @override
  void initState() {
    super.initState();
    _repo = SiteRepository(
      api: c.site as SiteDataService,
      storage: c.storage,
      site: () => c.settings.siteUrl,
      accountId: () => c.sessionExpired ? null : c.account?.id,
    );
    _scope = _repo.scope;
    c.addListener(_accountChanged);
    _load();
  }

  @override
  void didUpdateWidget(covariant UserProfilePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _generation++;
      _profile = {};
      _query = '';
      _search.clear();
      _popular = false;
      _level = {};
      _category = null;
      _copied = _manualCopy = false;
      _following = false;
      _load();
    }
  }

  void _accountChanged() {
    if (_scope != _repo.scope) {
      _scope = _repo.scope;
      _generation++;
      _profile = {};
      _query = '';
      _search.clear();
      _popular = false;
      _category = null;
      _copied = _manualCopy = false;
      _level = {};
      _following = false;
      _load();
    }
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    final ticket = ++_generation, name = username;
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      if (name.isEmpty) throw StateError('用户不存在');
      final result = await _repo.read(
        '/api/user/public/${Uri.encodeComponent(name)}',
      );
      if (!mounted || ticket != _generation) return;
      setState(() {
        _profile = mapOf(result.data);
        _notice = result.notice;
        _loading = false;
      });
      final id = textOf(user, 'id');
      if (RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(id)) {
        try {
          final levels = await _repo.read(
            '/api/growth/public?ids=${Uri.encodeQueryComponent(id)}',
          );
          if (mounted && ticket == _generation) {
            setState(
              () => _level =
                  rowsOf(levels.data)
                      .where((item) => item['userId'] == id)
                      .firstOrNull ??
                  {},
            );
          }
        } catch (_) {
          /* Public profile remains usable if the level service fails. */
        }
      }
    } catch (e) {
      if (mounted && ticket == _generation) {
        setState(() {
          _error = '$e';
          _profile = {};
        });
      }
    } finally {
      if (mounted && ticket == _generation) setState(() => _loading = false);
    }
  }

  Future<void> _toggleFollow() async {
    if (_following || isSelf || user['id'] == null) return;
    if (c.account == null || c.sessionExpired) {
      await showSiteLogin(context, c);
      return;
    }
    final owner = _repo.scope, target = textOf(user, 'id'), name = username;
    setState(() {
      _following = true;
      _error = '';
    });
    try {
      final result = await _repo.write(
        viewer['isFollowing'] == true ? 'DELETE' : 'POST',
        '/api/user/follow/${Uri.encodeComponent(target)}',
      );
      if (!mounted ||
          owner != _repo.scope ||
          username != name ||
          textOf(user, 'id') != target) {
        return;
      }
      final response = mapOf(result['data']);
      setState(() {
        _profile['viewer'] = {
          ...viewer,
          'isFollowing': response['isFollowing'] == true,
        };
        _profile['stats'] = {
          ...stats,
          if (response['followers'] != null) 'followers': response['followers'],
          if (response['following'] != null) 'following': response['following'],
        };
      });
    } catch (e) {
      if (mounted && owner == _repo.scope && username == name) {
        setState(() => _error = '$e');
      }
    } finally {
      if (mounted && owner == _repo.scope && username == name) {
        setState(() => _following = false);
      }
    }
  }

  @override
  void dispose() {
    _generation++;
    c.removeListener(_accountChanged);
    _search.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> get _visibleArticles {
    final query = _query.trim().toLowerCase();
    final visible = articles
        .where(
          (item) =>
              (_category == null || _tag(item) == _category) &&
              [
                item['title'],
                item['excerpt'],
              ].any((field) => '${field ?? ''}'.toLowerCase().contains(query)),
        )
        .toList();
    int views(Map item) => int.tryParse('${item['view_count']}') ?? 0;
    visible.sort((a, b) {
      final order = _popular ? views(b).compareTo(views(a)) : 0;
      return order != 0 ? order : _date(b).compareTo(_date(a));
    });
    return visible;
  }

  String _articlePath(Map item) =>
      '/articles/${Uri.encodeComponent(textOf(item, 'id'))}${textOf(item, 'slug').isEmpty ? '' : '/${Uri.encodeComponent(textOf(item, 'slug'))}'}';

  String _tag(Map item) => textOf(item, 'category').trim();
  String _label(String key) =>
      key.isEmpty ? siteTranslate(context, '未分类') : key;
  String _date(Map item) =>
      '${item['published_at'] ?? item['publish_date'] ?? item['created_at'] ?? ''}';
  String get _url =>
      endpointUri(c.settings.siteUrl)
          .resolve('/users/${Uri.encodeComponent(username)}')
          .toString();
  Future<void> _copy() async {
    final run = _generation;
    try {
      await Clipboard.setData(ClipboardData(text: _url));
      if (mounted && run == _generation) {
        setState(() {
          _copied = true;
          _manualCopy = false;
        });
      }
    } catch (_) {
      if (mounted && run == _generation) {
        setState(() {
          _copied = false;
          _manualCopy = true;
        });
      }
    }
  }

  void _reset() {
    _search.clear();
    setState(() {
      _query = '';
      _popular = false;
      _category = null;
    });
  }

  SitePalette get p => SitePalette.of(context);
  TextStyle get _muted => TextStyle(fontSize: 13, color: p.muted, height: 1.55);
  int get _total => editionInt(stats['articles'], articles.length);
  bool get _limited => _total > articles.length;
  List<MapEntry<String, int>> get _counts {
    final map = <String, int>{};
    for (final a in articles) {
      final key = _tag(a);
      map[key] = (map[key] ?? 0) + 1;
    }
    return map.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  }

  Widget _metrics() => LayoutBuilder(
    builder: (context, box) {
      final narrow =
          box.maxWidth < 660 * MediaQuery.textScalerOf(context).scale(1);
      return Container(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: p.line)),
        ),
        padding: EdgeInsets.symmetric(
          horizontal: narrow ? 4 : 24,
          vertical: 14,
        ),
        child: Wrap(
          alignment: WrapAlignment.start,
          runSpacing: 10,
          children: [
            for (final item in [
              ('公开文章', _total),
              ('累计阅读', stats['totalViews']),
              ('关注者', stats['followers']),
              ('正在关注', stats['following']),
            ])
              Container(
                width: narrow ? (box.maxWidth - 9) / 4 : null,
                decoration: item.$1 == '公开文章'
                    ? null
                    : BoxDecoration(
                        border: Border(left: BorderSide(color: p.line)),
                      ),
                padding: EdgeInsets.symmetric(horizontal: narrow ? 3 : 18),
                child: Flex(
                  direction: narrow ? Axis.vertical : Axis.horizontal,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      accountCount(editionInt(item.$2)),
                      style: const TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 19,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(width: narrow ? 0 : 8, height: narrow ? 2 : 0),
                    SiteText(
                      item.$1,
                      textAlign: TextAlign.center,
                      style: _muted.copyWith(fontSize: narrow ? 12 : 13),
                    ),
                  ],
                ),
              ),
          ],
        ),
      );
    },
  );
  Widget _hero() {
    final name = userDisplayName(user, fallback: username);
    final joinedAt = dateText(user['created_at']);
    final joined = joinedAt.isEmpty
        ? ''
        : siteTr(context, 'nativeProfileJoinedAt', params: {'date': joinedAt});
    final controls = <Widget>[
      if (isSelf)
        FilledButton.icon(
          onPressed: () => widget.onGo('/user-center'),
          icon: const Icon(Icons.edit_outlined, size: 17),
          label: const SiteText('编辑个人资料'),
        )
      else
        FilledButton.icon(
          key: const Key('profile-follow'),
          onPressed: _following ? null : _toggleFollow,
          icon: Icon(
            viewer['isFollowing'] == true
                ? Icons.person_remove_outlined
                : Icons.person_add_outlined,
            size: 17,
          ),
          label: SiteText(
            _following
                ? '正在更新关注状态'
                : viewer['isFollowing'] == true
                ? '取消关注'
                : '关注作者',
          ),
        ),
      IconButton.outlined(
        key: const Key('profile-copy'),
        onPressed: _copy,
        tooltip: siteTranslate(context, '复制主页链接'),
        icon: SiteIcon(_copied ? 'check' : 'copy', size: 19),
      ),
    ];
    final actions = MediaQuery.sizeOf(context).width < 768
        ? Row(
            children: [
              Expanded(child: controls.first),
              const SizedBox(width: 10),
              controls.last,
            ],
          )
        : Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: controls,
          );
    return SiteCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AccountCover(
            builder: (context, box, mobile, top) {
              final compact =
                  box.maxWidth <
                  755 * MediaQuery.textScalerOf(context).scale(1);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: p.surface,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(3),
                          child: SiteAvatar(
                            value: textOf(user, 'avatar'),
                            name: name,
                            site: c.settings.siteUrl,
                            size: mobile ? 60 : 88,
                            fallbackColor: p.selected,
                            initialColor: p.ink,
                          ),
                        ),
                      ),
                      SizedBox(width: mobile ? 12 : 20),
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(top: top),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 10,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    name,
                                    style: TextStyle(
                                      height: 1.25,
                                      fontSize: mobile ? 21 : 26,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  if (_level.isNotEmpty)
                                    NativeUserLevelBadge(
                                      level: editionInt(_level['level'], 1),
                                      compact: true,
                                      showTitle: true,
                                    ),
                                  if ([
                                    'admin',
                                    'super_admin',
                                  ].contains(user['role']))
                                    EditionTopic(
                                      siteTranslate(context, '管理员'),
                                      gold: true,
                                    ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '@${textOf(user, "username", username)}${joined.isEmpty ? '' : ' · $joined'}',
                                style: _muted,
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (!compact) ...[
                        const SizedBox(width: 16),
                        Padding(
                          padding: EdgeInsets.only(top: top),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 308),
                            child: actions,
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (compact) ...[const SizedBox(height: 14), actions],
                  if (textOf(user, 'bio').isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(
                      textOf(user, 'bio'),
                      style: TextStyle(
                        color: p.muted,
                        height: 1.7,
                        fontSize: 15,
                      ),
                    ),
                  ],
                  if (_copied)
                    const Padding(
                      padding: EdgeInsets.only(top: 10),
                      child: SiteText('主页链接已复制'),
                    ),
                  if (_manualCopy) ...[
                    const SizedBox(height: 10),
                    const SiteText('请复制主页链接'),
                    SelectableText(_url),
                  ],
                ],
              );
            },
          ),
          _metrics(),
        ],
      ),
    );
  }

  Widget _story(Map<String, dynamic> row, bool lead) {
    final tag = _label(_tag(row));
    final date = _date(row);
    final time = editionReadingTime(context, row);
    final cover = textOf(row, 'cover_image');
    return LayoutBuilder(
      builder: (context, box) {
        final compact =
            box.maxWidth < 520 * MediaQuery.textScalerOf(context).scale(1);
        final vertical = lead && compact || box.maxWidth < 240;
        final artWidth = vertical
            ? box.maxWidth - 30
            : (box.maxWidth * (lead ? .38 : .23)).clamp(80, 360).toDouble();
        final placeholder = ColoredBox(
          color: p.selected,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.menu_book_outlined,
                  size: lead ? 32 : 22,
                  color: p.accent,
                ),
                Text(
                  tag,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: p.accent),
                ),
              ],
            ),
          ),
        );
        final art = ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            width: artWidth,
            height: (artWidth / 1.65).clamp(75.0, vertical ? 180.0 : 232.0),
            child: cover.isEmpty
                ? placeholder
                : nativeSiteImage(
                    c.settings.siteUrl,
                    cover,
                    fallback: placeholder,
                  ),
          ),
        );
        final copy = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 4,
              children: [
                if (lead)
                  SiteText(
                    _limited ? '本页最新' : '最新创作',
                    style: _muted.copyWith(
                      color: p.accent,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                Text(tag, style: _muted),
                if (date.isNotEmpty) Text(dateText(date), style: _muted),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              textOf(row, 'title'),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: lead ? 22 : 17,
                height: 1.4,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (textOf(row, 'excerpt').isNotEmpty && (!compact || lead)) ...[
              const SizedBox(height: 6),
              Text(
                textOf(row, 'excerpt'),
                maxLines: lead ? 3 : 2,
                overflow: TextOverflow.ellipsis,
                style: _muted.copyWith(fontSize: 14),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              children: [
                Text(
                  '${editionInt(row["view_count"])} ${siteTranslate(context, "次阅读")}',
                  style: _muted,
                ),
                if (time.isNotEmpty) Text(time, style: _muted),
              ],
            ),
          ],
        );
        return InkWell(
          key: ValueKey('profile-article-${row["id"]}'),
          onTap: () => widget.onGo(_articlePath(row)),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: vertical
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [art, const SizedBox(height: 16), copy],
                  )
                : Row(
                    children: [
                      art,
                      const SizedBox(width: 14),
                      Expanded(child: copy),
                    ],
                  ),
          ),
        );
      },
    );
  }

  Widget _archive(List<MapEntry<String, int>> counts) {
    final dates =
        articles.map(_date).where((value) => value.isNotEmpty).toList()..sort();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SiteCard(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SiteText(
                _limited ? '本页主题分布' : '主题分布',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              for (final entry in counts)
                TextButton(
                  onPressed: () => setState(
                    () => _category = _category == entry.key ? null : entry.key,
                  ),
                  style: TextButton.styleFrom(
                    backgroundColor: _category == entry.key ? p.selected : null,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _label(entry.key),
                          style: TextStyle(color: p.ink),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: LinearProgressIndicator(
                          value: entry.value / counts.first.value,
                          color: p.accent,
                          backgroundColor: p.soft,
                          minHeight: 5,
                          borderRadius: BorderRadius.circular(5),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text('${entry.value}'),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SiteCard(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SiteText(
                '创作档案',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
              for (final entry in [
                ('本页最近发布', dates.isEmpty ? '—' : dateText(dates.last)),
                (
                  '篇均阅读',
                  '${(editionInt(stats["totalViews"]) / (_total > 0 ? _total : 1)).round()}',
                ),
              ]) ...[
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    SiteText(entry.$1, style: _muted),
                    Text(entry.$2),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _works() {
    final counts = _counts;
    final visible = _visibleArticles;
    final compact = MediaQuery.sizeOf(context).width < 740;
    final search = SizedBox(
      width: compact ? double.infinity : 270,
      child: TextField(
        controller: _search,
        key: const Key('profile-search'),
        onChanged: (value) => setState(() => _query = value),
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.search, size: 19),
          hintText: siteTranslate(context, '搜索标题或摘要'),
          isDense: true,
          suffixIcon: _query.isEmpty
              ? null
              : IconButton(
                  onPressed: () {
                    _search.clear();
                    setState(() => _query = '');
                  },
                  icon: const Icon(Icons.close, size: 18),
                ),
        ),
      ),
    );
    final lead =
        !_popular &&
        _category == null &&
        _query.trim().isEmpty &&
        visible.isNotEmpty;
    final main = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Wrap(
              spacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const SiteText(
                  '公开文章',
                  style: TextStyle(fontSize: 23, fontWeight: FontWeight.w600),
                ),
                Text('${visible.length} / $_total', style: _muted),
              ],
            ),
            if (articles.isNotEmpty)
              if (!compact) search,
          ],
        ),
        if (_limited)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: SiteText('筛选、排序和主题分布仅涵盖本页展示的文章。', style: _muted),
          ),
        if (articles.isNotEmpty) ...[
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, box) {
              final filters = EditionTabs<String?>(
                labels: {
                  null: siteTranslate(context, '全部'),
                  for (final e in counts) e.key: '${_label(e.key)} ${e.value}',
                },
                translate: false,
                value: _category,
                onChanged: (value) => setState(() => _category = value),
              );
              final order = EditionTabs<bool>(
                labels: const {false: '最新', true: '热门'},
                keys: const {true: Key('profile-popular')},
                value: _popular,
                onChanged: (v) => setState(() => _popular = v),
              );
              if (box.maxWidth <
                  630 * MediaQuery.textScalerOf(context).scale(1)) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    filters,
                    const SizedBox(height: 10),
                    if (compact &&
                        box.maxWidth >=
                            300 * MediaQuery.textScalerOf(context).scale(1))
                      Row(
                        children: [
                          Expanded(child: search),
                          const SizedBox(width: 8),
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: box.maxWidth * .42,
                            ),
                            child: order,
                          ),
                        ],
                      )
                    else ...[
                      if (compact) ...[search, const SizedBox(height: 10)],
                      order,
                    ],
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: filters),
                  const SizedBox(width: 12),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: box.maxWidth * .35),
                    child: order,
                  ),
                ],
              );
            },
          ),
        ],
        const SizedBox(height: 16),
        if (visible.isEmpty)
          SiteCard(
            child: Column(
              children: [
                SiteText(articles.isEmpty ? '暂无公开文章' : '没有匹配的文章'),
                if (articles.isNotEmpty)
                  TextButton(onPressed: _reset, child: const SiteText('清除筛选')),
              ],
            ),
          ),
        if (lead) ...[
          SiteCard(
            padding: EdgeInsets.zero,
            child: _story(visible.first, true),
          ),
          const SizedBox(height: 14),
        ],
        if (visible.length > (lead ? 1 : 0))
          SiteCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final item in visible.skip(lead ? 1 : 0)) ...[
                  _story(item, false),
                  if (item != visible.last) Divider(height: 1, color: p.line),
                ],
              ],
            ),
          ),
      ],
    );
    return articles.isEmpty
        ? main
        : EditionColumns(main: main, sidebar: _archive(counts), below: true);
  }

  @override
  Widget build(BuildContext context) => NativeSiteShell(
    controller: c,
    title: '${userDisplayName(user, fallback: username)} 的公开主页',
    onGo: widget.onGo,
    onTheme: widget.onTheme,
    onRefresh: _load,
    maxWidth: 1248,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: [
            TextButton.icon(
              onPressed: () => widget.onGo(isSelf ? '/user-center' : '/stage'),
              icon: const Icon(Icons.arrow_back, size: 17),
              label: SiteText(isSelf ? '账号中心' : '回到主舞台'),
            ),
            TextButton.icon(
              onPressed: () => widget.onGo('/notifications'),
              icon: const Icon(Icons.notifications_none, size: 17),
              label: const SiteText('消息通知'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_notice.isNotEmpty)
          nativeSiteFeedback(context, _notice, retry: _load),
        if (_error.isNotEmpty)
          nativeSiteFeedback(context, _error, error: true, retry: _load),
        if (_loading && _profile.isEmpty)
          const Center(child: CircularProgressIndicator()),
        if (_profile.isNotEmpty) ...[
          _hero(),
          const SizedBox(height: 24),
          _works(),
        ],
      ],
    ),
  );
}
