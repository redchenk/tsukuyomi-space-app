import 'package:flutter/material.dart';

import '../../core/site_localization.dart';
import '../settings/settings_dialog.dart';
import 'room_controller.dart';
import 'room_style.dart';
import '../site/site_icon.dart';

class RoomQuickSetup extends StatelessWidget {
  const RoomQuickSetup({
    super.key,
    required this.controller,
    this.onDiscover,
    this.onDismiss,
    this.inRoom = false,
    this.mobile = false,
  });
  final RoomController controller;
  final bool inRoom, mobile;
  final VoidCallback? onDiscover, onDismiss;

  @override
  Widget build(BuildContext context) => inRoom
      ? RoomOpeningLines(
          key: const Key('room-quick-setup'),
          controller: controller,
          mobile: mobile,
          onDiscover: onDiscover,
          onDismiss: onDismiss,
          setup: true,
        )
      : Material(
          key: const Key('room-quick-setup'),
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(16),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SiteText(
                  '第一次来，先和八千代聊起来',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 18),
                ),
                const SizedBox(height: 12),
                const SiteText(
                  '① 选择聊天服务\n② 测试连接并保存\n③ 发一句话，收到完整回复',
                  style: TextStyle(height: 1.9),
                ),
                const SizedBox(height: 8),
                const SiteText(
                  '语音、记忆和外观可以稍后设置。站内直供需要账号与可用额度，也可以连接自己的云端或本机模型。',
                  style: TextStyle(fontSize: 12, height: 1.7),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () =>
                      showRoomSettings(context, controller, guidedSetup: true),
                  child: const SiteText('开始分步配置'),
                ),
                if (onDiscover != null)
                  TextButton(
                    onPressed: onDiscover,
                    child: const SiteText('先看看能做什么'),
                  ),
                if (onDismiss != null)
                  TextButton(
                    onPressed: onDismiss,
                    child: const SiteText('稍后设置'),
                  ),
              ],
            ),
          ),
        );
}

class RoomOpeningLines extends StatelessWidget {
  const RoomOpeningLines({
    super.key,
    required this.controller,
    required this.mobile,
    this.onDiscover,
    this.setup = false,
    this.onDismiss,
  });
  final RoomController controller;
  final bool mobile, setup;
  final VoidCallback? onDiscover, onDismiss;
  @override
  Widget build(BuildContext context) {
    final p = RoomStyle(context);
    return Align(
      alignment: Alignment.topLeft,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          mobile ? 16 : 0,
          mobile ? 18 : 16,
          mobile ? 16 : 0,
          8,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            FractionallySizedBox(
              widthFactor: mobile ? .87 : .94,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 15,
                    vertical: 13,
                  ),
                  decoration: BoxDecoration(
                    color: p.dark
                        ? const Color(0x21ffffff)
                        : const Color(0xdfffffff),
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(4),
                      topRight: Radius.circular(18),
                      bottomLeft: Radius.circular(18),
                      bottomRight: Radius.circular(18),
                    ),
                  ),
                  child: SiteText(
                    '欢迎回来。湖上的灯刚亮起来，要一起看一会儿吗？',
                    style: TextStyle(
                      fontSize: mobile ? 15 : 16,
                      color: p.ink,
                      height: 1.6,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: 5,
              spacing: 4,
              children: [
                if (setup)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: p.accent,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 36),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () => showRoomSettings(
                      context,
                      controller,
                      guidedSetup: true,
                    ),
                    icon: const SiteIcon('settings', size: 14),
                    label: const SiteText(
                      '设置聊天服务',
                      style: TextStyle(fontSize: 12),
                    ),
                  )
                else if (controller.sharedConversation == null)
                  FilledButton.icon(
                    onPressed: controller.canSend
                        ? () => controller.send('', opener: true)
                        : null,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 35),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    icon: const SiteIcon('sparkles', size: 16),
                    label: const SiteText(
                      '我先说',
                      style: TextStyle(fontSize: 13),
                    ),
                  ),
                if (onDiscover != null)
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: p.muted,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 36),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: onDiscover,
                    child: SiteText(
                      setup ? '先看看能做什么' : '第一次使用 / 发现功能',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                if (setup && onDismiss != null)
                  IconButton(
                    tooltip: siteTranslate(context, '稍后设置'),
                    onPressed: onDismiss,
                    style: IconButton.styleFrom(
                      minimumSize: const Size.square(30),
                      padding: EdgeInsets.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: SiteIcon('x', size: 12, color: p.muted),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
