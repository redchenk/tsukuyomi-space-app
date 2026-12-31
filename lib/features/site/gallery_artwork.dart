import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as image;

import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/site_localization.dart';
import '../../core/site_theme.dart';
import 'edition_actions.dart';
import 'edition_topics.dart';
import 'edition_widgets.dart';
import 'native_gallery_details.dart';
import 'site_icon.dart';
import 'site_widgets.dart';

/// Keep the draft and its preview alive across validation or transport errors.
/// A caption-only edit must preserve the server's manual/automatic decision.
class GalleryArtworkDialog extends StatefulWidget {
  const GalleryArtworkDialog({
    super.key,
    required this.owner,
    this.asset,
    this.jpeg,
    this.name = '',
    this.forPlaza = false,
  }) : assert((asset == null) != (jpeg == null));
  final EditionSession owner;
  final Map<String, dynamic>? asset;
  final Uint8List? jpeg;
  final String name;
  final bool forPlaza;
  @override
  State<GalleryArtworkDialog> createState() => _GalleryArtworkDialogState();
}

class _GalleryArtworkDialogState extends State<GalleryArtworkDialog> {
  final title = TextEditingController(), description = TextEditingController();
  bool busy = false, automatic = false;
  String choice = '', error = '';
  bool get edit => widget.asset != null;
  Map<String, dynamic> get meta => mapOf(widget.asset?['metadata']);
  bool get valid =>
      !busy &&
      title.text.trim().isNotEmpty &&
      title.text.trim().runes.length <= 60 &&
      description.text.runes.length <= 300 &&
      widget.owner.current;
  @override
  void initState() {
    super.initState();
    final name = textOf(meta, 'title', textOf(meta, 'fileName', widget.name))
        .replaceFirst(
          RegExp(r'\.(png|jpe?g|gif|heic|webp|avif)$', caseSensitive: false),
          '',
        );
    title.text = String.fromCharCodes(name.runes.take(60));
    description.text = textOf(meta, 'description');
    if (widget.forPlaza) {
      choice = 'auto';
      return;
    }
    EditionAnalysis.of(widget.owner.controller).available().then((enabled) {
      if (mounted && widget.owner.current && enabled == true) {
        setState(() => automatic = true);
      }
    });
  }

