import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models.dart';
import '../../core/site_localization.dart';
import '../../core/site_theme.dart';
import 'site_icon.dart';

/// Width variants are defined only on the site's unsigned relative paths.
/// Never edit an OSS signature, an off-site resource, or a download URL.
String artworkPreview(String source, int width, {bool large = false}) {
  if (!RegExp(r'^/(?:api/assets/(?:proxy|local)|assets/uploads)/[^?#]+$')
      .hasMatch(source)) {
    return source;
  }
  final requested = width <= 320
      ? 320
      : width <= 640
      ? 640
      : width <= 960 || !large
      ? 960
      : 1200;
  return '$source?thumb=$requested';
}

class ReaderPhoto extends StatefulWidget {
  const ReaderPhoto({
    super.key,
    required this.source,
    required this.site,
    required this.alt,
    this.headers,
    this.inlineBytes,
    this.ratio,
    this.cover = false,
    this.gallery = false,
    this.leading = false,
    this.onLink,
  });
  final String source, site, alt;
  final Map<String, String>? headers;
  final Uint8List? inlineBytes;
  final double? ratio;
  final bool cover, gallery, leading;
  final VoidCallback? onLink;
  @override
  State<ReaderPhoto> createState() => _ReaderPhotoState();
}

class _ReaderPhotoState extends State<ReaderPhoto> {
  ScrollPosition? position;
  bool active = false, scheduled = false;
  int retry = 0;
  @override
  void initState() {
    super.initState();
    active = widget.cover || widget.inlineBytes != null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bind();
  }

  @override
  void didUpdateWidget(ReaderPhoto old) {
    super.didUpdateWidget(old);
    if (widget.source != old.source || widget.site != old.site) {
      active = widget.cover || widget.inlineBytes != null;
      retry = 0;
      _bind();
    }
  }

  void _bind() {
    final next = active
        ? null
        : Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
    if (position != next) {
      position?.removeListener(_schedule);
      position = next;
      position?.addListener(_schedule);
    }
    if (!active) _schedule();
  }

