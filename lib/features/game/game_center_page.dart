import '../../core/site_localization.dart';

import 'package:flutter/material.dart';

import '../room/room_controller.dart';
import '../../core/site_theme.dart';
import '../site/edition_widgets.dart';
import '../site/site_icon.dart';
import 'arcade_art.dart';
import '../site/native_site_shell.dart';

class GameCenterPage extends StatelessWidget {
  const GameCenterPage({
    super.key,
    required this.controller,
    required this.onGo,
    this.onTheme,
  });
  final RoomController controller;
  final ValueChanged<String> onGo;
  final VoidCallback? onTheme;
  Widget _tile(BuildContext context, {bool board = false}) {
    final p = SitePalette.of(context), width = MediaQuery.sizeOf(context).width;
    final title = arcadeCopy(context, board ? 'gomoku' : 'runner');
    return Material(
      color: p.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: p.line),
        borderRadius: BorderRadius.circular(20),
      ),
      child: InkWell(
        key: Key(board ? 'arcade-board' : 'arcade-practice'),
        onTap: () => onGo(board ? '/game/gomoku' : '/game/kaguya-run'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            AspectRatio(
              aspectRatio: 1.9,
              child: board
                  ? const CustomPaint(painter: ArcadeMaple())
                  : const ArcadeLake(mini: true),
            ),
            Padding(
              padding: EdgeInsets.all((width * .026).clamp(22.0, 42.0)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    board
                        ? '01　/　${arcadeCopy(context, 'boardTag')}'
                        : '02　/　${siteTranslate(context, '反应练习')}',
                    style: TextStyle(
                      color: p.accent,
                      letterSpacing: 1.55,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    title,
                    style: TextStyle(
                      color: p.ink,
                      fontSize: (width * .022).clamp(24.0, 34.0),
                      fontWeight: FontWeight.w700,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 10),
                  SiteText(
                    board ? '15 路棋盘，支持人机对弈和双人同屏。' : '本机静音练习，在月光经过圆环时接住它。',
                    style: TextStyle(fontSize: 15, height: 1.7, color: p.muted),
                  ),
                  const SizedBox(height: 24),
                  Row(
                    children: [
                      Flexible(
                        child: SiteText(
                          board ? '开始对弈' : '开始练习',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: p.ink,
                          ),
                        ),
                      ),
                      const SizedBox(width: 7),
                      const SiteIcon('arrowRight', size: 17),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final first = _tile(context, board: true), second = _tile(context);
    return NativeSiteShell(
      controller: controller,
      title: arcadeCopy(context, 'center'),
      onGo: onGo,
      onTheme: onTheme,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EditionHeading(
            arcadeCopy(context, 'center'),
            'MOON ARCADE',
            translate: false,
            actions: TextButton.icon(
              key: const Key('arcade-full'),
              onPressed: () => onGo('/game/kaguya-run?play=1'),
              iconAlignment: IconAlignment.end,
              icon: const Icon(Icons.north_east, size: 15),
              label: const SiteText('线上游戏'),
            ),
          ),
          if (width <= 690 ||
              MediaQuery.textScalerOf(context).scale(1) > 1.5) ...[
            first,
            const SizedBox(height: 16),
            second,
          ] else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: first),
                SizedBox(width: (width * .025).clamp(16.0, 40.0)),
                Expanded(child: second),
              ],
            ),
        ],
      ),
    );
  }
}
