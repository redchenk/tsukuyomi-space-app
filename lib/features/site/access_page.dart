import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/site_localization.dart';
import '../../core/site_theme.dart';
import 'edition_widgets.dart';
import 'shrine_celebration.dart';
import 'shrine_surface.dart';
import 'site_icon.dart';

class AccessPage extends StatefulWidget {
  const AccessPage({super.key, required this.onGo, required this.loadNative});
  final ValueChanged<String> onGo;
  final bool loadNative;
  @override
  State<AccessPage> createState() => _AccessPageState();
}

class _AccessPageState extends State<AccessPage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final _film = AnimationController(vsync: this)
    ..addStatusListener(_frameStatus);
  bool _initialized = false,
      _opening = false,
      _portrait = false,
      _night = false,
      _paused = false,
      _clear = false;
  bool _ready = false,
      _failed = false,
      _liveArrival = false,
      _ended = false,
      _foreground = true;
  bool _preview = false,
      _entering = false,
      _celebrate = false,
      _leaving = false;
  bool get _playing => _preview || _entering;
  bool get _reduce => MediaQuery.disableAnimationsOf(context);
  String tr(String zh, String en, String ja) =>
      editionText(context, (zh, en, ja));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      _portrait = MediaQuery.orientationOf(context) == Orientation.portrait;
      _opening = widget.loadNative && !_reduce;
    }
    if (_reduce) {
      _opening = false;
      _ready = false;
      if (_playing) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_playing) return;
          if (_preview) {
            _closePreview();
          } else {
            _enterHub();
          }
        });
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    final active = state == AppLifecycleState.resumed;
    if (active != _foreground) {
      setState(() => _foreground = active);
      if (!_playing) return;
      if (!active) {
        _film.stop();
      } else {
        _film.forward();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _film.dispose();
    super.dispose();
  }

  void _frameStatus(AnimationStatus state) {
    if (state != AnimationStatus.completed || !mounted || !_playing) return;
    if (_preview) {
      _closePreview();
    } else {
      _enterHub();
    }
  }

  void _enterHub() {
    if (!mounted || _leaving || ModalRoute.isCurrentOf(context) == false) {
      return;
    }
    _leaving = true;
    _film.stop();
    widget.onGo('/hub');
  }

  void _arrival({bool preview = false}) {
    if (_playing || _leaving) return;
    if (_reduce || (_paused && !preview)) {
      _enterHub();
      return;
    }
    setState(() {
      _clear = false;
      _preview = preview;
      _entering = !preview;
      _celebrate = SitePalette.of(context).newYear;
      _liveArrival = _ready && !_failed;
      _portrait = MediaQuery.orientationOf(context) == Orientation.portrait;
      _opening = false;
      _ended = false;
    });
    _film.duration = _celebrate
        ? ShrineCelebration.duration
        : const Duration(milliseconds: 2300);
    _film.forward(from: 0);
  }

  void _closePreview() {
    _film.stop();
    setState(() {
      _preview = _entering = _liveArrival = _celebrate = false;
      _ended = false;
    });
  }

  void _displayLake() {
    if (!mounted || !_opening) return;
    setState(() => _opening = false);
  }

  Future<void> _explore() async {
    final allowed = !_reduce;
    final links = [
      ('/room', tr('与八千代聊天', 'Chat with Yachiyo', 'ヤチヨと話す'), 'moon'),
      ('/drift', tr('星海来信', 'Starlit Letters', '星の海からの手紙'), 'mail'),
      ('/stage', tr('阅读', 'Read', '読む'), 'book'),
      ('/gallery', siteTr(context, 'gallery', fallback: '画廊'), 'image'),
      ('/plaza', tr('广场', 'Plaza', '広場'), 'plaza'),
      ('/wiki', siteTr(context, 'wiki', fallback: '百科'), 'crown'),
      ('/pixel', siteTr(context, 'arena', fallback: '像素画'), 'palette'),
      ('/chatroom', tr('月读聊天室', 'Moon Chat', '月読チャット'), 'message'),
      ('/editor', tr('写文章', 'New article', '記事を書く'), 'penLine'),
      ('/room/settings', tr('房间设置', 'Room settings', '部屋の設定'), 'settings'),
      ('/download', tr('应用下载', 'Download', 'アプリを入手'), 'download'),
      ('/login', siteTr(context, 'login'), 'user'),
    ];
    final label = tr('探索', 'Explore', '探す');
    final next = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 620),
      builder: (ctx) => SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * .8,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 26),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        style: Theme.of(ctx).textTheme.headlineSmall,
                      ),
                    ),
                    IconButton(
                      tooltip: MaterialLocalizations.of(ctx).closeButtonLabel,
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                LayoutBuilder(
                  builder: (ctx, box) {
                    final cols = box.maxWidth > 460
                        ? 3
                        : box.maxWidth > 276
                        ? 2
                        : 1;
                    return Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final entry in links)
                          SizedBox(
                            width: (box.maxWidth - 8 * (cols - 1)) / cols,
                            child: TextButton.icon(
                              key: Key('access-go-${entry.$1}'),
                              style: TextButton.styleFrom(
                                alignment: Alignment.centerLeft,
                                foregroundColor: SitePalette.of(ctx).ink,
                                minimumSize: const Size(44, 48),
                              ),
                              icon: SiteIcon(entry.$3, size: 18),
                              label: Text(entry.$2),
                              onPressed: () => Navigator.pop(ctx, entry.$1),
                            ),
                          ),
                      ],
                    );
                  },
                ),
                const Divider(height: 28),
                if (allowed && !_opening && widget.loadNative)
                  OutlinedButton.icon(
                    onPressed: () => Navigator.pop(ctx, 'replay'),
                    icon: const SiteIcon('play', size: 16),
                    label: Text(tr('播放序章', 'Play prologue', '序章を見る')),
                  ),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: () => Navigator.pop(ctx, 'direct'),
                  icon: const Icon(Icons.fast_forward_outlined, size: 18),
                  label: Text(tr('直接进入', 'Enter directly', 'すぐに入る')),
                ),
                const SizedBox(height: 16),
                Text(
                  siteTr(ctx, 'accessCopyright'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    color: SitePalette.of(ctx).muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted || next == null) return;
    if (next == 'direct') {
      _enterHub();
      return;
    }
    if (next == 'replay') {
      setState(() {
        _portrait = MediaQuery.orientationOf(context) == Orientation.portrait;
        _night = _paused = false;
        _opening = true;
      });
      return;
    }
    widget.onGo(next);
  }

  Widget _control(
    String tooltip,
    IconData icon,
    VoidCallback action, {
    String? text,
    Key? key,
  }) {
    return Tooltip(
      message: tooltip,
      child: TextButton(
        key: key,
        style: TextButton.styleFrom(
          foregroundColor: const Color(0xfffffaf2),
          backgroundColor: const Color(0x66181531),
          side: const BorderSide(color: Color(0x55fffbf1)),
          shape: const StadiumBorder(),
          minimumSize: const Size(44, 44),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          padding: EdgeInsets.symmetric(
            horizontal: text == null ? 0 : 15,
            vertical: 8,
          ),
          textStyle: Theme.of(context).textTheme.labelLarge
              ?.copyWith(fontWeight: FontWeight.w600),
        ),
        onPressed: action,
        child: text == null
            ? Icon(icon, size: 19)
            : FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(text),
                    const SizedBox(width: 8),
                    Icon(icon, size: 17),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _tools(double maxWidth, bool newYear) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_clear)
            _control(
              tr('显示界面', 'Show controls', '画面を表示'),
              Icons.fullscreen_exit,
              () => setState(() => _clear = false),
            )
          else ...[
            if (newYear && !_reduce && !_opening) ...[
              _control(
                tr('预览元旦开场', 'Preview New Year intro', '新春のオープニングを見る'),
                Icons.auto_awesome_outlined,
                () => _arrival(preview: true),
                key: const Key('access-fireworks'),
                text: maxWidth < 295
                    ? null
                    : tr('元旦开场', 'New Year intro', '新春の幕開け'),
              ),
              const SizedBox(width: 8),
            ],
            if (_opening)
              _control(
                tr('回到水面', 'Back to the lake', '湖に戻る'),
                Icons.close,
                _displayLake,
              )
            else
              _control(
                _night
                    ? tr('切换到夕暮', 'Switch to sunset', '夕暮れにする')
                    : tr('切换到月夜', 'Moonlit night', '月夜にする'),
                _night ? Icons.wb_sunny_outlined : Icons.nightlight_round,
                () => setState(() => _night = !_night),
              ),
            if (!_reduce && (_opening || _ready)) ...[
              const SizedBox(width: 8),
              _control(
                siteTr(context, _paused ? 'accessPlay' : 'accessPause'),
                _paused ? Icons.play_arrow_outlined : Icons.pause,
                () => setState(() => _paused = !_paused),
              ),
            ],
            const SizedBox(width: 8),
            _control(
              tr('隐藏界面', 'Hide controls', '画面を隠す'),
              Icons.fullscreen,
              () => setState(() => _clear = true),
            ),
          ],
        ],
      ),
    );
  }

  Widget _enter(bool newYear) {
    final title = siteTr(context, 'accessEnter');
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (newYear) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0x66181531),
              borderRadius: BorderRadius.circular(42),
              border: Border.all(color: Colors.white30),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    '2027',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                      color: Color(0xffffd39a),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    tr('元旦快乐', 'Happy New Year', '謹賀新年'),
                    style: const TextStyle(
                      color: Color(0xfffff6e9),
                      letterSpacing: 1.2,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
        ],
        Padding(
          padding: const EdgeInsets.all(7),
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.rectangle,
              borderRadius: BorderRadius.circular(50),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x5221172c),
                  offset: Offset(0, 7),
                  blurRadius: 30,
                ),
                BoxShadow(color: Color(0x40fffbf2), spreadRadius: 7),
                BoxShadow(color: Color(0x22fffbf2), spreadRadius: 6),
              ],
            ),
            child: FilledButton(
              key: const Key('access-enter'),
              onPressed: _arrival,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xfffffaf2),
                foregroundColor: const Color(0xff211d31),
                shape: const StadiumBorder(),
                minimumSize: const Size(180, 54),
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 12,
                ),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.nightlight_round, size: 19),
                    const SizedBox(width: 13),
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 20),
                    const SiteIcon(
                      'arrowRight',
                      size: 20,
                      color: Color(0xff211d31),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final suspended =
        !_foreground ||
        !TickerMode.valuesOf(context).enabled ||
        ModalRoute.isCurrentOf(context) == false;
    final active = widget.loadNative && !_reduce;
    final year = SitePalette.of(context).newYear;
    final showLive =
        active &&
        !_failed &&
        _ready &&
        !_opening &&
        (!_playing || _liveArrival);
    final fallbackNight = _playing && !showLive && (_ended || _night);
    final dismiss = tr('关闭', 'Close', '閉じる'),
        explore = tr('探索', 'Explore', '探す');
    final skip = siteTr(context, 'accessSkip');
    return PopScope(
      canPop: !_clear && !_playing,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_preview) {
          _closePreview();
        } else if (_entering) {
          _enterHub();
        } else if (_clear) {
          setState(() => _clear = false);
        }
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        // The sky extends behind system chrome in both day and night modes.
        value: SystemUiOverlayStyle.light.copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: Colors.transparent,
        ),
        child: Scaffold(
          backgroundColor: const Color(0xff19172e),
          body: LayoutBuilder(
            builder: (ctx, box) {
              final w = box.maxWidth, h = box.maxHeight;
              final short = h <= 485 && w > h;
              final compact = w <= 640;
              final edge = (w * .04).clamp(20.0, 88.0);
              final top = short
                  ? 8.0
                  : compact
                  ? 17.0
                  : (h * .056 - 22).clamp(16.0, 34.0);
              final bottom = short
                  ? 10.0
                  : compact
                  ? (h * .03).clamp(12.0, 26.0)
                  : (h * .054).clamp(22.0, 78.0);
              final centered = compact || (short && w < 1080);
              final space = math.max(1.0, w - edge * 2);
              final actionBottom = short
                  ? bottom + (centered ? 58.0 : 0)
                  : centered
                  ? math.max(bottom + 68, (h * .152).clamp(96.0, 156.0))
                  : (h * .112).clamp(70.0, 145.0);
              return Stack(
                fit: StackFit.expand,
                children: [
                  Image.asset(
                    shrinePoster(
                      w / math.max(1.0, h),
                      night: _night || fallbackNight,
                    ),
                    fit: BoxFit.cover,
                    excludeFromSemantics: true,
                    gaplessPlayback: true,
                  ),
                  if (active && !_failed && ShrineSurface.supported)
                    IgnorePointer(
                      ignoring: !showLive || _playing,
                      child: Opacity(
                        opacity: showLive ? 1 : .001,
                        child: ShrineSurface(
                          active: showLive,
                          paused: suspended || (_paused && !_playing),
                          night: _night,
                          arriving: _playing && _liveArrival,
                          ready: () {
                            if (mounted) setState(() => _ready = true);
                          },
                          failed: () {
                            if (mounted) {
                              setState(() {
                                _failed = true;
                                _ready = false;
                              });
                            }
                          },
                        ),
                      ),
                    ),
                  if (active &&
                      (_opening ||
                          (_playing && !showLive && !_ended && !_night)))
                    ShrineFilm(
                      key: ValueKey(_playing),
                      ending: _playing,
                      portrait: _portrait,
                      paused: suspended || (_paused && !_playing),
                      onDone: () {
                        if (!mounted) return;
                        if (_playing) {
                          setState(() => _ended = true);
                        } else {
                          _displayLake();
                        }
                      },
                    ),
                  if (_celebrate && _playing)
                    ShrineCelebration(progress: _film, still: !showLive),
                  if (!_clear && !_playing)
                    const IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: [0, .28, .61, 1],
                            colors: [
                              Color(0x65150e2c),
                              Colors.transparent,
                              Colors.transparent,
                              Color(0x6217122c),
                            ],
                          ),
                        ),
                      ),
                    ),
                  SafeArea(
                    child: Stack(
                      children: [
                        if (!_clear && !_playing) ...[
                          Positioned(
                            top: top,
                            left: edge,
                            width: math.min(
                              space * .50,
                              compact ? 138.0 : 164.0,
                            ),
                            height: 44,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: EditionBrand(
                                inverse: true,
                                small: compact,
                                seal: false,
                              ),
                            ),
                          ),
                          Positioned(
                            left: edge,
                            right: edge,
                            bottom: math.max(0.0, actionBottom - 7),
                            child: Center(
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxHeight: math.max(
                                    60.0,
                                    h - actionBottom - top - 46,
                                  ),
                                ),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: _enter(year && h > 330),
                                ),
                              ),
                            ),
                          ),
                        ],
                        if (!_clear)
                          Positioned(
                            right: edge,
                            top: top,
                            width: space * .49,
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: _preview
                                  ? _control(
                                      dismiss,
                                      Icons.close,
                                      _closePreview,
                                      text: dismiss,
                                    )
                                  : _entering
                                  ? _control(
                                      skip,
                                      Icons.fast_forward_outlined,
                                      _enterHub,
                                      text: skip,
                                      key: const Key('access-skip'),
                                    )
                                  : _control(
                                      explore,
                                      Icons.menu,
                                      _explore,
                                      text: explore,
                                      key: const Key('access-explore'),
                                    ),
                            ),
                          ),
                        if (!_playing)
                          Positioned(
                            bottom: bottom,
                            left: edge,
                            right: edge,
                            child: Align(
                              alignment: centered
                                  ? Alignment.center
                                  : Alignment.centerRight,
                              child: _tools(space, year),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
