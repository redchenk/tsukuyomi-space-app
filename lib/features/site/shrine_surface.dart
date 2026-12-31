import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

String shrinePoster(double aspect, {required bool night}) {
  final suffix = aspect > 16 / 9
      ? '-wide'
      : aspect >= 68 / 65
      ? ''
      : aspect >= 2 / 3
      ? '-tablet'
      : '-mobile';
  return 'assets/edition/shrine/shrine-${night ? 'moon' : 'poster'}$suffix.webp';
}

/// The only content of this platform view is a local WebGL canvas. The
/// generated asset has an inline, hashed script, in-memory textures, and a
/// restrictive CSP. No navigation, authentication or native APIs are exposed.
class ShrineSurface extends StatefulWidget {
  const ShrineSurface({
    super.key,
    required this.active,
    required this.paused,
    required this.night,
    required this.arriving,
    required this.ready,
    required this.failed,
  });
  final bool active, paused, night, arriving;
  final VoidCallback ready, failed;
  static const asset = 'assets/edition/shrine/shrine-view.html';
  static bool get supported =>
      !kIsWeb &&
      [
        TargetPlatform.android,
        TargetPlatform.iOS,
        TargetPlatform.macOS,
        TargetPlatform.windows,
      ].contains(defaultTargetPlatform) &&
      InAppWebViewPlatform.instance != null;
  @override
  State<ShrineSurface> createState() => _ShrineSurfaceState();
}

class _ShrineSurfaceState extends State<ShrineSurface> {
  InAppWebViewController? _surface;
  bool _loaded = false, _lost = false;
  Timer? _deadline;
  @override
  void initState() {
    super.initState();
    _deadline = Timer(const Duration(seconds: 14), _fail);
  }

  void _fail() {
    if (!mounted || _lost) return;
    _lost = true;
    _deadline?.cancel();
    widget.failed();
  }

  void _signal(String? title) {
    if (!mounted || _lost) return;
    if (title == 'tsu-sky-failed') {
      _fail();
      return;
    }
    if (!_loaded && title == 'tsu-sky-ready') {
      _deadline?.cancel();
      _loaded = true;
      widget.ready();
      unawaited(_sync());
    }
  }

  Future<void> _sync() async {
    if (!_loaded || _lost || _surface == null || !mounted) return;
    try {
      // Only booleans, never account or user input.
      await _surface!.evaluateJavascript(
        source:
            'window.tsukuyomiSky(${widget.active},${widget.paused},${widget.night},${widget.arriving})',
      );
    } catch (_) {
      _fail();
    }
  }

  @override
  void didUpdateWidget(ShrineSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active ||
        oldWidget.paused != widget.paused ||
        oldWidget.night != widget.night ||
        oldWidget.arriving != widget.arriving) {
      unawaited(_sync());
    }
  }

  @override
  void dispose() {
    _lost = true;
    _deadline?.cancel();
    _surface = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: InAppWebView(
      initialFile: ShrineSurface.asset,
      initialSettings: InAppWebViewSettings(
        useShouldOverrideUrlLoading: true,
        javaScriptEnabled: true,
        disableContextMenu: true,
        transparentBackground: true,
        useOnRenderProcessGone: true,
        disableVerticalScroll: true,
        disableHorizontalScroll: true,
        supportZoom: false,
        blockNetworkLoads: true,
        domStorageEnabled: false,
        allowFileAccess: false,
        allowContentAccess: false,
        allowFileAccessFromFileURLs: false,
        allowUniversalAccessFromFileURLs: false,
        javaScriptCanOpenWindowsAutomatically: false,
        mixedContentMode: MixedContentMode.MIXED_CONTENT_NEVER_ALLOW,
      ),
      gestureRecognizers: {
        Factory<EagerGestureRecognizer>(EagerGestureRecognizer.new),
      },
      onWebViewCreated: (c) => _surface = c,
      shouldOverrideUrlLoading: (_, action) async {
        final uri = action.request.url;
        return uri != null &&
                uri.scheme == 'file' &&
                uri.path.endsWith('/${ShrineSurface.asset}')
            ? NavigationActionPolicy.ALLOW
            : NavigationActionPolicy.CANCEL;
      },
      onPermissionRequest: (_, request) async => PermissionResponse(
        resources: request.resources,
        action: PermissionResponseAction.DENY,
      ),
      onTitleChanged: (_, title) => _signal(title),
      onLoadStop: (controller, _) async {
        try {
          _signal(await controller.getTitle());
        } catch (_) {
          _fail();
        }
      },
      onReceivedError: (_, request, _) {
        if (request.isForMainFrame == true) _fail();
      },
      onWebContentProcessDidTerminate: (_) => _fail(),
      onRenderProcessGone: (_, _) => _fail(),
    ),
  );
}

