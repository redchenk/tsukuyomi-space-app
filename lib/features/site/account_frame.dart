import 'package:flutter/material.dart';

import '../../core/site_localization.dart';
import '../../core/site_theme.dart';
import 'edition_widgets.dart';
import 'edition_rail.dart';
import 'site_icon.dart';

/// Order, labels and artwork come from the website's AccountFrame.
const _areas = {
  '/user': ('账号中心', 'badge', 'MY ACCOUNT'),
  '/mine': ('我的月读', 'bookmark', 'MY LIBRARY'),
  '/growth': ('月契成长', 'sprout', 'MOON BOND'),
  '/notifications': ('消息通知', 'bell', 'MY INBOX'),
  '/payments': ('支付中心', 'creditCard', 'ACCOUNT PAYMENT'),
};

String accountCount(int value) => value.toString().replaceAllMapped(
  RegExp(r'(\d)(?=(\d{3})+$)'),
  (m) => '${m[1]},',
);

bool compactAccount(BuildContext context) =>
    MediaQuery.sizeOf(context).width <= 960 ||
    MediaQuery.textScalerOf(context).scale(14) > 20;

class AccountFrame extends StatefulWidget {
  const AccountFrame({
    super.key,
    required this.path,
    required this.scroll,
    required this.onGo,
    required this.child,
    this.actions,
    this.navigation,
    this.areas = _areas,
    this.navigationLabel = '账号功能',
  });
  final String path;
  final ScrollController scroll;
  final ValueChanged<String> onGo;
  final Widget child;
  final Widget? actions, navigation;
  final Map<String, (String, String, String)> areas;
  final String navigationLabel;
  @override
  State<AccountFrame> createState() => _AccountFrameState();
}

