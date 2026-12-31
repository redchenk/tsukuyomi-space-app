import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:html/parser.dart' as html;
import 'package:url_launcher/url_launcher.dart';

import '../../core/models.dart';
import '../../core/desktop_window.dart';
import '../../core/site_localization.dart';
import '../../core/site_theme.dart';
import 'edition_widgets.dart';
import 'site_icon.dart';
import 'site_guide.dart';
import '../room/room_style.dart';
import '../room/room_controller.dart';
import '../room/room_music.dart';
import 'native_rich_text.dart';
import 'site_search.dart';
import 'site_chrome.dart';
import 'site_explore_menu.dart';
import 'site_mobile_navigation.dart';
import 'site_season_picker.dart';
import 'site_desktop_navigation.dart';

import '../updates/app_update_page.dart';
import '../updates/update_copy.dart';

const siteDestinations = <String, String>{
  '/picks': '月下精选',
  '/about': '关于月读',
  '/pages': '全部页面',
  '/online': '正式站服务',
  '/mine': '我的月读',
  '/hub': '中枢大厅',
  '/chatroom': '月读聊天室',
  '/download': '下载',
  '/': '重看开场',
  '/room': '私人居所',
  '/stage': '主舞台',
  '/plaza': '月读广场',
  '/conversations': '会话与记忆',
  '/growth': '月契成长',
  '/user': '个人中心',
  '/payments': '支付中心',
  '/notifications': '站内信',
  '/wiki': '月读百科',
  '/gallery': '月读画廊',
  '/pixel': '像素工坊',
  '/game': '游戏中心',
  '/game/gomoku': '月下五子棋',
  '/game/kaguya-run': '辉夜快跑',
  '/drift': '星海来信',
  '/admin/drift': '来信审核',
  '/friend-links': '友情链接',
  '/reality': '现实连接',
  '/editor': '创作文章',
  '/attachments': '附件管理',
  '/rss.xml': 'RSS 订阅',
  '/agent-os': 'Agent OS',
};
String siteDestinationLabel(BuildContext context, String path) {
  const keys = {
    '/hub': 'hubTitle',
    '/room': 'room',
    '/stage': 'stage',
    '/plaza': 'plaza',
    '/user': 'ucTitle',
    '/notifications': 'notifications',
    '/wiki': 'wiki',
    '/gallery': 'gallery',
    '/pixel': 'arena',
    '/game': 'game',
    '/reality': 'reality',
    '/editor': 'editorTitle',
    '/attachments': 'attachments',
    '/agent-os': 'agentOs',
  };
  if (path == '/chatroom') return channelTitle(context);
  final key = keys[path];
  return key == null
      ? siteTranslate(context, siteDestinations[path] ?? path)
      : siteTr(context, key);
}

String textOf(Map value, String key, [String fallback = '']) =>
    '${value[key] ?? fallback}';
Map<String, dynamic> mapOf(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : {};
List<Map<String, dynamic>> rowsOf(dynamic value) =>
    value is List ? value.whereType<Map>().map(mapOf).toList() : [];
String plainText(String source) => html.parseFragment(source).text ?? '';
String dateText(dynamic value) {
  final date = value is num
      ? DateTime.fromMillisecondsSinceEpoch(value.toInt())
      : DateTime.tryParse('$value');
  if (date == null) return '';
  final local = date.toLocal();
  return '${local.year}/${local.month.toString().padLeft(2, '0')}/${local.day.toString().padLeft(2, '0')}';
}

Future<bool> openSiteLink(String base, String value) async {
  final url = endpointUri(base).resolve(value);
  if (!['https', 'http'].contains(url.scheme) || url.userInfo.isNotEmpty) {
    return false;
  }
  return launchUrl(url, mode: LaunchMode.externalApplication);
}

class SiteLikeIcon extends StatelessWidget {
  const SiteLikeIcon(this.liked, {super.key, this.size});
  final bool liked;
  final double? size;
  @override
  Widget build(BuildContext context) {
    final icon = Icon(
      liked ? Icons.favorite : Icons.favorite_border,
      key: ValueKey(liked),
      size: size,
    );
    if (MediaQuery.disableAnimationsOf(context)) return icon;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOutBack,
      transitionBuilder: (child, animation) => ScaleTransition(
        scale: Tween(begin: .75, end: 1.0).animate(animation),
        child: child,
      ),
      child: icon,
    );
  }
}

