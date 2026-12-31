import '../../core/site_localization.dart';

import 'package:flutter/material.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';

import '../../core/models.dart';
import '../room/room_controller.dart';
import 'native_site_shell.dart';
import '../../core/site_theme.dart';
import 'edition_widgets.dart';
import 'edition_rail.dart';
import 'site_icon.dart';
import 'site_widgets.dart';

class RealityPage extends StatefulWidget {
  const RealityPage({
    super.key,
    required this.controller,
    this.path = '/reality',
    required this.onGo,
    this.onTheme,
  });
  final RoomController controller;
  final String path;
  final ValueChanged<String> onGo;
  final VoidCallback? onTheme;
  @override
  State<RealityPage> createState() => _RealityPageState();
}

class _RealityPageState extends State<RealityPage> {
  final scroll = ScrollController();
  late String expanded = Uri.parse(widget.path).fragment;
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  final _anchors = <String, GlobalKey>{};
  Map<String, dynamic> get data {
    final language = SiteLocaleScope.maybeOf(context)?.language ?? 'zh';
    return language == 'zh'
        ? SiteArchive.reality
        : mapOf(mapOf(SiteArchive.reality['localized'])[language]);
  }

  Map<String, dynamic> get copy => mapOf(data['copy']);
  String t(String key) => textOf(copy, 'reality$key');
  GlobalKey _key(String id) => _anchors.putIfAbsent(id, GlobalKey.new);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _jump(Uri.parse(widget.path).fragment),
    );
  }

  @override
  void didUpdateWidget(covariant RealityPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      expanded = Uri.parse(widget.path).fragment;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _jump(Uri.parse(widget.path).fragment),
      );
    }
  }

  void _jump(String id) {
    if (!mounted) return;
    final target =
        _anchors[id == 'notice' ? 'project-info' : id]?.currentContext;
    if (target != null) {
      Scrollable.ensureVisible(
        target,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 200),
        alignment: .05,
      );
    }
  }

  Widget _paragraph(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: SelectableText(
      text,
      style: const TextStyle(height: 1.85, fontSize: 16),
    ),
  );
  void toggle(String id) {
    final open =
        expanded != id &&
        !(id == 'contact-info' && expanded == 'contact') &&
        !(id == 'privacy-info' &&
            const ['rights', 'privacy'].contains(expanded)) &&
        !(id == 'project-info' && expanded == 'notice');
    setState(() => expanded = open ? id : '');
    if (open) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _jump(id);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = SitePalette.of(context);
    Widget group(
      String id,
      String title,
      String body,
      List<(String, String, String)> links,
    ) {
      return Container(
        key: _key(id),
        padding: EdgeInsets.only(top: id == 'contact' ? 0 : 24, bottom: 20),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: p.line)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SiteText(
              title,
              style: TextStyle(
                color: p.ink,
                fontSize: MediaQuery.sizeOf(context).width < 768 ? 20 : 23,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            SiteText(
              body,
              style: TextStyle(
                color: p.muted,
                fontSize: MediaQuery.sizeOf(context).width < 768 ? 14 : 15,
                height: 1.75,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                for (final (path, icon, label) in links)
                  TextButton.icon(
                    onPressed: () => path.startsWith('#')
                        ? toggle(path.substring(1))
                        : widget.onGo(path),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 2,
                        vertical: 6,
                      ),
                    ),
                    icon: SiteIcon(icon, size: 16),
                    label: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      children: [
                        SiteText(label),
                        if (path.startsWith('https://'))
                          const SiteIcon('arrowUpRight', size: 14)
                        else if (path.startsWith('#'))
                          SiteIcon(
                            expanded == path.substring(1)
                                ? 'chevronUp'
                                : 'chevronDown',
                            size: 14,
                          ),
                      ],
                    ),
                  ),
              ],
            ),
            if (id == 'support' && expanded == 'support')
              NativeSiteSection(
                title: t('SupportTitle'),
                subtitle: t('SupportLead'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 440),
                        child: InkWell(
                          onTap: () => widget.onGo(
                            'https://www.ifdian.net/a/redchenk?utm_source=copylink&utm_medium=link',
                          ),
                          child: Image.asset(
                            'assets/images/afdian-redchenk.jpg',
                            fit: BoxFit.contain,
                            semanticLabel: t('SupportImageAlt'),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    _paragraph(t('SupportNote')),
                    FilledButton(
                      onPressed: () => widget.onGo(
                        'https://www.ifdian.net/a/redchenk?utm_source=copylink&utm_medium=link',
                      ),
                      child: Text(t('SupportAction')),
                    ),
                  ],
                ),
              ),
          ],
        ),
      );
    }

    Widget panel(String id, String label, Widget info) {
      final visible =
          expanded == id ||
          id == 'project-info' && expanded == 'notice' ||
          id == 'privacy-info' &&
              const ['rights', 'privacy'].contains(expanded) ||
          id == 'contact-info' && expanded == 'contact';
      return Column(
        key: _key(id),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            onTap: () => toggle(id),
            title: Text(
              label,
              style: TextStyle(
                fontSize: 18,
                color: p.ink,
                fontWeight: FontWeight.w600,
              ),
            ),
            trailing: SiteIcon(visible ? 'chevronUp' : 'chevronDown'),
          ),
          if (visible) info,
          const Divider(),
        ],
      );
    }

    const repo = 'https://github.com/redchenk/tsukuyomi-space';
    return NativeSiteShell(
      controller: widget.controller,
      title: t('Title'),
      onGo: widget.onGo,
      onTheme: widget.onTheme,
      scrollController: scroll,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EditionHeading(
            t('Title'),
            'PROJECT REALITY',
            translate: false,
            stackBelow: 275,
            actions: TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: p.muted,
                padding: EdgeInsets.zero,
              ),
              onPressed: () => widget.onGo('/hub'),
              icon: const SiteIcon('home', size: 16),
              label: const SiteText('回到大厅'),
            ),
          ),
          LayoutBuilder(
            builder: (_, box) => EditionRail(
              scroll: scroll,
              width: box.maxWidth * .49,
              gap: box.maxWidth < 860 ? 26 : 54,
              breakpoint: 685,
              contents: (compact) => ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: Image.asset(
                  'assets/edition/commons/train.webp',
                  fit: BoxFit.cover,
                  width: double.infinity,
                  semanticLabel: siteTranslate(context, '樱花树下的湖畔车站'),
                  height: compact ? 200 : (box.maxWidth * .55).clamp(450, 740),
                ),
              ),
              page: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  group(
                    'contact',
                    '联系项目',
                    '项目反馈请附上页面、设备和复现步骤，记得隐藏个人信息。',
                    const [
                      (repo, 'code', '源代码'),
                      ('$repo/issues', 'message', '提交反馈'),
                      ('/plaza', 'messages', '社区讨论'),
                    ],
                  ),
                  group('support', '支持月读', '分享作品、整理资料，或者从项目里认领一个小问题。', const [
                    ('/editor', 'penLine', '写一篇文章'),
                    ('#support', 'heart', '查看支持方式'),
                  ]),
                  group('privacy', '隐私与权利', '查阅数据使用范围，管理自己的信息和作品。', const [
                    ('/privacy', 'shield', '隐私政策'),
                    ('/user', 'user', '账号中心'),
                    ('/delete-account', 'lock', '申请注销'),
                  ]),
                  group(
                    'statement',
                    '站点说明',
                    '《超时空辉夜姬！》非官方同人社区。素材权利归原权利人所有。',
                    const [
                      ('#project-info', 'info', '关于月读'),
                      ('https://www.cho-kaguyahime.com/', 'compass', '作品官网'),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 36),
          panel(
            'contact-info',
            t('ContactTitle'),
            NativeSiteSection(
              title: t('ContactTitle'),
              subtitle: t('ContactLead'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final item in const {
                    'Repo': 'https://github.com/redchenk/tsukuyomi-space',
                    'Issues':
                        'https://github.com/redchenk/tsukuyomi-space/issues',
                    'Plaza': '/plaza',
                  }.entries)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 18),
                      child: SiteCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              t('Contact${item.key}'),
                              style: const TextStyle(fontSize: 20),
                            ),
                            const SizedBox(height: 10),
                            _paragraph(t('Contact${item.key}Desc')),
                            OutlinedButton.icon(
                              onPressed: () => widget.onGo(item.value),
                              icon: const Icon(Icons.arrow_forward),
                              label: Text(t('Contact${item.key}')),
                            ),
                          ],
                        ),
                      ),
                    ),
                  TextButton(
                    onPressed: () => widget.onGo('/user-center'),
                    child: const SiteText('用户中心'),
                  ),
                ],
              ),
            ),
          ),
          panel(
            'privacy-info',
            t('PrivacyTitle'),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                NativeSiteSection(
                  title: t('PrivacyTitle'),
                  subtitle: t('PrivacyLead'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final row in rowsOf(data['privacyRows']))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 18),
                          child: SiteCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  textOf(row, 'type'),
                                  style: const TextStyle(fontSize: 20),
                                ),
                                const SizedBox(height: 10),
                                _paragraph(textOf(row, 'purpose')),
                                _paragraph(textOf(row, 'storage')),
                              ],
                            ),
                          ),
                        ),
                      _paragraph(
                        '原生客户端：设备配置、访客会话与草稿保存在本机；API Key 与会话密钥使用系统安全存储。登录后的会话、长期记忆、日记和公开互动使用相同网站服务器与账号权限。',
                      ),
                    ],
                  ),
                ),
                KeyedSubtree(
                  key: _key('rights'),
                  child: NativeSiteSection(
                    title: t('RightsTitle'),
                    subtitle: t('RightsLead'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final card in rowsOf(data['rightsCards'])) ...[
                          Text(
                            textOf(card, 'title'),
                            style: const TextStyle(fontSize: 20),
                          ),
                          const SizedBox(height: 10),
                          for (final item in card['items'] as List)
                            _paragraph('• $item'),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          panel(
            'project-info',
            t('NoticeTitle'),
            NativeSiteSection(
              title: t('NoticeTitle'),
              subtitle: t('NoticeLead'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final key in ['Virtual', 'Links', 'Update'])
                    _paragraph(t('Notice$key')),
                  for (final html in data['attributions'] as List)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: HtmlWidget(
                        '$html',
                        buildAsync: false,
                        baseUrl: endpointUri(
                          widget.controller.settings.siteUrl,
                        ),
                        textStyle: const TextStyle(height: 1.85, fontSize: 15),
                        onTapUrl: (value) {
                          widget.onGo(value);
                          return true;
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