class _AccountFrameState extends State<AccountFrame> {
  final active = GlobalKey();
  final nav = ScrollController();
  bool? previous;
  @override
  void dispose() {
    nav.dispose();
    super.dispose();
  }

  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !nav.hasClients || nav.position.axis != Axis.horizontal) {
        return;
      }
      final box = active.currentContext?.findRenderObject();
      if (box != null) nav.position.ensureVisible(box, alignment: .5);
    });
  }

  @override
  void didUpdateWidget(covariant AccountFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.path != oldWidget.path) _reveal();
  }

  @override
  Widget build(BuildContext context) {
    final p = SitePalette.of(context);
    final area = widget.areas[widget.path]!;
    final width = MediaQuery.sizeOf(context).width;
    final compact = compactAccount(context);
    if (previous != compact) {
      previous = compact;
      _reveal();
    }
    Widget contents(bool small) {
      final links = <Widget>[
        for (final entry in widget.areas.entries)
          Padding(
            key: entry.key == widget.path ? active : null,
            padding: EdgeInsets.only(
              right: small ? 6 : 0,
              bottom: small ? 0 : 4,
            ),
            child: Semantics(
              selected: widget.path == entry.key,
              child: Material(
                color: widget.path == entry.key
                    ? p.selected
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  key: ValueKey('area-${entry.key}'),
                  onTap: () {
                    if (entry.key != widget.path) {
                      widget.onGo(entry.key);
                    } else if (widget.scroll.hasClients) {
                      widget.scroll.animateTo(
                        0,
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOut,
                      );
                    }
                  },
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    constraints: BoxConstraints(minHeight: small ? 44 : 46),
                    padding: EdgeInsets.symmetric(
                      horizontal: small ? 12 : 13,
                      vertical: 10,
                    ),
                    child: Row(
                      mainAxisSize: small ? MainAxisSize.min : MainAxisSize.max,
                      children: [
                        SiteIcon(
                          entry.value.$2,
                          size: 18,
                          color: entry.key == widget.path ? p.accent : p.ink,
                        ),
                        SizedBox(width: small ? 8 : 12),
                        Flexible(
                          child: SiteText(
                            entry.value.$1,
                            style: TextStyle(
                              fontSize: small ? 14 : 15,
                              fontWeight: widget.path == entry.key
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: widget.path == entry.key
                                  ? p.accent
                                  : p.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (!small && widget.navigation != null) ...[
          const SizedBox(height: 20),
          widget.navigation!,
        ],
      ];
      return Semantics(
        label: siteTranslate(context, widget.navigationLabel),
        container: true,
        child: SingleChildScrollView(
          controller: nav,
          scrollDirection: small ? Axis.horizontal : Axis.vertical,
          child: small
              ? Row(children: links)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: links,
                ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EditionHeading(
          area.$1,
          area.$3,
          stackBelow: 344,
          actions: widget.actions,
        ),
        EditionRail(
          scroll: widget.scroll,
          width: (width * .168).clamp(202, 242),
          gap: (width * .045).clamp(32, 66),
          breakpoint: compact ? double.infinity : 0,
          contents: contents,
          page: widget.child,
        ),
      ],
    );
  }
}

/// Reuse the same selected-item reveal and sticky desktop rail as AccountFrame.
class OperationsFrame extends StatelessWidget {
  const OperationsFrame({
    super.key,
    required this.path,
    required this.scroll,
    required this.onGo,
    required this.child,
    this.limited = false,
  });
  final String path;
  final ScrollController scroll;
  final ValueChanged<String> onGo;
  final Widget child;
  final bool limited;
  @override
  Widget build(BuildContext context) => AccountFrame(
    path: path,
    scroll: scroll,
    onGo: onGo,
    navigationLabel: '管理区域',
    areas: {
      '/admin': ('内容管理', 'layers', 'CONTENT ADMIN'),
      '/admin?tab=drift': ('星海来信', 'mail', 'CONTENT ADMIN'),
      if (!limited) ...{
        '/admin/account-deletions': ('注销申请', 'user', 'CONTENT ADMIN'),
        '/admin/play-testing': ('测试申请', 'smartphone', 'CONTENT ADMIN'),
      },
    },
    actions: TextButton(
      onPressed: () => onGo('/terminal'),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SiteIcon('sliders', size: 16),
          SizedBox(width: 7),
          Flexible(child: SiteText('数据终端', textAlign: TextAlign.center)),
          SizedBox(width: 7),
          SiteIcon('arrowRight', size: 16),
        ],
      ),
    ),
    child: child,
  );
}

class AccountScenery extends StatelessWidget {
  const AccountScenery({super.key, required this.name, required this.child});
  final String name;
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 22),
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(21),
      color: const Color(0xff182039),
      image: DecorationImage(
        image: AssetImage('assets/edition/account/$name.webp'),
        fit: BoxFit.cover,
      ),
    ),
    child: Container(
      constraints: const BoxConstraints(minHeight: 210),
      alignment: Alignment.centerLeft,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xeb0d132b), Color(0x9611192e), Color(0x54101b38)],
          stops: [0, .52, 1],
        ),
      ),
      padding: EdgeInsets.all(
        MediaQuery.sizeOf(context).width < 768
            ? 18
            : (MediaQuery.sizeOf(context).width * .02).clamp(22, 30),
      ),
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: Colors.white),
        child: child,
      ),
    ),
  );
}

/// The avatar overlaps the banner, while its entire circle remains tappable.
class AccountCover extends StatelessWidget {
  const AccountCover({super.key, required this.builder});
  final Widget Function(BuildContext, BoxConstraints, bool, double) builder;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(16),
    child: LayoutBuilder(
      builder: (context, box) {
        final mobile =
            box.maxWidth - 40 < 660 * MediaQuery.textScalerOf(context).scale(1);
        final top = mobile ? 36.0 : 54.0;
        final inset = mobile ? 16.0 : 20.0;
        final height = MediaQuery.sizeOf(context).width <= 740
            ? (MediaQuery.sizeOf(context).width * .30).clamp(98.0, 158.0)
            : (MediaQuery.sizeOf(context).width * .13).clamp(152.0, 214.0);
        return Stack(
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: height,
              child: Image.asset(
                'assets/edition/walk/town.webp',
                fit: BoxFit.cover,
                alignment: const Alignment(0, .06),
                excludeFromSemantics: true,
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                inset,
                height + (mobile ? 12 : 16) - top,
                inset,
                mobile ? 16 : 22,
              ),
              child: LayoutBuilder(
                builder: (context, box) => builder(context, box, mobile, top),
              ),
            ),
          ],
        );
      },
    ),
  );
}
