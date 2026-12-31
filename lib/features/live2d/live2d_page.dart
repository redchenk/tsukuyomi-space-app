import 'dart:convert';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:tsukuyomi_live2d/tsukuyomi_live2d.dart';
import 'package:tsukuyomi_studio_motion/tsukuyomi_studio_motion.dart';

import '../../core/llm_client.dart';
import '../../core/room_archive.dart';
import '../../core/room_reference.dart';
import '../../core/site_localization.dart';
import '../../core/site_theme.dart';
import '../site/site_widgets.dart';
import 'studio_controls.dart';
import '../../live2d/character_stage.dart';
import '../room/room_display.dart';
import '../../live2d/live2d_semantics.dart';
import '../room/room_controller.dart';
import '../site/native_site_shell.dart';
import 'live2d_director_controller.dart';

class Live2DPage extends StatefulWidget {
  const Live2DPage({
    super.key,
    required this.controller,
    this.path = '/live2d',
    required this.onGo,
    this.onTheme,
    this.loadNative = true,
    this.modelLoader,
    this.motionLoader,
    this.director,
    this.directorChat,
  });
  final RoomController controller;
  final String path;
  final ValueChanged<String> onGo;
  final VoidCallback? onTheme;
  final bool loadNative;
  final Future<Live2DModel> Function()? modelLoader;
  final Future<StudioRuntime> Function()? motionLoader;
  final Live2DDirectorController? director;
  final ChatService? directorChat;
  @override
  State<Live2DPage> createState() => _Live2DPageState();
}

