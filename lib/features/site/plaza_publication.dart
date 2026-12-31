import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/site_localization.dart';
import '../../core/site_theme.dart';
import 'edition_actions.dart';
import 'edition_topics.dart';
import 'edition_widgets.dart';
import 'gallery_artwork.dart';
import 'native_asset_service.dart';
import 'native_gallery_details.dart';
import 'plaza_composer.dart';
import 'site_icon.dart';
import 'site_widgets.dart';

class PlazaPostDraft {
  String title = '', category = '';
  Map<String, dynamic>? picture;
  void clear() {
    title = category = '';
    picture = null;
  }
}

class PlazaPublication extends StatefulWidget {
  const PlazaPublication({
    super.key,
    required this.owner,
    required this.draft,
    required this.text,
    required this.onChanged,
    required this.onPublished,
  });
  final EditionSession owner;
  final PlazaPostDraft draft;
  final TextEditingController text;
  final ValueChanged<String> onChanged;
  final ValueChanged<Map<String, dynamic>> onPublished;
  @override
  State<PlazaPublication> createState() => _PlazaPublicationState();
}

class _PlazaPublicationState extends State<PlazaPublication> {
  late final title = TextEditingController(text: draft.title);
  final pictures = <Map<String, dynamic>>[];
  bool busy = false,
      automatic = false,
      showGallery = false,
      loading = false,
      attaching = false;
  int page = 1, pages = 1;
  String error = '', feedback = '';
  Route<dynamic>? imageDialog, form;
  EditionSession get owner => widget.owner;
  PlazaPostDraft get draft => widget.draft;
  bool get valid => mounted && owner.current;
  int get titleLength =>
      draft.title.trim().isEmpty ? 0 : draft.title.trim().length + 1;