  @override
  void dispose() {
    title.dispose();
    description.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!valid) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final artwork = {
        'title': title.text.trim(),
        'description': description.text.trim(),
        if (choice.isNotEmpty || !edit)
          'category': choice.isNotEmpty
              ? choice
              : automatic
              ? 'auto'
              : '',
      };
      Map<String, dynamic> result;
      if (edit) {
        final id = Uri.encodeComponent(textOf(widget.asset!, 'id'));
        await widget.owner.request(
          'POST',
          '/api/assets/gallery/$id/details',
          artwork,
        );
        final auto = ['', 'auto'].contains(choice);
        result = {
          ...widget.asset!,
          'metadata': {
            ...meta,
            ...artwork,
            if (choice.isNotEmpty) ...{
              'categorySource': auto ? 'auto' : 'manual',
              'category': auto ? '' : choice,
            },
          },
        };
      } else {
        final base = widget.name.replaceFirst(RegExp(r'\.[^.]*$'), '');
        final data = await widget.owner.request('POST', '/api/assets', {
          'dataUrl': 'data:image/jpeg;base64,${base64Encode(widget.jpeg!)}',
          'fileName': '${base.isEmpty ? "image" : base}.jpg',
          'mimeType': 'image/jpeg',
          'alt': artwork['title'],
          'collection': 'gallery',
          'artwork': artwork,
        });
        result = mapOf(data['data']);
        if (textOf(result, 'id').isEmpty) throw const ApiFailure('图片上传失败');
      }
      if (mounted && widget.owner.current) Navigator.pop(context, result);
    } catch (e) {
      if (mounted && widget.owner.current) {
        setState(() {
          busy = false;
          error = '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = SitePalette.of(context), c = widget.owner.controller;
    final previous = textOf(meta, 'category');
    final category = choice.isNotEmpty
        ? choice
        : meta['categorySource'] != 'auto' && galleryTypes.containsKey(previous)
        ? previous
        : automatic
        ? 'auto'
        : previous;
    return PopScope(
      canPop: !busy,
      child: Dialog(
        insetPadding: const EdgeInsets.all(14),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 492),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: SiteText(
                        edit ? '编辑画作' : '添加画作',
                        style: const TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: siteTranslate(context, '关闭'),
                      onPressed: busy ? null : () => Navigator.pop(context),
                      icon: const SiteIcon('x'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: ColoredBox(
                    color: p.soft,
                    child: SizedBox(
                      height: (MediaQuery.sizeOf(context).height * .24).clamp(
                        108.0,
                        220.0,
                      ),
                      child: edit
                          ? NativeGalleryImage(
                              asset: widget.asset!,
                              site: c.settings.siteUrl,
                              cookie: c.site.cookie,
                              fit: BoxFit.contain,
                              height: null,
                            )
                          : Image.memory(
                              widget.jpeg!,
                              fit: BoxFit.contain,
                              cacheWidth: 900,
                            ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                TextField(
                  key: const Key('gallery-art-title'),
                  controller: title,
                  enabled: !busy,
                  maxLength: 60,
                  decoration: InputDecoration(
                    labelText: siteTranslate(context, '作品标题'),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                if (widget.forPlaza)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 16),
                    child: SiteText('图片将公开发布到画廊。取消动态不会删除已上传的图片。'),
                  )
                else ...[
                  const SiteText(
                    '分类',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  IgnorePointer(
                    ignoring: busy,
                    child: EditionTabs<String>(
                      labels: {if (automatic) 'auto': '自动分类', ...galleryTypes},
                      value: category,
                      onChanged: (value) => setState(() => choice = value),
                    ),
                  ),
                  if (category == 'auto')
                    Padding(
                      padding: const EdgeInsets.only(top: 7),
                      child: SiteText(
                        '发布后根据画面和说明分类，可随时改选',
                        style: TextStyle(fontSize: 12, color: p.muted),
                      ),
                    ),
                  const SizedBox(height: 18),
                  TextField(
                    key: const Key('gallery-art-description'),
                    controller: description,
                    enabled: !busy,
                    maxLines: 3,
                    maxLength: 300,
                    decoration: InputDecoration(
                      labelText: siteTranslate(context, '作品说明'),
                      hintText: siteTranslate(context, '这张画里有什么故事？'),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ],
                if (error.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      error,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                if (busy) const LinearProgressIndicator(minHeight: 2),
                FilledButton.icon(
                  key: const Key('gallery-art-submit'),
                  onPressed: valid ? _save : null,
                  icon: SiteIcon(edit ? 'check' : 'upload', size: 17),
                  label: SiteText(
                    busy
                        ? (edit ? '正在保存…' : '正在上传…')
                        : (edit
                              ? '保存更改'
                              : widget.forPlaza
                              ? '上传并添加配图'
                              : '发布到画廊'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<Uint8List> galleryJpeg(
  Uint8List bytes, {
  int maxWidth = 2200,
  int maxHeight = 1800,
  int quality = 86,
}) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  try {
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    final scale = (maxWidth / descriptor.width).clamp(0.0, 1.0).toDouble();
    final heightScale = (maxHeight / descriptor.height)
        .clamp(0.0, 1.0)
        .toDouble();
    final resize = scale < heightScale ? scale : heightScale;
    codec = await descriptor.instantiateCodec(
      targetWidth: (descriptor.width * resize).round().clamp(1, maxWidth),
      targetHeight: (descriptor.height * resize).round().clamp(1, maxHeight),
    );
    final frame = await codec.getNextFrame();
    try {
      final data = await frame.image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      return await compute(_encodeGalleryJpeg, (
        frame.image.width,
        frame.image.height,
        data!.buffer.asUint8List(),
        quality,
      ));
    } finally {
      frame.image.dispose();
    }
  } finally {
    codec?.dispose();
    descriptor?.dispose();
    buffer.dispose();
  }
}

Uint8List _encodeGalleryJpeg((int, int, Uint8List, int) pixels) =>
    image.encodeJpg(
      image.Image.fromBytes(
        width: pixels.$1,
        height: pixels.$2,
        bytes: pixels.$3.buffer,
        numChannels: 4,
        order: image.ChannelOrder.rgba,
      ),
      quality: pixels.$4,
    );
