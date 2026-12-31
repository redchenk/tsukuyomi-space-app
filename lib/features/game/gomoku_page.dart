import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/llm_client.dart';
import '../../core/site_client.dart';
import '../../core/site_localization.dart';
import '../../core/site_theme.dart';
import '../room/room_controller.dart';
import '../site/edition_session.dart';
import '../site/edition_widgets.dart';
import '../site/native_site_shell.dart';
import '../site/site_guide.dart';
import '../site/site_icon.dart';
import '../site/site_widgets.dart';
import 'arcade_art.dart';
import 'gomoku.dart';
import 'gomoku_board.dart';
import 'gomoku_companion.dart';

int? _choose(String saved) => Gomoku.restore(saved)?.choose();

class GomokuPage extends StatefulWidget {
  const GomokuPage({
    super.key,
    required this.controller,
    required this.onGo,
    this.onTheme,
    this.path = '/game/gomoku',
    this.loadNative = true,
    this.chat,
  });
  final RoomController controller;
  final ValueChanged<String> onGo;
  final VoidCallback? onTheme;
  final String path;
  final bool loadNative;
  final ChatService? chat;
  @override
  State<GomokuPage> createState() => _GomokuPageState();
}

class _GomokuPageState extends State<GomokuPage> with WidgetsBindingObserver {
  final settingsKey = GlobalKey();
  final text = TextEditingController();
  final _games = <bool, Gomoku>{};
  final _storageAvailable = <bool, bool>{};
  late final GomokuCompanion companion;
  RoomController get c => widget.controller;
  String t(String key) => arcadeCopy(context, key);
  SitePalette get p => SitePalette.of(context);
  Gomoku game = Gomoku();
  bool local = false,
      loaded = false,
      thinking = false,
      resumed = false,
      active = true,
      chatOpen = false;
  int revision = 0, nextHuman = 1;
  String nextDifficulty = 'casual';
  int? hint;
  Timer? _timer;
  Future<void> writes = Future.value();
  bool get requestedLocal =>
      Uri.parse(widget.path).queryParameters['mode'] == 'local';
  bool get finished => game.winner != 0 || game.draw;
  bool get interactive =>
      loaded && !thinking && !finished && (local || game.turn == game.human);
  bool get undoable =>
      loaded &&
      (local
          ? game.moves.isNotEmpty
          : game.moves.any((i) => game.board[i] == game.human));
  String _key(bool twoPlayers) => twoPlayers ? 'gomoku:v1.local' : 'gomoku:v1';
  String get _language => SiteLocaleScope.maybeOf(context)?.language ?? 'zh';
  String get status {
    if (game.draw) return t('draw');
    if (local) {
      if (game.winner != 0) {
        return siteTranslate(context, game.winner == 1 ? '黑棋获胜' : '白棋获胜');
      }
      return siteTranslate(context, game.turn == 1 ? '轮到黑棋' : '轮到白棋');
    }
    if (game.winner != 0) return t(game.winner == game.human ? 'win' : 'lose');
    return t(thinking ? 'thinking' : 'yourTurn');
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    companion = GomokuCompanion(c, client: widget.chat);
    _chatOwner = EditionSession(c);
    c.addListener(_accountChanged);
    _open(requestedLocal);
  }

  late EditionSession _chatOwner;
  void _accountChanged() {
    if (!_chatOwner.current) {
      text.clear();
      _chatOwner = EditionSession(c);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    active = state == AppLifecycleState.resumed;
    if (!active && companion.busy) companion.cancel();
  }

  @override
  void didUpdateWidget(GomokuPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.path != oldWidget.path && requestedLocal != local) {
      _open(requestedLocal);
    }
  }

  @override
  void dispose() {
    revision++;
    _timer?.cancel();
    c.removeListener(_accountChanged);
    companion.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _rules.dispose();
    text.dispose();
    super.dispose();
  }

  void _cancelTurn() {
    revision++;
    _timer?.cancel();
    thinking = false;
    companion.cancel();
  }