  void _schedule() {
    if (active || scheduled) return;
    scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      scheduled = false;
      if (!mounted || active) return;
      final box = context.findRenderObject();
      if (box is! RenderBox || !box.hasSize) return;
      final height = MediaQuery.sizeOf(context).height;
      final edge = widget.leading ? math.min(720.0, height) : 360.0;
      final top = box.localToGlobal(Offset.zero).dy;
      if (top <= height + edge && top + box.size.height >= -360) {
        position?.removeListener(_schedule);
        position = null;
        setState(() => active = true);
      }
    });
  }

  @override
  void dispose() {
    position?.removeListener(_schedule);
    super.dispose();
  }

  ImageProvider _provider(String source) {
    if (widget.inlineBytes != null) return MemoryImage(widget.inlineBytes!);
    final uri = endpointUri(widget.site).resolve(source);
    return NetworkImage(
      '$uri',
      headers: uri.origin == endpointUri(widget.site).origin
          ? widget.headers
          : null,
    );
  }

  Future<void> _open() async {
    if (widget.onLink != null) {
      widget.onLink!();
      return;
    }
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black87,
      builder: (ctx) =>
          _Original(provider: _provider(widget.source), label: widget.alt),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = SitePalette.of(context);
    return LayoutBuilder(
      builder: (ctx, box) {
        final width = box.maxWidth.isFinite
            ? box.maxWidth
            : MediaQuery.sizeOf(ctx).width;
        final cache = (width * MediaQuery.devicePixelRatioOf(ctx)).ceil().clamp(
          1,
          1920,
        );
        final thumb = artworkPreview(widget.source, cache, large: true);
        final ratio = widget.cover
            ? (width < 720 ? 1.79 : 2.52)
            : widget.gallery
            ? 4 / 3
            : widget.ratio ?? 1.65;
        final height = (width / ratio).clamp(1.0, widget.cover ? 580.0 : 720.0);
        Widget show(String src) => Image(
          key: ValueKey((src, retry)),
          image: ResizeImage(
            _provider(src),
            width: cache,
            policy: ResizeImagePolicy.fit,
          ),
          semanticLabel: widget.alt,
          fit: widget.gallery || widget.cover ? BoxFit.cover : BoxFit.contain,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, _, _) => src != widget.source
              ? show(widget.source)
              : Center(
                  child: TextButton.icon(
                    onPressed: () async {
                      await _provider(widget.source).evict();
                      if (mounted) setState(() => retry++);
                    },
                    icon: const SiteIcon('refresh', size: 17),
                    label: SiteText(
                      widget.cover ? '封面加载失败 · 重试' : '图片加载失败 · 重试',
                    ),
                  ),
                ),
        );
        return SizedBox(
          width: width,
          height: height,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(widget.cover ? 18 : 10),
            child: Material(
              color: p.soft,
              child: InkWell(
                onTap: _open,
                child: Semantics(
                  button: true,
                  label: widget.cover
                      ? siteTranslate(ctx, '查看完整封面')
                      : '${siteTranslate(ctx, "查看大图")} ${widget.alt}',
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (active)
                        show(thumb)
                      else
                        Center(
                          child: SiteIcon('image', color: p.muted, size: 22),
                        ),
                      if (widget.cover)
                        const Positioned(
                          right: 14,
                          bottom: 14,
                          child: CircleAvatar(
                            backgroundColor: Colors.black54,
                            child: SiteIcon(
                              'maximize',
                              color: Colors.white,
                              size: 17,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Original extends StatefulWidget {
  const _Original({required this.provider, required this.label});
  final ImageProvider provider;
  final String label;
  @override
  State<_Original> createState() => _OriginalState();
}

class _OriginalState extends State<_Original> {
  final transform = TransformationController();
  int attempt = 0;
  void _zoom(double factor) {
    final old = transform.value.getMaxScaleOnAxis();
    final next = (old * factor).clamp(1.0, 8.0);
    if (next <= 1.0) {
      _reset();
      return;
    }
    final size = context.size ?? MediaQuery.sizeOf(context);
    final point = transform.toScene(size.center(Offset.zero));
    transform.value = transform.value.clone()
      ..translateByDouble(point.dx, point.dy, 0, 1)
      ..scaleByDouble(next / old, next / old, 1, 1)
      ..translateByDouble(-point.dx, -point.dy, 0, 1);
  }

  void _reset() {
    transform.value = Matrix4.identity();
  }

  @override
  void dispose() {
    transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.escape): () =>
          Navigator.pop(context),
      const SingleActivator(LogicalKeyboardKey.equal): () => _zoom(1.5),
      const SingleActivator(LogicalKeyboardKey.equal, shift: true): () =>
          _zoom(1.5),
      const SingleActivator(LogicalKeyboardKey.add): () => _zoom(1.5),
      const SingleActivator(LogicalKeyboardKey.minus): () => _zoom(1 / 1.5),
      const SingleActivator(LogicalKeyboardKey.digit0): _reset,
    },
    child: Focus(
      autofocus: true,
      child: Dialog.fullscreen(
        backgroundColor: Colors.transparent,
        child: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(
                child: InteractiveViewer(
                  transformationController: transform,
                  maxScale: 8,
                  minScale: 1,
                  child: Center(
                    child: Image(
                      key: ValueKey(attempt),
                      image: widget.provider,
                      fit: BoxFit.contain,
                      semanticLabel: widget.label,
                      errorBuilder: (_, _, _) => FilledButton(
                        onPressed: () async {
                          await widget.provider.evict();
                          if (mounted) setState(() => attempt++);
                        },
                        child: const SiteText('图片加载失败 · 重试'),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 8,
                right: 10,
                child: Material(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(26),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final e in <(String, String, VoidCallback)>[
                        ('zoomOut', '缩小', () => _zoom(1 / 1.5)),
                        ('maximize', '恢复默认', _reset),
                        ('zoomIn', '放大', () => _zoom(1.5)),
                        ('x', '关闭图片', () => Navigator.pop(context)),
                      ])
                        IconButton(
                          tooltip: siteTranslate(context, e.$2),
                          onPressed: e.$3,
                          icon: SiteIcon(e.$1, color: Colors.white, size: 18),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
