import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/season_theme.dart';
import '../../core/site_localization.dart';
import '../../core/site_theme.dart';
import '../room/room_controller.dart';
import 'design_copy.dart';
import 'native_site_shell.dart';
import 'site_icon.dart';
import 'site_widgets.dart';

/// The public, unlisted /design-system route. Specimen data is generated from
/// DesignSystemPage.vue. Sample actions only update this page's local state.
class DesignSystemPage extends StatefulWidget {
  const DesignSystemPage({
    super.key,
    required this.controller,
    required this.onGo,
    this.onTheme,
    this.section = '',
  });
  final RoomController controller;
  final ValueChanged<String> onGo;
  final VoidCallback? onTheme;
  final String section;
  @override
  State<DesignSystemPage> createState() => _DesignSystemPageState();
}

class _DesignSystemPageState extends State<DesignSystemPage> {
  final anchors = {for (final section in specSections) section.$1: GlobalKey()};
  final scroll = ScrollController();
  final name = TextEditingController();
  final custom = TextEditingController();
  final form = GlobalKey<FormState>();
  int choice = 0, message = 0, specimen = 0;
  bool narrow = false, busy = false, favourite = false, compact = false;
  String language = '', feedback = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (language.isNotEmpty) return;
    final locale = SiteLocaleScope.maybeOf(context)?.language;
    language = specWords.containsKey(locale) ? locale! : 'zh';
    name.text = specWords[language]!.value;
    if (anchors.containsKey(widget.section)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) jump(widget.section);
      });
    }
  }

  void jump(String id) {
    final target = anchors[id]?.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    scroll.dispose();
    name.dispose();
    custom.dispose();
    super.dispose();
  }

  static const serif = ['STSong', 'SimSun', 'Noto Serif CJK SC', 'serif'];
  Widget heading(String text, {double size = 24}) => SiteText(
    text,
    style: TextStyle(
      fontFamily: 'Songti SC',
      fontFamilyFallback: serif,
      fontSize: size,
      height: 1.4,
      fontWeight: FontWeight.w500,
    ),
  );
  Widget detail(String text) => SiteText(
    text,
    style: TextStyle(
      fontSize: 14,
      height: 1.65,
      color: SitePalette.of(context).muted,
    ),
  );
  Widget stack(List<Widget> children, {double gap = 12}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (i, item) in children.indexed) ...[
        if (i != 0) SizedBox(height: gap),
        item,
      ],
    ],
  );
  Widget actions(List<Widget> children) => Wrap(
    spacing: 8,
    runSpacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: children,
  );
  Widget pair(Widget start, Widget end) => LayoutBuilder(
    builder: (context, box) => box.maxWidth < 760
        ? stack([start, end])
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: start),
              const SizedBox(width: 20),
              Expanded(child: end),
            ],
          ),
  );
  Widget toggle(String text, bool value, ValueChanged<bool> change) =>
      MergeSemantics(
        child: InkWell(
          onTap: () => change(!value),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Checkbox(
                  value: value,
                  onChanged: (next) => change(next ?? false),
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: SiteText(text, style: const TextStyle(fontSize: 14)),
                ),
                const SizedBox(width: 10),
              ],
            ),
          ),
        ),
      );
  Widget button(
    String title,
    VoidCallback? action, {
    String? icon,
    bool pending = false,
  }) => FilledButton(
    onPressed: pending ? null : action,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (pending)
          const SizedBox.square(
            dimension: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        else if (icon != null)
          SiteIcon(icon, size: 17, color: SitePalette.of(context).onPrimary),
        if (pending || icon != null) const SizedBox(width: 8),
        Flexible(child: Text(title, textAlign: TextAlign.center)),
      ],
    ),
  );
  Widget hero(SitePalette palette) => LayoutBuilder(
    builder: (context, box) {
      final small = MediaQuery.sizeOf(context).width <= 640;
      final art = Image.asset(
        SeasonalArt(palette.season).gallery,
        fit: BoxFit.cover,
        alignment: small
            ? const Alignment(.3, -.42)
            : const Alignment(.4, -.36),
        excludeFromSemantics: true,
        color: palette.dark ? Colors.black.withValues(alpha: .22) : null,
        colorBlendMode: BlendMode.darken,
      );
      final column = Padding(
        padding: EdgeInsets.all(small ? 18 : 32),
        child: stack([
          SiteText(
            '月读设计系统',
            style: TextStyle(
              fontSize: small ? 30 : 40,
              height: 1.28,
              fontWeight: FontWeight.w600,
            ),
          ),
          detail('月白纸面与四季插画承托作品，宋体标出章节，黑体照顾每一行信息。'),
          actions([
            button(
              siteTranslate(context, '查看广场实页'),
              () => widget.onGo('/plaza'),
              icon: 'arrowRight',
            ),
            OutlinedButton(
              onPressed: widget.onTheme,
              child: SiteText(palette.dark ? '切为浅色' : '切为深色'),
            ),
          ]),
        ], gap: 16),
      );
      return SiteCard(
        padding: EdgeInsets.zero,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: small
              ? stack([
                  SizedBox(
                    height: (box.maxWidth * .22).clamp(92, 128),
                    child: art,
                  ),
                  column,
                ], gap: 0)
              : Stack(
                  alignment: Alignment.centerLeft,
                  children: [
                    Positioned(
                      top: 0,
                      right: 0,
                      bottom: 0,
                      width: box.maxWidth * .51,
                      child: ShaderMask(
                        blendMode: BlendMode.dstIn,
                        shaderCallback: (rect) => const LinearGradient(
                          colors: [Colors.transparent, Colors.black],
                          stops: [0, .33],
                        ).createShader(rect),
                        child: art,
                      ),
                    ),
                    Container(
                      alignment: Alignment.centerLeft,
                      width: box.maxWidth * .57,
                      constraints: const BoxConstraints(minHeight: 224),
                      child: column,
                    ),
                  ],
                ),
        ),
      );
    },
  );

  void report(String text) => setState(() => feedback = text);
  void submit() {
    if (!busy && form.currentState!.validate()) report(name.text);
  }

  Widget controls() {
    final t = specWords[language]!;
    final palette = SitePalette.of(context);
    final samples = pair(
      SiteCard(
        child: stack([
          heading('按钮与尺寸', size: 21),
          actions([
            button(t.primary, () => report(t.primary), pending: busy),
            OutlinedButton(
              onPressed: () => report(t.secondary),
              child: Text(t.secondary),
            ),
            TextButton(onPressed: () => report(t.quiet), child: Text(t.quiet)),
          ]),
          actions([
            FilterChip(
              label: Text(switch (language) {
                'ja' => 'お気に入り',
                'en' => 'Favourite',
                _ => '收藏',
              }),
              showCheckmark: false,
              avatar: SiteIcon(
                'heart',
                size: 16,
                color: favourite ? palette.coral : palette.muted,
              ),
              selected: favourite,
              onSelected: (value) => setState(() => favourite = value),
            ),
            OutlinedButton(
              style: OutlinedButton.styleFrom(foregroundColor: palette.danger),
              onPressed: () => report(t.danger),
              child: Text(t.danger),
            ),
          ]),
          actions([
            TextButton.icon(
              icon: const SiteIcon('creditCard', size: 16),
              onPressed: () => widget.onGo('/payments'),
              label: Text(switch (language) {
                'ja' => 'お支払い',
                'en' => 'Payments',
                _ => '支付中心',
              }),
            ),
            button(t.primary, null),
          ]),
        ]),
      ),
      SiteCard(
        child: Form(
          key: form,
          child: stack([
            heading('筛选与提交', size: 21),
            _Choices(
              labels: t.filters,
              value: choice,
              change: (index) => setState(() => choice = index),
            ),
            TextFormField(
              controller: name,
              maxLength: 72,
              decoration: InputDecoration(labelText: t.field, counterText: ''),
              validator: (text) =>
                  text == null || text.isEmpty ? t.field : null,
            ),
            TextField(
              controller: custom,
              maxLength: 320,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: siteTranslate(context, '试用长按钮文字'),
                hintText: t.long,
                counterText: '',
              ),
              onSubmitted: (_) => submit(),
            ),
            button(
              custom.text.isEmpty ? t.long : custom.text,
              submit,
              pending: busy,
              icon: 'check',
            ),
          ]),
        ),
      ),
    );
    return stack([
      heading(
        '操作与表单',
        size: (16 + MediaQuery.sizeOf(context).width * .008).clamp(20, 28),
      ),
      actions([
        const SiteText('示例语言'),
        DecoratedBox(
          decoration: BoxDecoration(
            color: SitePalette.of(context).surface,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: SitePalette.of(context).line),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: DropdownButton<String>(
              underline: const SizedBox.shrink(),
              value: language,
              items: const [
                DropdownMenuItem(value: 'zh', child: Text('中文')),
                DropdownMenuItem(value: 'en', child: Text('English')),
                DropdownMenuItem(value: 'ja', child: Text('日本語')),
              ],
              onChanged: (lang) {
                if (lang == null) return;
                setState(() {
                  language = lang;
                  name.text = specWords[lang]!.value;
                  feedback = '';
                });
              },
            ),
          ),
        ),
        toggle('窄栏预览', narrow, (value) => setState(() => narrow = value)),
        toggle('忙碌状态', busy, (value) => setState(() => busy = value)),
      ]),
      detail('按 Tab 键查看焦点，进入筛选组后用方向键移动，按空格选中。切换语言、栏宽或忙碌状态，检查文字与按钮的排列。'),
      Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: narrow ? 320 : double.infinity),
          child: samples,
        ),
      ),
      if (feedback.isNotEmpty)
        Semantics(
          liveRegion: true,
          child: Text(feedback, key: const Key('design-feedback')),
        ),
    ]);
  }

  Widget states() {
    final state = specStates[message];
    return stack([
      heading('状态卡片'),
      detail('只在成功读取后显示空列表。遇到访问限制或加载失败，卡片说明原因并提供可执行的下一步。'),
      _Choices(
        labels: [
          for (final option in specStates) siteTranslate(context, option.label),
        ],
        value: message,
        change: (i) => setState(() => message = i),
      ),
      SiteCard(
        child: stack([
          heading(state.title, size: 20),
          detail(state.detail),
          if (state.action.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: button(siteTranslate(context, state.action), () {
                if (state.to.isNotEmpty) {
                  widget.onGo(state.to);
                } else {
                  setState(() => message = 3);
                }
              }),
            ),
        ]),
      ),
    ]);
  }

  Widget swatches(SitePalette p) {
    final season = SiteSeasonScope.maybeOf(context);
    final choices = {
      'spring': '春樱',
      'summer': '夏海',
      'autumn': '秋枫',
      'winter': '冬雪',
      if (season?.campaign ?? p.newYear) 'new-year': '2027',
    };
    final key = p.newYear ? 'new-year' : p.season.name;
    final index = choices.keys.toList().indexOf(key);
    final tones = {
      'paper': p.background,
      'surface': p.surface,
      'soft': p.soft,
      'ink': p.ink,
      'read-secondary': p.muted,
      'muted': p.muted,
      'line': p.line,
      'line-strong': p.strongLine,
      'accent': p.illustrationColors.$1,
      'on-accent': p.dark ? const Color(0xff151923) : Colors.white,
      'accent-ink': p.illustrationColors.$2,
      'danger': p.danger,
      'success': p.success,
    };
    Widget swatch(String token, String label) {
      final color = tones[token]!;
      final hex =
          '#${color.toARGB32().toRadixString(16).substring(2).toUpperCase()}';
      return Row(
        children: [
          Container(
            width: 32,
            height: 40,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              color: color,
              border: Border.all(color: p.line),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: stack([
              SiteText(
                label,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              Text('--$token', style: TextStyle(fontSize: 12, color: p.muted)),
              SelectableText(
                hex,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
            ], gap: 1),
          ),
        ],
      );
    }

    return stack([
      heading('颜色 Token'),
      detail('纸面、正文、说明和操作各有固定用途。切换季节或深浅色，可查看该主题实际使用的色值。'),
      actions([
        SizedBox(
          width: 152,
          height: 47,
          child: CustomPaint(
            painter: _Dots(p.season.name, p.ink, p.illustrationColors.$2),
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SiteText('四季配色'),
            Text(
              '0${index + 1} / 0${choices.length}',
              style: TextStyle(fontSize: 13, color: p.muted),
            ),
          ],
        ),
        SiteText(choices[key]!),
        OutlinedButton.icon(
          onPressed: season == null
              ? null
              : () => season.select(
                  choices.keys.elementAt((index + 1) % choices.length),
                ),
          label: const SiteText('下一季'),
          icon: const SiteIcon('arrowRight', size: 15),
        ),
      ]),
      actions([
        for (final entry in choices.entries)
          ChoiceChip(
            label: SiteText(entry.value),
            selected: entry.key == key,
            showCheckmark: false,
            onSelected: season == null ? null : (_) => season.select(entry.key),
          ),
        FilterChip(
          label: const SiteText('夜间模式'),
          avatar: SiteIcon(p.dark ? 'moon' : 'sun', size: 15),
          selected: p.dark,
          onSelected: widget.onTheme == null ? null : (_) => widget.onTheme!(),
        ),
      ]),
      const Divider(),
      LayoutBuilder(
        builder: (context, box) {
          final count =
              (box.maxWidth / (172 * MediaQuery.textScalerOf(context).scale(1)))
                  .floor()
                  .clamp(1, 5);
          return Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              for (final token in specSwatches)
                SizedBox(
                  width: (box.maxWidth + 16) / count - 16,
                  child: swatch(token.$1, token.$2),
                ),
            ],
          );
        },
      ),
    ]);
  }

  Widget typography(SitePalette p) {
    final w = MediaQuery.sizeOf(context).width;
    final sizes = [
      (w * .04).clamp(30.0, 48.0),
      (17.6 + w * .0075).clamp(22.0, 28.0),
      18.0,
      17.0,
      16.0,
      14.0,
      13.0,
    ];
    const heights = [1.25, 1.35, 1.45, 1.8, 1.5, 1.65, 1.5];
    return stack([
      heading('字体与阅读层级'),
      detail('页名与章节用宋体。条目、操作和说明用黑体，中文按自然字距排。长文每行约 38–44 个汉字。'),
      for (final (i, level) in specScale.indexed) ...[
        const Divider(height: 1),
        LayoutBuilder(
          builder: (context, box) {
            final role = detail(level.$1);
            final sample = SiteText(
              level.$2,
              style: TextStyle(
                fontFamily: i < 2 ? 'Songti SC' : null,
                fontFamilyFallback: i < 2 ? serif : null,
                fontSize: sizes[i],
                fontWeight: i < 3 ? FontWeight.w500 : FontWeight.w400,
                height: heights[i],
                color: i >= 5 ? p.muted : p.ink,
              ),
            );
            final metric = Text(
              level.$3,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 13,
                color: p.muted,
              ),
            );
            if (box.maxWidth < 600 ||
                MediaQuery.textScalerOf(context).scale(1) > 1.3) {
              return stack([
                actions([role, metric]),
                sample,
              ], gap: 4);
            }
            return Row(
              children: [
                SizedBox(width: 130, child: role),
                Expanded(child: sample),
                metric,
              ],
            );
          },
        ),
      ],
    ]);
  }

  Widget spacing(SitePalette p) => stack([
    heading('间距'),
    detail('以 4 px 为一格。名称和说明离得最近，条目之间其次，分组之间最远。'),
    Wrap(
      spacing: 20,
      runSpacing: 20,
      children: [
        for (final (size, role) in specSpaces)
          SizedBox(
            width: 228,
            child: Row(
              children: [
                SizedBox(
                  width: 60,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      width: size.toDouble(),
                      height: 14,
                      color: p.illustrationColors.$1,
                    ),
                  ),
                ),
                Expanded(
                  child: stack([
                    Text(
                      '$size px',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    detail(role),
                  ], gap: 3),
                ),
              ],
            ),
          ),
      ],
    ),
  ]);

  Widget example(String key) {
    Widget row(String icon, String text, {String? help}) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 3),
          child: SiteIcon(
            icon,
            size: 18,
            color: SitePalette.of(context).accent,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: stack([
            SiteText(
              text,
              style: const TextStyle(
                fontSize: 16,
                height: 1.5,
                fontWeight: FontWeight.w500,
              ),
            ),
            if (help != null) detail(help),
          ], gap: 4),
        ),
      ],
    );
    return SiteCard(
      padding: const EdgeInsets.all(16),
      child: stack(switch (key) {
        'plaza' => [
          heading('广场周边', size: 18),
          for (final item in specLinks)
            InkWell(
              onTap: () => widget.onGo(item.href),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: row(item.icon, item.name, help: item.hint),
              ),
            ),
          actions([
            TextButton(
              onPressed: () => widget.onGo('/friend-links'),
              child: const SiteText('浏览友链'),
            ),
            TextButton(
              onPressed: () => widget.onGo('/friend-links/apply'),
              child: const SiteText('申请友链'),
            ),
          ]),
        ],
        'requirements' => [
          heading('收录条件', size: 18),
          for (final rule in specRules) row(rule.$1, rule.$2),
        ],
        _ => [
          heading('支付中心', size: 18),
          detail('统一查看网站余额、充值订单和站内直供用量。'),
          TextButton(
            onPressed: () => widget.onGo('/payments'),
            child: const SiteText('进入支付中心'),
          ),
        ],
      }),
    );
  }

  Widget reading(SitePalette p) {
    final sample = specExamples[specimen];
    final asset = sample.key == 'plaza'
        ? 'plaza-${p.dark ? "dark" : "light"}'
        : sample.key;
    final width = compact ? 220 : sample.width;
    return stack([
      heading('辅助栏排版'),
      detail('先读名称，再读说明。图标、计数和箭头让出同一条文字起始线。'),
      _Choices(
        labels: [for (final e in specExamples) siteTranslate(context, e.name)],
        value: specimen,
        change: (i) => setState(() => specimen = i),
      ),
      pair(
        stack([
          actions([
            heading('现行样式', size: 19),
            detail('${sample.note} · ${sample.width} px'),
          ]),
          Center(
            child: Image.asset(
              'assets/edition/design-system/$asset.jpg',
              width: sample.width.toDouble(),
              fit: BoxFit.contain,
              semanticLabel: sample.name,
            ),
          ),
        ]),
        stack([
          actions([
            heading('二版规范', size: 19),
            toggle(
              compact ? '恢复原宽' : '试读窄栏',
              compact,
              (v) => setState(() => compact = v),
            ),
          ]),
          Center(
            child: SizedBox(
              width: width.toDouble(),
              child: example(sample.key),
            ),
          ),
        ]),
      ),
      detail(sample.source),
      actions([
        detail('新版试读宽度 $width px。'),
        TextButton(
          onPressed: () => widget.onGo(sample.path),
          child: SiteText(sample.link),
        ),
      ]),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final palette = SitePalette.of(context);
    final sections = [
      controls(),
      states(),
      swatches(palette),
      typography(palette),
      spacing(palette),
      reading(palette),
    ];
    return NativeSiteShell(
      controller: widget.controller,
      title: '月读设计系统',
      onTheme: widget.onTheme,
      onGo: widget.onGo,
      scrollController: scroll,
      maxWidth: 1152,
      child: stack([
        hero(palette),
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: palette.line)),
          ),
          child: Wrap(
            spacing: 27,
            children: [
              for (final section in specSections)
                TextButton(
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(40, 44),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    foregroundColor: palette.newYear
                        ? palette.accent
                        : palette.danger,
                  ),
                  onPressed: () => jump(section.$1),
                  child: SiteText(section.$2),
                ),
            ],
          ),
        ),
        for (final (index, section) in specSections.indexed)
          Padding(
            key: anchors[section.$1],
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: sections[index],
          ),
      ], gap: 24),
    );
  }
}