  Future<void> _open(bool twoPlayers) async {
    if (loaded) _games[local] = game;
    _cancelTurn();
    companion.reset();
    text.clear();
    final epoch = revision;
    setState(() {
      local = twoPlayers;
      loaded = false;
      hint = null;
    });
    var match = _games[local];
    if (match == null) {
      try {
        final saved = await c.storage.draft(_key(twoPlayers));
        match = Gomoku.restore(saved);
      } catch (_) {
        _storageAvailable[twoPlayers] = false;
      }
    }
    if (!mounted || epoch != revision) return;
    setState(() {
      game = match ?? Gomoku();
      nextDifficulty = game.difficulty;
      nextHuman = game.human;
      resumed = game.moves.isNotEmpty;
      loaded = true;
    });
    _opponent(announce: false);
  }

  void _save() {
    final mode = local, saved = game.save(), storage = c.storage;
    _games[mode] = game;
    writes = writes.then((_) async {
      var success = true;
      try {
        await storage.saveDraft(_key(mode), saved);
      } catch (_) {
        success = false;
      }
      if (!mounted || _storageAvailable[mode] == success) return;
      setState(() => _storageAvailable[mode] = success);
    });
  }

  void _react(String event) {
    if (!local &&
        active &&
        mounted &&
        ModalRoute.isCurrentOf(context) == true) {
      unawaited(companion.send(game, event, hint: hint, language: _language));
    }
  }