class _Live2DPageState extends State<Live2DPage> with WidgetsBindingObserver {
  late final Live2DDirectorController d;
  final _stageKey = GlobalKey<CharacterStageState>();
  final _advancedKey = GlobalKey();
  late final StudioControls ctrl;
  bool _failed = false, _directorOpen = false, _logOpen = false;
  int _rehearsals = 0;
  SitePalette get p => SitePalette.of(context);
  String local((String, String, String) copy) =>
      switch (SiteLocaleScope.maybeOf(context)?.language) {
        'ja' => copy.$3,
        'en' => copy.$2,
        _ => copy.$1,
      };
  String get _directorTitle =>
      local(('演出控制', 'Performance controls', '演出コントロール'));
  bool get _portraitOnly => _failed || (!widget.loadNative && !canAct);
  String get _liveLabel => d.error.isNotEmpty
      ? 'ERROR'
      : !d.running
      ? 'OFF AIR'
      : d.status == 'thinking'
      ? 'THINKING'
      : d.status == 'speaking'
      ? 'SPEAKING'
      : 'ON AIR';
  bool _localized = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_localized) {
      _localized = true;
      _prompt.text = local((
        '向观众打个招呼，露出明亮的笑容。',
        'Say hello to the audience and smile.',
        '観客に明るい笑顔で挨拶して。',
      ));
      if (widget.director == null) {
        _topic.text = d.topic = local((
          '八千代的深夜电台',
          'Yachiyo after midnight',
          'ヤチヨの深夜ラジオ',
        ));
      }
    }
  }

  bool? _rehearsalDay;
  final _prompt = TextEditingController(text: '向观众打个招呼，选择明亮的表情和自然的动作。'),
      _topic = TextEditingController(),
      _audience = TextEditingController(),
      _json = TextEditingController(
        text: '{\n  "expression": "smile",\n  "actions": [{"type": "head_tilt", "side": "left", "duration": 1.2}],\n  "durationMs": 3000\n}',
      );
  bool _ready = false, _streaming = true;
  String _commandError = '', _actionNotice = '';
  bool get canAct => !_failed && (_ready || d.animation.ready);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    d =
        widget.director ??
        Live2DDirectorController(widget.controller, chat: widget.directorChat);
    _topic.text = d.topic;
    ctrl = StudioControls(widget.controller.storage);
    unawaited(ctrl.restore());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) d.stop();
  }

  void _act(Map<String, dynamic> command) {
    try {
      d.animation.custom(command);
      setState(() {
        _commandError = '';
        _actionNotice = '动作指令已发送';
      });
    } catch (e) {
      setState(() => _commandError = '$e');
    }
  }

  void _sendAudience() {
    d.sendAudience(_audience.text);
    _audience.clear();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ctrl.dispose();
    if (widget.director == null) {
      d.dispose();
    } else {
      d.stop();
    }
    for (final field in [_prompt, _topic, _audience, _json]) {
      field.dispose();
    }
    super.dispose();
  }

  Widget _controls() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Wrap(
        spacing: 10,
        runSpacing: 8,
        children: [
          IconButton(
            tooltip: siteTranslate(context, '保存角色截图'),
            onPressed: () => _stageKey.currentState?.saveStageImage(),
            icon: const Icon(Icons.camera_alt_outlined),
          ),
          IconButton(
            tooltip: siteTranslate(context, '全屏角色舞台'),
            onPressed: () => _stageKey.currentState?.openStage(),
            icon: const Icon(Icons.fullscreen),
          ),
          IconButton(
            tooltip: siteTranslate(context, '角色状态'),
            onPressed: () => _stageKey.currentState?.showModelDiagnostics(),
            icon: const Icon(Icons.assessment_outlined),
          ),
          TextButton.icon(
            onPressed: canAct
                ? () {
                    _stageKey.currentState?.toggleStageMotion();
                    setState(() {});
                  }
                : null,
            icon: Icon(_paused ? Icons.play_arrow : Icons.pause),
            label: SiteText(_paused ? '继续动作' : '暂停动作'),
          ),
        ],
      ),
      if (d.showLog.isNotEmpty)
        ExpansionTile(
          initiallyExpanded: true,
          title: const SiteText('直播记录'),
          children: [
            for (final line in d.showLog)
              ListTile(
                title: Text(
                  line['role'] == 'yachiyo'
                      ? 'Yachiyo'
                      : line['role'] == 'audience'
                      ? 'Chat'
                      : 'System',
                ),
                subtitle: Text(
                  '${line['text']}',
                  style: const TextStyle(height: 1.7),
                ),
              ),
          ],
        ),
      NativeSiteSection(
        title: '直播导演',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('live2d-topic'),
              controller: _topic,
              onChanged: (text) => d.topic = text,
              decoration: InputDecoration(
                labelText: siteTranslate(context, '直播主题'),
              ),
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const SiteText('自动语音'),
              value: d.autoVoice,
              onChanged: (value) => setState(() => d.autoVoice = value),
            ),
            FilledButton.icon(
              key: const Key('live2d-director'),
              onPressed: d.running
                  ? d.stop
                  : canAct && !d.loading
                  ? d.start
                  : null,
              icon: Icon(d.running ? Icons.stop : Icons.play_arrow),
              label: Text(
                d.running
                    ? local(('停止', 'Stop', '停止'))
                    : local(('开始演出', 'Start', '開始')),
              ),
            ),
            const SizedBox(height: 18),
            TextField(
              key: const Key('live2d-audience'),
              controller: _audience,
              onSubmitted: (_) => _sendAudience(),
              maxLength: 500,
              decoration: InputDecoration(
                labelText: siteTranslate(context, '观众留言'),
              ),
            ),
            OutlinedButton.icon(
              onPressed: _sendAudience,
              icon: const Icon(Icons.send_outlined),
              label: const SiteText('加入观众队列'),
            ),
            if (d.audienceQueue.isNotEmpty)
              Text(
                siteTr(
                  context,
                  'nativeLive2DAudienceQueue',
                  fallback: '{count} 条留言等待回应',
                  params: {'count': d.audienceQueue.length},
                ),
              ),
            if (d.error.isNotEmpty)
              Text(
                d.error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (d.speechError.isNotEmpty)
              Text(
                d.speechError,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
      NativeSiteSection(
        title: '全部表情与动作',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final item in RoomReference.rows('expressions'))
                  OutlinedButton(
                    onPressed: canAct
                        ? () => _act({
                            'expression': item['id'],
                            'durationMs': 4200,
                          })
                        : null,
                    child: Text('${item['label']}'),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final item in Live2DSemantics.actions)
                  OutlinedButton(
                    onPressed: canAct
                        ? () => _act({
                            'actions': [
                              {'type': item['id'], 'intensity': .85},
                            ],
                            'durationMs': 2600,
                          })
                        : null,
                    child: Text('${item['label']}'),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  onPressed: canAct
                      ? () => _act({
                          'sequence': [
                            {
                              'expression': 'smile',
                              'bodyPose': 'bounce',
                              'durationMs': 2300,
                            },
                            {
                              'expression': 'bsmile',
                              'bodyPose': 'lean_in',
                              'delayMs': 180,
                              'durationMs': 2600,
                            },
                            {
                              'expression': 'neutral',
                              'bodyPose': 'sway',
                              'delayMs': 180,
                              'durationMs': 2200,
                            },
                          ],
                        })
                      : null,
                  child: const SiteText('打招呼'),
                ),
                OutlinedButton(
                  onPressed: canAct && d.caption.isNotEmpty && !d.loading
                      ? d.speakCaption
                      : null,
                  child: const SiteText('朗读字幕'),
                ),
                OutlinedButton(
                  onPressed: d.animation.clear,
                  child: const SiteText('清空动作队列'),
                ),
              ],
            ),
          ],
        ),
      ),
      NativeSiteSection(
        title: '单次 LLM 导演',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('live2d-prompt'),
              controller: _prompt,
              maxLines: 3,
              maxLength: 4000,
              decoration: InputDecoration(
                labelText: siteTranslate(context, '让模型控制 Live2D'),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const SiteText('流式导演'),
              subtitle: const SiteText('BEAT / VOICE / CONTROL'),
              value: _streaming,
              onChanged: d.loading
                  ? null
                  : (value) => setState(() => _streaming = value),
            ),
            FilledButton(
              key: const Key('live2d-perform'),
              onPressed: canAct && !d.loading
                  ? () => d.perform(_prompt.text, streaming: _streaming)
                  : null,
              child: SiteText(d.loading ? '正在思考…' : '执行 LLM 指令'),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                TextButton(
                  onPressed: d.loading ? d.stop : null,
                  child: const SiteText('停止请求'),
                ),
                TextButton(
                  onPressed: d.clearHistory,
                  child: const SiteText('清除导演历史'),
                ),
                TextButton(
                  onPressed: () => widget.onGo('/room/settings'),
                  child: const SiteText('模型与语音设置'),
                ),
              ],
            ),
            if (d.loading) const LinearProgressIndicator(),
            if (d.intent.isNotEmpty)
              ExpansionTile(
                title: const SiteText('ACT · 实际执行指令'),
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: SelectableText(
                      const JsonEncoder.withIndent('  ').convert(d.intent),
                    ),
                  ),
                ],
              ),
            if (d.raw.isNotEmpty)
              ExpansionTile(
                title: const SiteText('模型原始输出'),
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: SelectableText(d.raw),
                  ),
                ],
              ),
          ],
        ),
      ),
      NativeSiteSection(
        title: '参数 JSON',
        subtitle: '支持 expressionMix、actions、parameters、sequence 和 interruptPolicy。未知参数不会写入模型。',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('live2d-json'),
              controller: _json,
              minLines: 5,
              maxLines: 14,
              decoration: InputDecoration(
                labelText: siteTranslate(context, 'Live2D JSON 指令'),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: canAct ? () => _applyJson() : null,
              child: const SiteText('应用 JSON'),
            ),
            if (_commandError.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  _commandError,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ExpansionTile(
              title: const SiteText('可控 Cubism 参数'),
              children: [
                for (final item in jsonRows(
                  RoomReference.map('live2d')['parameterControls'],
                ))
                  ListTile(
                    title: Text('${item['id']}'),
                    subtitle: Text(
                      '${item['label']} · ${item['min']}…${item['max']}',
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    ],
  );
  void _applyJson() {
    try {
      final value = jsonDecode(_json.text);
      d.animation.custom(value);
      setState(() => _commandError = '');
    } catch (e) {
      setState(() => _commandError = 'JSON 指令无效：$e');
    }
  }

  bool get _paused => _stageKey.currentState?.paused ?? false;
  void _preview({String? face, String? pose}) {
    if (!canAct) return;
    if (face != null) ctrl.expression = face;
    if (pose != null) ctrl.pose = pose;
    ctrl.remember();
    try {
      if (_paused) _stageKey.currentState?.toggleStageMotion();
      d.animation.custom(ctrl.command(faceOnly: face != null));
      setState(() {
        _rehearsals++;
        _commandError = '';
        _actionNotice = face != null
            ? '已发送表情指令'
            : ctrl.pose == 'nod'
            ? '点头指令已发送'
            : '动作指令已发送';
      });
    } catch (_) {
      setState(() => _actionNotice = '动作暂时不可用，请重试。');
    }
  }

  Widget _glass(Widget child, {bool caption = false}) => Material(
    color: caption ? const Color(0xcf10162c) : const Color(0x8013162e),
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(caption ? 15 : 40),
      side: const BorderSide(color: Color(0x33ffffff)),
    ),
    child: DefaultTextStyle.merge(
      style: const TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w500,
        color: Colors.white,
        height: 1.5,
      ),
      child: child,
    ),
  );
  Widget _skyButton(
    IconData icon,
    String hint,
    VoidCallback? onTap, {
    Key? key,
  }) => IconButton(
    key: key,
    tooltip: siteTranslate(context, hint),
    icon: Icon(icon, size: 19),
    onPressed: onTap,
    style: IconButton.styleFrom(
      foregroundColor: Colors.white,
      disabledForegroundColor: Colors.white38,
      fixedSize: const Size.square(41),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
  );
  Widget _rehearsalStage(bool mobile) {
    final display = widget.controller.display.studio;
    final day = _rehearsalDay ?? display.daylight(p.dark);
    final scene =
        const {
          'classic': '和室',
          'spring': '樱花',
          'summer': '夏日',
          'autumn': '红叶',
          'winter': '冬雪',
        }[display.effectiveScene(p.season)] ??
        '和室';
    final gap = mobile ? 12.0 : 18.0;
    return Stack(
      fit: StackFit.expand,
      children: [
        CharacterStage(
          key: _stageKey,
          display: _rehearsalDay == null
              ? display
              : RoomDisplay.read({
                  ...display.toJson(),
                  'sky': day ? 'day' : 'night',
                }, studio: true),
          voice: widget.controller.voice,
          animation: d.animation,
          settings: widget.controller.settings,
          loadNative: widget.loadNative,
          modelLoader: widget.modelLoader,
          motionLoader: widget.motionLoader,
          rehearsalScale: ctrl.scale / 100,
          onReady: (ready) {
            if (mounted) {
              setState(() {
                _failed = false;
                _ready = ready;
              });
            }
          },
          onLoadError: () {
            if (mounted) {
              setState(() {
                _failed = true;
                _ready = false;
              });
            }
          },
          mobile: mobile,
          onSettings: () => widget.onGo('/room/settings?section=debug'),
          onVoiceSettings: () => widget.onGo('/room/settings?tab=voice'),
        ),
        Positioned(
          top: gap,
          left: gap,
          right: gap,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: _glass(
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: mobile ? 11 : 14,
                      vertical: mobile ? 6 : 8,
                    ),
                    child: Text(
                      '${siteTranslate(context, scene)} · ${siteTranslate(context, day ? '白昼' : '月夜')}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: mobile ? 12 : 14),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              _glass(
                _skyButton(
                  day ? Icons.dark_mode_outlined : Icons.wb_sunny_outlined,
                  day ? '预览夜景' : '预览日景',
                  () => setState(() => _rehearsalDay = !day),
                  key: const Key('rehearsal-lighting'),
                ),
              ),
            ],
          ),
        ),
        Positioned(
          bottom: 20,
          left: 5,
          right: 5,
          child: Center(
            child: _glass(
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _skyButton(
                    Icons.remove,
                    '缩小模型',
                    ctrl.scale > 66 ? () => ctrl.zoom(ctrl.scale - 8) : null,
                  ),
                  TextButton(
                    onPressed: () => ctrl.zoom(100),
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                    ),
                    child: Tooltip(
                      message: siteTranslate(context, '复位模型'),
                      child: Text('${ctrl.scale}%'),
                    ),
                  ),
                  _skyButton(
                    Icons.add,
                    '放大模型',
                    ctrl.scale < 145 ? () => ctrl.zoom(ctrl.scale + 8) : null,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_failed ||
            d.caption.isNotEmpty ||
            d.running ||
            d.showLog.isNotEmpty)
          Positioned(
            bottom: 76,
            left: 18,
            right: 18,
            child: Center(
              child: _glass(
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: mobile ? 121 : 182),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: _failed
                        ? Wrap(
                            runSpacing: 5,
                            spacing: 10,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              const SiteText('角色加载失败，已切换到静态预览。'),
                              TextButton(
                                key: const Key('live2d-retry'),
                                style: TextButton.styleFrom(
                                  foregroundColor: Colors.white,
                                ),
                                onPressed: () {
                                  setState(() => _failed = false);
                                  _stageKey.currentState?.retryModel();
                                },
                                child: const SiteText('重试'),
                              ),
                            ],
                          )
                        : Semantics(
                            liveRegion: true,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '$_liveLabel · ${d.turn}',
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12,
                                  ),
                                ),
                                if (d.caption.isNotEmpty)
                                  SelectableText(
                                    d.caption,
                                    key: const Key('live2d-caption'),
                                    style: const TextStyle(
                                      fontSize: 16,
                                      color: Colors.white,
                                      height: 1.6,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                  ),
                ),
                caption: true,
              ),
            ),
          ),
      ],
    );
  }

  Widget _choices(
    Map<String, (String, String, String)> values, {
    bool expression = false,
  }) => LayoutBuilder(
    builder: (ctx, b) {
      final large = MediaQuery.textScalerOf(context).scale(14) > 18;
      final width = (b.maxWidth - 24) / 4;
      final count = width < (large ? 85 : 52) ? 2 : 4;
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final entry in values.entries)
            Builder(
              builder: (context) {
                final selected =
                    entry.key == (expression ? ctrl.expression : ctrl.pose);
                return Semantics(
                  selected: selected,
                  child: SizedBox(
                    width: (b.maxWidth - 8 * (count - 1)) / count,
                    child: TextButton(
                      key: Key('studio-${entry.key}'),
                      onPressed: canAct
                          ? () => expression
                                ? _preview(face: entry.key)
                                : _preview(pose: entry.key)
                          : null,
                      style: TextButton.styleFrom(
                        backgroundColor: selected ? p.selected : p.soft,
                        foregroundColor: selected ? p.accent : p.muted,
                        disabledForegroundColor: p.muted.withValues(alpha: .65),
                        minimumSize: const Size(0, 41),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 9,
                        ),
                      ),
                      child: Text(
                        local(entry.value),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      );
    },
  );
  TextStyle get _labelStyle => TextStyle(
    fontSize: 15,
    height: 1.48,
    fontWeight: FontWeight.w600,
    color: p.ink,
  );
  Widget _slider(bool strength) {
    final title = siteTranslate(context, strength ? '动作强度' : '表情持续时间');
    final value = strength
        ? '${ctrl.intensity}%'
        : '${(ctrl.hold / 1000).toStringAsFixed(1)} ${siteTranslate(context, '秒')}';
    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          child: Wrap(
            spacing: 5,
            runSpacing: 4,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text(title, style: _labelStyle),
              Text(
                value,
                style: TextStyle(
                  color: p.accent,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        Semantics(
          label: title,
          child: SizedBox(
            height: 39,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 4,
                activeTrackColor: p.accent,
                inactiveTrackColor: p.line,
                thumbColor: p.accent,
                tickMarkShape: SliderTickMarkShape.noTickMark,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
              ),
              child: Slider(
                key: Key(strength ? 'studio-intensity' : 'studio-duration'),
                min: strength ? 10 : 1000,
                max: strength ? 100 : 8000,
                divisions: strength ? 90 : 35,
                value: (strength ? ctrl.intensity : ctrl.hold).toDouble(),
                label: value,
                onChanged: (v) => strength
                    ? ctrl.adjust(strength: v.round())
                    : ctrl.adjust(duration: v.round()),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _panel(bool compact) => SiteCard(
    padding: EdgeInsets.all(compact ? 18 : 26),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            SiteText(
              '表情与动作',
              style: _labelStyle.copyWith(
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(22),
                color: canAct ? p.selected : p.soft,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              child: SiteText(
                _portraitOnly
                    ? '静态预览'
                    : canAct
                    ? '模型已就绪'
                    : '载入中…',
                style: TextStyle(
                  color: canAct ? p.accent : p.muted,
                  fontSize: 13,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        SiteText('表情', style: _labelStyle),
        const SizedBox(height: 10),
        _choices(rehearsalFaces, expression: true),
        const SizedBox(height: 20),
        SiteText('动作', style: _labelStyle),
        const SizedBox(height: 10),
        _choices(rehearsalPoses),
        const SizedBox(height: 20),
        Divider(height: 1, color: p.line),
        const SizedBox(height: 18),
        _slider(true),
        const SizedBox(height: 7),
        _slider(false),
        const SizedBox(height: 12),
        FilledButton.icon(
          key: const Key('studio-preview'),
          onPressed: canAct ? () => _preview() : null,
          icon: const Icon(Icons.play_arrow, size: 18),
          label: const SiteText('试演组合'),
        ),
        const SizedBox(height: 16),
        Divider(height: 1, color: p.line),
        InkWell(
          onTap: () => setState(() => _logOpen = !_logOpen),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                Icon(
                  _logOpen ? Icons.expand_more : Icons.chevron_right,
                  size: 19,
                  color: p.muted,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    '${siteTranslate(context, '动作参数')} · $_rehearsals ${siteTranslate(context, '次试演')}',
                    style: TextStyle(fontSize: 14, color: p.muted),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_logOpen)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: p.soft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: SelectableText(
              const JsonEncoder.withIndent('  ').convert(ctrl.sample),
              style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
            ),
          ),
        if (_actionNotice.isNotEmpty)
          Semantics(
            liveRegion: true,
            child: SiteText(
              _actionNotice,
              style: TextStyle(color: p.accent, fontSize: 14),
            ),
          ),
      ],
    ),
  );

  void _revealDirector() {
    setState(() => _directorOpen = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _advancedKey.currentContext;
      if (mounted && target != null) {
        Scrollable.ensureVisible(
          target,
          alignment: .07,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  Widget _directorHelp(bool compact) => SiteCard(
    padding: EdgeInsets.all(compact ? 18 : 25),
    child: DefaultTextStyle.merge(
      style: TextStyle(fontSize: 14, height: 1.75, color: p.muted),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SiteText('第一次玩舞台？', style: _labelStyle.copyWith(fontSize: 17)),
          const SizedBox(height: 8),
          const SiteText('① 等待角色就绪 → ② 点一次“试试点头” → ③ 再尝试 AI 演出。'),
          const SizedBox(height: 8),
          Semantics(
            liveRegion: true,
            child: SiteText(
              _failed
                  ? '角色加载失败，已切换到静态预览。'
                  : canAct
                  ? '角色已就绪，可以试表情和动作。'
                  : _portraitOnly
                  ? '静态预览'
                  : '正在加载角色，动作按钮将在就绪后开放。',
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const Key('live2d-first-action'),
            onPressed: canAct ? () => _preview(pose: 'nod') : null,
            icon: const Icon(Icons.play_arrow, size: 17),
            label: const SiteText('试试点头'),
          ),
          if (_actionNotice.isNotEmpty)
            SiteText(_actionNotice, style: TextStyle(color: p.accent)),
          const SizedBox(height: 12),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            collapsedShape: const Border(),
            shape: const Border(),
            title: const SiteText(
              '有文字，却没动作或声音？',
              style: TextStyle(fontSize: 14),
            ),
            children: [
              const SiteText(
                '文字、动作与语音分别运行。先用点头按钮检查角色；AI 演出需要配置聊天模型，声音还需要语音服务。没有声音时也可以先试动作。',
              ),
              Wrap(
                spacing: 6,
                children: [
                  TextButton(
                    onPressed: () => widget.onGo('/room/settings?setup=1'),
                    child: const SiteText('配置聊天模型'),
                  ),
                  TextButton(
                    onPressed: () => widget.onGo('/room/settings'),
                    child: const SiteText('语音与其他设置'),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _desk(BoxConstraints box) {
    final size = MediaQuery.sizeOf(context),
        mobile = box.maxWidth <= 700,
        compact = box.maxWidth <= 935;
    final stage = _rehearsalStage(mobile);
    final panel = _panel(compact);
    final gap = mobile
        ? 16.0
        : compact
        ? 19.0
        : 22.0;
    final controlsWidth = compact ? math.max(310.0, box.maxWidth * .44) : 405.0;
    final help = _directorHelp(compact);
    final advanced = SiteCard(
      key: _advancedKey,
      padding: EdgeInsets.all(compact ? 18 : 25),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            expanded: _directorOpen,
            child: InkWell(
              key: const Key('studio-director-toggle'),
              onTap: () => setState(() => _directorOpen = !_directorOpen),
              child: Row(
                children: [
                  Icon(
                    _directorOpen ? Icons.expand_more : Icons.chevron_right,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _directorTitle,
                      style: _labelStyle.copyWith(fontSize: 17),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_directorOpen) ...[const SizedBox(height: 12), _controls()],
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: mobile ? 67 : 83),
          child: Row(
            children: [
              Flexible(
                fit: FlexFit.tight,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: p.muted,
                      padding: EdgeInsets.zero,
                    ),
                    onPressed: () =>
                        widget.onGo('/room/settings?section=debug'),
                    icon: const Icon(Icons.arrow_back, size: 16),
                    label: const SiteText('房间设置'),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                fit: FlexFit.tight,
                flex: 2,
                child: SiteText(
                  'Live2D 工作室',
                  textAlign: mobile ? TextAlign.right : TextAlign.center,
                  style: _labelStyle.copyWith(
                    fontSize: mobile ? 18 : 21,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (!mobile)
                Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Icon(
                        ctrl.saved == false ? Icons.info_outline : Icons.check,
                        size: 15,
                        color: p.muted,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Semantics(
                          liveRegion: true,
                          child: SiteText(
                            ctrl.saved == false
                                ? '仅本次有效'
                                : ctrl.saved == true
                                ? '参数已保存'
                                : '本机预览',
                            style: TextStyle(fontSize: 13, color: p.muted),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (mobile) ...[
          SizedBox(height: (size.height * .47).clamp(280, 430), child: stage),
          SizedBox(height: gap),
          panel,
        ] else
          Stack(
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: (size.height - 250).clamp(540, 870),
                ),
                child: Align(
                  alignment: Alignment.topRight,
                  child: SizedBox(width: controlsWidth, child: panel),
                ),
              ),
              Positioned(
                top: 0,
                bottom: 0,
                left: 0,
                right: controlsWidth + gap,
                child: stage,
              ),
            ],
          ),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 68),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runAlignment: WrapAlignment.center,
            children: [
              TextButton.icon(
                onPressed: () => widget.onGo('/room'),
                icon: const Icon(Icons.arrow_forward, size: 16),
                label: const SiteText('返回房间'),
                iconAlignment: IconAlignment.end,
              ),
              TextButton.icon(
                key: const Key('studio-open-director'),
                onPressed: _revealDirector,
                icon: const Icon(Icons.tune, size: 16),
                label: Text(_directorTitle),
              ),
            ],
          ),
        ),
        if (compact) ...[
          help,
          SizedBox(height: gap),
          advanced,
        ] else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 8, child: help),
              SizedBox(width: gap),
              Expanded(flex: 15, child: advanced),
            ],
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([
      ctrl,
      d,
      widget.controller.voice,
      widget.controller.display,
    ]),
    builder: (context, _) => NativeSiteShell(
      controller: widget.controller,
      title: 'Live2D 工作室',
      onGo: widget.onGo,
      onTheme: widget.onTheme,
      child: LayoutBuilder(builder: (context, box) => _desk(box)),
    ),
  );
}
