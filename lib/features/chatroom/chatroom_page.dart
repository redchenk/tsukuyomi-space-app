import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/site_localization.dart';
import '../room/room_controller.dart';
import '../site/login_dialog.dart';
import '../site/site_widgets.dart';
import '../../core/site_theme.dart';
import '../site/native_site_shell.dart';
import '../site/site_icon.dart';
import 'chatroom_copy.dart';
import 'chatroom_session.dart';

class ChatroomPage extends StatefulWidget {
  const ChatroomPage({
    super.key,
    required this.controller,
    required this.onGo,
    this.channel,
    this.onTheme,
  });
  final RoomController controller;
  final ValueChanged<String> onGo;
  final String? channel;
  final VoidCallback? onTheme;
  @override
  State<ChatroomPage> createState() => _ChatroomPageState();
}

class _ChatroomPageState extends State<ChatroomPage>
    with WidgetsBindingObserver {
  final scaffold = GlobalKey<ScaffoldState>();
  final input = TextEditingController(), feed = ScrollController();
  final focus = FocusNode(), finderFocus = FocusNode();
  final search = TextEditingController();
  final ribbon = ScrollController();
  final channelKeys = {for (final id in channelIds) id: GlobalKey()};
  bool searching = false;
  double previousOffset = 0;
  SitePalette get p => SitePalette.of(context);
  bool get wide => MediaQuery.sizeOf(context).width >= 1100;
  bool get filtered => searching && search.text.trim().isNotEmpty;
  int get characterCount => input.text.trim().runes.length;
  String get channelName => t('channel_${session.channel}');
  static const art = {
    'lobby': 'walk/canal',
    'studio': 'commons/pixel',
    'games': 'commons/train',
    'ai': 'commons/wiki-scene',
    'tech': 'commons/paper',
  };
  static const icons = {
    'lobby': 'messages',
    'ai': 'sparkles',
    'games': 'gamepad',
    'studio': 'penTool',
    'tech': 'code',
  };
  late final ChatroomSession session;
  ChannelDraft? displayed;
  bool current = false, foreground = true, roster = true, newBelow = false;
  int lastId = 0;
  String get language => SiteLocaleScope.maybeOf(context)?.language ?? 'zh';
  String t(String key) =>
      (chatroomCopy[language] ?? chatroomCopy['zh']!)[key] ?? key;
  String get mention => switch (language) {
    'ja' => '@ヤチヨ',
    'en' => '@Yachiyo',
    _ => '@八千代',
  };
  bool get compact => MediaQuery.sizeOf(context).width <= 760;
  @override
  void initState() {
    super.initState();
    session = ChatroomSession(widget.controller, widget.channel)
      ..addListener(_changed);
    focus.onKeyEvent = (node, event) {
      final platform = Theme.of(context).platform;
      if (!{
            TargetPlatform.macOS,
            TargetPlatform.windows,
            TargetPlatform.linux,
          }.contains(platform) ||
          event.logicalKey != LogicalKeyboardKey.enter &&
              event.logicalKey != LogicalKeyboardKey.numpadEnter ||
          HardwareKeyboard.instance.isShiftPressed ||
          !input.value.composing.isCollapsed) {
        return KeyEventResult.ignored;
      }
      if (event is KeyDownEvent) {
        unawaited(_send());
      }
      return KeyEventResult.handled;
    };
    displayed = session.draft;
    WidgetsBinding.instance.addObserver(this);
    feed.addListener(_scroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _showChannel();
    });
    finderFocus.onKeyEvent = (node, event) {
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.escape &&
          search.value.composing.isCollapsed) {
        _changeSearch();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    };
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    current = ModalRoute.isCurrentOf(context) ?? true;
    session.activate(current && foreground);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    session.activate(current && foreground);
  }

  void _scroll() {
    if (!filtered && newBelow && feed.hasClients && feed.offset < 85) {
      setState(() => newBelow = false);
    }
  }

  void _changed() {
    if (!mounted) return;
    final draft = session.draft;
    if (!identical(draft, displayed)) {
      lastId = 0;
      newBelow = false;
      searching = false;
      search.clear();
      displayed = draft;
      if (feed.hasClients) feed.jumpTo(0);
    }
    if (input.text != draft.text) {
      input.value = TextEditingValue(
        text: draft.text,
        selection: TextSelection.collapsed(offset: draft.text.length),
      );
    }
    final id = session.messages.lastKey() ?? 0;
    if (lastId != 0 && id > lastId && feed.hasClients && feed.offset >= 85) {
      newBelow = true;
    }
    lastId = id;
    setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    session.dispose();
    search.dispose();
    finderFocus.dispose();
    ribbon.dispose();
    input.dispose();
    feed.dispose();
    focus.dispose();
    super.dispose();
  }

  void _login() => showSiteLogin(context, widget.controller);
  void _mention() {
    if (session.user == null) {
      _login();
      return;
    }
    if (session.draft.sending) return;
    if (!RegExp(
      r'[@＠](?:月见八千代|月見八千代|八千代|ヤチヨ|yachiyo\b)',
      caseSensitive: false,
    ).hasMatch(input.text)) {
      session.draft.text = '$mention ${input.text}';
      _changed();
    }
    focus.requestFocus();
  }

  void _notice(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  Future<void> _action(int id, String action) async {
    try {
      await session.action(id, action);
      if (mounted && {'report', 'mute'}.contains(action)) {
        _notice(t(action == 'mute' ? 'muted' : 'reported'));
      }
    } catch (error) {
      if (mounted) _notice('$error');
    }
  }

  Future<void> _manage() async {
    final owner = session.user, origin = widget.controller.settings.siteUrl;
    try {
      final data = await session.reports();
      if (!mounted || !session.moderator || session.user != owner) return;
      final rows = rowsOf(data['items']);
      final choice = await showDialog<(int, String)>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: Text(t('manage')),
          children: [
            ListTile(
              title: Text('${t('active')} · ${data['activeToday'] ?? 0}'),
            ),
            if (rows.isEmpty) ListTile(title: Text(t('noReports'))),
            for (final row in rows)
              ListTile(
                title: Text(textOf(row, 'content')),
                subtitle: Text('${row['nickname'] ?? ''} · ${row['reports']}'),
                trailing: PopupMenuButton<String>(
                  onSelected: (action) =>
                      Navigator.pop(ctx, (row['id'] as int, action)),
                  itemBuilder: (_) => [
                    for (final a in ['dismiss', 'remove', 'mute'])
                      PopupMenuItem(
                        value: a,
                        child: Text(t(a == 'remove' ? 'withdraw' : a)),
                      ),
                  ],
                ),
              ),
          ],
        ),
      );
      if (mounted &&
          choice != null &&
          session.moderator &&
          owner == session.user &&
          origin == widget.controller.settings.siteUrl) {
        await _action(choice.$1, choice.$2);
      }
    } catch (error) {
      if (mounted) _notice('$error');
    }
  }

  @override
  void didUpdateWidget(ChatroomPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.channel != oldWidget.channel) {
      session.select(widget.channel ?? channelIds.first);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showChannel();
      });
    }
  }

  void _showChannel() {
    final current = channelKeys[session.channel]?.currentContext;
    if (current != null) {
      Scrollable.ensureVisible(
        current,
        alignment: .5,
        duration: const Duration(milliseconds: 180),
      );
    }
  }

  void _select(String id) {
    if (scaffold.currentState?.isDrawerOpen == true) {
      scaffold.currentState!.closeDrawer();
    }
    session.select(id);
    _showChannel();
  }

  void _bottom() {
    if (feed.hasClients) feed.jumpTo(0);
    if (newBelow) setState(() => newBelow = false);
  }

  void _changeSearch({bool restore = true}) {
    setState(() {
      searching = !searching;
      if (searching) {
        previousOffset = feed.hasClients ? feed.offset : 0;
      } else {
        search.clear();
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (searching) {
        finderFocus.requestFocus();
      } else if (restore && feed.hasClients) {
        feed.jumpTo(previousOffset.clamp(0.0, feed.position.maxScrollExtent));
      }
    });
  }

  Future<void> _send() async {
    final pending = session.draft;
    if (session.user == null ||
        pending.sending ||
        characterCount == 0 ||
        characterCount > 2000) {
      return;
    }
    await session.send();
    if (!mounted ||
        !identical(session.draft, pending) ||
        pending.text.isNotEmpty) {
      return;
    }
    if (searching) _changeSearch(restore: false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _bottom();
    });
  }

  void _reply(int id) {
    if (searching) _changeSearch();
    if (session.user == null) {
      _login();
      return;
    }
    if (session.draft.sending) return;
    session.setReply(id);
    focus.requestFocus();
  }

  Widget _cover({bool sidebar = false}) {
    final text = sidebar ? t('title') : t('topic_${session.channel}');
    return ClipRRect(
      borderRadius: BorderRadius.circular(compact && !sidebar ? 12 : 15),
      child: Stack(
        children: [
          Positioned.fill(
            child: Image.asset(
              'assets/edition/${art[sidebar ? 'lobby' : session.channel]}.webp',
              fit: BoxFit.cover,
              alignment: const Alignment(0, .16),
              excludeFromSemantics: true,
            ),
          ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    Colors.black.withValues(alpha: .6),
                  ],
                ),
              ),
            ),
          ),
          Container(
            width: double.infinity,
            alignment: Alignment.bottomLeft,
            padding: EdgeInsets.all(
              sidebar
                  ? 17
                  : compact
                  ? 11
                  : 20,
            ),
            constraints: BoxConstraints(
              minHeight: sidebar
                  ? 110
                  : compact
                  ? 82
                  : 132,
            ),
            child: Text(
              text,
              style: TextStyle(
                fontSize: sidebar
                    ? 18
                    : compact
                    ? 13
                    : 15,
                fontWeight: sidebar ? FontWeight.w700 : FontWeight.w500,
                color: Colors.white,
                height: 1.5,
                shadows: const [Shadow(color: Colors.black54, blurRadius: 5)],
              ),
            ),
          ),
          if (compact && sidebar)
            Positioned(
              right: 5,
              top: 5,
              child: IconButton.filled(
                onPressed: () => scaffold.currentState?.closeDrawer(),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.black45,
                  foregroundColor: Colors.white,
                ),
                tooltip: t('close'),
                icon: const Icon(Icons.close, size: 18),
              ),
            ),
        ],
      ),
    );
  }

  Widget _channel(String id, {bool horizontal = false}) {
    final active = id == session.channel;
    final color = active ? p.accent : p.ink;
    return Semantics(
      selected: active,
      button: true,
      child: Material(
        key: horizontal ? channelKeys[id] : ValueKey('channel-$id'),
        color: active ? p.selected : Colors.transparent,
        borderRadius: BorderRadius.circular(horizontal ? 24 : 12),
        child: InkWell(
          onTap: () => _select(id),
          borderRadius: BorderRadius.circular(horizontal ? 24 : 12),
          child: Container(
            constraints: BoxConstraints(minHeight: horizontal ? 36 : 46),
            padding: EdgeInsets.symmetric(
              horizontal: horizontal ? 10 : 13,
              vertical: 7,
            ),
            child: Row(
              mainAxisSize: horizontal ? MainAxisSize.min : MainAxisSize.max,
              children: [
                SiteIcon(icons[id]!, size: horizontal ? 16 : 18, color: color),
                SizedBox(width: horizontal ? 6 : 10),
                Flexible(
                  fit: horizontal ? FlexFit.loose : FlexFit.tight,
                  child: Text(
                    t('channel_$id'),
                    style: TextStyle(
                      fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                      fontSize: horizontal ? 13 : 15,
                      color: color,
                    ),
                  ),
                ),
                if (session.unread.contains(id))
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Semantics(
                      label: t('jump'),
                      child: CircleAvatar(radius: 3, backgroundColor: p.coral),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  double get rail =>
      (MediaQuery.sizeOf(context).width * .0166).clamp(17.0, 30.0);
  double get gutter => compact
      ? 14
      : (MediaQuery.sizeOf(context).width * .024).clamp(20.0, 42.0);
  TextStyle get subtle => TextStyle(fontSize: 12, color: p.muted, height: 1.55);
  Widget _sidebar() => Container(
    padding: EdgeInsets.fromLTRB(rail, rail, rail, 0),
    decoration: BoxDecoration(
      color: p.surface,
      border: Border(right: BorderSide(color: p.line)),
    ),
    child: CustomScrollView(
      slivers: [
        SliverList.list(
          children: [
            _cover(sidebar: true),
            const SizedBox(height: 17),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 8, 8),
              child: Text(t('channels'), style: subtle),
            ),
            for (final id in channelIds) _channel(id),
          ],
        ),
        SliverFillRemaining(
          hasScrollBody: false,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.only(top: 16, bottom: 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Divider(height: 20, color: p.line),
                  Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: p.selected,
                        radius: 16,
                        child: SiteIcon(
                          session.rewarded ? 'check' : 'sparkles',
                          color: p.accent,
                          size: 18,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              t('growth'),
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                              ),
                            ),
                            Text(
                              session.rewarded
                                  ? t('awarded')
                                  : '${t("xp")} +5 XP',
                              style: subtle,
                            ),
                          ],
                        ),
                      ),
                      if (session.moderator)
                        IconButton(
                          onPressed: () {
                            scaffold.currentState?.closeDrawer();
                            _manage();
                          },
                          tooltip: t('manage'),
                          icon: const Icon(Icons.shield_outlined, size: 18),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
  );
  Widget _portrait(double size) => ClipOval(
    child: Image.asset(
      'assets/images/sakura/yachiyo-portrait.webp',
      width: size,
      height: size,
      fit: BoxFit.cover,
      alignment: const Alignment(0, -.52),
      excludeFromSemantics: true,
    ),
  );
  Widget _roster() {
    final avatars = <String, String>{
      if (widget.controller.account != null)
        widget.controller.account!.id: widget.controller.account!.avatar,
      for (final item in session.messages.values)
        if (item['userId'] != null &&
            item['removed'] != true &&
            textOf(item, 'avatar').isNotEmpty)
          textOf(item, 'userId'): textOf(item, 'avatar'),
    };
    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(left: BorderSide(color: p.line)),
      ),
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(rail, 10, 10, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${t("online")} ${session.members.isEmpty ? '' : session.members.length}',
                    style: subtle.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: t('close'),
                  onPressed: () {
                    if (wide) {
                      setState(() => roster = false);
                    } else {
                      scaffold.currentState?.closeEndDrawer();
                    }
                  },
                  icon: const Icon(Icons.close, size: 18),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(rail, 0, rail, 18),
              children: [
                Material(
                  color: p.soft,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () {
                      scaffold.currentState?.closeEndDrawer();
                      _mention();
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 13,
                      ),
                      child: Row(
                        children: [
                          _portrait(36),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  t('yachiyo'),
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  '${t("ai")} · ${t("free")}',
                                  style: subtle,
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.alternate_email,
                            color: p.accent,
                            size: 17,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  session.members.isEmpty
                      ? t('noMembers')
                      : '${session.members.length} ${t("here")}',
                  style: subtle,
                ),
                for (final member in session.members)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    child: Row(
                      children: [
                        SiteAvatar(
                          value: avatars[textOf(member, 'id')] ?? '',
                          name: textOf(member, 'name', '?'),
                          site: widget.controller.settings.siteUrl,
                          size: 36,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                textOf(member, 'name'),
                                style: const TextStyle(fontSize: 14),
                              ),
                              if (textOf(member, 'id') == session.user)
                                SiteText('我', style: subtle),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _header(int hits, {required bool smallHeight}) {
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final on = wide ? roster : scaffold.currentState?.isEndDrawerOpen == true;
    final title = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SiteIcon(icons[session.channel]!, size: 20, color: p.ink),
        SizedBox(width: compact ? 6 : 9),
        Flexible(
          child: Text(
            channelName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: compact ? 15 : 18,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        if (compact) ...[
          const SizedBox(width: 4),
          const SiteIcon('chevronDown', size: 14),
        ],
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (compact &&
            !smallHeight &&
            MediaQuery.viewInsetsOf(context).bottom == 0) ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            controller: ribbon,
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
            child: Row(
              children: [
                for (final id in channelIds)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: _channel(id, horizontal: true),
                  ),
              ],
            ),
          ),
          Divider(height: 1, color: p.line),
        ],
        Container(
          constraints: BoxConstraints(
            minHeight: smallHeight
                ? 44
                : compact
                ? 50
                : 65,
          ),
          padding: EdgeInsets.only(
            left: compact ? 10 : gutter,
            right: compact ? 7 : gutter,
          ),
          child: LayoutBuilder(
            builder: (context, box) {
              final status = box.maxWidth >= 348 * scale;
              return Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: compact
                              ? InkWell(
                                  key: const Key('channel-picker'),
                                  onTap: () =>
                                      scaffold.currentState?.openDrawer(),
                                  child: Container(
                                    constraints: const BoxConstraints(
                                      minHeight: 44,
                                    ),
                                    child: Center(widthFactor: 1, child: title),
                                  ),
                                )
                              : title,
                        ),
                        if (status)
                          Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: _chip(
                              t(session.status),
                              color: session.status == 'reconnecting'
                                  ? p.coral
                                  : null,
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const Key('channel-find'),
                    onPressed: _changeSearch,
                    tooltip: siteTranslate(
                      context,
                      searching ? '结束查找' : '查找消息',
                    ),
                    icon: Icon(
                      searching ? Icons.close : Icons.search,
                      size: 20,
                      color: searching ? p.accent : p.ink,
                    ),
                  ),
                  TextButton(
                    key: const Key('channel-members'),
                    onPressed: () {
                      if (wide) {
                        setState(() => roster = !roster);
                      } else {
                        scaffold.currentState?.openEndDrawer();
                      }
                    },
                    style: TextButton.styleFrom(
                      minimumSize: const Size(44, 44),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    child: Tooltip(
                      message: t('online'),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SiteIcon(
                            'users',
                            color: on ? p.accent : p.ink,
                            size: 20,
                          ),
                          if (session.members.isNotEmpty && scale < 1.6)
                            Padding(
                              padding: const EdgeInsets.only(left: 6),
                              child: Text(
                                '${session.members.length}',
                                style: TextStyle(color: p.muted),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        Divider(color: p.line, height: 1),
        if (searching)
          Container(
            color: p.soft,
            padding: EdgeInsets.symmetric(horizontal: gutter),
            child: Row(
              children: [
                Icon(Icons.search, color: p.muted, size: 17),
                const SizedBox(width: 9),
                Expanded(
                  child: TextField(
                    key: const Key('channel-query'),
                    controller: search,
                    focusNode: finderFocus,
                    maxLength: 80,
                    decoration:
                        InputDecoration.collapsed(
                          hintText: siteTranslate(context, '查找已加载的消息或昵称'),
                        ).copyWith(
                          counterText: '',
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          disabledBorder: InputBorder.none,
                          filled: false,
                          constraints: const BoxConstraints(minHeight: 44),
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 11,
                          ),
                        ),
                    textInputAction: TextInputAction.search,
                    onChanged: (_) {
                      setState(() {});
                      if (feed.hasClients) feed.jumpTo(0);
                    },
                  ),
                ),
                if (filtered)
                  Text('$hits', key: const Key('channel-hits'), style: subtle),
              ],
            ),
          ),
      ],
    );
  }

  String speaker(Map m) => m['userId'] == null
      ? t('yachiyo')
      : textOf(m, 'nickname', textOf(m, 'authorName'));
  DateTime? _date(Map m) => switch (m['createdAt']) {
    num n => DateTime.fromMillisecondsSinceEpoch(n.toInt()),
    String s => DateTime.tryParse(s)?.toLocal(),
    _ => null,
  };
  String _day(Map m) {
    final d = _date(m);
    if (d == null) return '';
    return switch (language) {
      'zh' || 'ja' => '${d.month}月${d.day}日',
      _ => MaterialLocalizations.of(context).formatShortMonthDay(d),
    };
  }

  Widget _chip(String name, {bool assistant = false, Color? color}) =>
      Container(
        decoration: BoxDecoration(
          color: assistant ? p.selected : p.soft,
          borderRadius: BorderRadius.circular(22),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        child: Text(
          name,
          style: TextStyle(
            fontSize: 11,
            color: color ?? (assistant ? p.accent : p.muted),
            height: 1.4,
          ),
        ),
      );
  Widget _message(Map<String, dynamic> m) {
    final id = m['id'] as int, removed = m['removed'] == true;
    final bot = m['userId'] == null,
        own = textOf(m, 'userId') == session.user,
        date = _date(m);
    final size = compact ? 34.0 : 40.0;
    final reply = IconButton(
      key: ValueKey('channel-reply-$id'),
      tooltip: t('reply'),
      onPressed: () => _reply(id),
      icon: Icon(Icons.reply_outlined, size: 17, color: p.muted),
      visualDensity: VisualDensity.compact,
    );
    return Padding(
      key: ValueKey(id),
      padding: EdgeInsets.symmetric(vertical: compact ? 10 : 13),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          bot
              ? _portrait(size)
              : SiteAvatar(
                  value: textOf(m, 'avatar'),
                  name: speaker(m),
                  site: widget.controller.settings.siteUrl,
                  size: size,
                ),
          SizedBox(width: compact ? 9 : 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: compact ? 6 : 9,
                  runSpacing: 3,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      speaker(m),
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: compact ? 13 : 15,
                        color: p.ink,
                      ),
                    ),
                    _chip(bot ? 'AI' : 'Lv.${m["level"] ?? 1}', assistant: bot),
                    if (date != null)
                      Text(
                        MaterialLocalizations.of(context).formatTimeOfDay(
                          TimeOfDay.fromDateTime(date),
                          alwaysUse24HourFormat: language != 'en',
                        ),
                        style: subtle,
                      ),
                  ],
                ),
                if (!removed && m['replyTo'] != null)
                  Container(
                    margin: const EdgeInsets.symmetric(vertical: 5),
                    padding: const EdgeInsets.only(left: 10),
                    decoration: BoxDecoration(
                      border: Border(
                        left: BorderSide(width: 2, color: p.accent),
                      ),
                    ),
                    child: Text(
                      '↳ ${m["quote"] ?? t("removed")}',
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: subtle,
                    ),
                  ),
                const SizedBox(height: 3),
                SelectableText(
                  removed ? t('removed') : textOf(m, 'content'),
                  style: TextStyle(
                    fontSize: compact ? 14 : 15,
                    color: removed ? p.muted : p.ink,
                    height: 1.55,
                  ),
                ),
                if (!removed && ['pending', 'failed'].contains(m['aiStatus']))
                  Text(
                    t(m['aiStatus'] == 'pending' ? 'waiting' : 'failed'),
                    style: subtle,
                  ),
              ],
            ),
          ),
          if (!removed) reply,
          if (!removed && session.user != null)
            PopupMenuButton<String>(
              tooltip: t('actions'),
              iconSize: 17,
              padding: EdgeInsets.zero,
              icon: Icon(Icons.more_horiz, color: p.muted),
              onSelected: (a) {
                if (a == 'reply') {
                  _reply(id);
                } else {
                  unawaited(_action(id, a));
                }
              },
              itemBuilder: (_) => [
                for (final a in [
                  'reply',
                  if (!own) 'report',
                  if (own || session.moderator) 'remove',
                  if (session.moderator && !bot) 'mute',
                ])
                  PopupMenuItem(
                    value: a,
                    child: Text(t(a == 'remove' ? 'withdraw' : a)),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  List<Map<String, dynamic>> get _results {
    final filter = search.text.trim().toLowerCase();
    return session.messages.values
        .where(
          (m) =>
              !filtered ||
              m['removed'] != true &&
                  (speaker(m).toLowerCase().contains(filter) ||
                      textOf(m, 'content').toLowerCase().contains(filter)),
        )
        .toList(growable: false);
  }

  Widget _intro() {
    final live = session.status == 'live';
    return Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircleAvatar(
            radius: 24,
            backgroundColor: p.selected,
            child: SiteIcon(
              filtered ? 'search' : icons[session.channel]!,
              color: p.accent,
              size: 22,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            filtered
                ? siteTranslate(context, '没有找到消息')
                : t(live ? 'first' : session.status),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          if (filtered)
            TextButton(onPressed: _changeSearch, child: const SiteText('返回本频道'))
          else
            Text(
              live ? t('invite') : channelName,
              style: subtle,
              textAlign: TextAlign.center,
            ),
        ],
      ),
    );
  }

  Widget _timeline(
    List<Map<String, dynamic>> rows, {
    required bool smallHeight,
  }) {
    final showArt = !smallHeight && !filtered && !session.older;
    final insets = EdgeInsets.fromLTRB(gutter, compact ? 13 : 22, gutter, 16);
    final head = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showArt) ...[_cover(), SizedBox(height: compact ? 12 : 17)],
        if (session.older)
          Center(
            child: TextButton(
              onPressed: session.loadingOlder ? null : session.earlier,
              child: Text(t('older')),
            ),
          ),
      ],
    );
    if (rows.isEmpty) {
      return CustomScrollView(
        slivers: [
          SliverPadding(
            padding: insets.copyWith(bottom: 0),
            sliver: SliverToBoxAdapter(child: head),
          ),
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(child: _intro()),
          ),
        ],
      );
    }
    return Align(
      alignment: Alignment.topCenter,
      child: ListView.builder(
        controller: feed,
        reverse: true,
        shrinkWrap: rows.length < 14,
        padding: insets,
        itemCount: rows.length + 1,
        itemBuilder: (context, index) {
          final i = rows.length - 1 - index;
          if (i < 0) return head;
          final date = _day(rows[i]);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (date.isNotEmpty &&
                  (i == 0 ? !showArt : date != _day(rows[i - 1])))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(date, textAlign: TextAlign.center, style: subtle),
                ),
              _message(rows[i]),
            ],
          );
        },
      ),
    );
  }

  Widget _composer({required bool smallHeight}) {
    final reply = session.messages[session.draft.replyTo];
    final busy = session.draft.sending,
        valid = characterCount > 0 && characterCount <= 2000;
    final inset = compact ? 12.0 : gutter;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        inset,
        4,
        inset,
        smallHeight
            ? 6
            : compact
            ? 10
            : 22,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (newBelow && !filtered)
            Center(
              child: OutlinedButton(
                onPressed: _bottom,
                child: Text('${t("jump")} ↓'),
              ),
            ),
          if (session.feedback.isNotEmpty || session.awardedXp != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                session.feedback.isNotEmpty
                    ? session.feedback
                    : '${t("earned")} +${session.awardedXp} XP',
                style: subtle,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ListenableBuilder(
            listenable: focus,
            builder: (context, child) => DecoratedBox(
              decoration: BoxDecoration(
                color: p.surface,
                border: Border.all(color: focus.hasFocus ? p.accent : p.line),
                borderRadius: BorderRadius.circular(18),
                boxShadow: [
                  BoxShadow(
                    color: focus.hasFocus
                        ? p.accent.withValues(alpha: .08)
                        : Colors.black.withValues(alpha: .03),
                    blurRadius: focus.hasFocus ? 0 : 18,
                    spreadRadius: focus.hasFocus ? 3 : 0,
                  ),
                ],
              ),
              child: child,
            ),
            child: Padding(
              padding: compact
                  ? const EdgeInsets.fromLTRB(12, 5, 8, 6)
                  : const EdgeInsets.fromLTRB(16, 10, 12, 9),
              child: session.user == null
                  ? Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(t('guest'), style: subtle.copyWith(fontSize: 14)),
                        OutlinedButton(
                          onPressed: _login,
                          child: Text('${t("login")} →'),
                        ),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (reply != null)
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${t("reply")} · ${speaker(reply)}',
                                  style: subtle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              IconButton(
                                onPressed: busy
                                    ? null
                                    : () => session.setReply(null),
                                icon: const Icon(Icons.close, size: 15),
                                tooltip: t('cancel'),
                                visualDensity: VisualDensity.compact,
                              ),
                            ],
                          ),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: smallHeight
                                ? 36
                                : compact
                                ? 41
                                : 58,
                          ),
                          child: TextField(
                            key: const Key('channel-input'),
                            controller: input,
                            focusNode: focus,
                            enabled: !busy,
                            keyboardType: TextInputType.multiline,
                            textInputAction: TextInputAction.newline,
                            maxLines: smallHeight
                                ? 2
                                : compact
                                ? 4
                                : 5,
                            minLines: 1,
                            maxLength: 4000,
                            decoration:
                                InputDecoration.collapsed(
                                  hintText: '${t("placeholder")} $channelName…',
                                ).copyWith(
                                  counterText: '',
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  disabledBorder: InputBorder.none,
                                  filled: false,
                                  contentPadding: const EdgeInsets.symmetric(
                                    vertical: 4,
                                  ),
                                ),
                            onChanged: (v) =>
                                setState(() => session.draft.text = v),
                          ),
                        ),
                        LayoutBuilder(
                          builder: (context, box) {
                            final changes = MediaQuery.textScalerOf(context)
                                .scale(1);
                            final mentionControl = TextButton(
                              key: const Key('channel-mention'),
                              onPressed: busy ? null : _mention,
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                ),
                                minimumSize: const Size(40, 40),
                              ),
                              child: Text(
                                compact ? mention : '$mention  ${t("free")}',
                                style: const TextStyle(fontSize: 13),
                              ),
                            );
                            final send = FilledButton.icon(
                              key: const Key('channel-send'),
                              onPressed: busy || !valid ? null : _send,
                              style: FilledButton.styleFrom(
                                padding: EdgeInsets.symmetric(
                                  horizontal: compact ? 14 : 19,
                                ),
                                minimumSize: const Size(45, 40),
                              ),
                              icon: const SiteIcon('send', size: 16),
                              label: Text(t('send')),
                            );
                            final count = Text(
                              '$characterCount/2000',
                              style: subtle.copyWith(
                                color: characterCount > 2000
                                    ? p.danger
                                    : p.muted,
                              ),
                            );
                            if (box.maxWidth <
                                (compact ? 294 : 422) * changes) {
                              return Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [mentionControl, count, send],
                              );
                            }
                            return Row(
                              children: [
                                Flexible(
                                  fit: FlexFit.tight,
                                  child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: mentionControl,
                                  ),
                                ),
                                count,
                                const SizedBox(width: 12),
                                send,
                              ],
                            );
                          },
                        ),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = _results;
    final width = MediaQuery.sizeOf(context).width;
    final drawerWidth = (width * .84).clamp(0.0, 300.0);
    return NativeSiteShell(
      controller: widget.controller,
      onGo: widget.onGo,
      title: t('title'),
      onTheme: widget.onTheme,
      fixedViewport: true,
      child: Scaffold(
        key: scaffold,
        backgroundColor: p.surface,
        resizeToAvoidBottomInset: false,
        drawer: compact
            ? Drawer(
                width: drawerWidth,
                shape: const RoundedRectangleBorder(),
                child: _sidebar(),
              )
            : null,
        endDrawer: !wide
            ? Drawer(
                width: drawerWidth,
                shape: const RoundedRectangleBorder(),
                child: _roster(),
              )
            : null,
        body: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!compact)
              SizedBox(
                width: (width * .18).clamp(205.0, 300.0),
                child: _sidebar(),
              ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) {
                  final small = box.maxHeight < 450;
                  return Column(
                    children: [
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: box.maxHeight * .46,
                        ),
                        child: SingleChildScrollView(
                          child: _header(rows.length, smallHeight: small),
                        ),
                      ),
                      Expanded(child: _timeline(rows, smallHeight: small)),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: box.maxHeight * .48,
                        ),
                        child: SingleChildScrollView(
                          reverse: true,
                          child: _composer(smallHeight: small),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            if (wide && roster)
              SizedBox(
                width: (width * .1875).clamp(205.0, 310.0),
                child: _roster(),
              ),
          ],
        ),
      ),
    );
  }
}
