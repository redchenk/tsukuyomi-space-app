import 'dart:ui' show AppExitResponse;

import '../../core/site_localization.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../site/site_icon.dart';
import '../site/edition_widgets.dart' show editionEdge;
import 'room_companion.dart';
import 'room_display.dart';
import 'room_entrance.dart';
import 'room_sheet.dart';

import 'package:flutter/services.dart';
import 'package:tsukuyomi_live2d/tsukuyomi_live2d.dart';
import 'package:tsukuyomi_studio_motion/tsukuyomi_studio_motion.dart';

import '../../core/models.dart';
import '../../core/room_files.dart';
import '../settings/room_memory_manager.dart';
import 'room_actions.dart';
import 'room_music.dart';
import 'room_navigation.dart';
import 'room_search.dart';
import '../../live2d/character_stage.dart';
import '../settings/settings_dialog.dart';
import '../site/login_dialog.dart';
import '../site/site_navigation.dart';
import 'room_controller.dart';
import 'room_panels.dart';
import 'room_style.dart';
import 'room_quick_setup.dart';
import 'room_help.dart';
import 'room_message_cache.dart';
import 'room_chat_view.dart';
import 'room_composer.dart';
import 'room_interaction.dart';
import 'room_selector.dart';
import '../agent/agent_panel.dart';
import '../agent/desktop_agent_controller.dart';

class RoomPage extends StatefulWidget {
  const RoomPage({
    super.key,
    required this.controller,
    this.loadNative = true,
    this.onToggleTheme,
    this.modelLoader,
    this.motionLoader,
    this.onNavigate,
  });
  final RoomController controller;
  final ValueChanged<String>? onNavigate;
  final bool loadNative;
  final VoidCallback? onToggleTheme;
  final Future<Live2DModel> Function()? modelLoader;
  final Future<StudioRuntime> Function()? motionLoader;
  @override
  State<RoomPage> createState() => _RoomPageState();
}

class _RoomPageState extends State<RoomPage> with WidgetsBindingObserver {
  final _stageKey = GlobalKey<CharacterStageState>();
  final _composerKey = GlobalKey<RoomComposerState>();
  final _messages = RoomMessageCache();
  final _interaction = RoomInteraction();
  final _ready = ValueNotifier<bool>(false);
  Object? _stageStamp;
  Widget? _stageWidget, _chatWidget, _conversationWidget, _navigationWidget;
  Object? _conversationStamp, _navigationStamp;
  bool? _chatMobile;
  late final RoomMusic _roomMusic;
  late final Listenable _sceneSources, _workspaceSources;
  late final bool _ownsMusic;
  String _panel = '聊天';
  String _imageScope = '';
  bool _quiet = false, _setupDismissed = false;
  DesktopAgentController? _agent;
  Map<String, IconData> get _roomTabs => {
    ..._tabs,
    if (desktopAgentSupported) 'Agent': Icons.auto_awesome,
  };
  RoomController get c => widget.controller;
  static const _tabs = <String, IconData>{
    '聊天': CupertinoIcons.chat_bubble,
    '日记': CupertinoIcons.book,
    '资料': CupertinoIcons.person,
    '便签': CupertinoIcons.doc_text,
  };
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final shared = SiteMusicScope.maybeOf(context);
    _ownsMusic = shared == null;
    _roomMusic = shared ?? RoomMusic(c);
    _sceneSources = Listenable.merge([c, _roomMusic]);
    _workspaceSources = Listenable.merge([c, _ready]);
    if (_ownsMusic) {
      c.registerBackgroundMusic(this, _roomMusic.suspend);
      unawaited(_roomMusic.load());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ready.dispose();
    _interaction.dispose();
    _messages.clear();
    _agent?.dispose();
    if (_ownsMusic) {
      c.unregisterBackgroundMusic(this);
      _roomMusic.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      c.resume();
    } else if (state == AppLifecycleState.detached) {
      unawaited(_agent?.shutdown().catchError((Object _) {}));
      c.pause();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      c.pause();
    }
  }

