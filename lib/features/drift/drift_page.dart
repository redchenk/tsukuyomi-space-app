import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';

import '../../core/site_theme.dart';
import '../site/edition_widgets.dart';
import '../site/edition_data.dart';
import '../site/site_icon.dart';

import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/site_client.dart';
import '../../core/site_localization.dart';
import '../room/room_controller.dart';
import '../site/native_site_shell.dart';
import '../site/site_widgets.dart';
import 'drift_submissions.dart';
import 'drift_lantern_scene.dart';

part 'drift_mailbox.dart';

class DriftPage extends StatefulWidget {
  const DriftPage({
    super.key,
    required this.controller,
    required this.onGo,
    this.onTheme,
    this.path = '/drift',
    this.admin = false,
  });
  final RoomController controller;
  final ValueChanged<String> onGo;
  final VoidCallback? onTheme;
  final String path;
  final bool admin;
  @override
  State<DriftPage> createState() => _DriftPageState();
}

class _DriftPageState extends State<DriftPage> with WidgetsBindingObserver {
  late final submissions = DriftSubmissions(c.storage);
  final regularDraft = TextEditingController(),
      dailyDraft = TextEditingController(),
      reply = TextEditingController();
  final replyDrafts = <String, String>{};
  final replied = <String>{};
  TextEditingController get draft => daily ? dailyDraft : regularDraft;
  bool sealed = false, stale = false;
  int listEpoch = 0, total = 0, inspiration = -1;
  String lastSent = '';
  Timer? promptTimer;
  Map<String, String> get query => Uri.parse(widget.path).queryParameters;
  String get firstFilter =>
      query['bottle'] != null ||
          const ['bottles', 'chat'].contains(query['tab'])
      ? 'all'
      : 'received';
  void _start() {
    page = 1;
    pages = 1;
    total = 0;
    filter = firstFilter;
    unawaited(_load());
    if (!permitted || widget.admin) return;
    final bottle = query['bottle'];
    if (bottle != null && RegExp(r'^[1-9][0-9]*$').hasMatch(bottle)) {
      unawaited(_run(() => _open(bottle)));
    } else if (query['daily'] == '1' || query['tab'] == 'write') {
      unawaited(_run(() => _write(query['daily'] == '1')));
    }
  }

  void _change(VoidCallback fn) => setState(fn);
  void _hide() {
    if (sent) {
      _finish();
      return;
    }
    if (busy) return;
    refresh?.cancel();
    promptTimer?.cancel();
    readEpoch++;
    if (thread != null) replyDrafts['${thread!['bottle']['id']}'] = reply.text;
    FocusScope.of(context).unfocus();
    setState(() {
      thread = null;
      writing = false;
      sealed = false;
      error = '';
      translated = '';
    });
  }

  void _finish() {
    if (mounted && sent) setState(() => sent = false);
  }

  void _login([String? next]) => widget.onGo(
    Uri(
      path: '/login',
      queryParameters: {'redirect': next ?? widget.path},
    ).toString(),
  );
  Future<void> _pick() async {
    final found = await _request('POST', '/api/drift/pick');
    if (found == null) {
      setState(() => notice = '湖面暂时没有新的来信');
      return;
    }
    final id = '${found['id']}';
    await _open(id);
    if (!mounted || '${thread?['bottle']?['id']}' != id) return;
    setState(() => sealed = true);
    await _load(next: 'received', number: 1);
  }

  bool _starred(Map b) => b['bookmarked'] == 1 || b['bookmarked'] == true;
  Future<void> _star() async {
    final bottle = mapOf(thread?['bottle']);
    if (c.account == null || '${bottle['recipient_id']}' != c.account!.id) {
      return;
    }
    final id = '${bottle['id']}';
    readEpoch++;
    final result = mapOf(
      await _request(
        _starred(bottle) ? 'DELETE' : 'POST',
        '/api/drift/$id/bookmark',
      ),
    );
    if (!mounted || '${thread?['bottle']?['id']}' != id) return;
    final saved = _starred(result);
    setState(() {
      thread!['bottle'] = {...bottle, 'bookmarked': saved ? 1 : 0};
      for (final b in bottles) {
        if ('${b['id']}' == id) b['bookmarked'] = saved ? 1 : 0;
      }
      if (!saved && filter == 'saved') {
        bottles = bottles.where((b) => '${b['id']}' != id).toList();
        total = math.max(0, total - 1);
      }
    });
    if (filter == 'saved' && !saved) {
      await _load(number: bottles.isEmpty && page > 1 ? page - 1 : page);
    }
  }