  @override
  void initState() {
    super.initState();
    owner.controller.addListener(_checkAccount);
    EditionAnalysis.of(owner.controller).available().then((available) {
      if (valid && available == true) setState(() => automatic = true);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    form = ModalRoute.of(context);
  }

  void _checkAccount() {
    if (!mounted || owner.current) return;
    final navigator = Navigator.of(context, rootNavigator: true);
    for (final route in [imageDialog, form]) {
      if (route?.isActive == true) navigator.removeRoute(route!);
    }
  }

  @override
  void dispose() {
    owner.controller.removeListener(_checkAccount);
    title.dispose();
    super.dispose();
  }

  Future<void> _publish() async {
    final text = widget.text.text;
    if (!valid ||
        busy ||
        attaching ||
        text.trim().isEmpty ||
        text.length + titleLength > 300) {
      return;
    }
    setState(() {
      busy = true;
      error = feedback = '';
    });
    try {
      final result = await owner.request('POST', '/api/messages', {
        'content': text.trim(),
        'category': draft.category.isEmpty ? 'auto' : draft.category,
        'title': draft.title.trim(),
        'gallery_id': draft.picture?['id'],
      });
      if (!mounted || !valid) return;
      final moderation = mapOf(result['moderation']);
      final pending = moderation['status'] == 'pending';
      if (widget.text.text == text) {
        widget.text.clear();
        widget.onChanged('');
        draft.clear();
        title.clear();
      }
      widget.onPublished(result);
      if (pending) {
        setState(() {
          feedback = ['已提交，等待人工审核。', textOf(moderation, 'reason')].join(' ');
          showGallery = false;
        });
      } else {
        Navigator.pop(context);
      }
    } catch (e) {
      if (valid) setState(() => error = '$e');
    } finally {
      if (valid) setState(() => busy = false);
    }
  }

  Future<void> _gallery(int target) async {
    if (loading || attaching || !valid) return;
    setState(() {
      loading = showGallery = true;
      error = '';
    });
    try {
      final data = mapOf(
        await owner.get('/api/assets/gallery?page=$target&limit=8&sort=latest'),
      );
      if (!valid) return;
      setState(() {
        pictures
          ..clear()
          ..addAll(
            rowsOf(
              data['assets'],
            ).where((a) => mapOf(a['metadata'])['galleryListing'] != 'hidden'),
          );
        page = target;
        pages = editionInt(mapOf(data['pagination'])['totalPages'], 1);
      });
    } catch (e) {
      if (valid) setState(() => error = '$e');
    } finally {
      if (valid) setState(() => loading = false);
    }
  }

  void _select(Map<String, dynamic>? item) {
    setState(() {
      draft.picture = item;
      showGallery = false;
    });
  }

  Future<void> _local() async {
    if (!valid || busy || attaching) return;
    setState(() {
      attaching = true;
      error = '';
    });
    try {
      final file = await openFile(
        acceptedTypeGroups: [
          const XTypeGroup(
            label: '图片',
            extensions: ['jpg', 'jpeg', 'png', 'webp', 'gif'],
          ),
        ],
      );
      if (file == null || !valid) return;
      if (await file.length() > maxAttachmentBytes) {
        throw const ApiFailure('单个文件不能超过 100 MB');
      }
      final bytes = await galleryJpeg(await file.readAsBytes());
      if (!mounted || !valid) return;
      final route = DialogRoute<Map<String, dynamic>>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => GalleryArtworkDialog(
          owner: owner,
          forPlaza: true,
          jpeg: bytes,
          name: file.name,
        ),
      );
      imageDialog = route;
      final selected = await Navigator.of(
        context,
        rootNavigator: true,
      ).push(route);
      if (valid && selected != null) _select(selected);
    } catch (e) {
      if (valid) setState(() => error = '$e');
    } finally {
      imageDialog = null;
      if (valid) setState(() => attaching = false);
    }
  }

  Widget _image(Map<String, dynamic> item) => ClipRRect(
    borderRadius: BorderRadius.circular(9),
    child: NativeGalleryImage(
      asset: item,
      site: owner.site,
      cookie: owner.controller.site.cookie,
      height: null,
      fit: BoxFit.cover,
    ),
  );
  Widget _attachment() {
    final picture = draft.picture;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        if (picture != null)
          Row(
            children: [
              SizedBox.square(dimension: 74, child: _image(picture)),
              const SizedBox(width: 10),
              Flexible(
                child: TextButton.icon(
                  onPressed: busy ? null : () => _select(null),
                  icon: const SiteIcon('x', size: 16),
                  label: const SiteText('移除配图'),
                ),
              ),
            ],
          )
        else
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('plaza-attach'),
              onPressed: busy || attaching
                  ? null
                  : () {
                      if (showGallery) {
                        setState(() => showGallery = false);
                      } else {
                        _gallery(1);
                      }
                    },
              icon: const SiteIcon('image', size: 16),
              label: const SiteText('添加配图'),
            ),
          ),
        if (showGallery) ...[
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const SiteText('从公开画廊选择'),
              OutlinedButton.icon(
                onPressed: busy || attaching ? null : _local,
                icon: const SiteIcon('upload', size: 16),
                label: const SiteText('上传图片'),
              ),
            ],
          ),
          if (attaching || loading) const LinearProgressIndicator(minHeight: 2),
          GridView.count(
            crossAxisCount: 4,
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 8),
            physics: const NeverScrollableScrollPhysics(),
            children: [
              for (final pic in pictures)
                Semantics(
                  label: galleryImageTitle(pic),
                  button: true,
                  child: InkWell(
                    key: ValueKey('plaza-picture-${pic["id"]}'),
                    onTap: loading || attaching || busy
                        ? null
                        : () => _select(pic),
                    child: _image(pic),
                  ),
                ),
            ],
          ),
          if (pages > 1)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  onPressed: page <= 1 || loading || busy
                      ? null
                      : () => _gallery(page - 1),
                  icon: const SiteIcon('chevronLeft'),
                ),
                Text('$page / $pages'),
                IconButton(
                  onPressed: page >= pages || loading || busy
                      ? null
                      : () => _gallery(page + 1),
                  icon: const SiteIcon('chevronRight'),
                ),
              ],
            ),
        ],
        if (error.isNotEmpty)
          Text(error, style: TextStyle(color: SitePalette.of(context).danger)),
        if (feedback.isNotEmpty) SiteText(feedback),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = owner.controller;
    return PopScope(
      canPop: !busy && !attaching,
      child: Dialog(
        alignment: MediaQuery.sizeOf(context).width < 650
            ? Alignment.bottomCenter
            : Alignment.center,
        insetPadding: const EdgeInsets.all(10),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: Row(
                    children: [
                      const Expanded(
                        child: SiteText(
                          '发动态',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: busy || attaching
                            ? null
                            : () => Navigator.pop(context),
                        tooltip: siteTranslate(context, '关闭'),
                        icon: const SiteIcon('x'),
                      ),
                    ],
                  ),
                ),
                PlazaComposer(
                  controller: widget.text,
                  signedIn: true,
                  busy: busy || attaching,
                  author: c.account?.displayName ?? '',
                  avatar: c.account?.avatar ?? '',
                  site: owner.site,
                  onSubmit: _publish,
                  onLogin: () {},
                  onChanged: widget.onChanged,
                  titleLength: titleLength,
                  before: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      IgnorePointer(
                        ignoring: busy || attaching,
                        child: EditionTabs<String>(
                          labels: {
                            if (automatic) 'auto': '自动分类',
                            'chat': '闲聊',
                            'creative': '创作',
                          },
                          value: draft.category.isNotEmpty
                              ? draft.category
                              : automatic
                              ? 'auto'
                              : 'chat',
                          onChanged: (value) =>
                              setState(() => draft.category = value),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const Key('plaza-title'),
                        controller: title,
                        maxLength: 48,
                        enabled: !busy && !attaching,
                        decoration: InputDecoration(
                          counterText: '',
                          hintText: siteTranslate(context, '动态标题（选填）'),
                        ),
                        onChanged: (v) => setState(() => draft.title = v),
                      ),
                      const SizedBox(height: 12),
                    ],
                  ),
                  attachment: _attachment(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