/// Silent bundled opening and nightfall footage. The poster below remains
/// visible until the first decoded frame, including on unsupported devices.
class ShrineFilm extends StatefulWidget {
  const ShrineFilm({
    super.key,
    required this.ending,
    required this.portrait,
    required this.paused,
    required this.onDone,
  });
  final bool ending, portrait, paused;
  final VoidCallback onDone;
  @override
  State<ShrineFilm> createState() => _ShrineFilmState();
}

class _ShrineFilmState extends State<ShrineFilm> {
  Player? _player;
  VideoController? _video;
  bool _firstFrame = false, _done = false;
  final _listeners = <StreamSubscription<Object?>>[];
  Timer? _watchdog;
  @override
  void initState() {
    super.initState();
    _open();
  }

  void _resetDeadline() {
    _watchdog?.cancel();
    if (!_done && !widget.paused) {
      _watchdog = Timer(Duration(seconds: widget.ending ? 3 : 6), _finish);
    }
  }

  void _finish() {
    if (!mounted || _done) return;
    _watchdog?.cancel();
    _done = true;
    widget.onDone();
  }

  Future<void> _open() async {
    try {
      _resetDeadline();
      MediaKit.ensureInitialized();
      final player = _player = Player();
      final video = _video = VideoController(player);
      _listeners.addAll([
        player.stream.completed.listen((ended) {
          if (ended) _finish();
        }),
        player.stream.error.listen((_) {
          _finish();
        }),
        player.stream.position.listen((_) {
          if (mounted) _resetDeadline();
        }),
      ]);
      await player.setVolume(0);
      if (!mounted || _done) return;
      final name =
          'shrine-${widget.ending ? 'nightfall' : 'standby'}${widget.portrait ? '-mobile' : ''}';
      await player.open(
        Media('asset:///assets/edition/shrine/$name.mp4'),
        play: !widget.paused,
      );
      if (!mounted || _done) return;
      await video.waitUntilFirstFrameRendered;
      if (mounted && !_done) setState(() => _firstFrame = true);
    } catch (_) {
      scheduleMicrotask(_finish);
    }
  }

  @override
  void didUpdateWidget(ShrineFilm old) {
    super.didUpdateWidget(old);
    if (widget.paused != old.paused) {
      _resetDeadline();
      final player = _player;
      if (player != null) {
        unawaited(
          (widget.paused ? player.pause() : player.play()).catchError((_) {
            _finish();
          }),
        );
      }
    }
  }

  @override
  void dispose() {
    _watchdog?.cancel();
    _done = true;
    for (final listener in _listeners) {
      unawaited(listener.cancel());
    }
    unawaited(_player?.dispose().catchError((_) {}));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: AnimatedOpacity(
      duration: const Duration(milliseconds: 160),
      opacity: _firstFrame ? 1 : 0,
      child: _video == null
          ? const SizedBox.shrink()
          : Video(
              controller: _video!,
              fit: BoxFit.cover,
              controls: NoVideoControls,
              wakelock: false,
              pauseUponEnteringBackgroundMode: false,
              resumeUponEnteringForegroundMode: false,
            ),
    ),
  );
}