class SiteCard extends StatelessWidget {
  const SiteCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(22),
  });
  final Widget child;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) => Material(
    color: RoomStyle(context).surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(SitePalette.cardRadius),
      side: BorderSide(color: RoomStyle(context).line),
    ),
    child: Padding(padding: padding, child: child),
  );
}

/// Editorial page heading shared by the website's content surfaces.
class SitePageHero extends StatelessWidget {
  const SitePageHero({
    super.key,
    required this.title,
    this.kicker = '',
    this.subtitle = '',
    this.actions,
    this.background,
    this.translate = true,
  });
  final String title, kicker, subtitle;
  final Widget? actions;
  final Widget? background;
  final bool translate;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: SiteCard(
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(SitePalette.cardRadius),
        child: Stack(
          children: [
            if (background != null) Positioned.fill(child: background!),
            if (background != null)
              const Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xef10111f), Color(0xa610111f)],
                    ),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (kicker.isNotEmpty)
                    SiteText(
                      kicker,
                      style: TextStyle(
                        fontSize: 11,
                        color: background == null
                            ? RoomStyle(context).accent
                            : Colors.white70,
                        letterSpacing: 1,
                      ),
                    ),
                  const SizedBox(height: 8),
                  SiteText(
                    title,
                    translate: translate,
                    style: TextStyle(
                      fontSize: 40,
                      fontWeight: FontWeight.w600,
                      color: background == null ? null : Colors.white,
                    ),
                  ),
                  if (subtitle.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    SiteText(
                      subtitle,
                      translate: translate,
                      style: TextStyle(
                        height: 1.7,
                        color: background == null
                            ? RoomStyle(context).muted
                            : Colors.white70,
                      ),
                    ),
                  ],
                  if (actions != null) ...[
                    const SizedBox(height: 20),
                    actions!,
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class SiteResponsiveGrid extends StatelessWidget {
  const SiteResponsiveGrid({
    super.key,
    required this.children,
    this.minWidth = 280,
    this.maxColumns = 3,
    this.spacing = 16,
  });
  final List<Widget> children;
  final double minWidth, spacing;
  final int maxColumns;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      final columns = (box.maxWidth / (minWidth * scale)).floor().clamp(
        1,
        maxColumns,
      );
      final width = (box.maxWidth - spacing * (columns - 1)) / columns;
      return Wrap(
        spacing: spacing,
        runSpacing: spacing,
        children: [
          for (final child in children) SizedBox(width: width, child: child),
        ],
      );
    },
  );
}

