import '../../core/site_localization.dart';

import 'dart:async';

import '../../core/site_repository.dart';
import '../../core/site_theme.dart';
import 'edition_actions.dart';
import 'edition_content.dart';
import 'edition_widgets.dart';
import 'edition_discovery_bar.dart';
import 'edition_topics.dart';
import 'gallery_artwork.dart';
import 'gallery_discussion.dart';
import 'site_icon.dart';

import 'package:file_selector/file_selector.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/models.dart';
import '../room/room_controller.dart';
import 'content_page_shell.dart';
import 'login_dialog.dart';
import 'native_asset_service.dart';
import 'native_gallery_details.dart';
import 'gallery_copy.dart';
import 'native_media_view.dart';
import 'site_widgets.dart';

class GalleryPage extends StatelessWidget {
  const GalleryPage({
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
  Widget build(BuildContext context) => AssetLibraryPage(
    controller: controller,
    path: path,
    gallery: true,
    onGo: onGo,
    onTheme: onTheme,
  );
}

class AttachmentsPage extends StatelessWidget {
  const AttachmentsPage({
    super.key,
    required this.controller,
    required this.path,
    required this.onGo,
    this.onTheme,
    this.onSelect,
    this.imageOnly = false,
  });
  final RoomController controller;
  final String path;
  final ValueChanged<String> onGo;
  final VoidCallback? onTheme;
  final ValueChanged<Map<String, dynamic>>? onSelect;
  final bool imageOnly;
  @override
  Widget build(BuildContext context) => AssetLibraryPage(
    controller: controller,
    path: path,
    gallery: false,
    onGo: onGo,
    onTheme: onTheme,
    onSelect: onSelect,
    imageOnly: imageOnly,
  );
}

class AssetLibraryPage extends StatefulWidget {
  const AssetLibraryPage({
    super.key,
    required this.controller,
    required this.path,
    required this.gallery,
    required this.onGo,
    this.onTheme,
    this.onSelect,
    this.imageOnly = false,
    this.service,
    this.pickFile,
  });
  final RoomController controller;
  final String path;
  final bool gallery, imageOnly;
  final ValueChanged<String> onGo;
  final VoidCallback? onTheme;
  final ValueChanged<Map<String, dynamic>>? onSelect;
  final NativeAssetService? service;
  final Future<XFile?> Function()? pickFile;
  @override
  State<AssetLibraryPage> createState() => _AssetLibraryPageState();
}

class _AssetLibraryPageState extends State<AssetLibraryPage>
    with WidgetsBindingObserver {
  late final NativeAssetService service;
  late final NativePublicUserLevels userLevels;
  final search = TextEditingController();
  List<Map<String, dynamic>> assets = [], pending = [];
  bool loading = true, uploading = false, admin = false, randomLoading = false;
  String category = '', sort = 'latest';
  bool lastAuthenticated = false;
  int galleryColumns = 4;
  late EditionActions feed;
  final drafts = <String, PhotoDraft>{};
  final follow = PublishedTopics();
  final listingBusy = <String>{};
  String listing = 'all', activeTag = '', appliedSearch = '';
  bool saved = false, entryHandled = false, picking = false;
  int topicsRevision = 0;
  Route<dynamic>? workRoute;
  static const legacyFilters = {
    'wallpaper': '壁纸',
    'screenshot': '截图',
    'character': '角色',
  };
  Map<String, String> get query => Uri.parse(widget.path).queryParameters;

  void _navigate(String path) {
    if (!mounted) return;
    if (viewerRoute?.isCurrent == true) {
      Navigator.of(context, rootNavigator: true).pop();
    }
    widget.onGo(path);
  }

  void _params() {
    if (!widget.gallery) {
      scope = Uri.parse(widget.path).queryParameters['scope'] == 'all'
          ? 'all'
          : 'mine';
      return;
    }
    final q = query;
    saved = !manage && q['scope'] == 'saved';
    listing = manage && ['hidden', 'listed'].contains(q['listing'])
        ? q['listing']!
        : 'all';
    category = {...galleryTypes, ...legacyFilters}.containsKey(q['category'])
        ? q['category']!
        : '';
    sort = q['sort'] == 'oldest' ? 'oldest' : 'latest';
    activeTag = q['tag'] ?? '';
    search.text = activeTag.isNotEmpty ? activeTag : q['search'] ?? '';
    page = editionInt(q['page'], 1).clamp(1, 999999);
    entryHandled = false;
  }

  void _clearGallery() {
    follow.clear();
    feed.dispose();
    for (final draft in drafts.values) {
      draft.dispose();
    }
    drafts.clear();
    listingBusy.clear();
  }

  @override
  void didUpdateWidget(AssetLibraryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _params();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) load();
      });
    }
  }

  Route<void>? viewerRoute;
  String error = '',
      notice = '',
      type = 'all',
      scope = 'mine',
      owner = '',
      phase = '';
  double? progress;
  int targetPage = 1;
  int page = 1, pages = 1, total = 0, requestId = 0, randomRequest = 0;
  AssetUploadCancellation? upload;
  RoomController get c => widget.controller;
  bool get manage =>
      widget.gallery && Uri.parse(widget.path).path.endsWith('/manage');
  bool get private => !widget.gallery || manage || saved;
  bool get authed => c.account != null && !c.sessionExpired;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    service = widget.service ?? NativeAssetService(c);
    userLevels = NativePublicUserLevels(c);
    owner = service.scope;
    lastAuthenticated = authed;
    feed = EditionActions(c, _navigate);
    _params();
    type = widget.imageOnly ? 'image' : 'all';
    c.addListener(accountChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) load();
    });
  }

  void accountChanged() {
    if (!mounted) return;
    if (owner != service.scope ||
        lastAuthenticated != authed ||
        !feed.session.current) {
      _overDropZone = false;
      owner = service.scope;
      lastAuthenticated = authed;
      _clearGallery();
      feed = EditionActions(c, _navigate);
      if (workRoute?.isActive == true) {
        Navigator.of(context, rootNavigator: true).removeRoute(workRoute!);
      }
      picking = false;
      requestId++;
      randomRequest++;
      if (viewerRoute?.isActive == true) {
        Navigator.of(context, rootNavigator: true).removeRoute(viewerRoute!);
      }
      upload?.cancel();
      uploading = false;
      upload = null;
      assets = [];
      randomLoading = false;
      pending = [];
      admin = false;
      pendingTicket++;
      removing.clear();
      cancelling.clear();
      scope = 'mine';
      search.clear();
      appliedSearch = '';
      activeTag = '';
      type = widget.imageOnly ? 'image' : 'all';
      notice = '';
      page = 1;
      load();
    }
    setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        mounted &&
        ModalRoute.of(context)?.isCurrent == true) {
      _reload();
    }
  }

  @override
  void dispose() {
    requestId++;
    randomRequest++;
    upload?.cancel();
    c.removeListener(accountChanged);
    WidgetsBinding.instance.removeObserver(this);
    _clearGallery();
    search.dispose();
    super.dispose();
  }

  Future<void> _reload() =>
      load(requestedPage: targetPage, queryText: appliedSearch);

  Future<void> load({int? requestedPage, String? queryText}) async {
    final ticket = ++requestId, current = service.scope;
    // Retrying, paginating and deleting must not implicitly submit the next
    // search while the user is still editing the field.
    final term =
        queryText ?? (activeTag.isNotEmpty ? activeTag : search.text.trim());
    final target = requestedPage ?? page;
    setState(() {
      loading = true;
      targetPage = target;
      appliedSearch = term;
      if (!widget.gallery) pages = 1;
      error = '';
    });
    if (private && !authed) {
      setState(() => loading = false);
      return;
    }
    final limit = widget.gallery
        ? 12
        : MediaQuery.sizeOf(context).width <= 760
        ? 18
        : 36;
    try {
      admin = authed && c.account?.isAdministrator == true;
      if (authed && (manage || !widget.gallery)) {
        final canModerate = await service.moderator();
        if (!mounted || current != service.scope || ticket != requestId) return;
        admin = canModerate;
        if (!admin) scope = 'mine';
      }
      final params = <String, String>{
        'page': '$target',
        'limit': '$limit',
        'search': term,
        if (activeTag.isNotEmpty) 'tag': activeTag,
        if (!widget.gallery) 'type': type,
        if (widget.gallery) 'category': category,
        if (widget.gallery) 'sort': sort,
        if (manage) 'scope': admin && query['scope'] != 'mine' ? 'all' : 'mine',
        if (manage) 'listing': listing,
        if (saved) 'scope': 'saved',
        if (!widget.gallery && admin && scope == 'all') 'scope': 'all',
      };
      final path =
          '${widget.gallery ? '/api/assets/gallery' : '/api/assets'}?${Uri(queryParameters: params).query}';
      final doc = private
          ? SiteDocument(await EditionSession(c).request('GET', path))
          : await service.repository.read(path);
      if (!mounted || current != service.scope || ticket != requestId) return;
      final data = mapOf(doc.data),
          pagination = mapOf(mapOf(doc.data)['pagination']);
      setState(() {
        assets = rowsOf(data['assets']);
        page = (pagination['page'] as num? ?? 1).toInt();
        pages = (pagination['totalPages'] as num? ?? 1).toInt().clamp(
          1,
          999999,
        );
        total = (pagination['total'] as num? ?? assets.length).toInt();
        notice = doc.notice;
      });
      if (widget.gallery) {
        unawaited(hydrateLevels(assets, ticket: ticket));
        if (!entryHandled) unawaited(_openEntry(ticket));
      }
      if (!widget.gallery) {
        await loadPending();
      }
    } catch (e) {
      if (mounted && current == service.scope && ticket == requestId) {
        setState(() {
          error = '$e';
          if (!widget.gallery) assets = [];
        });
      }
    } finally {
      if (mounted && current == service.scope && ticket == requestId) {
        setState(() => loading = false);
      }
    }
  }

  Future<void> browseRandom() async {
    if (randomLoading) return;
    final current = service.scope, ticket = ++randomRequest;
    setState(() => randomLoading = true);
    try {
      final doc = await service.request(
        'GET',
        '/api/assets/gallery/public?limit=1&random=1',
      );
      if (!mounted || current != service.scope || ticket != randomRequest) {
        return;
      }
      if (doc['success'] != true) {
        throw ApiFailure('${doc['message'] ?? '无法读取随机图片'}');
      }
      final asset = rowsOf(mapOf(doc['data'])['assets']).firstOrNull;
      if (asset == null) {
        setState(
          () => notice = galleryCopy(
            context,
            '图库暂时还没有图片',
            'No images in the gallery yet',
            'ギャラリーにはまだ画像がありません',
          ),
        );
      } else {
        unawaited(hydrateLevels([asset]));
        unawaited(preview(asset));
      }
    } catch (e) {
      if (mounted && current == service.scope && ticket == randomRequest) {
        setState(() => error = '$e');
      }
    } finally {
      if (mounted && current == service.scope && ticket == randomRequest) {
        setState(() => randomLoading = false);
      }
    }
  }

  Future<void> hydrateLevels(
    List<Map<String, dynamic>> rows, {
    int? ticket,
  }) async {
    final current = service.scope;
    try {
      await userLevels.hydrate(rows.map((asset) => asset['owner_id']));
      if (mounted &&
          current == service.scope &&
          (ticket == null || ticket == requestId)) {
        setState(() {});
      }
    } catch (_) {
      // An unavailable public badge must not hide the gallery itself.
    }
  }

  Future<void> loadPending() async {
    final current = service.scope,
        session = feed.session,
        ticket = ++pendingTicket;
    try {
      final doc = await service.request('GET', '/api/assets/uploads');
      if (mounted &&
          session.current &&
          ticket == pendingTicket &&
          current == service.scope) {
        setState(() => pending = rowsOf(doc['data']));
      }
    } catch (_) {}
  }

  Future<void> _openEntry(int ticket) async {
    if (entryHandled || !mounted || ticket != requestId) return;
    entryHandled = true;
    final id = query['image'] ?? '';
    if (id.isNotEmpty && id.length <= 200) {
      final current = feed.session;
      try {
        final listed = assets.where((a) => textOf(a, 'id') == id).firstOrNull;
        final asset =
            listed ??
            mapOf(
              await current.get(
                '/api/assets/gallery/${Uri.encodeComponent(id)}',
              ),
            );
        if (!mounted || !current.current || ticket != requestId) return;
        if (textOf(asset, 'id') != id) throw const ApiFailure('图片已删除或未公开');
        if (listed == null) unawaited(hydrateLevels([asset]));
        final raw = query['comment'] ?? '';
        unawaited(
          preview(
            asset,
            focusComments: query['discussion'] == '1',
            anchor: RegExp(r'^\d{1,15}$').hasMatch(raw) ? raw : '',
          ),
        );
      } catch (e) {
        if (mounted && current.current && ticket == requestId) {
          setState(() => error = '$e');
        }
      }
    } else if (query['upload'] == '1') {
      if (!authed) {
        widget.onGo(editionLoginPath(widget.path));
        return;
      }
      final owner = feed.session;
      final select = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const SiteText('上传图片'),
          content: const SiteText('选择图片后，可填写标题和说明，再发布到公开画廊。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const SiteText('关闭'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const SiteText('选择图片'),
            ),
          ],
        ),
      );
      if (select == true && mounted && owner.current) await chooseAndUpload();
    }
  }

  Future<Map<String, dynamic>?> _artwork({
    Map<String, dynamic>? asset,
    Uint8List? jpeg,
    String name = '',
  }) async {
    if (workRoute != null || !authed) return null;
    final owner = feed.session;
    final route = DialogRoute<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => GalleryArtworkDialog(
        owner: owner,
        asset: asset,
        jpeg: jpeg,
        name: name,
      ),
    );
    workRoute = route;
    try {
      return await Navigator.of(context, rootNavigator: true).push(route);
    } finally {
      if (identical(workRoute, route)) workRoute = null;
    }
  }

  bool _canEdit(Map a) =>
      authed && (admin || textOf(a, 'owner_id') == c.account?.id);
  bool _hidden(Map a) => mapOf(a['metadata'])['galleryListing'] == 'hidden';
  void _patch(Map<String, dynamic> asset, Map<String, dynamic> change) {
    if (!mounted) return;
    final id = textOf(asset, 'id');
    setState(() {
      asset.addAll(change);
      for (final other in assets) {
        if (textOf(other, 'id') == id && !identical(asset, other)) {
          other.addAll(change);
        }
      }
    });
  }

  void _classify(String id, Map<String, dynamic> info) {
    if (!mounted || id.isEmpty) return;
    final asset = assets.where((a) => textOf(a, 'id') == id).firstOrNull;
    if (asset == null) return;
    final wasReady = asset['ai_tags'] != null;
    _patch(asset, {
      'ai_tags': info['tags'],
      'metadata': {
        ...mapOf(asset['metadata']),
        if (textOf(info, 'current').isNotEmpty) 'category': info['current'],
        'categorySource': info['automatic'] == true ? 'auto' : 'manual',
      },
    });
    if (!wasReady && info['state'] == 'ready') setState(() => topicsRevision++);
  }

  bool get _filtered =>
      appliedSearch.isNotEmpty ||
      category.isNotEmpty ||
      saved ||
      listing != 'all';
  Future<void> _edit(Map<String, dynamic> asset) async {
    if (!_canEdit(asset)) return;
    final owner = feed.session;
    final result = await _artwork(asset: asset);
    if (!mounted || !owner.current || result == null) return;
    _patch(asset, result);
    if (_filtered) await _reload();
    if (mounted && owner.current) setState(() => notice = '作品资料已保存');
  }

  Future<void> _listing(Map<String, dynamic> asset) async {
    final owner = feed.session, id = textOf(asset, 'id');
    if (!_canEdit(asset) || !listingBusy.add(id)) return;
    final next = _hidden(asset) ? 'listed' : 'hidden';
    setState(() {
      error = '';
    });
    try {
      await owner.request(
        'POST',
        '/api/assets/gallery/${Uri.encodeComponent(id)}/listing',
        {'listing': next},
      );
      if (!mounted || !owner.current) return;
      _patch(asset, {
        'metadata': {...mapOf(asset['metadata']), 'galleryListing': next},
      });
      if (listing != 'all') {
        await load(
          requestedPage: assets.length == 1 && page > 1 ? page - 1 : page,
          queryText: appliedSearch,
        );
      }
      if (mounted && owner.current) {
        setState(
          () => notice = next == 'hidden' ? '已从画廊隐藏，原图链接仍可访问。' : '已恢复公开展示',
        );
      }
    } catch (e) {
      if (mounted && owner.current) setState(() => error = '$e');
    } finally {
      if (mounted && owner.current) setState(() => listingBusy.remove(id));
    }
  }

  Future<void> chooseAndUpload([XFile? dropped]) async {
    if (uploading || picking) return;
    if (!authed) {
      if (widget.gallery) {
        widget.onGo(editionLoginPath('/gallery?upload=1'));
      } else {
        await showSiteLogin(context, c);
      }
      return;
    }
    final current = feed.session;
    setState(() => picking = true);
    try {
      await _pick(current, dropped);
    } catch (e) {
      if (mounted && current.current) setState(() => error = '$e');
    } finally {
      if (mounted && current.current) setState(() => picking = false);
    }
  }

  Future<void> _pick(EditionSession session, XFile? dropped) async {
    final current = service.scope;
    final file =
        dropped ??
        await (widget.pickFile?.call() ??
            openFile(
              acceptedTypeGroups: [
                XTypeGroup(
                  label: widget.gallery || widget.imageOnly ? '图片' : '附件',
                  extensions: attachmentMimeTypes.keys
                      .where(
                        (extension) =>
                            !(widget.gallery || widget.imageOnly) ||
                            attachmentMimeTypes[extension]!.startsWith(
                              'image/',
                            ),
                      )
                      .toList(),
                ),
              ],
            ));
    if (file == null ||
        !mounted ||
        !session.current ||
        current != service.scope) {
      return;
    }
    AssetUploadFile selected;
    try {
      selected = await AssetUploadFile.fromXFile(file);
    } catch (e) {
      if (mounted && session.current && current == service.scope) {
        setState(() => error = '无法读取所选文件：$e');
      }
      return;
    }
    if (!mounted || !session.current || current != service.scope) return;
    if ((widget.gallery || widget.imageOnly) &&
        !selected.mime.startsWith('image/')) {
      setState(() => error = '请选择图片文件');
      return;
    }
    upload = AssetUploadCancellation();
    setState(() {
      uploading = true;
      error = '';
      progress = 0;
      phase = '正在检查文件…';
    });
    try {
      Map<String, dynamic> asset;
      if (widget.gallery) {
        if (selected.size > maxAttachmentBytes) {
          throw const ApiFailure('单个文件不能超过 100 MB');
        }
        final bytes = await selected.readRange(0, selected.size);
        final compressed = await galleryJpeg(bytes);
        if (!mounted || current != service.scope || !session.current) return;
        upload!.check();
        setState(() {
          phase = '';
          progress = null;
        });
        final result = await _artwork(jpeg: compressed, name: selected.name);
        if (result == null || !mounted || !session.current) return;
        asset = result;
      } else {
        asset = await service.upload(
          selected,
          cancellation: upload,
          onProgress: (value, label) {
            if (mounted && session.current && current == service.scope) {
              setState(() {
                progress = value;
                phase = label;
              });
            }
          },
        );
      }
      if (!mounted || current != service.scope) return;
      if (widget.gallery) {
        search.clear();
        category = activeTag = '';
        saved = false;
        listing = 'all';
        sort = 'latest';
      }
      await load(requestedPage: 1);
      if (mounted && session.current && current == service.scope) {
        setState(() => notice = widget.gallery ? '图片已加入图库' : '附件已上传');
        if (widget.gallery) {
          final id = textOf(asset, 'id');
          follow.follow(c, 'gallery', id, (info) => _classify(id, info));
        }
        widget.onSelect?.call(asset);
      }
    } catch (e) {
      if (mounted && session.current && current == service.scope) {
        setState(() => error = '$e');
      }
    } finally {
      if (mounted && session.current && current == service.scope) {
        setState(() {
          uploading = false;
          phase = '';
          progress = null;
        });
      }
      if (!widget.gallery && current == service.scope) {
        await loadPending();
      }
    }
  }

  Future<void> delete(Map<String, dynamic> asset) async {
    final current = service.scope,
        session = feed.session,
        id = textOf(asset, 'id');
    if (removing.contains(id)) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('删除「${nativeAssetName(asset)}」？'),
        content: const SiteText('已插入文章的资源链接可能会失效。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const SiteText('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const SiteText('删除'),
          ),
        ],
      ),
    );
    if (confirm != true ||
        !mounted ||
        !session.current ||
        current != service.scope ||
        removing.contains(id)) {
      return;
    }
    setState(() => removing.add(id));
    try {
      await session.request('DELETE', '/api/assets/${Uri.encodeComponent(id)}');
      if (mounted && session.current) {
        await load(
          requestedPage: assets.length == 1 && page > 1 ? page - 1 : page,
          queryText: appliedSearch,
        );
        if (mounted && session.current) setState(() => notice = '附件已删除');
      }
    } catch (e) {
      if (mounted && session.current) setState(() => error = '$e');
    } finally {
      if (mounted && session.current) setState(() => removing.remove(id));
    }
  }

  Future<bool> copy(Map<String, dynamic> asset) async {
    final current = service.scope;
    try {
      await Clipboard.setData(ClipboardData(text: nativeAssetMarkdown(asset)));
      if (mounted && current == service.scope) {
        setState(() => notice = 'Markdown 已复制，可以直接粘贴到文章正文');
        return true;
      }
    } catch (_) {
      if (mounted && current == service.scope) {
        setState(() => error = '复制失败，请重试');
      }
    }
    return false;
  }

  Future<void> preview(
    Map<String, dynamic> asset, {
    String anchor = '',
    bool focusComments = false,
  }) async {
    if (!widget.gallery) return attachmentPreview(asset);
    if (viewerRoute != null) return;
    final actions = feed, initialId = textOf(asset, 'id');
    void close() {
      if (viewerRoute?.isCurrent == true) {
        Navigator.of(context, rootNavigator: true).pop();
      }
    }

    final route = DialogRoute<void>(
      context: context,
      barrierColor: const Color(0xb8090c18),
      builder: (ctx) => EditionFeed.bind(
        actions,
        NativeGalleryViewer(
          initial: asset,
          assets: List.unmodifiable(assets),
          site: c.settings.siteUrl,
          cookie: c.site.cookie,
          manage: manage,
          likeButton: (a) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              EditionReaction(a, image: true),
              EditionReaction(
                a,
                image: true,
                save: true,
                onChanged: _savedChanged,
              ),
            ],
          ),
          tools: manage ? (a) => _tools(a, close: close) : null,
          discussion: (a) {
            final id = textOf(a, 'id');
            return Column(
              key: ValueKey('gallery-thread-$id'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                EditionAnalysisLine(
                  controller: c,
                  kind: 'gallery',
                  id: id,
                  onClassified: (info) => _classify(id, info),
                  onTopic: (tag) {
                    close();
                    _tag(tag);
                  },
                ),
                GalleryDiscussion(
                  controller: c,
                  assetId: id,
                  draft: drafts.putIfAbsent(id, PhotoDraft.new),
                  onGo: _navigate,
                  initialCount: editionInt(a['comment_count']),
                  admin: admin,
                  focusComments: id == initialId && focusComments,
                  anchor: id == initialId ? anchor : '',
                  onCount: (count) {
                    if (actions.current && count != a['comment_count']) {
                      _patch(a, {'comment_count': count});
                    }
                  },
                ),
              ],
            );
          },
          level: (asset) => userLevels.level(asset['owner_id']),
          onProfile: (a) => _navigate(
            '/users/${Uri.encodeComponent(textOf(a, "owner_username"))}',
          ),
          onCopy: copy,
          onDelete: (a) async {
            close();
            await delete(a);
          },
          canDelete: _canEdit,
          isCurrent: () => mounted && actions.current,
        ),
      ),
    );
    viewerRoute = route;
    await Navigator.of(context, rootNavigator: true).push(route);
    if (identical(viewerRoute, route)) viewerRoute = null;
  }

  void _savedChanged(bool checked) {
    if (!checked && saved && mounted) {
      load(
        requestedPage: assets.length == 1 && page > 1 ? page - 1 : page,
        queryText: appliedSearch,
      );
    }
  }

  Future<void> attachmentPreview(Map<String, dynamic> asset) =>
      showDialog<void>(
        context: context,
        builder: (context) => Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1000, maxHeight: 800),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(nativeAssetName(asset))),
                      IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  Flexible(
                    child: '${asset['mime_type'] ?? ''}'.startsWith('image/')
                        ? InteractiveViewer(child: _image(asset, height: 600))
                        : NativeMediaView(
                            url: endpointUri(c.settings.siteUrl)
                                .resolve(nativeAssetUrl(asset))
                                .toString(),
                            headers: _assetHeaders(nativeAssetUrl(asset)),
                          ),
                  ),
                  if (widget.gallery) uploader(asset, dismissPreview: true),
                ],
              ),
            ),
          ),
        ),
      );
  Widget _image(Map asset, {double height = 200, BoxFit fit = BoxFit.contain}) {
    return NativeGalleryImage(
      asset: asset,
      site: c.settings.siteUrl,
      cookie: c.site.cookie,
      height: height,
      fit: fit,
      preview: widget.gallery,
    );
  }

  Widget uploader(Map<String, dynamic> asset, {bool dismissPreview = false}) {
    final name = '${asset['owner_username'] ?? ''}'.trim();
    return TextButton(
      onPressed: name.isEmpty
          ? null
          : () {
              if (dismissPreview) Navigator.pop(context);
              widget.onGo('/users/${Uri.encodeComponent(name)}');
            },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          NativeGalleryAvatar(
            asset: asset,
            site: c.settings.siteUrl,
            cookie: c.site.cookie,
          ),
          const SizedBox(width: 8),
          Flexible(
            child: name.isEmpty
                ? const SiteText('站点归档')
                : Text(
                    galleryUploaderName(asset),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
          ),
          if ('${asset['owner_id'] ?? ''}'.isNotEmpty) ...[
            const SizedBox(width: 8),
            NativeUserLevelBadge(
              level: userLevels.level(asset['owner_id']),
              compact: true,
              showTitle: false,
            ),
          ],
        ],
      ),
    );
  }

  Map<String, String>? _assetHeaders(String value) {
    return galleryMediaHeaders(value, c.settings.siteUrl, c.site.cookie);
  }

  @override
  Widget build(BuildContext context) => ContentPageShell(
    controller: c,
    title: widget.gallery
        ? manage
              ? '图库管理'
              : '图库'
        : widget.onSelect != null
        ? '选择附件'
        : '附件库',
    onGo: widget.onGo,
    onTheme: widget.onTheme,
    loading: loading,
    error: error,
    notice: notice,
    onRefresh: _reload,
    maxWidth: widget.gallery ? 1336 : 1200,
    child: widget.gallery ? _galleryBody() : _libraryBody(),
  );

  void _tag(String tag) {
    activeTag = search.text = tag;
    category = '';
    load(requestedPage: 1);
  }

  void _apply(String type) {
    if (activeTag.isNotEmpty) {
      activeTag = '';
      search.clear();
    }
    category = type;
    load(requestedPage: 1);
  }

  void _reset() {
    category = activeTag = '';
    search.clear();
    saved = false;
    listing = 'all';
    load(requestedPage: 1);
  }

  void _option(String value) {
    if (value.startsWith('column:')) {
      setState(() => galleryColumns = int.parse(value.split(':').last));
      return;
    }
    if (value.startsWith('tag:')) {
      _tag(value.substring(4));
      return;
    }
    if (value == 'random') {
      browseRandom();
      return;
    }
    if (value == 'saved') {
      if (!authed) {
        widget.onGo(editionLoginPath('/gallery?scope=saved'));
        return;
      }
      saved = !saved;
    } else if (value == 'latest' || value == 'oldest') {
      sort = value;
    } else {
      _apply(value == category ? '' : value);
      return;
    }
    load(requestedPage: 1);
  }

  bool _overDropZone = false;

  Widget _galleryDropZone(SitePalette p) {
    final session = feed.session;
    final canDrop =
        !kIsWeb &&
        switch (defaultTargetPlatform) {
          TargetPlatform.macOS ||
          TargetPlatform.windows ||
          TargetPlatform.linux => true,
          _ => false,
        };
    final label = canDrop ? '拖入图片即可公开展示。隐藏后，文章和原图链接仍可访问。' : '隐藏后，文章和原图链接仍可访问。';
    final message =
        '${admin ? siteTranslate(context, "正在管理全部画作。") : ""}${siteTranslate(context, label)}';
    final child = Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: _overDropZone ? p.selected : null,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          SiteIcon('image', color: p.accent, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(fontSize: 14, height: 1.65, color: p.muted),
            ),
          ),
        ],
      ),
    );
    if (!canDrop || !authed) return child;
    // Drag events may arrive after the desktop window changed pages. Never
    // reuse the old owner's file, even if a different user is already online.
    bool ready() =>
        mounted &&
        session.current &&
        !picking &&
        !uploading &&
        manage &&
        authed &&
        ModalRoute.isCurrentOf(context) != false;
    return DropTarget(
      key: ObjectKey(session),
      enable:
          !uploading && !picking && ModalRoute.isCurrentOf(context) != false,
      onDragEntered: (_) {
        if (ready()) setState(() => _overDropZone = true);
      },
      onDragExited: (_) {
        if (mounted && _overDropZone) setState(() => _overDropZone = false);
      },
      onDragDone: (details) {
        if (!ready()) return;
        setState(() => _overDropZone = false);
        final first = details.files.firstOrNull;
        if (first is! DropItemFile) {
          setState(() => error = siteTranslate(context, '请选择图片文件'));
          return;
        }
        unawaited(chooseAndUpload(first));
      },
      child: child,
    );
  }

  Widget _galleryBody() {
    final p = SitePalette.of(context);
    final compact = MediaQuery.sizeOf(context).width < 768;
    final mobile = MediaQuery.sizeOf(context).width < 440;
    final extra = [
      if (appliedSearch.isNotEmpty) appliedSearch,
      if (saved) siteTranslate(context, '我的收藏'),
      if (legacyFilters.containsKey(category))
        siteTranslate(context, legacyFilters[category]!),
    ];
    return EditionFeed.bind(
      feed,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EditionHeading(
            manage ? '画廊管理' : '月读画廊',
            manage ? 'Gallery Desk' : 'Gallery',
            stackBelow: manage ? 0 : 480,
            actions: Wrap(
              spacing: compact ? 2 : 9,
              runSpacing: 6,
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (!manage)
                  if (compact)
                    TextButton(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        foregroundColor: p.muted,
                      ),
                      onPressed: () => widget.onGo('/gallery/manage'),
                      child: const SiteText('管理'),
                    )
                  else
                    TextButton.icon(
                      onPressed: () => widget.onGo('/gallery/manage'),
                      icon: const SiteIcon('folderOpen', size: 17),
                      label: const SiteText('管理'),
                    ),
                if (!manage || authed)
                  FilledButton.icon(
                    key: const Key('gallery-upload'),
                    style: FilledButton.styleFrom(
                      padding: EdgeInsets.symmetric(
                        horizontal: compact ? 16 : 19,
                      ),
                    ),
                    onPressed: uploading ? null : chooseAndUpload,
                    icon: manage && compact
                        ? null
                        : const SiteIcon('upload', size: 16),
                    label: SiteText(
                      uploading
                          ? '正在上传'
                          : manage
                          ? '添加画作'
                          : '上传图片',
                      style: const TextStyle(fontSize: 14),
                    ),
                  ),
                if (!manage)
                  if (compact)
                    IconButton(
                      tooltip: siteTranslate(context, '幻灯大图'),
                      style: IconButton.styleFrom(
                        side: BorderSide(color: p.line),
                      ),
                      visualDensity: VisualDensity.compact,
                      onPressed: loading || assets.isEmpty
                          ? null
                          : () => preview(assets.first),
                      icon: const SiteIcon('maximize', size: 16),
                    )
                  else
                    OutlinedButton.icon(
                      onPressed: loading || assets.isEmpty
                          ? null
                          : () => preview(assets.first),
                      icon: const SiteIcon('maximize', size: 16),
                      label: const SiteText('幻灯大图'),
                    ),
              ],
            ),
          ),
          if (private && !authed)
            SiteCard(
              child: Column(
                children: [
                  const SiteText('请先登录'),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 10,
                    children: [
                      FilledButton(
                        onPressed: () => widget.onGo(
                          editionLoginPath(
                            saved ? '/gallery?scope=saved' : widget.path,
                          ),
                        ),
                        child: const SiteText('去登录'),
                      ),
                      OutlinedButton(
                        onPressed: () => widget.onGo('/gallery'),
                        child: const SiteText('查看公开图库'),
                      ),
                    ],
                  ),
                ],
              ),
            )
          else ...[
            if (uploading && phase.isNotEmpty) ...[
              LinearProgressIndicator(value: progress),
              SiteText(phase),
            ],
            LayoutBuilder(
              builder: (ctx, box) {
                final tabs = manage
                    ? EditionTabs<String>(
                        labels: const {
                          'all': '全部',
                          'listed': '展示中',
                          'hidden': '已隐藏',
                        },
                        value: listing,
                        onChanged: (value) {
                          listing = value;
                          load(requestedPage: 1);
                        },
                      )
                    : EditionTabs<String>(
                        labels: const {'': '全部', ...galleryTypes},
                        value: category,
                        keys: {
                          for (final k in ['', ...galleryTypes.keys])
                            k: Key('gallery-filter-$k'),
                        },
                        onChanged: _apply,
                      );
                return EditionDiscoveryBar(
                  id: 'gallery',
                  tabs: tabs,
                  search: search,
                  manage: manage,
                  showSubmit: true,
                  maxLength: 80,
                  hasQuery: appliedSearch.isNotEmpty,
                  hint: '搜索图库',
                  onChanged: (_) => setState(() => activeTag = ''),
                  onSubmit: () => load(requestedPage: 1),
                  sort: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: box.maxWidth * (manage ? .78 : .36),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: PopupMenuButton<String>(
                            key: const Key('gallery-sort'),
                            tooltip: siteTranslate(context, '图库筛选'),
                            onSelected: _option,
                            position: PopupMenuPosition.under,
                            itemBuilder: (ctx) => [
                              for (final v in {
                                'latest': '最新上传',
                                'oldest': '最早上传',
                              }.entries)
                                CheckedPopupMenuItem(
                                  key: Key("gallery-sort-${v.key}"),
                                  value: v.key,
                                  checked: sort == v.key,
                                  child: SiteText(v.value),
                                ),
                              if (box.maxWidth >= 930)
                                for (final v in [3, 4])
                                  CheckedPopupMenuItem(
                                    key: Key('gallery-columns-$v'),
                                    value: 'column:$v',
                                    checked: galleryColumns == v,
                                    child: SiteText(
                                      v == 3 ? '宽松三列视图' : '紧凑四列视图',
                                    ),
                                  ),
                              const PopupMenuDivider(),
                              for (final filter in {
                                if (manage) ...galleryTypes,
                                ...legacyFilters,
                              }.entries)
                                CheckedPopupMenuItem(
                                  key: Key('gallery-filter-${filter.key}'),
                                  value: filter.key,
                                  checked: category == filter.key,
                                  child: SiteText(filter.value),
                                ),
                              if (!manage) ...[
                                const PopupMenuDivider(),
                                CheckedPopupMenuItem(
                                  key: const Key('gallery-saved'),
                                  value: 'saved',
                                  checked: saved,
                                  child: const SiteText('我的收藏'),
                                ),
                                PopupMenuItem(
                                  key: const Key('gallery-random'),
                                  value: 'random',
                                  enabled: !randomLoading,
                                  child: const Row(
                                    children: [
                                      SiteIcon('compass', size: 16),
                                      SizedBox(width: 10),
                                      Flexible(child: SiteText('随机看看')),
                                    ],
                                  ),
                                ),
                                PopupMenuItem(
                                  key: const Key('gallery-tags'),
                                  value: 'tag:八千代',
                                  child: const SiteText('八千代'),
                                ),
                              ],
                            ],
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 10,
                                horizontal: 4,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const SiteIcon('listFilter', size: 16),
                                  if (box.maxWidth > (manage ? 309 : 318) &&
                                      MediaQuery.textScalerOf(ctx).scale(14) <
                                          19) ...[
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: SiteText(
                                        sort == 'oldest' ? '最早上传' : '默认排序',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: mobile ? 13 : 14,
                                          color: p.muted,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (manage &&
                            box.maxWidth > 309 &&
                            MediaQuery.textScalerOf(ctx).scale(14) < 19)
                          Flexible(
                            child: TextButton.icon(
                              onPressed: () => widget.onGo('/gallery'),
                              style: TextButton.styleFrom(
                                foregroundColor: p.ink,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                ),
                              ),
                              icon: const SiteIcon('arrowLeft', size: 16),
                              label: const SiteText(
                                '返回画廊',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 13),
                              ),
                            ),
                          )
                        else if (manage)
                          IconButton(
                            tooltip: siteTranslate(context, '返回画廊'),
                            onPressed: () => widget.onGo('/gallery'),
                            icon: const SiteIcon('arrowLeft', size: 16),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
            if (extra.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: InputChip(
                  label: Text(
                    extra.join(' · '),
                    overflow: TextOverflow.ellipsis,
                  ),
                  onDeleted: _reset,
                ),
              ),
            if (!manage)
              EditionTopicFilter(
                controller: c,
                collection: 'gallery',
                active: activeTag,
                revision: topicsRevision,
                onSelect: _tag,
              )
            else
              _galleryDropZone(p),
            const SizedBox(height: 22),
            if (assets.isEmpty && !loading && error.isEmpty)
              SiteCard(
                child: Column(
                  children: [
                    SiteIcon(
                      _filtered ? 'search' : 'image',
                      size: 30,
                      color: p.muted,
                    ),
                    const SizedBox(height: 8),
                    SiteText(
                      _filtered
                          ? '没有找到匹配的图片'
                          : manage
                          ? '这里还没有画作'
                          : '还没有图片',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SiteText(
                      _filtered
                          ? '筛选会匹配图片的名称、标签和描述。试试其他关键词，或查看全部图片。'
                          : '挑选一张图片，写下标题与说明。',
                    ),
                    const SizedBox(height: 14),
                    if (_filtered || page > 1)
                      TextButton(
                        onPressed: _reset,
                        child: const SiteText('查看全部图片'),
                      )
                    else
                      OutlinedButton(
                        onPressed: uploading ? null : chooseAndUpload,
                        child: const SiteText('选择图片'),
                      ),
                  ],
                ),
              ),
            LayoutBuilder(
              builder: (ctx, box) {
                final columns = box.maxWidth < 260
                    ? 1
                    : box.maxWidth < 680
                    ? 2
                    : box.maxWidth < 930
                    ? 3
                    : galleryColumns;
                return EditionGrid(
                  key: Key('gallery-grid-$columns'),
                  columns: columns,
                  children: [
                    for (final asset in assets)
                      EditionTile(
                        asset,
                        image: true,
                        key: ValueKey('gallery-card-${asset["id"]}'),
                        previewKey: ValueKey('gallery-preview-${asset["id"]}'),
                        onOpen: () => preview(asset),
                        onComment: () => preview(asset, focusComments: true),
                        onTag: (tag) {
                          final key = {...galleryTypes, ...legacyFilters}
                              .entries
                              .where((e) => e.value == tag)
                              .firstOrNull
                              ?.key;
                          if (key != null) {
                            _apply(key);
                          } else {
                            _tag(tag);
                          }
                        },
                        onSaved: _savedChanged,
                        tools: manage ? _tools(asset) : _tags(asset),
                      ),
                  ],
                );
              },
            ),
            if (pages > 1)
              Padding(
                padding: const EdgeInsets.only(top: 26),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      onPressed: loading || page <= 1
                          ? null
                          : () => load(requestedPage: page - 1),
                      tooltip: siteTranslate(context, '上一页'),
                      icon: const SiteIcon('chevronLeft'),
                    ),
                    Flexible(
                      child: Text(
                        '$page / $pages',
                        textAlign: TextAlign.center,
                      ),
                    ),
                    IconButton(
                      onPressed: loading || page >= pages
                          ? null
                          : () => load(requestedPage: page + 1),
                      tooltip: siteTranslate(context, '下一页'),
                      icon: const SiteIcon('chevronRight'),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget? _tags(Map<String, dynamic> asset) {
    if (asset['ai_tags'] is! List || (asset['ai_tags'] as List).isEmpty) {
      return null;
    }
    return Wrap(
      spacing: 8,
      children: [
        for (final tag in (asset['ai_tags'] as List).whereType<String>().take(
          3,
        ))
          InkWell(
            onTap: () => _tag(tag),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Text(
                '#${siteTranslate(context, tag)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: SitePalette.of(context).muted,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _tools(Map<String, dynamic> a, {VoidCallback? close}) {
    final id = textOf(a, 'id');
    if (!_canEdit(a)) return const SizedBox.shrink();
    final p = SitePalette.of(context);
    final hidden = _hidden(a);
    Widget control(
      String key,
      String icon,
      String title,
      String tooltip,
      VoidCallback? action, {
      bool danger = false,
    }) {
      if (close != null) {
        return IconButton(
          key: Key('gallery-$key-$id'),
          tooltip: siteTranslate(context, tooltip),
          icon: SiteIcon(icon, size: 16),
          onPressed: action,
          visualDensity: VisualDensity.compact,
        );
      }
      return Tooltip(
        message: siteTranslate(context, tooltip),
        child: TextButton.icon(
          key: Key('gallery-$key-$id'),
          icon: SiteIcon(icon, size: 15),
          label: SiteText(
            title,
            style: const TextStyle(fontSize: 13, height: 1.5),
          ),
          onPressed: action,
          style: TextButton.styleFrom(
            foregroundColor: danger ? p.danger : p.ink,
            backgroundColor: danger ? p.danger.withValues(alpha: .08) : null,
            minimumSize: const Size(36, 40),
            padding: EdgeInsets.symmetric(
              horizontal: danger ? 12 : 7,
              vertical: 7,
            ),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
      );
    }

    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        control('edit', 'penLine', '编辑', '编辑画作', () {
          close?.call();
          _edit(a);
        }),
        control(
          'listing',
          hidden ? 'eye' : 'eyeOff',
          hidden ? '恢复展示' : '隐藏',
          hidden ? '恢复展示' : '从画廊隐藏',
          listingBusy.contains(id)
              ? null
              : () {
                  close?.call();
                  _listing(a);
                },
        ),
        if (close == null) ...[
          control('copy', 'copy', 'Markdown', '复制 Markdown', () => copy(a)),
          control(
            'delete',
            'trash',
            '删除图片',
            '删除',
            removing.contains(id) ? null : () => delete(a),
            danger: true,
          ),
        ],
      ],
    );
  }

  int pendingTicket = 0;
  final removing = <String>{}, cancelling = <String>{};
  void _resetAttachments() {
    search.clear();
    type = widget.imageOnly ? 'image' : 'all';
    load(requestedPage: 1);
  }

  Future<void> _cancelPending(Map item) async {
    final id = textOf(item, 'id'), session = feed.session;
    if (item['processing'] == true || id.isEmpty || cancelling.contains(id)) {
      return;
    }
    setState(() => cancelling.add(id));
    try {
      await session.request(
        'DELETE',
        '/api/assets/uploads/${Uri.encodeComponent(id)}',
      );
      if (mounted && session.current) await loadPending();
    } catch (e) {
      if (mounted && session.current) setState(() => error = '$e');
    } finally {
      if (mounted && session.current) setState(() => cancelling.remove(id));
    }
  }

  Widget _pendingRow(Map item) {
    final size = editionInt(item['size']),
        received = editionInt(item['received']);
    final id = textOf(item, 'id'), busy = item['processing'] == true;
    final percent = size <= 0
        ? 0
        : (received * 100 / size).floor().clamp(0, 100);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Wrap(
        spacing: 12,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            textOf(item, 'fileName'),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          Text(
            '${siteTranslate(context, "已确认")} $percent%${busy ? " · ${siteTranslate(context, '正在保存')}" : ""}',
          ),
          OutlinedButton(
            key: ValueKey('cancel-upload-$id'),
            onPressed: busy || cancelling.contains(id)
                ? null
                : () => _cancelPending(item),
            child: const SiteText('取消上传'),
          ),
        ],
      ),
    );
  }

  Widget _attachmentFilters() {
    final searchTools = LayoutBuilder(
      builder: (context, box) {
        final compact = box.maxWidth < 410;
        final field = ValueListenableBuilder(
          valueListenable: search,
          builder: (context, value, child) => TextField(
            key: const Key('attachment-search'),
            controller: search,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => load(requestedPage: 1),
            decoration: InputDecoration(
              hintText: siteTranslate(context, '搜索文件名、路径或备注'),
              isDense: true,
              fillColor: SitePalette.of(context).surface,
              filled: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(30),
              ),
              prefixIcon: IconButton(
                icon: const SiteIcon('search', size: 18),
                tooltip: siteTranslate(context, '搜索'),
                onPressed: () => load(requestedPage: 1),
              ),
              suffixIcon: search.text.isNotEmpty || appliedSearch.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      tooltip: siteTranslate(context, '重置'),
                      onPressed: _resetAttachments,
                    )
                  : null,
            ),
          ),
        );
        if (widget.onSelect != null) return field;
        final link = TextButton.icon(
          icon: const SiteIcon('arrowLeft', size: 16),
          label: const SiteText('返回编辑器', style: TextStyle(fontSize: 13)),
          style: TextButton.styleFrom(
            foregroundColor: SitePalette.of(context).ink,
            padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 10),
          ),
          onPressed: () => widget.onGo('/editor'),
        );
        if (box.maxWidth < 285 * MediaQuery.textScalerOf(context).scale(1)) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [field, link],
          );
        }
        return Row(
          children: [
            Expanded(child: field),
            const SizedBox(width: 10),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: box.maxWidth * .40),
              child: link,
            ),
          ],
        );
      },
    );
    final typeTabs = EditionTabs<String>(
      labels: widget.imageOnly
          ? const {'image': '图片'}
          : const {
              'all': '全部',
              'image': '图片',
              'video': '视频',
              'audio': '音频',
              'document': '文档',
              'file': '文件',
            },
      value: type,
      onChanged: (v) {
        if (type == v) return;
        type = v;
        load(requestedPage: 1);
      },
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final scale = MediaQuery.textScalerOf(context).scale(1);
            if (box.maxWidth < 954 * scale) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [typeTabs, const SizedBox(height: 12), searchTools],
              );
            }
            return Row(
              children: [
                Expanded(child: typeTabs),
                const SizedBox(width: 18),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: box.maxWidth * .48),
                  child: searchTools,
                ),
              ],
            );
          },
        ),
        if (admin) ...[
          const SizedBox(height: 14),
          EditionTabs<String>(
            labels: const {'mine': '我的附件', 'all': '全部附件'},
            value: scope,
            onChanged: (value) {
              if (scope == value) return;
              scope = value;
              assets = [];
              load(requestedPage: 1);
            },
          ),
        ],
        const SizedBox(height: 14),
        SiteText(
          admin
              ? '管理图片、音视频与文档，支持复制 Markdown 或从编辑器插入。管理员上传不限制文件大小，支持自动重试和断点续传。'
              : '管理图片、音视频与文档，支持复制 Markdown 或从编辑器插入。单文件最大 100 MB，支持自动重试和断点续传。',
          style: TextStyle(
            color: SitePalette.of(context).muted,
            fontSize: 13,
            height: 1.65,
          ),
        ),
      ],
    );
  }

  Widget _attachmentCard(Map<String, dynamic> asset) {
    final p = SitePalette.of(context),
        mime = textOf(asset, 'mime_type', textOf(asset, 'asset_type', 'file'));
    final image = mime.startsWith('image/'),
        media = mime.startsWith('audio/') || mime.startsWith('video/');
    final name = nativeAssetName(asset),
        id = textOf(asset, 'id'),
        storageKey = textOf(asset, 'storage_key');
    final canRemove =
        admin ||
        scope == 'mine' &&
            (asset['owner_id'] == null ||
                textOf(asset, 'owner_id') == c.account?.id);
    Widget icon(IconData icon, String tooltip, VoidCallback? onTap) =>
        IconButton(
          tooltip: siteTranslate(context, tooltip),
          icon: Icon(icon, size: 18),
          onPressed: onTap,
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
        );
    return SiteCard(
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(SitePalette.cardRadius),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (image)
              LayoutBuilder(
                builder: (context, box) => Tooltip(
                  message: '${siteTranslate(context, '复制 Markdown')} · $name',
                  child: InkWell(
                    key: ValueKey('attachment-copy-$id'),
                    onTap: () => copy(asset),
                    onLongPress: () => preview(asset),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(
                        SitePalette.cardRadius,
                      ),
                      child: _image(
                        asset,
                        fit: BoxFit.cover,
                        height:
                            box.maxWidth /
                            (MediaQuery.sizeOf(context).width <= 700
                                ? 1.2
                                : 1.65),
                      ),
                    ),
                  ),
                ),
              )
            else if (media)
              NativeMediaView(
                url: endpointUri(c.settings.siteUrl)
                    .resolve(nativeAssetUrl(asset))
                    .toString(),
                headers: _assetHeaders(nativeAssetUrl(asset)),
              )
            else
              AspectRatio(
                aspectRatio: MediaQuery.sizeOf(context).width <= 700
                    ? 1.2
                    : 1.65,
                child: ColoredBox(
                  color: p.soft,
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.description_outlined,
                          size: 30,
                          color: p.accent,
                        ),
                        Text(
                          textOf(asset, 'asset_type', 'file'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: p.muted),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Tooltip(
                    message: name,
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: p.ink,
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    mime,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: p.muted),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (widget.onSelect != null)
                    FilledButton(
                      onPressed: () => widget.onSelect!(asset),
                      child: const SiteText('插入'),
                    ),
                  icon(Icons.copy_outlined, '复制 Markdown', () => copy(asset)),
                  icon(
                    image || media
                        ? Icons.visibility_outlined
                        : Icons.open_in_new,
                    '打开',
                    () => image || media
                        ? preview(asset)
                        : openSiteLink(
                            c.settings.siteUrl,
                            nativeAssetUrl(asset),
                          ),
                  ),
                  if (canRemove)
                    icon(
                      Icons.delete_outline,
                      '删除',
                      removing.contains(id) ? null : () => delete(asset),
                    ),
                  if (storageKey.isNotEmpty)
                    icon(
                      Icons.info_outline,
                      '文件信息',
                      () => showDialog<void>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const SiteText('文件信息'),
                          content: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (media) const SiteText('可直接在文章中以播放器方式调用'),
                              SelectableText(storageKey),
                            ],
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx),
                              child: const SiteText('关闭'),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _libraryBody() {
    final filtered =
        appliedSearch.isNotEmpty ||
        type != (widget.imageOnly ? 'image' : 'all');
    final uploadButton = FilledButton.icon(
      onPressed: uploading ? null : chooseAndUpload,
      icon: const Icon(Icons.file_upload_outlined, size: 17),
      label: SiteText(uploading ? '上传中...' : '上传文件'),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EditionHeading(
          widget.onSelect == null ? '附件库' : '选择附件',
          'ASSET LIBRARY',
          actions: authed ? uploadButton : null,
        ),
        const SizedBox(height: 18),
        if (!authed)
          SiteCard(
            child: Column(
              children: [
                const SiteText('登录后可以管理自己上传的图片附件。'),
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: () => showSiteLogin(context, c),
                  child: const SiteText('去登录'),
                ),
              ],
            ),
          )
        else ...[
          _attachmentFilters(),
          if (uploading) ...[
            const SizedBox(height: 18),
            SiteCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SiteText(phase),
                  const SizedBox(height: 10),
                  LinearProgressIndicator(value: progress),
                  TextButton(
                    onPressed: () => upload?.cancel(),
                    child: const SiteText('暂停上传'),
                  ),
                ],
              ),
            ),
          ],
          if (!uploading && pending.isNotEmpty) ...[
            const SizedBox(height: 18),
            SiteCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SiteText('未完成的上传会保留 24 小时。点击“上传文件”重新选择同一文件，即可校验后继续。'),
                  for (final item in pending) _pendingRow(item),
                ],
              ),
            ),
          ],
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            minTileHeight: 44,
            dense: true,
            leading: const Icon(Icons.info_outline, size: 17),
            title: const SiteText('存储与权限', style: TextStyle(fontSize: 14)),
            childrenPadding: const EdgeInsets.only(bottom: 12),
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            children: const [
              SiteText(
                '存储位置由站点统一管理',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              SizedBox(height: 8),
              SiteText('启用并配置 OSS 后，所有附件统一保存到对象存储，未启用时使用本地存储。'),
              SizedBox(height: 8),
              SiteText('附件自动分类保存。你可以管理自己的文件，管理员可在全站附件管理中查看全部附件。'),
            ],
          ),
          const SizedBox(height: 12),
          if (!loading && assets.isEmpty && error.isEmpty)
            SiteCard(
              child: Column(
                children: [
                  SiteText(filtered ? '没有匹配的附件' : '还没有附件'),
                  const SizedBox(height: 12),
                  if (filtered)
                    OutlinedButton(
                      onPressed: _resetAttachments,
                      child: const SiteText('清除筛选'),
                    )
                  else
                    uploadButton,
                ],
              ),
            ),
          EditionGrid(
            columns:
                MediaQuery.sizeOf(context).width <= 700 &&
                    widget.onSelect == null
                ? 1
                : null,
            children: [
              for (final asset in assets)
                KeyedSubtree(
                  key: ValueKey('attachment-${asset["id"]}'),
                  child: _attachmentCard(asset),
                ),
            ],
          ),
          if (pages > 1) ...[
            const SizedBox(height: 22),
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 8,
              children: [
                TextButton(
                  onPressed: page > 1 && !loading
                      ? () => load(
                          requestedPage: page - 1,
                          queryText: appliedSearch,
                        )
                      : null,
                  child: const SiteText('上一页'),
                ),
                Text(
                  siteTr(
                    context,
                    'nativeAssetPagination',
                    params: {'total': total, 'page': page, 'pages': pages},
                  ),
                ),
                TextButton(
                  onPressed: page < pages && !loading
                      ? () => load(
                          requestedPage: page + 1,
                          queryText: appliedSearch,
                        )
                      : null,
                  child: const SiteText('下一页'),
                ),
              ],
            ),
          ],
        ],
      ],
    );
  }
}
