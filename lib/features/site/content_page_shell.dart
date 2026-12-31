import '../../core/site_localization.dart';

import 'package:flutter/material.dart';

import '../room/room_controller.dart';
import 'native_site_shell.dart';
import 'login_dialog.dart';
import 'site_widgets.dart';

class ContentPageShell extends StatelessWidget {
  const ContentPageShell({
    super.key,
    required this.controller,
    required this.title,
    required this.onGo,
    required this.child,
    this.onTheme,
    this.loading = false,
    this.error = '',
    this.notice = '',
    this.onRefresh,
    this.maxWidth = 1432,
    this.toolbar,
  });
  final RoomController controller;
  final String title, error, notice;
  final ValueChanged<String> onGo;
  final VoidCallback? onTheme;
  final bool loading;
  final Future<void> Function()? onRefresh;
  final Widget child;
  final Widget? toolbar;
  final double maxWidth;
  @override
  Widget build(BuildContext context) {
    return NativeSiteShell(
      controller: controller,
      title: title,
      onGo: onGo,
      onTheme: onTheme,
      onRefresh: onRefresh,
      maxWidth: maxWidth,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (loading) const LinearProgressIndicator(minHeight: 2),
          if (controller.sessionExpired)
            MaterialBanner(
              content: const SiteText('登录已过期，本机草稿已保留。'),
              actions: [
                TextButton(
                  onPressed: () => showSiteLogin(context, controller),
                  child: const SiteText('重新登录'),
                ),
              ],
            ),
          if (toolbar != null)
            Padding(padding: const EdgeInsets.only(bottom: 14), child: toolbar),
          if (notice.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: SiteText(notice),
            ),
          if (error.isNotEmpty)
            SiteCard(
              child: Column(
                children: [
                  Text(error),
                  if (onRefresh != null)
                    TextButton(
                      onPressed: loading ? null : onRefresh,
                      child: const SiteText('重试'),
                    ),
                ],
              ),
            ),
          child,
        ],
      ),
    );
  }
}