/// The same fixed scenery and editorial tint used by the website and Room.
class SiteBackground extends StatelessWidget {
  const SiteBackground({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    return Material(color: SitePalette.of(context).background, child: child);
  }
}

class SiteAvatar extends StatefulWidget {
  const SiteAvatar({
    super.key,
    required this.value,
    required this.name,
    required this.site,
    this.size = 40,
    this.headers,
    this.journal = false,
    this.fushiFallback = false,
    this.fallbackColor,
    this.initialColor,
  });
  final bool journal, fushiFallback;
  final Color? fallbackColor, initialColor;
  final String value, name, site;
  final double size;
  final Map<String, String>? headers;
  @override
  State<SiteAvatar> createState() => _SiteAvatarState();
}

class _SiteAvatarState extends State<SiteAvatar> {
  String? decodedValue;
  Uint8List? decodedBytes;
  @override
  Widget build(BuildContext context) {
    final value = widget.value, name = widget.name, site = widget.site;
    final size = widget.size, headers = widget.headers;
    final fallback = widget.fushiFallback
        ? Image.asset(
            'assets/edition/portraits/fushi.webp',
            alignment: const Alignment(0, -.78),
            fit: BoxFit.cover,
            cacheWidth: (size * 3).ceil(),
          )
        : Center(
            child: Text(
              name.isEmpty ? '月' : name.characters.first,
              style: TextStyle(
                fontSize: size * .44,
                color:
                    widget.initialColor ??
                    (widget.journal
                        ? SitePalette.of(context).accent
                        : Colors.white),
                fontWeight: widget.journal ? FontWeight.w600 : null,
              ),
            ),
          );
    Widget picture = fallback;
    final decodeSize = (size * MediaQuery.devicePixelRatioOf(context))
        .ceil()
        .clamp(1, 512);
    try {
      if (value.startsWith('data:image/') && value.contains(';base64,')) {
        if (decodedValue != value) {
          decodedBytes = base64Decode(value.split(';base64,').last);
          decodedValue = value;
        }
        picture = Image(
          image: ResizeImage(
            MemoryImage(decodedBytes!),
            width: decodeSize,
            height: decodeSize,
            policy: ResizeImagePolicy.fit,
          ),
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback,
        );
      } else if (value.isNotEmpty) {
        final uri = endpointUri(site).resolve(value);
        if (['https', 'http'].contains(uri.scheme)) {
          picture = Image(
            image: ResizeImage(
              NetworkImage(
                '$uri',
                headers: uri.origin == endpointUri(site).origin
                    ? headers
                    : null,
              ),
              width: decodeSize,
              height: decodeSize,
              policy: ResizeImagePolicy.fit,
            ),
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => fallback,
          );
        }
      }
    } catch (_) {
      picture = fallback;
    }
    return ClipOval(
      child: Container(
        width: size,
        height: size,
        color:
            widget.fallbackColor ??
            (widget.fushiFallback
                ? SitePalette.of(context).soft
                : widget.journal
                ? SitePalette.of(context).selected
                : RoomStyle(context).primary),
        child: picture,
      ),
    );
  }
}

class SiteHeader extends StatelessWidget {
  const SiteHeader({
    super.key,
    required this.title,
    required this.onGo,
    required this.onLogin,
    this.username,
    this.onTheme,
    this.role,
    this.onHero = false,
  });
  final String title;
  final bool onHero;
  final String? username;
  final String? role;
  final ValueChanged<String> onGo;
  final VoidCallback onLogin;
  final VoidCallback? onTheme;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final style = RoomStyle(context);
      final compact =
          box.maxWidth <
          850 * (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(1, 1.4);
      final path = ModalRoute.of(context)?.settings.name ?? '';
      final controller = SiteControllerScope.maybeOf(context);
      final music = SiteMusicScope.maybeOf(context);
      final window = DesktopWindowScope.maybeOf(context);
      final administrator =
          username != null && (role == 'admin' || role == 'super_admin');
      void selectAction(String value) {
        if (value == 'fullscreen') {
          toggleDesktopFullscreen(context);
        } else if (value == 'season') {
          showSiteSeasonPicker(context);
        } else if (value == 'theme') {
          onTheme?.call();
        } else if (value == 'search') {
          if (controller != null) showSiteSearch(context, controller, onGo);
        } else if (value == 'guide') {
          if (controller != null) {
            showSiteGuide(context, controller, path, onGo);
          }
        } else if (value == 'music') {
          if (music != null) showRoomMusic(context, music);
        } else if (value.startsWith('language:')) {
          SiteLocaleScope.maybeOf(context)?.setLanguage(value.substring(9));
        } else if (value == 'logout') {
          controller?.logout();
        } else if (value == '/login') {
          onLogin();
        } else {
          onGo(value);
        }
      }

      Future<void> openMobileAccount() async {
        final selected = await showSiteMobilePanel<String>(
          context,
          builder: (ctx) {
            Widget contents() => SiteMobileNavigation(
              account: true,
              username: controller == null
                  ? username
                  : controller.sessionExpired
                  ? null
                  : controller.account?.displayName,
              administrator: controller == null
                  ? administrator
                  : !controller.sessionExpired &&
                        (controller.account?.role == 'admin' ||
                            controller.account?.role == 'super_admin'),
              currentPath: path,
              onPreference: selectAction,
              onSelected: (value) => Navigator.pop(ctx, value),
            );
            return controller == null
                ? contents()
                : ListenableBuilder(
                    listenable: controller,
                    builder: (_, _) => contents(),
                  );
          },
        );
        if (context.mounted && selected != null) selectAction(selected);
      }

      Widget buildExplore() => SiteExploreMenu(
        currentPath: path,
        administrator: administrator,
        username: username,
        onPreference: selectAction,
        showLabel: !compact,
        actions: {
          'search': '搜索月读空间',
          'music': '全站音乐',
          'guide': '八千代使用向导',
          'theme': '切换主题',
          'season': '季节主题',
          if (window?.supported == true)
            'fullscreen': desktopFullscreenLabel(context, window!.fullscreen),
          'language:zh': '中文',
          'language:ja': '日本語',
          'language:en': 'English',
          if (AppUpdateScope.maybeOf(context) != null)
            '/app/update': updateText(context, 'title'),
        },
        onSelected: selectAction,
      );
      final explore = window?.supported == true
          ? ListenableBuilder(
              listenable: window!,
              builder: (_, _) => buildExplore(),
            )
          : buildExplore();
      final ink = style.ink;
      final small = box.maxWidth < 768;
      final edge = small
          ? (box.maxWidth < 360 ? 6.0 : 10.0)
          : editionEdge(box.maxWidth);
      final updates = AppUpdateScope.maybeOf(context);
      final tight = box.maxWidth < 1100;
      final controls = IconButton.styleFrom(
        foregroundColor: ink,
        minimumSize: const Size(40, 40),
        padding: const EdgeInsets.all(4),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      );
      return Material(
        color: style.surface,
        child: Container(
          height: small ? 58 : 72,
          padding: EdgeInsets.symmetric(horizontal: edge),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: style.line)),
          ),
          child: Theme(
            data: Theme.of(
              context,
            ).copyWith(iconButtonTheme: IconButtonThemeData(style: controls)),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  flex: compact ? 1 : 2,
                  fit: compact ? FlexFit.tight : FlexFit.loose,
                  child: InkWell(
                    key: const Key('site-brand-title'),
                    onTap: () => onGo('/hub'),
                    child: FittedBox(
                      alignment: Alignment.centerLeft,
                      fit: BoxFit.scaleDown,
                      child: EditionBrand(small: small),
                    ),
                  ),
                ),
                if (!compact)
                  Expanded(
                    flex: 6,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SiteDesktopNavigation(
                            onGo: onGo,
                            path: path,
                            color: ink,
                          ),
                          explore,
                        ],
                      ),
                    ),
                  ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (updates != null)
                      ListenableBuilder(
                        listenable: updates,
                        builder: (context, _) => updates.hasUpdate && !tight
                            ? AppUpdateButton(onOpen: () => onGo('/app/update'))
                            : const SizedBox.shrink(),
                      ),
                    if (!compact &&
                        username != null &&
                        SiteChromeScope.maybeOf(context)?.authed == true)
                      IconButton(
                        onPressed: () => onGo('/notifications'),
                        tooltip: siteTr(context, 'notifications'),
                        icon: const SiteNotificationBadge(),
                      ),
                    IconButton(
                      onPressed: onTheme,
                      tooltip: siteTranslate(
                        context,
                        style.dark ? '切换浅色主题' : '切换深色主题',
                      ),
                      icon: SiteIcon(style.dark ? 'sun' : 'moon', size: 18),
                    ),
                    const SizedBox(width: 4),
                    SizedBox(
                      width: tight ? 40 : 118,
                      height: 38,
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          backgroundColor: style.soft,
                          minimumSize: Size.zero,
                          padding: EdgeInsets.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: controller == null
                            ? null
                            : () => showSiteSearch(context, controller, onGo),
                        child: Tooltip(
                          message: siteTranslate(context, '搜索月读空间'),
                          child: FittedBox(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SiteIcon(
                                  'search',
                                  size: 16,
                                  color: style.muted,
                                ),
                                if (!tight) ...[
                                  const SizedBox(width: 8),
                                  SiteText(
                                    '搜索',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: style.muted,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: tight ? 5 : 10),
                    SizedBox(
                      width: tight ? 42 : 104,
                      height: tight ? 42 : 38,
                      child: FilledButton(
                        key: const Key('site-create-menu'),
                        style: FilledButton.styleFrom(
                          minimumSize: Size.zero,
                          padding: EdgeInsets.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () => showCreationMenu(
                          context,
                          onGo,
                          signedIn: username != null,
                        ),
                        child: Tooltip(
                          message: siteTranslate(context, '创作'),
                          child: FittedBox(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SiteIcon(
                                  'penLine',
                                  size: 16,
                                  color: style.onPrimary,
                                ),
                                if (!tight) ...[
                                  const SizedBox(width: 7),
                                  const SiteText(
                                    '创作',
                                    style: TextStyle(fontSize: 13),
                                  ),
                                  const SizedBox(width: 6),
                                  SiteIcon(
                                    'chevronDown',
                                    color: style.onPrimary,
                                    size: 13,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: tight ? 4 : 8),
                    IconButton(
                      key: const Key('site-account-menu'),
                      onPressed: openMobileAccount,
                      tooltip: siteTranslate(context, '账号菜单'),
                      icon: Badge(
                        isLabelVisible:
                            compact &&
                            (SiteChromeScope.maybeOf(context)?.unread ?? 0) > 0,
                        child: _SiteAccountPicture(username: username),
                      ),
                    ),
                    if (compact) explore,
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// Only profile/identity changes rebuild the picture, not streaming chat tokens.
class _SiteAccountPicture extends StatefulWidget {
  const _SiteAccountPicture({required this.username});
  final String? username;
  @override
  State<_SiteAccountPicture> createState() => _SiteAccountPictureState();
}

class _SiteAccountPictureState extends State<_SiteAccountPicture> {
  RoomController? room;
  (String?, String?, String?, bool?, String?)? signature;
  (String?, String?, String?, bool?, String?) get currentSignature => (
    room?.account?.id,
    room?.account?.avatar,
    room?.settings.siteUrl,
    room?.sessionExpired,
    room?.site.cookie,
  );
  void changed() {
    final next = currentSignature;
    if (next != signature && mounted) setState(() => signature = next);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = context
        .dependOnInheritedWidgetOfExactType<SiteControllerScope>()
        ?.controller;
    if (next != room) {
      room?.removeListener(changed);
      room = next;
      room?.addListener(changed);
      signature = currentSignature;
    }
  }

  @override
  void dispose() {
    room?.removeListener(changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final account = room?.sessionExpired == true ? null : room?.account;
    if (widget.username == null || account == null || account.avatar.isEmpty) {
      return Container(
        width: 34,
        height: 34,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: const Color(0xfffafafa),
          shape: BoxShape.circle,
          border: Border.all(color: RoomStyle(context).line),
        ),
        child: ClipOval(
          child: Image.asset(
            'assets/edition/portraits/fushi.webp',
            cacheWidth: 96,
          ),
        ),
      );
    }
    return SiteAvatar(
      key: ValueKey('nav-account-avatar:${account.id}'),
      value: account.avatar,
      name: account.displayName,
      site: room!.settings.siteUrl,
      headers: room!.site.cookie == null
          ? null
          : {'Cookie': room!.site.cookie!},
      size: 34,
    );
  }
}

class ArticleBody extends StatelessWidget {
  const ArticleBody({
    super.key,
    required this.content,
    required this.format,
    required this.site,
    this.onNavigate,
    this.initialAnchor = '',
    this.headers,
  });
  final String content, format, site, initialAnchor;
  final ValueChanged<String>? onNavigate;
  final Map<String, String>? headers;

  @override
  Widget build(BuildContext context) => NativeRichText(
    content: content,
    format: format,
    site: site,
    onNavigate: onNavigate,
    initialAnchor: initialAnchor,
    headers: headers,
  );
}

/// The website returns a flat list; replies belong below their root message.
List<Map<String, dynamic>> messageThreads(List<Map<String, dynamic>> messages) {
  final copies = {
    for (final m in messages)
      '${m['id']}': {...m, 'replies': <Map<String, dynamic>>[]},
  };
  bool hasParent(Map m) =>
      m['parent_id'] != null && m['parent_id'] != 0 && m['parent_id'] != '';
  final roots = copies.values.where((m) => !hasParent(m)).toList();
  for (final m in copies.values.where(hasParent)) {
    Map<String, dynamic>? root = m;
    final seen = <String>{};
    while (root != null && hasParent(root)) {
      if (!seen.add('${root['id']}')) {
        root = null;
        break;
      }
      root = copies['${root['parent_id']}'];
    }
    // Match the website: deleted parents and cyclic legacy rows are not roots.
    if (root != null) (root['replies'] as List<Map<String, dynamic>>).add(m);
  }
  for (final m in roots) {
    (m['replies'] as List<Map<String, dynamic>>).sort(
      (a, b) => '${a['created_at']}'.compareTo('${b['created_at']}'),
    );
  }
  return roots;
}