  @override
  Future<AppExitResponse> didRequestAppExit() async {
    try {
      await _agent?.shutdown();
    } catch (_) {
      // Exiting must still proceed if the local history cannot be saved.
    }
    return AppExitResponse.exit;
  }

  @override
  void didChangeMetrics() {
    _interaction.keyboardTransition();
  }

  void _settings() =>
      unawaited(showRoomSettings(context, c, onTheme: widget.onToggleTheme));
  void _help() => unawaited(
    showRoomHelp(context, c, onGo: _website, onDiary: () => _selectPanel('日记')),
  );
  void _account() {
    if (c.account != null && !c.sessionExpired && widget.onNavigate != null) {
      widget.onNavigate!('/user');
    } else {
      unawaited(showSiteLogin(context, c));
    }
  }

  void _notice(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
  Future<void> _website(String path) async {
    if (path == '/room') {
      _selectPanel('聊天');
      return;
    }
    if (widget.onNavigate != null) {
      widget.onNavigate!(path);
    } else {
      await navigateSite(context, c, path);
    }
  }

  Future<void> _newConversation() async {
    try {
      if (!c.canSend) return;
      if (!await roomConfirm(
        context,
        '开启新的对话？',
        '这会清空当前聊天和未生成日记的录制，已保存的日记与长期记忆会保留。',
      )) {
        return;
      }
      await c.startConversation(clearHistory: true);
      if (mounted && c.canSend) {
        setState(() {
          _panel = '聊天';
          _quiet = false;
        });
      }
    } catch (_) {
      if (mounted) _notice('新建会话失败，原对话已保留');
    }
  }

  void _endConversation() =>
      unawaited(endRoomConversation(context, c, () => _selectPanel('日记')));
  void _music() {
    unawaited(showRoomMusic(context, _roomMusic));
  }

  void _selectPanel(String panel) {
    if (panel == 'Agent' && _agent == null) {
      _agent = DesktopAgentController(c);
      unawaited(_agent!.restore());
    }
    setState(() {
      _panel = panel;
      _quiet = false;
    });
  }

  Future<void> _attach() async {
    final scope = c.scope;
    try {
      final image = await pickRoomImage();
      if (image != null && scope == c.scope) await c.attach(image);
    } catch (e) {
      if (mounted) _notice(e is ApiFailure ? e.message : '图片读取失败，请重新选择');
    }
  }

  Widget _image(Map<String, dynamic> image, {double height = 160}) {
    final data = '${image['dataUrl'] ?? ''}', url = '${image['url'] ?? ''}';
    Widget error(BuildContext context, Object error, StackTrace? stack) =>
        const SiteText('图片暂不可用');
    try {
      final origin = endpointUri(c.settings.siteUrl);
      final remote = origin.resolve(url);
      if (!data.startsWith('data:image/') &&
          !['https', 'http'].contains(remote.scheme)) {
        return const SiteText('图片地址不可用');
      }
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: data.startsWith('data:image/')
            ? Image.memory(
                _messages.image(data),
                height: height,
                cacheHeight: (height * MediaQuery.devicePixelRatioOf(context))
                    .ceil(),
                fit: BoxFit.contain,
                errorBuilder: error,
              )
            : Image.network(
                remote.toString(),
                headers: c.site.cookie == null || remote.origin != origin.origin
                    ? null
                    : {'Cookie': c.site.cookie!},
                height: height,
                cacheHeight: (height * MediaQuery.devicePixelRatioOf(context))
                    .ceil(),
                fit: BoxFit.contain,
                errorBuilder: error,
              ),
      );
    } catch (_) {
      return const SiteText('图片暂不可用');
    }
  }