  Future<void> _finish() async {
    if (local ||
        !active ||
        !finished ||
        c.site is! SiteDataService ||
        !mounted ||
        ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    try {
      await EditionSession(c).request('POST', '/api/stats/journey', {
        'kind': 'gomoku_finish',
        'key': 'board',
        'moves': List.of(game.moves),
      });
    } catch (_) {
      // The board and its save must work offline.
    }
  }

  void _opponent({bool announce = true}) {
    if (local || game.turn == game.human || finished) return;
    final epoch = ++revision,
        snapshot = game.save(),
        session = EditionSession(c);
    setState(() => thinking = true);
    _timer = Timer(const Duration(milliseconds: 420), () async {
      final move = await compute(_choose, snapshot);
      if (!mounted || revision != epoch || local) return;
      setState(() {
        if (move != null) game.play(move);
        thinking = false;
      });
      _save();
      if (!session.current) return;
      if (finished) unawaited(_finish());
      if (announce) {
        _react(
          finished
              ? 'result'
              : game.moves.length == 1
              ? 'start'
              : 'move',
        );
      }
    });
  }

  void _play(int index) {
    if (!interactive || !game.play(index)) return;
    _cancelTurn();
    setState(() {
      hint = null;
      resumed = false;
    });
    _save();
    if (finished) {
      unawaited(_finish());
      _react('result');
    } else {
      _opponent();
    }
  }

  void _undo() {
    if (!undoable) return;
    _cancelTurn();
    setState(() {
      game.undo(local: local);
      game = Gomoku.restore(game.save())!;
      hint = null;
      resumed = false;
    });
    _save();
    _react('undo');
  }

  Future<void> _hint() async {
    if (!interactive) return;
    final epoch = revision, snapshot = game.save();
    final move = await compute(_choose, snapshot);
    if (!mounted || revision != epoch || snapshot != game.save()) return;
    setState(() => hint = move);
    _react('hint');
  }

  Future<void> _restart() async {
    if (!loaded) return;
    final mode = local;
    if (game.moves.isNotEmpty && !finished) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(t('confirm')),
          content: Text(t('confirmBody')),
          actions: [
            TextButton(
              key: const Key('gomoku-keep'),
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(t('cancel')),
            ),
            FilledButton(
              key: const Key('gomoku-restart-confirm'),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(t('restart')),
            ),
          ],
        ),
      );
      if (!mounted || mode != local || yes != true) return;
    }
    _cancelTurn();
    companion.reset();
    setState(() {
      game = local
          ? Gomoku()
          : Gomoku(human: nextHuman, difficulty: nextDifficulty);
      hint = null;
      resumed = false;
    });
    _save();
    if (game.turn == game.human) {
      _react('start');
    } else {
      _opponent();
    }
  }

  void _send() {
    if (thinking ||
        local ||
        text.text.trim().isEmpty ||
        companion.busy ||
        !companion.configured) {
      return;
    }
    final question = text.text;
    text.clear();
    unawaited(
      companion.send(
        game,
        'chat',
        text: question,
        hint: hint,
        language: _language,
      ),
    );
  }

  Future<void> _talk() async {
    if (local || chatOpen || !loaded) return;
    setState(() => chatOpen = true);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (ctx) => ListenableBuilder(
        listenable: companion,
        builder: (ctx, _) {
          final connected = companion.configured;
          final answer = companion.reply.isNotEmpty
              ? companion.reply
              : t('responding');
          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              0,
              20,
              MediaQuery.viewInsetsOf(ctx).bottom + 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          t('conversation'),
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 18,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        tooltip: t('closeChat'),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  Text(
                    connected
                        ? '${t('selectedModel')} ${c.settings.model} · ${t("modelUsage")}'
                        : t('connectHint'),
                    style: _meta,
                  ),
                  if (!connected)
                    FilledButton(
                      onPressed: () {
                        Navigator.pop(ctx);
                        widget.onGo('/room/settings');
                      },
                      child: Text(t('modelSettings')),
                    )
                  else ...[
                    SwitchListTile.adaptive(
                      key: const Key('gomoku-auto'),
                      contentPadding: EdgeInsets.zero,
                      value: companion.autoTalk,
                      onChanged: companion.setAuto,
                      title: Text(t('autoTalk')),
                    ),
                    if (companion.turns.isEmpty &&
                        !companion.busy &&
                        companion.error.isEmpty)
                      Text(t('chatWelcome'), style: _meta),
                    for (final turn in companion.turns) ...[
                      if ((jsonDecode(turn.user)['userText'] as String)
                          .isNotEmpty)
                        Align(
                          alignment: Alignment.centerRight,
                          child: Text(
                            jsonDecode(turn.user)['userText'] as String,
                            style: TextStyle(color: p.accent),
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.only(top: 5, bottom: 14),
                        child: SelectableText(turn.assistant),
                      ),
                    ],
                    if (companion.question.isNotEmpty)
                      Align(
                        alignment: Alignment.centerRight,
                        child: Text(
                          companion.question,
                          style: TextStyle(color: p.accent),
                        ),
                      ),
                    if (companion.busy || companion.reply.isNotEmpty)
                      SelectableText(answer),
                    if (companion.error.isNotEmpty)
                      Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            t(companion.error),
                            style: TextStyle(color: p.danger),
                          ),
                          if (companion.canRetry)
                            TextButton(
                              onPressed: companion.retry,
                              child: Text(t('retry')),
                            ),
                        ],
                      ),
                    const SizedBox(height: 14),
                    TextField(
                      key: const Key('gomoku-question'),
                      controller: text,
                      maxLength: 500,
                      minLines: 1,
                      maxLines: 3,
                      enabled: !companion.busy,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(
                        labelText: t('chatLabel'),
                        hintText: t('chatPlaceholder'),
                      ),
                    ),
                    if (companion.busy)
                      OutlinedButton(
                        onPressed: () => companion.cancel(),
                        child: Text(t('stop')),
                      )
                    else
                      ValueListenableBuilder(
                        valueListenable: text,
                        builder: (_, value, child) => FilledButton(
                          onPressed: thinking || value.text.trim().isEmpty
                              ? null
                              : _send,
                          child: Text(t('send')),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
    if (mounted) setState(() => chatOpen = false);
  }

  TextStyle get _meta => TextStyle(color: p.muted, fontSize: 13, height: 1.75);
  Widget _controls() {
    final parties = local
        ? '${t("black")} · ${t("first")}　/　${t("white")} · ${t("second")}'
        : '${t("you")} · ${t(game.human == 1 ? 'black' : 'white')}　/　${t("yachiyo")} · ${t(game.human == 2 ? 'black' : 'white')}　/　${t(game.difficulty)}';
    final narrow = MediaQuery.sizeOf(context).width < 690;
    return SiteCard(
      padding: EdgeInsets.all(narrow ? 16 : 21),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              StoneSymbol(game.winner == 0 ? game.turn : game.winner),
              const SizedBox(width: 10),
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    status,
                    key: const Key('gomoku-status'),
                    style: TextStyle(
                      fontSize: narrow ? 18 : 21,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: p.soft,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  child: Text(
                    '${game.moves.length} ${t("move")}',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(parties, style: _meta),
          SizedBox(height: narrow ? 14 : 22),
          Wrap(
            spacing: narrow ? 6 : 10,
            runSpacing: 8,
            children: [
              for (final a in [
                ('undo', Icons.undo, undoable ? _undo : null),
                ('hint', Icons.lightbulb_outline, interactive ? _hint : null),
              ])
                OutlinedButton.icon(
                  key: Key('gomoku-${a.$1}'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  onPressed: a.$3,
                  icon: Icon(a.$2, size: 16),
                  label: Text(t(a.$1)),
                ),
              FilledButton(
                key: const Key('gomoku-restart'),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                ),
                onPressed: loaded ? _restart : null,
                child: Text(t('newGame')),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _history() {
    final visible = game.moves.skip(math.max(0, game.moves.length - 8));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SiteText(
          '最近落子',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        if (visible.isNotEmpty) ...[
          const SizedBox(height: 9),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              for (final index in visible)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    StoneSymbol(game.board[index], size: 14),
                    const SizedBox(width: 5),
                    Text(
                      Gomoku.coordinate(index),
                      style: const TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ],
        if (!local)
          ListenableBuilder(
            listenable: companion,
            builder: (context, _) {
              if (!companion.configured && companion.latest.isEmpty) {
                return const SizedBox.shrink();
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (companion.latest.isNotEmpty || companion.busy)
                    TextButton(
                      onPressed: _talk,
                      child: Text(
                        '${t("yachiyo")} · ${companion.latest.isEmpty ? t("responding") : companion.latest}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: p.accent),
                      ),
                    ),
                  if (companion.configured)
                    SwitchListTile.adaptive(
                      value: companion.autoTalk,
                      contentPadding: EdgeInsets.zero,
                      onChanged: companion.setAuto,
                      title: Text(
                        t('autoTalk'),
                        style: const TextStyle(fontSize: 14),
                      ),
                      subtitle: Text(t('modelUsage'), style: _meta),
                    ),
                ],
              );
            },
          ),
        const SizedBox(height: 10),
        Text(
          t(
            _storageAvailable[local] == false
                ? 'unsaved'
                : resumed
                ? 'resumed'
                : 'saved',
          ),
          style: _meta,
        ),
      ],
    );
  }

  Widget _settings() {
    final controls = ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: Text(t('settings')),
      childrenPadding: const EdgeInsets.only(bottom: 14),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(t('difficulty'), style: _meta),
        DropdownButton<String>(
          isExpanded: true,
          value: nextDifficulty,
          items: [
            for (final level in ['casual', 'challenge'])
              DropdownMenuItem(value: level, child: Text(t(level))),
          ],
          onChanged: (value) {
            if (value != null) setState(() => nextDifficulty = value);
          },
        ),
        Text(t('order'), style: _meta),
        DropdownButton<int>(
          isExpanded: true,
          value: nextHuman,
          items: [
            for (final side in [1, 2])
              DropdownMenuItem(
                value: side,
                child: Text(
                  t(side == 1 ? 'humanFirst' : 'aiFirst'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (value) {
            if (value != null) setState(() => nextHuman = value);
          },
        ),
        OutlinedButton(
          onPressed: loaded ? _restart : null,
          child: Text(t('apply')),
        ),
      ],
    );
    final rules = ExpansionTile(
      controller: _rules,
      tilePadding: EdgeInsets.zero,
      title: Text(t('rules')),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(t('ruleText'), style: _meta),
        const SizedBox(height: 12),
        Text(t('keyboard'), style: _meta),
      ],
    );
    return LayoutBuilder(
      key: settingsKey,
      builder: (context, box) {
        if (local) return rules;
        if (box.maxWidth < 400 * MediaQuery.textScalerOf(context).scale(1)) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [controls, rules],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: controls),
            const SizedBox(width: 14),
            Expanded(child: rules),
          ],
        );
      },
    );
  }

  final _rules = ExpansibleController();
  void _showRules() {
    _rules.expand();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (settingsKey.currentContext case final ctx?) {
        Scrollable.ensureVisible(
          ctx,
          alignment: .4,
          duration: const Duration(milliseconds: 230),
        );
      }
    });
  }

  bool get _compactPet {
    final view = MediaQuery.of(context);
    return view.size.width <= 900 &&
        view.size.height - view.padding.vertical <
            math.min(view.size.width, 540) + 350;
  }

  Widget _pet(double size) => local
      ? SiteGuideButton(
          controller: c,
          path: '/game/gomoku?mode=local',
          onGo: widget.onGo,
          reduced:
              !widget.loadNative || MediaQuery.disableAnimationsOf(context),
          width: size,
        )
      : SitePet(
          label: t('petOpen'),
          width: size,
          reduced:
              !widget.loadNative || MediaQuery.disableAnimationsOf(context),
          onTap: _talk,
        );
  Widget _info() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 7,
        children: [
          Text(
            'TSUKUYOMI　/　GOMOKU',
            style: TextStyle(
              fontSize: 12,
              color: p.accent,
              letterSpacing: 1.65,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            t('gomoku'),
            style: TextStyle(
              fontWeight: FontWeight.w700,
              height: 1.35,
              fontSize: (MediaQuery.sizeOf(context).width * .032).clamp(
                30.0,
                49.0,
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 16),
      Row(
        children: [
          Expanded(
            child: EditionTabs<bool>(
              labels: const {false: '人机对弈', true: '双人同屏'},
              keys: const {
                false: Key('gomoku-solo'),
                true: Key('gomoku-local'),
              },
              value: local,
              onChanged: (mode) {
                if (mode != local) _open(mode);
              },
            ),
          ),
          if (_compactPet) _pet(54),
        ],
      ),
      const SizedBox(height: 18),
      _controls(),
      const SizedBox(height: 20),
      _history(),
      const SizedBox(height: 14),
      _settings(),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final small = width < 768;
    final expandBoard = width <= 480;
    final margin = EdgeInsets.symmetric(
      horizontal: expandBoard ? editionEdge(width) - 3 : 0,
    );
    final navigation = TextButton.styleFrom(
      padding: EdgeInsets.zero,
      foregroundColor: p.ink,
      minimumSize: const Size(44, 44),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    final gap = width > 1000 ? (width * .05).clamp(30.0, 90.0) : 22.0;
    final board = RepaintBoundary(
      child: GomokuBoard(
        game: game,
        onPlay: _play,
        interactive: interactive,
        hint: hint,
      ),
    );
    return NativeSiteShell(
      controller: c,
      title: t('gomoku'),
      onGo: widget.onGo,
      onTheme: widget.onTheme,
      maxWidth: 1292,
      contentInset: expandBoard ? 3 : null,
      floatingActionButton: !loaded || chatOpen || _compactPet
          ? null
          : Padding(
              // Keep the entire set of dock destinations tappable on a phone.
              padding: EdgeInsets.only(bottom: small ? 54 : 0),
              child: _pet((width * .09).clamp(104, 152).toDouble()),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: margin,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 10,
              children: [
                TextButton.icon(
                  style: navigation,
                  onPressed: () => widget.onGo('/game'),
                  icon: const SiteIcon('arrowLeft', size: 17),
                  label: Text(t('center')),
                ),
                TextButton.icon(
                  style: navigation,
                  onPressed: _showRules,
                  iconAlignment: IconAlignment.end,
                  icon: const SiteIcon('arrowDown', size: 16),
                  label: Text(t('rules')),
                ),
              ],
            ),
          ),
          SizedBox(height: width <= 900 ? 12 : 23),
          if (!loaded)
            const LinearProgressIndicator()
          else if (width <= 900 ||
              MediaQuery.textScalerOf(context).scale(1) > 1.45)
            Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 540),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    board,
                    const SizedBox(height: 32),
                    Padding(padding: margin, child: _info()),
                  ],
                ),
              ),
            )
          else
            Row(
              crossAxisAlignment: width < 1000
                  ? CrossAxisAlignment.start
                  : CrossAxisAlignment.center,
              children: [
                Expanded(flex: 100, child: board),
                SizedBox(width: gap),
                Expanded(flex: width <= 1000 ? 80 : 75, child: _info()),
              ],
            ),
          if (small) const SizedBox(height: 32),
        ],
      ),
    );
  }
}
