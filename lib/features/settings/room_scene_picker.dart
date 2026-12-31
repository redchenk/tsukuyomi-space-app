import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/site_localization.dart';
import '../room/room_display.dart';
import '../room/room_entrance.dart';
import '../room/room_style.dart';
import '../site/site_icon.dart';

/// Mirrors the five scenes and lighting modes in the chamber. All display-only
/// changes persist separately from unsaved provider credentials.
class RoomScenePicker extends StatelessWidget {
  const RoomScenePicker({
    super.key,
    required this.display,
    required this.pose,
    required this.enter,
    required this.customize,
    this.detail = false,
  });

  final RoomDisplayController display;
  final Map<String, dynamic> pose;
  final VoidCallback enter, customize;
  final bool detail;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: display,
    builder: (ctx, _) {
      final p = RoomStyle(ctx), config = display.value;
      final selected = config.effectiveScene(p.palette.season);
      final day = config.daylight(p.dark);
      final follow = config.scene == 'site' && config.sky == 'theme';
      void light(String value) => display.update(
        value == 'site'
            ? {'sky': 'theme', 'scene': 'site'}
            : {'sky': value, 'scene': selected},
      );
      final controls = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!detail && MediaQuery.sizeOf(ctx).width >= 768)
            Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: SiteText(
                '我的房间',
                style: TextStyle(
                  fontSize: (MediaQuery.sizeOf(ctx).width * .0225).clamp(
                    24,
                    32,
                  ),
                  fontWeight: FontWeight.w800,
                  color: p.ink,
                  letterSpacing: -.7,
                ),
              ),
            ),
          _field(
            ctx,
            '房间场景',
            _select(ctx, '房间光线', follow ? 'site' : config.sky, {
              ...roomSkyNames,
              'night': '夜晚',
              'site': '跟随全站',
            }, light),
            top: false,
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final item in roomSceneNames.entries) ...[
                    if (item.key != 'classic') const SizedBox(width: 8),
                    Expanded(
                      child: Semantics(
                        selected: selected == item.key,
                        button: true,
                        child: InkWell(
                          key: Key('settings-scene-${item.key}'),
                          onTap: () => display.update({'scene': item.key}),
                          borderRadius: BorderRadius.circular(12),
                          child: Column(
                            children: [
                              AspectRatio(
                                aspectRatio: 1.25,
                                child: Container(
                                  padding: const EdgeInsets.all(2),
                                  decoration: BoxDecoration(
                                    border: Border.all(
                                      width: 2,
                                      color: selected == item.key
                                          ? p.accent
                                          : Colors.transparent,
                                    ),
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(10),
                                    child: Image.asset(
                                      RoomDisplay(scene: item.key)
                                          .image(p.palette.season, day),
                                      cacheWidth: 216,
                                      fit: BoxFit.cover,
                                      excludeFromSemantics: true,
                                      gaplessPlayback: true,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              SiteText(
                                item.value,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: selected == item.key
                                      ? p.accent
                                      : p.muted,
                                  fontWeight: selected == item.key
                                      ? FontWeight.bold
                                      : FontWeight.w500,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          _field(
            ctx,
            '角色显示',
            _select(
              ctx,
              '角色显示',
              config.character,
              roomCharacterNames,
              (v) => display.update({'character': v}),
            ),
          ),
          _field(
            ctx,
            '快捷话题',
            Switch(
              key: const Key('settings-quick-topics'),
              value: config.quick,
              onChanged: (v) => display.update({'quick': v}),
            ),
            note: '在输入框上方显示话题建议',
          ),
          if (detail) ...[
            _field(
              ctx,
              '角色位置',
              _select(ctx, '角色位置', config.right ? 'right' : 'left', const {
                'left': '左侧',
                'right': '右侧',
              }, (v) => display.update({'layout': v})),
              note: '宽屏时与聊天面板并排',
            ),
            _field(
              ctx,
              '对话字号',
              Slider(
                min: 14,
                max: 22,
                divisions: 8,
                value: config.bubble.toDouble(),
                onChanged: (v) => display.update({'bubble': v.round()}),
              ),
              tail: '${config.bubble} px',
            ),
            _field(
              ctx,
              '面板不透明度',
              Slider(
                min: 72,
                max: 100,
                divisions: 28,
                value: config.glass.toDouble(),
                onChanged: (v) => display.update({'glass': v.round()}),
              ),
              tail: '${config.glass}%',
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: SiteText(
                '这些显示偏好会自动保存在这台设备上。',
                style: TextStyle(fontSize: 12, color: p.muted),
              ),
            ),
            _field(
              ctx,
              '跳过房间开场',
              Switch(
                key: const Key('settings-skip-intro'),
                value: config.skipIntro,
                onChanged: (v) => display.update({'skipIntro': v}),
              ),
              note: '默认每天首次进入时播放。开启后，这台设备将始终跳过开场。',
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () => RoomEntrance.preview(ctx, display),
                icon: const SiteIcon('play', size: 16),
                label: const SiteText('预览房间开场'),
              ),
            ),
          ] else
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                iconAlignment: IconAlignment.end,
                style: TextButton.styleFrom(
                  foregroundColor: p.accent,
                  padding: const EdgeInsets.symmetric(
                    vertical: 12,
                    horizontal: 4,
                  ),
                ),
                onPressed: customize,
                icon: const SiteIcon('arrowRight', size: 16),
                label: const SiteText('调整角色和布局'),
              ),
            ),
          if (display.failed)
            Semantics(
              liveRegion: true,
              child: SiteText(
                '当前预览已更改，设备暂时无法保存显示偏好。',
                style: TextStyle(color: p.danger, fontSize: 13),
              ),
            ),
        ],
      );
      return LayoutBuilder(
        builder: (ctx, box) {
          final wide =
              box.maxWidth >= 710 &&
              MediaQuery.textScalerOf(ctx).scale(14) < 20;
          final scene = _preview(ctx, p, config, day, selected, light);
          if (detail) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: math.min(340, box.maxWidth * .67),
                  child: scene,
                ),
                const SizedBox(height: 20),
                controls,
                const SizedBox(height: 22),
              ],
            );
          }
          if (!wide) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: (box.maxWidth * .67).clamp(188.0, 410.0),
                  child: scene,
                ),
                const SizedBox(height: 22),
                controls,
              ],
            );
          }
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: 106,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 421),
                    child: scene,
                  ),
                ),
                SizedBox(width: (box.maxWidth * .04).clamp(22, 40)),
                Expanded(flex: 100, child: controls),
              ],
            ),
          );
        },
      );
    },
  );

  Widget _select(
    BuildContext context,
    String label,
    String selected,
    Map<String, String> values,
    ValueChanged<String> onSelect,
  ) {
    final p = RoomStyle(context);
    return Semantics(
      label: siteTranslate(context, label),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(40),
          color: p.surface,
          border: Border.all(color: p.line),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            value: selected,
            isDense: true,
            isExpanded: true,
            borderRadius: BorderRadius.circular(18),
            icon: const SiteIcon('chevronDown', size: 15),
            dropdownColor: p.surface,
            style: Theme.of(context).textTheme.bodyMedium!.copyWith(
              fontSize: 13.5,
              color: p.ink,
              fontWeight: FontWeight.w500,
            ),
            items: [
              for (final item in values.entries)
                DropdownMenuItem(
                  value: item.key,
                  child: SiteText(
                    item.value,
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                ),
            ],
            onChanged: (v) {
              if (v != null) onSelect(v);
            },
          ),
        ),
      ),
    );
  }

  Widget _field(
    BuildContext context,
    String label,
    Widget editor, {
    String? note,
    String? tail,
    bool top = true,
  }) {
    final p = RoomStyle(context);
    return Container(
      decoration: top
          ? BoxDecoration(
              border: Border(top: BorderSide(color: p.line)),
            )
          : null,
      padding: EdgeInsets.symmetric(vertical: top ? 14 : 0),
      child: Row(
        children: [
          Expanded(
            flex: 5,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SiteText(
                  label,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: p.ink,
                    fontSize: 15,
                  ),
                ),
                if (tail != null)
                  Text(tail, style: TextStyle(fontSize: 14, color: p.ink)),
                if (note != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: SiteText(
                      note,
                      style: TextStyle(fontSize: 12.5, color: p.muted),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (editor is Switch)
            editor
          else
            Expanded(
              flex: 6,
              child: Align(
                alignment: Alignment.centerRight,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 194),
                  child: editor,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _preview(
    BuildContext ctx,
    RoomStyle p,
    RoomDisplay config,
    bool day,
    String scene,
    ValueChanged<String> light,
  ) {
    final mobile = MediaQuery.sizeOf(ctx).width < 768;
    const shade = Color(0x9912132d), line = BorderSide(color: Colors.white30);
    final caption =
        '${siteTranslate(ctx, roomSceneNames[scene]!)}　·　${siteTranslate(ctx, day ? '日间' : '夜晚')}';
    double n(String key, [double fallback = 0]) =>
        double.tryParse('${pose[key]}') ?? fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(mobile ? 17 : 21),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            config.image(p.palette.season, day),
            fit: BoxFit.cover,
            cacheWidth: 1200,
            gaplessPlayback: true,
            excludeFromSemantics: true,
          ),
          if (config.character != 'off')
            Positioned.fill(
              child: CustomSingleChildLayout(
                delegate: _SamplePose(
                  n('modelX'),
                  n('modelY'),
                  n('modelScale', 100),
                  mobile,
                ),
                child: Image.asset(
                  config.character == 'art' ? roomIllustration : roomPortrait,
                  fit: BoxFit.contain,
                  excludeFromSemantics: true,
                  gaplessPlayback: true,
                ),
              ),
            ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0, .36, .66, 1],
                colors: [
                  Color(0x2a100c29),
                  Colors.transparent,
                  Colors.transparent,
                  Color(0x66100c29),
                ],
              ),
            ),
          ),
          Positioned(
            left: mobile ? 12 : 16,
            right: 68,
            top: mobile ? 12 : 16,
            child: Align(
              alignment: Alignment.topLeft,
              child: DecoratedBox(
                decoration: const ShapeDecoration(
                  shape: StadiumBorder(side: line),
                  color: shade,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 8,
                    horizontal: 14,
                  ),
                  child: Text(
                    caption,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            right: mobile ? 10 : 14,
            top: mobile ? 10 : 14,
            child: IconButton(
              tooltip: siteTranslate(ctx, day ? '切换到夜晚' : '切换到日间'),
              onPressed: () => light(day ? 'night' : 'day'),
              style: IconButton.styleFrom(
                backgroundColor: shade,
                foregroundColor: Colors.white,
                side: line,
                minimumSize: const Size.square(42),
              ),
              icon: SiteIcon(
                day ? 'moon' : 'sun',
                color: Colors.white,
                size: 18,
              ),
            ),
          ),
          Positioned(
            left: 14,
            right: mobile ? 12 : 14,
            bottom: mobile ? 12 : 20,
            child: Align(
              alignment: mobile ? Alignment.bottomRight : Alignment.center,
              child: TextButton.icon(
                onPressed: enter,
                iconAlignment: IconAlignment.end,
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white,
                  backgroundColor: shade,
                  side: line,
                  padding: const EdgeInsets.symmetric(
                    vertical: 10,
                    horizontal: 18,
                  ),
                ),
                icon: const SiteIcon(
                  'arrowUpRight',
                  size: 16,
                  color: Colors.white,
                ),
                label: const SiteText('进入房间'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SamplePose extends SingleChildLayoutDelegate {
  _SamplePose(this.x, this.y, this.scale, this.mobile);
  final bool mobile;
  final double x, y, scale;
  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.tightFor(
        height:
            constraints.maxHeight *
            (mobile ? 1.33 : .97) *
            scale.clamp(60, 160) /
            100,
      );
  @override
  Offset getPositionForChild(Size size, Size childSize) => Offset(
    size.width * (.5 + x / 960) - childSize.width / 2,
    size.height * ((mobile ? .606 : .47) + y / 720) - childSize.height / 2,
  );
  @override
  bool shouldRelayout(_SamplePose old) =>
      old.mobile != mobile || x != old.x || y != old.y || scale != old.scale;
}