  Widget _characterStage({
    required bool mobile,
    required bool keyboardOpen,
    required double chatWidth,
  }) {
    if (_imageScope != c.scope) {
      _imageScope = c.scope;
      _messages.clear();
    }
    final stamp = (
      c.scope,
      c.settings,
      c.voice,
      c.animation,
      c.workspace.currentWorld['city'],
      widget.loadNative,
      widget.modelLoader,
      widget.motionLoader,
      mobile,
      chatWidth,
      c.display.value,
      keyboardOpen,
      _roomMusic.index,
      _roomMusic.playing,
      _roomMusic.loading,
    );
    if (_stageStamp != stamp) {
      _stageStamp = stamp;
      _stageWidget = CharacterStage(
        key: _stageKey,
        chatWidth: chatWidth,
        display: c.display.value,
        inRoom: true,
        voice: c.voice,
        settings: c.settings,
        animation: c.animation,
        world: c.workspace.currentWorld,
        onWorld: () => unawaited(
          showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(
                '${siteTranslate(context, roomSceneNames[c.display.value.effectiveScene(RoomStyle(context).palette.season)] ?? '和室')} · ${siteTranslate(context, c.display.value.daylight(RoomStyle(context).dark) ? '白昼' : '月夜')}',
              ),
              content: AnimatedBuilder(
                animation: c.workspace,
                builder: (context, _) => Text(
                  '${c.workspace.currentWorld["city"] ?? "月读空间"}  ${c.workspace.currentWorld["temperature"] ?? ""}°\n${c.workspace.worldStatus}',
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    Navigator.pop(context);
                    _settings();
                  },
                  child: const SiteText('房间与角色设置'),
                ),
                TextButton(
                  onPressed: () => c.workspace.refreshWorld(),
                  child: const SiteText('刷新'),
                ),
                TextButton(
                  onPressed: () => c.workspace.refreshWorld(locate: true),
                  child: const SiteText('使用当前位置'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const SiteText('关闭'),
                ),
              ],
            ),
          ),
        ),
        loadNative: widget.loadNative,
        modelLoader: widget.modelLoader,
        motionLoader: widget.motionLoader,
        mobile: mobile,
        keyboardOpen: keyboardOpen,
        interacting: _interaction,
        onSettings: _settings,
        onVoiceSettings: () => showRoomSettings(
          context,
          c,
          section: 'tts',
          onTheme: widget.onToggleTheme,
        ),
        onMusic: _music,
        musicTitle: '${_roomMusic.tracks[_roomMusic.index]['title']}',
        musicPlaying: _roomMusic.playing,
        musicLoading: _roomMusic.loading,
        onMusicToggle: () async {
          await _roomMusic.toggle();
          if (mounted && _roomMusic.error.isNotEmpty) {
            _notice(_roomMusic.error);
          }
        },
        onReady: (value) {
          if (mounted) _ready.value = value;
        },
      );
    }
    return _stageWidget!;
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.keyK, meta: true): _search,
      const SingleActivator(LogicalKeyboardKey.keyK, control: true): _search,
    },
    child: RoomEntrance(
      display: c.display,
      enabled: widget.loadNative,
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        body: SafeArea(
          maintainBottomViewPadding: true,
          child: ListenableBuilder(
            listenable: c.display,
            builder: (ctx, _) => RoomDisplayScope(
              value: c.display.value,
              child: LayoutBuilder(
                builder: (context, box) {
                  final keyboard = MediaQuery.viewInsetsOf(context).bottom;
                  final width = box.maxWidth;
                  final mobile = width < 768;
                  final header = mobile ? 58.0 : 72.0;
                  final compact = box.maxHeight - keyboard < 275;
                  final rail = math.max(
                    editionEdge(width).clamp(0.0, 56.0),
                    (width - 1320) / 2,
                  );
                  final panelWidth = math
                      .min(540.0, (width - rail * 2 - 32) / 2.08)
                      .clamp(0.0, 540.0);
                  final display = c.display.value;
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      Positioned.fill(
                        top: header,
                        child: RoomSelector(
                          listenable: _sceneSources,
                          select: () => (
                            c.scope,
                            c.settings,
                            c.workspace.currentWorld['city'],
                            _roomMusic.index,
                            _roomMusic.playing,
                            _roomMusic.loading,
                          ),
                          builder: (_) => _characterStage(
                            mobile: mobile,
                            keyboardOpen: keyboard > 0,
                            chatWidth: mobile ? 0 : panelWidth + rail * .72,
                          ),
                        ),
                      ),
                      if (!_quiet || !mobile)
                        RoomSelector(
                          listenable: c,
                          select: () => (
                            c.scope,
                            c.visibleTurns.isNotEmpty,
                            c.sendingText.isNotEmpty,
                          ),
                          builder: (_) => RoomSheet(
                            mobile: mobile,
                            hasUser:
                                c.visibleTurns.isNotEmpty ||
                                c.sendingText.isNotEmpty,
                            chatWidth: panelWidth,
                            rail: rail,
                            keyboard: keyboard,
                            display: display,
                            header: _companionBar(mobile),
                            body: (small) => _panel == '聊天'
                                ? _conversation(
                                    mobile: mobile,
                                    keyboard: keyboard > 0 || small,
                                    short: small || box.maxHeight < 650,
                                  )
                                : mobile
                                ? _mobilePanel()
                                : _utilityPanel(),
                          ),
                        ),
                      if (mobile && _quiet)
                        Positioned(
                          right: 16,
                          top: header + 12,
                          child: Material(
                            color: RoomStyle(context).glass,
                            shape: const CircleBorder(),
                            child: _mobileTools(),
                          ),
                        ),
                      if (!compact)
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          height: header,
                          child: _navigation(mobile, width),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    ),
  );
  Widget _navigation(bool mobile, double width) {
    final stamp = (mobile, width, widget.onToggleTheme, widget.onNavigate);
    if (_navigationStamp != stamp) {
      _navigationStamp = stamp;
      _navigationWidget = RoomSelector(
        listenable: c,
        select: () => (
          c.loading,
          c.busy,
          c.generating,
          c.sessionExpired,
          c.account,
          c.sessionVerified,
        ),
        builder: (_) => RoomNavigation(
          mobile: mobile,
          width: width,
          onGo: (path) => path == '/room' ? _selectPanel('聊天') : _website(path),
          onSearch: _search,
          onSettings: _settings,
          onTheme: widget.onToggleTheme,
          onAccount: c.loading || c.busy || c.generating ? null : _account,
          accountLabel: c.sessionExpired
              ? '重新登录'
              : c.account?.displayName ?? '登录',
        ),
      );
    }
    return _navigationWidget!;
  }

  Widget _companionBar(bool mobile) => RoomSelector(
    listenable: _workspaceSources,
    select: () => (
      _ready.value,
      c.generating,
      c.account?.id,
      c.sessionExpired,
      c.canSend,
    ),
    builder: (ctx) {
      final p = RoomStyle(ctx);
      final online = _ready.value || c.display.value.character != 'live';
      Widget control(
        String label,
        String icon,
        VoidCallback? invoke, {
        bool selected = false,
      }) => IconButton(
        tooltip: siteTranslate(context, label),
        onPressed: invoke,
        style: IconButton.styleFrom(
          backgroundColor: selected ? p.accent.withValues(alpha: .09) : null,
          minimumSize: Size(mobile ? 44 : 34, mobile ? 44 : 38),
          fixedSize: Size(mobile ? 44 : 34, mobile ? 44 : 38),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        icon: SiteIcon(
          icon,
          size: mobile ? 19 : 16,
          color: selected ? p.accent : p.ink,
        ),
      );
      final size = mobile ? 34.0 : 42.0;
      final title = FittedBox(
        alignment: Alignment.centerLeft,
        fit: BoxFit.scaleDown,
        child: Row(
          children: [
            ClipOval(
              child: Image.asset(
                roomGuideAvatar,
                width: size,
                height: size,
                fit: BoxFit.cover,
                excludeFromSemantics: true,
              ),
            ),
            SizedBox(width: mobile ? 10 : 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                SiteText(
                  '八千代房间',
                  style: TextStyle(
                    color: p.ink,
                    fontSize: mobile ? 16 : 19,
                    fontWeight: FontWeight.w700,
                    height: 1.4,
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: online ? p.accent : const Color(0xffed8585),
                      ),
                      child: const SizedBox.square(dimension: 7),
                    ),
                    const SizedBox(width: 6),
                    SiteText(
                      c.generating ? '正在认真回应你…' : '在这里，陪着你',
                      style: TextStyle(
                        fontSize: mobile ? 11 : 12,
                        color: p.dark
                            ? const Color(0xffd0d6e3)
                            : const Color(0xff435266),
                        height: 1.6,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      );
      return Container(
        height: mobile ? 67 : 82,
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: p.dark ? Colors.white12 : const Color(0x30324e6b),
            ),
          ),
        ),
        child: LayoutBuilder(
          builder: (_, box) {
            final condensed = !mobile && box.maxWidth < 403;
            final day = c.display.value.daylight(p.dark);
            return Row(
              children: [
                Expanded(
                  child: Align(alignment: Alignment.centerLeft, child: title),
                ),
                if (mobile || condensed) ...[
                  if (mobile)
                    control(
                      '房间环境',
                      day ? 'sun' : 'moon',
                      () => _stageKey.currentState?.showScene(),
                    ),
                  _mobileTools(),
                ] else ...[
                  for (final tab in const {
                    '聊天': 'message',
                    '日记': 'book',
                    '资料': 'user',
                    '便签': 'note',
                  }.entries)
                    control(
                      tab.key,
                      tab.value,
                      () => _selectPanel(tab.key),
                      selected: _panel == tab.key,
                    ),
                  if (desktopAgentSupported)
                    control(
                      'Agent',
                      'bot',
                      () => _selectPanel('Agent'),
                      selected: _panel == 'Agent',
                    ),
                  control('开始使用与发现功能', 'helpCircle', _help),
                  control(
                    '好感度',
                    'heart',
                    () => showRoomRelationship(context, c),
                  ),
                ],
                control('房间设置', 'settings', _settings),
              ],
            );
          },
        ),
      );
    },
  );
  Widget _mobileTools() {
    final p = RoomStyle(context);
    return SizedBox.square(
      dimension: 44,
      child: PopupMenuButton<String>(
        tooltip: siteTranslate(context, '房间功能'),
        offset: const Offset(0, 54),
        icon: SiteIcon('message', size: 20, color: p.ink),
        onSelected: (v) {
          if (_roomTabs.containsKey(v)) {
            _selectPanel(v);
          } else if (v == 'help') {
            _help();
          } else if (v == 'new') {
            _newConversation();
          } else if (v == 'history') {
            _history();
          } else if (v == 'quiet') {
            setState(() => _quiet = !_quiet);
          } else if (v == 'character') {
            _stageKey.currentState?.showRoomControls();
          } else if (v == 'growth') {
            _website('/growth');
          } else if (v == 'relationship') {
            showRoomRelationship(context, c);
          } else if (v == 'music') {
            _music();
          } else if (v == 'end') {
            _endConversation();
          }
        },
        itemBuilder: (_) => [
          const PopupMenuItem<String>(
            value: 'help',
            child: SiteText('开始使用与发现功能'),
          ),
          const PopupMenuItem<String>(
            enabled: false,
            child: SiteText('这一刻，慢慢聊'),
          ),
          PopupMenuItem(
            value: 'new',
            enabled: c.canSend,
            child: const SiteText('新建会话'),
          ),
          const PopupMenuItem(value: 'history', child: SiteText('查看对话开头')),
          for (final e in _roomTabs.entries)
            PopupMenuItem(
              value: e.key,
              child: Row(
                children: [
                  Icon(e.value, size: 18),
                  const SizedBox(width: 12),
                  SiteText(e.key),
                ],
              ),
            ),
          const PopupMenuItem(value: 'music', child: SiteText('房间音乐')),
          const PopupMenuItem(value: 'character', child: SiteText('角色与音乐')),
          const PopupMenuItem(value: 'growth', child: SiteText('月契成长')),
          const PopupMenuItem(value: 'relationship', child: SiteText('好感度')),
          PopupMenuItem(value: 'quiet', child: Text(_quiet ? '返回聊天' : '安静陪伴')),
          const PopupMenuItem(value: 'end', child: SiteText('结束聊天')),
        ],
      ),
    );
  }

  Widget _utilityPanel() => RoomSelector(
    listenable: c,
    select: () => c.scope,
    builder: (_) => _utilityPanelBody(),
  );

  Widget _utilityPanelBody() => _panel == 'Agent'
      ? AgentPanel(controller: _agent!, onGo: (path) => _website(path))
      : RoomUtilityPanel(
          key: ValueKey('${c.scope}:$_panel'),
          panel: _panel,
          controller: c,
          onSettings: _settings,
          onOpenWebsite: () => _website('/room'),
        );
  Widget _mobilePanel() {
    final p = RoomStyle(context);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: p.line),
      ),
      child: Column(
        children: [
          Row(
            children: [
              SiteText(_panel, style: const TextStyle(fontSize: 18)),
              const Spacer(),
              IconButton(
                tooltip: siteTranslate(context, '返回聊天'),
                onPressed: () => _selectPanel('聊天'),
                icon: const Icon(CupertinoIcons.xmark, size: 18),
              ),
            ],
          ),
          Expanded(child: _utilityPanel()),
        ],
      ),
    );
  }

  Widget _conversation({
    required bool mobile,
    bool keyboard = false,
    bool short = false,
  }) {
    final stamp = (
      mobile,
      keyboard,
      short,
      _setupDismissed,
      c.display.value,
      Theme.of(context),
    );
    if (_conversationStamp != stamp) {
      _conversationStamp = stamp;
      _conversationWidget = RoomSelector(
        listenable: c,
        select: () => (
          c.scope,
          c.account?.id,
          c.sessionVerified,
          c.sessionExpired,
          c.loading,
          c.settings.demo,
          c.settings.model,
          c.visibleTurns.isEmpty,
          c.generating,
          c.error,
          c.draft.isNotEmpty,
          c.attachment,
          c.canSend,
        ),
        builder: (_) =>
            _conversationBody(mobile: mobile, keyboard: keyboard, short: short),
      );
    }
    return _conversationWidget!;
  }

  Widget _conversationBody({
    required bool mobile,
    required bool keyboard,
    required bool short,
  }) {
    final turns = c.visibleTurns;
    final p = RoomStyle(context);
    final needsSetup =
        !c.loading && !c.settings.demo && c.settings.model.trim().isEmpty;
    return Column(
      children: [
        if (!mobile &&
            !keyboard &&
            !short &&
            c.account != null &&
            c.sessionVerified &&
            !c.sessionExpired)
          RoomGrowthLink(
            key: ValueKey(c.scope),
            controller: c,
            open: () => _website('/growth'),
          ),
        if (!mobile && turns.isNotEmpty && !keyboard)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                TextButton.icon(
                  onPressed: _history,
                  icon: const SiteIcon('history', size: 15),
                  label: const SiteText('查看对话历史'),
                ),
                TextButton.icon(
                  onPressed: c.canSend ? _newConversation : null,
                  icon: const SiteIcon('squarePen', size: 15),
                  label: const SiteText('新建会话'),
                ),
              ],
            ),
          ),
        if (needsSetup && !keyboard && (_setupDismissed || turns.isNotEmpty))
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              style: TextButton.styleFrom(
                backgroundColor: p.glass,
                foregroundColor: p.ink,
              ),
              onPressed: () => showRoomSettings(context, c, guidedSetup: true),
              icon: const Icon(Icons.tune, size: 18),
              label: const SiteText('配置聊天模型'),
            ),
          ),
        Expanded(
          child: needsSetup && !_setupDismissed && turns.isEmpty
              ? Padding(
                  padding: EdgeInsets.zero,
                  child: RoomQuickSetup(
                    inRoom: true,
                    mobile: mobile,
                    controller: c,
                    onDiscover: _help,
                    onDismiss: () => setState(() => _setupDismissed = true),
                  ),
                )
              : c.loading && turns.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : turns.isEmpty && !c.generating
              ? _welcome(mobile: mobile, short: short || keyboard)
              : _chat(mobile),
        ),
        if (c.error.isNotEmpty)
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: mobile ? 16 : 0,
              vertical: 4,
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: p.glass,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(CupertinoIcons.info_circle, size: 14, color: p.accent),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      c.error,
                      style: TextStyle(fontSize: 12, color: p.ink),
                    ),
                  ),
                  if (c.interruptedReply.isNotEmpty)
                    IconButton(
                      tooltip: '查看未完成的回复',
                      icon: const Icon(Icons.notes_outlined),
                      onPressed: () => showModalBottomSheet<void>(
                        context: context,
                        useSafeArea: true,
                        showDragHandle: true,
                        builder: (_) => ListView(
                          shrinkWrap: true,
                          padding: const EdgeInsets.all(20),
                          children: [
                            const SiteText('未完成的回复'),
                            const SizedBox(height: 12),
                            SelectableText(c.interruptedReply),
                          ],
                        ),
                      ),
                    ),
                  if (c.canRetryReply &&
                      c.settings.usesOfficialApi &&
                      c.replyFailureStatus == 402)
                    TextButton(
                      onPressed: () => _website('/payments'),
                      child: const SiteText('支付中心'),
                    )
                  else if (c.canRetryReply &&
                      c.settings.usesOfficialApi &&
                      c.replyFailureStatus == 401)
                    TextButton(
                      onPressed: () => showSiteLogin(context, c),
                      child: const SiteText('登录'),
                    )
                  else if (c.canRetryReply &&
                      const [
                        400,
                        401,
                        403,
                        404,
                        422,
                      ].contains(c.replyFailureStatus))
                    TextButton(
                      onPressed: _settings,
                      child: const SiteText('聊天设置'),
                    )
                  else if (c.canRetryReply)
                    TextButton(
                      onPressed: c.retryReply,
                      child: const SiteText('重试'),
                    ),
                ],
              ),
            ),
          ),
        if (!keyboard &&
            turns.isEmpty &&
            !c.generating &&
            c.display.value.quick)
          _suggestions(mobile),
        if (c.attachment != null)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                _image(c.attachment!, height: 64),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${c.attachment!['name']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  tooltip: siteTranslate(context, '移除图片'),
                  onPressed: c.canSend ? () => c.attach(null) : null,
                  icon: const Icon(CupertinoIcons.xmark),
                ),
              ],
            ),
          ),
        Padding(
          key: const ValueKey('room-composer-slot'),
          padding: EdgeInsets.symmetric(horizontal: mobile ? 16 : 0),
          child: RoomComposer(
            key: _composerKey,
            controller: c,
            mobile: mobile,
            onAttach: () => unawaited(_attach()),
            onTyping: _interaction.typing,
          ),
        ),
        if (!mobile && !keyboard)
          RoomSelector(
            listenable: c,
            select: () =>
                (c.settings.demo, c.syncStatus, c.account, c.generating),
            builder: (_) => Padding(
              padding: const EdgeInsets.only(top: 7),
              child: Row(
                children: [
                  IconButton(
                    tooltip: siteTranslate(context, '结束聊天'),
                    onPressed: _endConversation,
                    style: IconButton.styleFrom(
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      minimumSize: const Size(24, 24),
                      padding: const EdgeInsets.all(3),
                    ),
                    icon: const Icon(CupertinoIcons.book, size: 12),
                  ),
                  Expanded(
                    child: Text(
                      c.settings.demo ? '离线演示 · 仅保存在本机' : c.syncStatus,
                      style: TextStyle(
                        fontSize: 9,
                        height: 1.15,
                        color: p.muted,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (c.account != null)
                    IconButton(
                      tooltip: siteTranslate(context, '同步会话'),
                      onPressed: c.generating ? null : c.sync,
                      icon: const Icon(
                        CupertinoIcons.arrow_2_circlepath,
                        size: 14,
                      ),
                    ),
                  Flexible(
                    child: SiteText(
                      'AI 角色对话 · 请理性判断生成内容',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 8, color: p.muted),
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (mobile && c.settings.demo && keyboard)
          const Padding(
            padding: EdgeInsets.only(top: 3),
            child: SiteText(
              '离线演示',
              style: TextStyle(fontSize: 9, color: Colors.white70),
            ),
          ),
      ],
    );
  }

  Widget _chat(bool mobile) {
    if (_chatWidget == null || _chatMobile != mobile) {
      _chatMobile = mobile;
      _chatWidget = RoomChatView(
        controller: c,
        mobile: mobile,
        onNavigate: _website,
        onNotice: _notice,
        onScrollActivity: _interaction.scrolling,
      );
    }
    return _chatWidget!;
  }

  Widget _welcome({required bool mobile, required bool short}) => RoomSelector(
    listenable: _workspaceSources,
    select: () => (c.canSend, c.settings.demo, _ready.value),
    builder: (_) => _welcomeBody(mobile: mobile, short: short),
  );

  Widget _welcomeBody({required bool mobile, required bool short}) =>
      RoomOpeningLines(controller: c, mobile: mobile, onDiscover: _help);
  Widget _suggestions(bool mobile) {
    final p = RoomStyle(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        mobile ? 12 : 0,
        0,
        mobile ? 12 : 0,
        mobile ? 10 : 12,
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (final text in ['想去川床散步', '聊聊彩叶', '辉夜在做什么', '今天有点累'])
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: OutlinedButton(
                  onPressed: () {
                    _composerKey.currentState?.fillDraft(
                      siteTranslate(context, text),
                    );
                  },
                  style: OutlinedButton.styleFrom(
                    backgroundColor: p.dark
                        ? const Color(0xda131c32)
                        : const Color(0xebffffff),
                    foregroundColor: p.ink,
                    side: BorderSide(color: p.line),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    minimumSize: Size(0, mobile ? 32 : 35),
                  ),
                  child: SiteText(
                    text,
                    style: TextStyle(fontSize: mobile ? 12 : 13),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _history() => showDialog<void>(
    context: context,
    builder: (context) => Dialog(
      child: SizedBox(
        width: 580,
        height: MediaQuery.sizeOf(context).height * .75,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              Row(
                children: [
                  const SiteText('对话历史', style: TextStyle(fontSize: 20)),
                  const Spacer(),
                  IconButton(
                    tooltip: siteTranslate(context, '关闭'),
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(CupertinoIcons.xmark),
                  ),
                ],
              ),
              Expanded(
                child: RoomChatHistoryView(
                  controller: c,
                  mobile:
                      MediaQuery.sizeOf(context).width <= RoomStyle.breakpoint,
                  onNavigate: _website,
                  onNotice: _notice,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  void _search() => unawaited(showRoomSearch(context, c, _website));
}