class _Choices extends StatelessWidget {
  const _Choices({
    required this.labels,
    required this.value,
    required this.change,
  });
  final List<String> labels;
  final int value;
  final ValueChanged<int> change;

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      for (final entry in {
        LogicalKeyboardKey.arrowLeft: TraversalDirection.left,
        LogicalKeyboardKey.arrowRight: TraversalDirection.right,
        LogicalKeyboardKey.arrowDown: TraversalDirection.down,
        LogicalKeyboardKey.arrowUp: TraversalDirection.up,
      }.entries)
        SingleActivator(entry.key): () =>
            FocusManager.instance.primaryFocus?.focusInDirection(entry.value),
    },
    child: FocusTraversalGroup(
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          for (final (i, label) in labels.indexed)
            ChoiceChip(
              label: Text(label),
              selected: i == value,
              showCheckmark: false,
              onSelected: (_) => change(i),
            ),
        ],
      ),
    ),
  );
}

class _Dots extends CustomPainter {
  const _Dots(this.season, this.ink, this.accent);
  final String season;
  final Color ink, accent;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 280, size.height / 85);
    final paint = Paint()..color = ink.withValues(alpha: .16);
    void dot(int x, int y, double r) =>
        canvas.drawCircle(Offset(x * 5 + 2.5, y * 5 + 2.5), r, paint);
    for (int i = 0; i < 56; i++) {
      for (int j = 0; j < 17; j++) {
        dot(i, j, .9);
      }
    }
    void stamp(List<String> lines, int dx, int dy) {
      for (final (y, line) in lines.indexed) {
        for (int x = 0; x < line.length; x++) {
          if (line[x] == '1' || line[x] == 'x') {
            dot(x + dx, y + dy, 1.65);
          }
        }
      }
    }

    paint.color = accent;
    stamp(specMarks[season]!, 1, 2);
    paint.color = ink;
    for (int i = 0; i < season.length; i++) {
      stamp(specLetters[season[i].toUpperCase()]!, 19 + 6 * i, 5);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Dots old) =>
      old.season != season || old.ink != ink || old.accent != accent;
}
