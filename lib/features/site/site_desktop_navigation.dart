import 'package:flutter/material.dart';

import '../../core/site_localization.dart';
import '../../core/site_theme.dart';
import '../chatroom/chatroom_copy.dart';

const primarySiteLinks = [
  ('/hub', '中枢大厅', 'Home', 'ホーム'),
  ('/stage', '主舞台', 'Stage', 'メインステージ'),
  ('/plaza', '月读广场', 'Plaza', '月読広場'),
  ('/gallery', '画廊', 'Gallery', '画廊'),
  ('/wiki', '百科', 'Wiki', '百科'),
];

bool primarySiteActive(String path, String item) {
  final route = Uri.tryParse(path)?.path;
  return route == item ||
      item == '/stage' &&
          (route?.startsWith('/articles/') == true || route == '/editor') ||
      item == '/wiki' && route?.startsWith('/wiki/') == true ||
      item == '/gallery' && route == '/gallery/manage';
}

String primarySiteLabel(
  BuildContext context,
  (String, String, String, String) item,
) => switch (SiteLocaleScope.maybeOf(context)?.language) {
  'en' => item.$3,
  'ja' => item.$4,
  _ => item.$2,
};

String channelTitle(BuildContext context) =>
    (chatroomCopy[SiteLocaleScope.maybeOf(context)?.language] ??
    chatroomCopy['zh']!)['title']!;

class SiteDesktopNavigation extends StatelessWidget {
  const SiteDesktopNavigation({
    super.key,
    required this.onGo,
    required this.path,
    this.color,
  });
  final ValueChanged<String> onGo;
  final String path;
  final Color? color;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final item in primarySiteLinks)
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: MediaQuery.sizeOf(context).width < 1120 ? 8 : 14,
          ),
          child: Semantics(
            selected: primarySiteActive(path, item.$1),
            child: InkWell(
              key: ValueKey('site-navigation-link-${item.$1}'),
              onTap: () => onGo(item.$1),
              child: SizedBox(
                height: 72,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Text(
                      primarySiteLabel(context, item),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: primarySiteActive(path, item.$1)
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: color,
                      ),
                    ),
                    if (primarySiteActive(path, item.$1))
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        height: 3,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: SitePalette.of(context).rainbow,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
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