  Map<String, dynamic>? thread, prompt, writingPrompt, pendingDaily;
  List<Map<String, dynamic>> bottles = [], moderationReplies = [];
  String owner = '', filter = 'all', notice = '', error = '', translated = '';
  String translationSource() => '${thread?['bottle']}:${thread?['replies']}';
  Future<void> _translate() async {
    if (thread == null || c.site is! SiteClient) return;
    final identity = owner, source = translationSource();
    final texts = [
      '${thread!['bottle']['content']}',
      for (final r in rowsOf(thread!['replies'])) '${r['content']}',
    ];
    final output = <String>[];
    for (var start = 0; start < texts.length; start += 8) {
      output.addAll(
        await (c.site as SiteClient).translatePrivate(
          c.settings.siteUrl,
          texts.sublist(start, (start + 8).clamp(0, texts.length)),
        ),
      );
      if (!mounted || identity != owner || source != translationSource()) {
        return;
      }
    }
    setState(() => translated = output.join('\n\n'));
  }

  int page = 1, pages = 1, epoch = 0, readEpoch = 0;
  bool loading = true,
      busy = false,
      writing = false,
      daily = false,
      sent = false;
  Timer? refresh;
  RoomController get c => widget.controller;
  bool get permitted =>
      c.account != null && (!widget.admin || c.account!.isAdministrator);
  String get lang => Localizations.localeOf(context).languageCode;
  @override
  void initState() {
    super.initState();
    owner = c.scope;
    c.addListener(_scope);
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  void _scope() {
    if (owner == c.scope) return;
    owner = c.scope;
    epoch++;
    readEpoch++;
    refresh?.cancel();
    regularDraft.clear();
    dailyDraft.clear();
    promptTimer?.cancel();
    lastSent = '';
    writingPrompt = null;
    moderationReplies = [];
    inspiration = -1;
    stale = false;
    reply.clear();
    replyDrafts.clear();
    replied.clear();
    sealed = false;
    notice = '';
    pendingDaily = null;
    setState(() {
      thread = null;
      translated = '';
      prompt = null;
      writing = false;
      sent = false;
      bottles = [];
      busy = false;
      error = '';
    });
    _start();
  }

  Future<dynamic> _request(
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    final site = c.site, scope = c.scope;
    if (site is! SiteDataService) throw const ApiFailure('当前连接不支持星海来信');
    final response = await (site as SiteDataService).request(
      c.settings.siteUrl,
      method,
      path,
      body,
    );
    if (!mounted || scope != c.scope) throw const ApiFailure('账号已切换');
    return response['data'];
  }

  Future<void> _run(Future<void> Function() task) async {
    if (busy || !permitted) return;
    final current = epoch;
    setState(() {
      busy = true;
      error = '';
      notice = '';
    });
    try {
      await task();
    } catch (e) {
      if (mounted && current == epoch) {
        setState(() => error = e is ApiFailure ? e.message : '连接失败，请重试');
      }
    } finally {
      if (mounted && current == epoch) setState(() => busy = false);
    }
  }

  Future<void> _load({String? next, int? number}) async {
    final current = epoch, serial = ++listEpoch;
    final target = next ?? filter;
    if (!permitted) {
      if (mounted) setState(() => loading = false);
      return;
    }
    setState(() => loading = true);
    try {
      if (widget.admin) {
        final data = mapOf(await _request('GET', '/api/admin/drift'));
        if (current != epoch || serial != listEpoch || !mounted) return;
        setState(() {
          bottles = rowsOf(data['bottles']);
          moderationReplies = rowsOf(data['replies']);
        });
      } else {
        final data = mapOf(
          await _request(
            'GET',
            '/api/drift?page=${number ?? page}&filter=$target',
          ),
        );
        if (current != epoch || serial != listEpoch || !mounted) return;
        setState(() {
          bottles = rowsOf(data['items']);
          filter = target;
          total = (data['total'] as num?)?.toInt() ?? bottles.length;
          page = (data['page'] as num? ?? 1).toInt();
          pages = (data['totalPages'] as num? ?? 1).toInt();
        });
      }
    } catch (e) {
      if (mounted && current == epoch) {
        setState(() => error = e is ApiFailure ? e.message : '无法加载来信');
      }
    } finally {
      if (mounted && current == epoch && serial == listEpoch) {
        setState(() => loading = false);
      }
    }
  }

  Future<void> _open(String id) async {
    promptTimer?.cancel();
    final request = ++readEpoch;
    final data = mapOf(
      await _request('GET', '/api/drift/${Uri.encodeComponent(id)}'),
    );
    if (!mounted || request != readEpoch) return;
    if (thread != null && '${thread!['bottle']['id']}' != id) {
      replyDrafts['${thread!['bottle']['id']}'] = reply.text;
    }
    setState(() {
      if (data['bottle'].toString() != thread?['bottle'].toString() ||
          data['replies'].toString() != thread?['replies'].toString()) {
        translated = '';
      }
      if ('${thread?['bottle']?['id']}' != id) sealed = false;
      final previous = '${thread?['bottle']?['id']}';
      thread = data;
      writing = false;
      if (previous != id) reply.text = replyDrafts[id] ?? '';
    });
    refresh?.cancel();
    refresh = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!busy &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          thread != null) {
        unawaited(_open('${thread!['bottle']['id']}').catchError((_) {}));
      }
    });
  }

  Future<void> _checkPrompt() async {
    final active = writingPrompt;
    if (!writing || !daily || pendingDaily != null || active == null || busy) {
      return;
    }
    try {
      final fresh = mapOf(await _request('GET', '/api/drift/daily-prompt'));
      if (!mounted ||
          !identical(active, writingPrompt) ||
          pendingDaily != null ||
          !writing) {
        return;
      }
      setState(() {
        prompt = fresh;
        stale = active['id'] != fresh['id'] || active['date'] != fresh['date'];
      });
    } catch (_) {}
  }

  Future<void> _write(bool topic) async {
    refresh?.cancel();
    readEpoch++;
    promptTimer?.cancel();
    if (topic && pendingDaily == null) {
      prompt = mapOf(await _request('GET', '/api/drift/daily-prompt'));
      writingPrompt = Map.of(prompt!);
    }
    if (!mounted) return;
    setState(() {
      daily = topic;
      stale = false;
      writing = true;
      thread = null;
      sent = false;
    });
    if (topic) {
      promptTimer = Timer.periodic(
        const Duration(minutes: 1),
        (_) => _checkPrompt(),
      );
    }
  }

  Future<void> _send() async {
    if (draft.text.trim().isEmpty || daily && stale && pendingDaily == null) {
      return;
    }
    final identity = owner;
    FocusManager.instance.primaryFocus?.unfocus();
    final promptDate = pendingDaily?['promptDate'] ?? writingPrompt?['date'];
    final promptId = pendingDaily?['promptId'] ?? writingPrompt?['id'];
    final scope = '$owner:${daily ? 'daily:$promptDate:$promptId' : 'bottle'}';
    var payload = daily ? pendingDaily : null;
    payload ??= await submissions.prepare(scope, {
      'content': draft.text.trim(),
      'language': lang,
      if (daily) 'promptDate': writingPrompt?['date'],
      if (daily) 'promptId': writingPrompt?['id'],
    });
    if (!mounted || identity != owner) return;
    if (daily) pendingDaily = payload;
    dynamic result;
    try {
      result = await _request(
        'POST',
        daily ? '/api/drift/daily' : '/api/drift',
        payload,
      );
    } catch (e) {
      if (!mounted || identity != owner) return;
      if (daily && e is ApiFailure && e.code == 'DRIFT_PROMPT_CHANGED') {
        pendingDaily = null;
        stale = true;
        await _write(true);
        if (mounted) {
          setState(() => notice = siteTr(context, 'drift.promptChanged'));
        }
        return;
      }
      if (daily &&
          e is ApiFailure &&
          e.status != null &&
          e.status! < 500 &&
          e.code != 'DRIFT_SUBMISSION_UNKNOWN') {
        pendingDaily = null;
      }
      rethrow;
    }
    await submissions.complete(scope, '${payload['requestId']}');
    if (!mounted || identity != owner) return;
    promptTimer?.cancel();
    final receipt = mapOf(result),
        award = mapOf(mapOf(receipt['growth'])['award']);
    setState(() {
      if (daily) pendingDaily = null;
      draft.clear();
      writing = false;
      sent =
          !MediaQuery.disableAnimationsOf(context) &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
      lastSent = '${receipt['id'] ?? ''}';
      notice =
          award['awarded'] == true && award['eventKey'] == 'daily_drift_prompt'
          ? siteTr(
              context,
              'drift.questCompleted',
              params: {'xp': '${award['xp']}'},
            )
          : "${siteTr(context, daily ? 'drift.dailySaved' : 'drift.saved')} · ${siteTranslate(context, _status(receipt))}";
    });
    await _load(next: 'sent', number: 1);
    if (mounted && identity == owner && error.isNotEmpty) {
      setState(() {
        notice = siteTr(context, 'drift.savedRefreshFailed');
        error = '';
      });
    }
  }

  Future<void> _reply() async {
    final id = '${thread!['bottle']['id']}', content = reply.text.trim();
    if (content.isEmpty) return;
    final scope = '$owner:reply:$id', identity = owner;
    final payload = await submissions.prepare(scope, {
      'content': content,
      'language': lang,
    });
    if (!mounted ||
        identity != c.scope ||
        thread?['bottle']?['id'].toString() != id) {
      return;
    }
    final result = mapOf(
      await _request('POST', '/api/drift/$id/replies', payload),
    );
    await submissions.complete(scope, '${payload['requestId']}');
    if (!mounted || identity != owner) return;
    replied.add(id);
    replyDrafts.remove(id);
    final receipt = switch (result['status']) {
      'approved' => '回信已发送',
      'pending' => '回信已提交，审核通过后对方就能看到',
      'rejected' => '回信未通过审核，对方无法看到',
      _ => '回信已保存',
    };
    setState(() {
      if ('${thread?['bottle']?['id']}' == id) reply.clear();
      notice = receipt;
    });
    if ('${thread?['bottle']?['id']}' == id) {
      try {
        await _open(id);
      } catch (_) {
        if (mounted && identity == owner) {
          setState(() => notice = '$receipt · 往返信件暂时无法刷新');
        }
      }
    }
  }

  Future<void> _action(String action, String label) async {
    final id = '${thread!['bottle']['id']}';
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(label),
        content: const SiteText('确定继续吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const SiteText('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const SiteText('确定'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    await _request('POST', '/api/drift/$id/$action');
    if (!mounted) return;
    readEpoch++;
    refresh?.cancel();
    setState(() {
      thread = null;
      if (action == 'return') {
        replyDrafts.remove(id);
        bottles.removeWhere((b) => '${b['id']}' == id);
      }
      notice = '$label · 已完成';
    });
    await _load();
  }

  String _status(Map b) => b['status'] == 'pending'
      ? '等待审核'
      : b['status'] == 'rejected'
      ? '未通过审核'
      : b['closed'] == 1 || b['closed'] == true
      ? '已结束'
      : b['recipient_id'] == null
      ? '正在漂流'
      : '已拾起';
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      refresh?.cancel();
      _finish();
    } else if (writing && daily) {
      unawaited(_checkPrompt());
    } else if (thread != null) {
      _open('${thread!['bottle']['id']}').catchError((_) {});
    }
  }

  @override
  void dispose() {
    epoch++;
    readEpoch++;
    refresh?.cancel();
    c.removeListener(_scope);
    WidgetsBinding.instance.removeObserver(this);
    promptTimer?.cancel();
    regularDraft.dispose();
    dailyDraft.dispose();
    reply.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final overlay = writing || thread != null;
    return PopScope(
      canPop: !overlay && !sent,
      onPopInvokedWithResult: (done, _) {
        if (!done) _hide();
      },
      child: CallbackShortcuts(
        bindings: {
          if (overlay || sent)
            const SingleActivator(LogicalKeyboardKey.escape): _hide,
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            ExcludeFocus(
              excluding: overlay || sent,
              child: NativeSiteShell(
                controller: c,
                title: widget.admin ? '来信审核' : '星海来信',
                onGo: widget.onGo,
                onTheme: widget.onTheme,
                onRefresh: () async {
                  if (!busy) {
                    error = '';
                    await _load();
                  }
                },
                child: !widget.admin
                    ? _mailbox()
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (loading) const LinearProgressIndicator(),
                          if (notice.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.all(12),
                              child: Text(notice),
                            ),
                          if (error.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.all(12),
                              child: Text(error),
                            ),
                          if (!permitted)
                            SiteCard(
                              child: Column(
                                children: [
                                  SiteText(
                                    widget.admin
                                        ? '仅管理员可查看来信审核'
                                        : '登录后写信、拾起一封来信，或查看自己的信件。',
                                  ),
                                  TextButton(
                                    onPressed: () =>
                                        widget.onGo('/login?redirect=%2Fdrift'),
                                    child: const SiteText('登录'),
                                  ),
                                ],
                              ),
                            )
                          else if (widget.admin) ...[
                            for (final group in [
                              ('bottles', bottles),
                              ('replies', moderationReplies),
                            ])
                              for (final item in group.$2)
                                SiteCard(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text('${item['content']}'),
                                      Wrap(
                                        children: [
                                          for (final decision in [
                                            ('approved', '通过'),
                                            ('rejected', '拒绝'),
                                          ])
                                            TextButton(
                                              onPressed: busy
                                                  ? null
                                                  : () => _run(() async {
                                                      await _request(
                                                        'POST',
                                                        '/api/admin/drift/${group.$1}/${item['id']}',
                                                        {'status': decision.$1},
                                                      );
                                                      await _load();
                                                    }),
                                              child: Text(decision.$2),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                            if (bottles.isEmpty && moderationReplies.isEmpty)
                              const SiteText('暂无待审核来信'),
                          ],
                        ],
                      ),
              ),
            ),
            if (overlay) ...[
              ModalBarrier(
                color: const Color(0x620b1328),
                dismissible: !busy,
                onDismiss: _hide,
                semanticsLabel: siteTranslate(context, '关闭'),
              ),
              Material(
                type: MaterialType.transparency,
                child: SafeArea(
                  child: AnimatedPadding(
                    padding: EdgeInsets.only(
                      bottom: MediaQuery.viewInsetsOf(context).bottom,
                    ),
                    duration: const Duration(milliseconds: 150),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 672),
                        child: FocusScope(
                          autofocus: true,
                          child: SingleChildScrollView(
                            key: ValueKey(writing ? 'writer' : 'thread'),
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (error.isNotEmpty || notice.isNotEmpty)
                                  SiteCard(
                                    padding: EdgeInsets.zero,
                                    child: _feedback,
                                  ),
                                if (writing) _writer() else _thread(),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
            if (sent) ...[
              const ModalBarrier(dismissible: false),
              DriftLanternScene(finish: _finish),
            ],
          ],
        ),
      ),
    );
  }

  Widget _thread() {
    final bottle = mapOf(thread!['bottle']),
        replies = rowsOf(thread!['replies']),
        peer = mapOf(thread!['peer']);
    final canReply =
        bottle['status'] == 'approved' &&
        bottle['recipient_id'] != null &&
        bottle['closed'] != 1 &&
        bottle['closed'] != true &&
        thread!['blocked'] != true;
    final canReturn =
        canReply &&
        '${bottle['recipient_id']}' == c.account?.id &&
        replies.isEmpty &&
        !replied.contains('${bottle['id']}');
    if (sealed) {
      return SiteCard(
        child: Column(
          children: [
            Image.asset(
              'assets/images/drift/lantern/paper-lantern.webp',
              height: 120,
            ),
            const SiteText('拾到了一封来信'),
            Wrap(
              spacing: 12,
              children: [
                if (canReturn)
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => _run(() => _action('return', '放回湖中')),
                    child: const SiteText('放回湖中'),
                  ),
                FilledButton(
                  onPressed: () => setState(() => sealed = false),
                  child: const SiteText('打开来信'),
                ),
              ],
            ),
          ],
        ),
      );
    }
    return SiteCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: SiteText('月光下的来信', style: TextStyle(fontSize: 22)),
              ),
              if ('${bottle['recipient_id']}' == c.account?.id)
                IconButton(
                  key: const ValueKey('drift-bookmark'),
                  tooltip: siteTranslate(
                    context,
                    _starred(bottle) ? '取消收藏' : '收藏来信',
                  ),
                  isSelected: _starred(bottle),
                  onPressed: busy ? null : () => _run(_star),
                  selectedIcon: const Icon(
                    Icons.star_rounded,
                    color: Color(0xffda9638),
                  ),
                  icon: const Icon(Icons.star_outline_rounded),
                ),
              IconButton(
                tooltip: siteTranslate(context, '收好来信'),
                onPressed: busy ? null : _hide,
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          Wrap(
            spacing: 10,
            runSpacing: 6,
            children: [
              Text(
                userDisplayName(bottle),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              Text(dateText(bottle['created_at'])),
              SiteText(_status(bottle)),
            ],
          ),
          if (bottle['dailyPrompt'] != null)
            Text(
              _promptText(bottle['dailyPrompt']),
              style: TextStyle(color: SitePalette.of(context).accent),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: SelectableText(
              '${bottle['content']}',
              style: const TextStyle(fontSize: 17, height: 2),
            ),
          ),
          for (final r in replies)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${r['user_id']}' == c.account?.id
                        ? '我'
                        : '${peer['nickname'] ?? '有缘人'}',
                  ),
                  SelectableText('${r['content']}'),
                  if (r['status'] != 'approved') Text(_status(r)),
                ],
              ),
            ),
          if (c.site is SiteClient &&
              (c.site as SiteClient).translatesContent(c.settings.siteUrl))
            ExpansionTile(
              title: const Text('Translate to English'),
              children: [
                const Text(
                  'Translate this private conversation on request. Original messages remain unchanged.',
                ),
                TextButton(
                  onPressed: busy ? null : () => _run(_translate),
                  child: const Text('Translate'),
                ),
                if (translated.isNotEmpty) SelectableText(translated),
              ],
            ),
          if (canReply) ...[
            TextField(
              controller: reply,
              maxLines: 4,
              maxLength: 2000,
              decoration: const InputDecoration(labelText: '回信'),
            ),
            FilledButton(
              onPressed: busy ? null : () => _run(_reply),
              child: const SiteText('寄出回信'),
            ),
          ],
          Wrap(
            spacing: 8,
            children: [
              TextButton(
                onPressed: busy
                    ? null
                    : () => _run(() => _open('${bottle['id']}')),
                child: const SiteText('刷新'),
              ),
              if (peer['id'] != null)
                TextButton(
                  onPressed: busy
                      ? null
                      : () => _run(() async {
                          await _request(
                            'POST',
                            '/api/user/follow/${Uri.encodeComponent('${peer['id']}')}',
                          );
                          setState(() => notice = '已关注');
                        }),
                  child: const SiteText('关注对方'),
                ),
              if (canReturn)
                TextButton(
                  onPressed: busy
                      ? null
                      : () => _run(() => _action('return', '放回湖中')),
                  child: const SiteText('放回湖中'),
                ),
              for (final a in [
                ('close', '结束通信'),
                ('report', '举报'),
                if (peer['id'] != null) ('block', '屏蔽对方'),
              ])
                TextButton(
                  onPressed: busy
                      ? null
                      : () => _run(() => _action(a.$1, a.$2)),
                  child: SiteText(a.$2),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
