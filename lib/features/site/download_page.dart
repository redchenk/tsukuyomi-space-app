import 'dart:convert';
import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_update_abi_stub.dart'
    if (dart.library.ffi) 'dart:ffi'
    show Abi;
import '../../core/download_catalog.dart';
import '../../core/site_theme.dart';
import 'edition_widgets.dart';
import 'edition_exhibit.dart';
import 'site_icon.dart';

import 'package:flutter/services.dart';

import '../../core/app_update_release.dart';
import '../../core/site_client.dart';
import '../../core/site_localization.dart';
import '../room/room_controller.dart';
import 'native_site_shell.dart';
import 'site_widgets.dart';

class DownloadPage extends StatefulWidget {
  const DownloadPage({
    super.key,
    required this.controller,
    required this.onGo,
    this.onTheme,
  });
  final RoomController controller;
  final ValueChanged<String> onGo;
  final VoidCallback? onTheme;
  @override
  State<DownloadPage> createState() => _DownloadPageState();
}

class _DownloadPageState extends State<DownloadPage>
    with WidgetsBindingObserver {
  Map<String, dynamic> copy = {};
  List<DownloadRelease> releases = [], snapshot = [];
  bool showAll = false, ready = false;
  String? selected;
  final scroll = ScrollController();
  bool loading = false;
  bool? preview;
  String source = 'verified', error = '';
  final platforms = GlobalKey();
  int revision = 0;
  String origin = '';
  Timer? timer;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.addListener(siteChanged);
    origin = widget.controller.settings.siteUrl;
    initialize();
    timer = Timer.periodic(const Duration(minutes: 5), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          ModalRoute.of(context)?.isCurrent == true) {
        refresh();
      }
    });
  }

  void siteChanged() {
    final next = widget.controller.settings.siteUrl;
    if (next != origin) {
      origin = next;
      revision++;
      releases = snapshot;
      ready = false;
      source = 'verified';
      loading = false;
      refresh();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        ModalRoute.of(context)?.isCurrent == true) {
      refresh();
    }
  }

  Future<void> initialize() async {
    final data = await Future.wait([
      rootBundle.loadString('assets/site/download-copy.json'),
      rootBundle.loadString('assets/site/app-releases.json'),
    ]);
    if (!mounted) return;
    setState(() {
      copy = mapOf(jsonDecode(data[0]));
      snapshot = DownloadRelease.select(jsonDecode(data[1]));
      if (releases.isEmpty) releases = snapshot;
    });
    await refresh();
  }

  Future<void> refresh() async {
    if (loading) return;
    final ticket = ++revision;
    setState(() {
      loading = true;
      error = '';
    });
    try {
      final result = await (widget.controller.site as SiteDataService).request(
        origin,
        'GET',
        '/api/app/releases',
      );
      final data = mapOf(result['data']);
      if (result['success'] != true ||
          !const {
            'verified',
            'cache',
            'distribution',
          }.contains(data['source']) ||
          data['stale'] is! bool) {
        throw const FormatException();
      }
      final list = DownloadRelease.select(data['releases']);
      if (list.isEmpty) throw const FormatException('Invalid catalog');
      if (mounted && revision == ticket) {
        setState(() {
          if (data['stale'] == true && ready && source != 'verified') {
            error = 'checkFailedCached';
            return;
          }
          releases = list;
          source = data['source'] == 'distribution'
              ? 'latest'
              : data['source'] == 'cache'
              ? 'cached'
              : 'verified';
          if (data['stale'] == true) {
            error = source == 'verified' ? 'checkFailed' : 'checkFailedCached';
          }
        });
      }
    } catch (_) {
      if (mounted && revision == ticket) {
        setState(
          () => error = source == 'verified'
              ? 'checkFailed'
              : 'checkFailedCached',
        );
      }
    } finally {
      if (mounted && revision == ticket) {
        setState(() {
          loading = false;
          ready = true;
        });
      }
    }
  }

  @override
  void dispose() {
    revision++;
    scroll.dispose();
    timer?.cancel();
    widget.controller.removeListener(siteChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  static const names = {
    'macos': 'macOS',
    'windows': 'Windows',
    'android': 'Android',
    'ios': 'iPhone / iPad',
    'ohos': 'HarmonyOS',
    'linux': 'Linux',
  };
  static const extras = {
    'android': 'androidEmulator',
    'windows': 'windowsPortable',
    'linux': 'linuxPortable',
  };
  String get device {
    final platform = Theme.of(context).platform.name.toLowerCase();
    if (platform == 'android') {
      try {
        final abi = Abi.current();
        if (abi == Abi.androidX64) return 'androidEmulator';
        if (abi != Abi.androidArm64) return '';
      } on UnsupportedError {
        return '';
      }
    }
    if (platform == 'windows' || platform == 'linux') {
      try {
        if (Abi.current() !=
            (platform == 'linux' ? Abi.linuxX64 : Abi.windowsX64)) {
          return '';
        }
      } on UnsupportedError {
        return '';
      }
    }
    return names.containsKey(platform) ? platform : '';
  }

  String size(UpdateAsset a) =>
      '${(a.size / 1048576).toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '')} MB';
  Widget get badge => ClipRRect(
    borderRadius: BorderRadius.circular(12),
    child: Image.asset(
      'assets/edition/download/icon-512.png',
      width: 34,
      height: 34,
    ),
  );
  void jump() {
    final target = platforms.currentContext;
    if (target != null) {
      Scrollable.ensureVisible(
        target,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 300),
      );
    }
  }

  Widget _preview(BuildContext context) {
    Widget screen(bool phone, double width) {
      final asset =
          'assets/edition/download/room-${phone ? 'mobile' : 'desktop'}.webp';
      final title = siteTranslate(
        context,
        phone ? '网页版与原生应用 · 移动端界面' : '网页版与原生应用 · 桌面端界面',
      );
      return SizedBox(
        width: width,
        child: AspectRatio(
          aspectRatio: phone ? 390 / 844 : 1400 / 960,
          child: Material(
            elevation: 9,
            color: const Color(0xff262636),
            shadowColor: Colors.black45,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(phone ? width * .17 : 15),
              side: BorderSide(
                color: const Color(0xff262636),
                width: MediaQuery.sizeOf(context).width <= 976 ? 4 : 6,
              ),
            ),
            child: Tooltip(
              message: siteTranslate(context, phone ? '查看移动端对比图' : '查看桌面端对比图'),
              child: InkWell(
                onTap: () => showEditionExhibit(context, asset, title),
                // scripts/artwork-sizes.mjs crops the native side of the
                // comparison. Keep the entire image for the zoomed view.
                child: ClipRect(
                  child: FractionallySizedBox(
                    widthFactor: phone ? 796 / 390 : 2850 / 1400,
                    heightFactor: phone ? 890 / 844 : 1006 / 960,
                    alignment: Alignment.bottomRight,
                    child: Image.asset(
                      asset,
                      fit: BoxFit.fill,
                      semanticLabel: title,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return AspectRatio(
      aspectRatio: 1.66,
      child: LayoutBuilder(
        builder: (context, box) => Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              right: 0,
              top: box.maxHeight * .05,
              child: screen(false, box.maxWidth * .91),
            ),
            Positioned(
              left: 0,
              bottom: -box.maxHeight * .03,
              child: screen(true, box.maxWidth * .25),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (copy.isEmpty) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final p = SitePalette.of(context);
    final width = MediaQuery.sizeOf(context).width, narrow = width < 768;
    final labels = mapOf(
      copy[SiteLocaleScope.maybeOf(context)?.language ?? 'zh'],
    );
    String t(String key) => textOf(labels, key);
    final release =
        releases.where((r) => r.preview == preview).firstOrNull ??
        releases.firstOrNull;
    final files = release?.files ?? const <String, UpdateAsset>{};
    final recommended = device;
    final current =
        selected ??
        (recommended == 'androidEmulator'
            ? 'android'
            : recommended.isEmpty
            ? 'macos'
            : recommended);
    final asset = files[recommended];
    final introPlatform = mapOf(
      mapOf(labels['platformsCopy'])[recommended == 'androidEmulator'
          ? 'android'
          : recommended],
    );
    final primary = asset == null
        ? t('choose')
        : textOf(
            introPlatform,
            recommended == 'androidEmulator' ? 'extra' : 'action',
          );
    final note = textOf(
      introPlatform,
      recommended == 'androidEmulator' ? 'extra' : 'target',
    );
    final muted = TextStyle(color: p.muted, fontSize: 13, height: 1.65);
    void go(String url) {
      if (ready) widget.onGo(url);
    }

    Widget link(String label, String url) => TextButton.icon(
      onPressed: ready ? () => go(url) : null,
      label: Text(label),
      icon: const SiteIcon('external', size: 13),
      iconAlignment: IconAlignment.end,
    );
    Widget downloadButton(
      String label,
      UpdateAsset? item, {
      bool hero = false,
    }) => FilledButton.icon(
      onPressed: !ready
          ? null
          : item == null
          ? jump
          : () => go(item.url.toString()),
      icon: const SiteIcon('download', size: 18),
      label: Text(ready ? label : t('checking')),
      style: FilledButton.styleFrom(
        minimumSize: Size(0, hero && !narrow ? 52 : 44),
        shape: const StadiumBorder(),
        padding: EdgeInsets.symmetric(
          horizontal: narrow ? 16 : 23,
          vertical: 11,
        ),
      ),
    );
    final heroCopy = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 9,
          runSpacing: 7,
          children: [
            badge,
            Text(
              t('app'),
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: p.ink,
              ),
            ),
            if (!ready)
              Text(t('checking'), style: muted)
            else if (release != null) ...[
              Text(release.tag, style: muted),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: p.selected,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  t(release.preview ? 'preview' : 'stable'),
                  style: TextStyle(
                    color: p.accent,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
              ),
              if (error.isNotEmpty)
                TextButton.icon(
                  onPressed: loading ? null : refresh,
                  icon: const SiteIcon('refresh', size: 14),
                  label: Text(t(loading ? 'checking' : 'retryLatest')),
                ),
            ],
          ],
        ),
        SizedBox(height: narrow ? 16 : 22),
        EditionTitle(
          t('title'),
          'DOWNLOAD',
          translate: false,
          size: narrow ? 34 : (width * .041).clamp(40, 60),
        ),
        SizedBox(height: narrow ? 14 : 23),
        for (final line in ['打开应用，回到八千代的房间。', '聊天、看文章，接着写下你的故事。'])
          SiteText(
            line,
            style: TextStyle(
              color: p.ink,
              height: 1.8,
              fontSize: (width * .0123).clamp(16, 20),
            ),
          ),
        SizedBox(height: narrow ? 19 : 28),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: narrow ? 8 : 20,
          runSpacing: 6,
          children: [
            downloadButton(primary, asset, hero: true),
            TextButton.icon(
              onPressed: () => openSiteLink(origin, '/room'),
              style: TextButton.styleFrom(
                foregroundColor: p.ink,
                padding: const EdgeInsets.symmetric(horizontal: 6),
              ),
              label: const SiteText('使用网页版'),
              icon: const SiteIcon('arrowRight', size: 16),
              iconAlignment: IconAlignment.end,
            ),
          ],
        ),
        const SizedBox(height: 11),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 14,
          children: [
            if (asset != null && ready)
              Text('${size(asset)}　·　$note', style: muted),
            TextButton.icon(
              onPressed: jump,
              style: TextButton.styleFrom(
                foregroundColor: p.ink,
                padding: EdgeInsets.zero,
                minimumSize: const Size(44, 36),
              ),
              label: Text(
                t('other'),
                style: const TextStyle(
                  fontSize: 13,
                  decoration: TextDecoration.underline,
                ),
              ),
              icon: const SiteIcon('chevronDown', size: 14),
              iconAlignment: IconAlignment.end,
            ),
          ],
        ),
      ],
    );
    final hero = DecoratedBox(
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(bottom: BorderSide(color: p.line)),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: ClipRect(
              child: CustomPaint(
                painter: EditionHempPattern(p.ink.withValues(alpha: .04)),
              ),
            ),
          ),
          for (final pair in [
            (
              const Alignment(.98, .18),
              p.dark ? const Color(0xff274255) : const Color(0xffe2f5ff),
            ),
            (
              const Alignment(.33, 1.1),
              p.dark ? const Color(0xff483141) : const Color(0xfffce1e6),
            ),
          ])
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: pair.$1,
                    radius: .9,
                    colors: [pair.$2, pair.$2.withValues(alpha: 0)],
                  ),
                ),
              ),
            ),
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: editionEdge(width),
              vertical: (width * .046).clamp(26, 86),
            ),
            child: LayoutBuilder(
              builder: (context, box) =>
                  box.maxWidth >= 910 &&
                      MediaQuery.textScalerOf(context).scale(14) <= 22
                  ? Row(
                      children: [
                        Expanded(flex: 83, child: heroCopy),
                        const SizedBox(width: 46),
                        Expanded(flex: 117, child: _preview(context)),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        heroCopy,
                        const SizedBox(height: 18),
                        Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 436),
                            child: _preview(context),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );

    Widget platformRow(String key) {
      final file = files[key];
      final alt = files[extras[key]];
      final item = mapOf(mapOf(labels['platformsCopy'])[key]);
      final manual = key == 'ohos'
          ? files['ohosInstall'] ?? files['install']
          : files['install'];
      final checks = key == 'ohos'
          ? files['ohosChecksums']
          : files['checksums'];
      final info = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            children: [
              Text(
                names[key]!,
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                  color: p.ink,
                ),
              ),
              Text(
                textOf(item, 'format'),
                style: TextStyle(color: p.accent, fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            "${item['target']}${ready && file != null ? '　·　${size(file)}' : ''}",
            style: const TextStyle(height: 1.6),
          ),
          const SizedBox(height: 5),
          Text(textOf(item, 'note'), style: muted),
        ],
      );
      final command = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (file != null || !ready)
            downloadButton(textOf(item, 'action'), file)
          else
            Text(t('unavailable')),
          if (ready && release != null)
            link(siteTranslate(context, 'GitHub 发行页'), release.url),
        ],
      );
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: SiteCard(
          key: ValueKey('download-$key'),
          padding: EdgeInsets.all(narrow ? 16 : 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LayoutBuilder(
                builder: (_, box) =>
                    box.maxWidth > 700 &&
                        MediaQuery.textScalerOf(context).scale(14) < 19
                    ? Row(
                        children: [
                          Expanded(child: info),
                          const SizedBox(width: 23),
                          Flexible(fit: FlexFit.loose, child: command),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [info, const SizedBox(height: 16), command],
                      ),
              ),
              if (ready) ...[
                const SizedBox(height: 12),
                const Divider(),
                if (file != null) ...[
                  SelectableText(file.name, style: muted),
                  if (file.digest != null)
                    ExpansionTile(
                      key: ValueKey(file.url),
                      tilePadding: EdgeInsets.zero,
                      leading: const SiteIcon('shield', size: 16),
                      title: const SiteText('文件校验'),
                      children: [
                        SelectableText('SHA-256　${file.digest}', style: muted),
                        const SizedBox(height: 14),
                      ],
                    ),
                  if (key == 'ohos' && manual != null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: link(
                        textOf(item, 'guideAction'),
                        manual.url.toString(),
                      ),
                    ),
                ],
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: Text(t('alternative')),
                  children: [
                    Text(textOf(item, 'extraNote'), style: muted),
                    Wrap(
                      spacing: 10,
                      children: [
                        if (alt != null)
                          link(
                            "${item['extra']} · ${size(alt)}",
                            alt.url.toString(),
                          ),
                        if (manual != null)
                          link(t('guide'), manual.url.toString()),
                        if (checks != null)
                          link(t('checksum'), checks.url.toString()),
                      ],
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      );
    }

    final heading = TextStyle(
      color: p.ink,
      fontSize: 24,
      fontWeight: FontWeight.bold,
    );
    return NativeSiteShell(
      controller: widget.controller,
      title: t('app'),
      onGo: widget.onGo,
      onTheme: widget.onTheme,
      scrollController: scroll,
      fullBleed: true,
      onRefresh: refresh,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          hero,
          Center(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 1250),
              padding: EdgeInsets.symmetric(
                horizontal: narrow ? 18 : 40,
                vertical: narrow ? 30 : 42,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    key: platforms,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SiteText('选择安装包', style: heading),
                      TextButton.icon(
                        onPressed: () => setState(() => showAll = !showAll),
                        icon: SiteIcon(showAll ? 'monitor' : 'list', size: 16),
                        label: SiteText(showAll ? '按设备选择' : '全部文件'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 19),
                  if (!showAll)
                    LayoutBuilder(
                      builder: (ctx, box) {
                        final scale =
                            MediaQuery.textScalerOf(ctx).scale(14) / 14;
                        final count = box.maxWidth / scale > 950
                            ? 6
                            : box.maxWidth / scale > 442
                            ? 3
                            : box.maxWidth / scale < 254
                            ? 1
                            : 2;
                        return Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            for (final entry in names.entries)
                              SizedBox(
                                width:
                                    (box.maxWidth - 10 * (count - 1)) / count,
                                child: Semantics(
                                  selected: current == entry.key,
                                  child: OutlinedButton.icon(
                                    key: ValueKey('platform-${entry.key}'),
                                    onPressed: () =>
                                        setState(() => selected = entry.key),
                                    style: OutlinedButton.styleFrom(
                                      backgroundColor: entry.key == current
                                          ? p.selected
                                          : p.surface,
                                      foregroundColor: entry.key == current
                                          ? p.accent
                                          : p.ink,
                                      side: BorderSide(
                                        color: entry.key == current
                                            ? p.accent
                                            : p.line,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      minimumSize: const Size(0, 54),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 11,
                                      ),
                                    ),
                                    icon: SiteIcon(switch (entry.key) {
                                      'android' ||
                                      'ios' ||
                                      'ohos' => 'smartphone',
                                      'macos' => 'laptop',
                                      _ => 'monitor',
                                    }, size: 18),
                                    label: Text(
                                      entry.value,
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  for (final key in names.keys)
                    if (showAll || current == key) platformRow(key),
                  const SizedBox(height: 24),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(t(ready ? source : 'release'), style: muted),
                      if (ready && release != null)
                        Text(
                          "${t('published')} ${dateText(release.published)}",
                          style: muted,
                        ),
                      if (ready &&
                          releases.map((r) => r.preview).toSet().length == 2)
                        EditionTabs<bool>(
                          labels: {true: t('preview'), false: t('stable')},
                          value: release!.preview,
                          onChanged: (v) => setState(() => preview = v),
                          translate: false,
                        ),
                      if (ready && release != null)
                        link(t('versionNotes'), release.url),
                      TextButton.icon(
                        onPressed: loading ? null : refresh,
                        icon: const SiteIcon('refresh', size: 16),
                        label: Text(t(loading ? 'checking' : 'check')),
                      ),
                    ],
                  ),
                  if (error.isNotEmpty) Text(t(error), style: muted),
                  if (ready && release?.preview == true)
                    Text(t('previewNote'), style: muted),
                  const SizedBox(height: 12),
                  Text(t('direct'), style: muted),
                  if (ready)
                    Wrap(
                      spacing: 12,
                      children: [
                        if (files['install'] case final file?)
                          link(t('guide'), file.url.toString()),
                        if (files['checksums'] case final file?)
                          link(t('checksum'), file.url.toString()),
                        link(t('history'), '$appRepository/releases'),
                        link(t('source'), appRepository),
                      ],
                    ),
                  const SizedBox(height: 26),
                  SiteCard(
                    padding: EdgeInsets.zero,
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      onTap: () => widget.onGo('/apply'),
                      leading: badge,
                      title: Text(
                        t('playTest'),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: const SiteText('查看 Android 设备要求、报名流程与加入教程。'),
                      trailing: const SiteIcon('arrowRight'),
                    ),
                  ),
                  const SizedBox(height: 38),
                  Text(t('stepsTitle'), style: heading),
                  for (final (i, step) in (labels['steps'] as List).indexed)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Text(
                        '0${i + 1}',
                        style: TextStyle(fontSize: 19, color: p.accent),
                      ),
                      title: Text(step[0]),
                      subtitle: Text(step[1], style: muted),
                    ),
                  const SizedBox(height: 30),
                  Text(t('helpTitle'), style: heading),
                  for (final item in labels['help'] as List)
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                      title: Text(item[0]),
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(bottom: 18),
                          child: Text(item[1], style: muted),
                        ),
                      ],
                    ),
                  EditionFooter(onGo: widget.onGo, scroll: scroll),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
