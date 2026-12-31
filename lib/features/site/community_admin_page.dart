import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/room_files.dart';
import '../../core/site_client.dart';
import '../room/room_controller.dart';
import 'account_frame.dart';
import 'edition_session.dart';
import 'play_invitation.dart';
import 'site_icon.dart';
import '../../core/site_localization.dart';
import '../../core/site_theme.dart';
import 'native_site_shell.dart';
import 'site_widgets.dart';

class CommunityAdminPage extends StatefulWidget {
  const CommunityAdminPage({
    super.key,
    required this.room,
    required this.path,
    required this.onGo,
    this.onTheme,
  });
  final RoomController room;
  final String path;
  final ValueChanged<String> onGo;
  final VoidCallback? onTheme;
  @override
  State<CommunityAdminPage> createState() => _CommunityState();
}

class _CommunityState extends State<CommunityAdminPage> {
  final scroll = ScrollController();
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.room,
    builder: (context, _) {
      final room = widget.room, path = Uri.parse(widget.path).path;
      final site = room.site;
      final terminal = (site.cookie ?? '')
          .split(';')
          .any(
            (c) =>
                c.trim().startsWith('tsukuyomi_admin_session=') &&
                c.trim().split('=').last.isNotEmpty,
          );
      final play = path.endsWith('/play-testing');
      final allowed =
          !room.loading &&
          !room.sessionExpired &&
          (room.account?.role == 'super_admin' || terminal);
      final p = SitePalette.of(context);
      return NativeSiteShell(
        controller: room,
        title: play ? 'Google Play 测试申请' : '注销申请工作台',
        onTheme: widget.onTheme,
        onGo: widget.onGo,
        scrollController: scroll,
        child: OperationsFrame(
          scroll: scroll,
          path: path,
          onGo: widget.onGo,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: p.soft,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SiteIcon('shield', color: p.accent, size: 17),
                    const SizedBox(width: 10),
                    Expanded(
                      child: SiteText(
                        play
                            ? '只有超级管理员可以查看邮箱。发送邀请邮件后自动登记，Google 实际测试资格以 Play Console 为准。'
                            : '仅超级管理员可查看。核验后按清单处理。“开始处理”不会删除用户，“完成”也不会代替实际清理。',
                        style: TextStyle(
                          color: p.muted,
                          fontSize: 14,
                          height: 1.6,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              if (room.loading)
                const LinearProgressIndicator()
              else if (!allowed)
                const SiteText('请先在数据终端登录超级管理员账号，再返回本页。')
              else
                _AdminContents(
                  key: ValueKey((
                    room.settings.siteUrl,
                    room.account?.id,
                    room.account?.role,
                    terminal,
                    site is SiteClient ? site.sessionRevision : 0,
                    path,
                  )),
                  room: room,
                  path: path,
                  onGo: widget.onGo,
                ),
            ],
          ),
        ),
      );
    },
  );
}

class _AdminContents extends StatefulWidget {
  const _AdminContents({
    super.key,
    required this.room,
    required this.path,
    required this.onGo,
  });
  final ValueChanged<String> onGo;
  final RoomController room;
  final String path;
  @override
  State<_AdminContents> createState() => _AdminState();
}

class _AdminState extends State<_AdminContents> {
  final search = TextEditingController(),
      join = TextEditingController(),
      mailLink = TextEditingController();
  final receipts = <String, String>{}, checks = <String, Set<String>>{};
  static const checklist = {
    'identity': '已通过绑定邮箱核验身份和范围',
    'balance': '已核对余额、订单、退款或法定留存',
    'content': '已清理公开文章、评论、作品与关联',
    'privateData': '已清理聊天、记忆、日记、登录绑定及账号',
    'storage': '已清理附件、对象版本及 CDN 缓存',
    'processors': '已处理向量库、独立 API 服务及第三方副本',
    'backups': '已清理或隔离备份，并登记恢复后重新删除安排',
    'notification': '已向核验邮箱发送完成回执及必要留存范围、依据和期限',
  };
  static const statuses = {
    'pending': '待核验',
    'processing': '处理中',
    'completed': '已完成',
    'cancelled': '已撤回',
  };
  static const playStatuses = {
    'all': '全部',
    'pending': '待处理',
    'invited': '已发邀请',
  };
  bool get play => widget.path.endsWith('/play-testing');
  late String filter = play ? 'all' : 'pending';
  late final owner = EditionSession(widget.room);
  String error = '', notice = '', savedMail = '', deleteId = '';
  Map<String, dynamic> result = {};
  bool previewOpen = false;
  bool busy = false,
      authorized = false,
      registration = false,
      published = false;
  int get page => (result['page'] as num?)?.toInt() ?? 1;
  String query(int page) => Uri(
    queryParameters: {
      'status': filter,
      'page': '$page',
      if (play) 'search': search.text.trim(),
    },
  ).query;
  @override
  void initState() {
    super.initState();
    run(() => load(1));
  }

  @override
  void dispose() {
    for (final c in [search, join, mailLink]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<dynamic> request(
    String suffix, [
    Map<String, dynamic>? body,
    String method = 'POST',
  ]) async {
    if (!mounted || !owner.current) throw const ApiFailure('身份已更改');
    final response = await owner.request(
      body == null ? 'GET' : method,
      '/api${widget.path}$suffix',
      body,
    );
    if (!mounted || !owner.current) throw const ApiFailure('身份已更改');
    return response['data'];
  }

  Future<void> run(Future<void> Function() task) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
      notice = '';
    });
    try {
      await task();
    } catch (e) {
      if (mounted) {
        setState(() {
          error = '$e';
          if (e is ApiFailure && {401, 403}.contains(e.status)) {
            authorized = false;
            result = {};
            mailLink.clear();
            savedMail = '';
            join.clear();
            search.clear();
            receipts.clear();
            checks.clear();
          }
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> load(int target) async {
    final List<dynamic> results;
    try {
      results = await Future.wait([
        request('?${query(target)}'),
        if (play) request('/settings'),
        if (play) request('/invitation-settings'),
      ]);
    } catch (_) {
      if (mounted) {
        setState(() {
          authorized = false;
          result = {};
        });
      }
      rethrow;
    }
    if (!mounted) return;
    setState(() {
      result = mapOf(results.first);
      authorized = true;
      deleteId = '';
      if (play) {
        final settings = mapOf(results[1]);
        registration = settings['registrationOpen'] == true;
        join.text = textOf(settings, 'joinUrl');
        published = false;
        savedMail = textOf(mapOf(results[2]), 'actionUrl');
        mailLink.text = savedMail;
      }
    });
  }

  Future<void> inspect(String id) async {
    final next = mapOf(
      await request('/${Uri.encodeComponent(id)}/invitation-preview'),
    );
    if (!mounted || !owner.current) return;
    if (textOf(next, 'applicationId') != id) {
      throw const ApiFailure('申请已变化，请重新打开预览');
    }
    setState(() => previewOpen = true);
    final String? message;
    try {
      message = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (_) =>
            PlayInvitation(owner: owner, application: id, initial: next),
      );
    } finally {
      if (mounted) setState(() => previewOpen = false);
    }
    if (!mounted || !owner.current) return;
    if (message != null) notice = message;
    await load(page);
  }

  Future<void> saveLink() async {
    await request('/invitation-settings', {
      'actionUrl': mailLink.text.trim(),
      'previousActionUrl': savedMail,
    });
    if (!mounted) return;
    await load(page);
    notice = '邀请邮件链接已保存，后续邀请将使用此链接。';
  }

  Future<void> export() async {
    final csv = await request('/export?${query(page)}');
    if (!mounted || csv is! String) return;
    final saved = await exportRoomFile(
      context,
      Uint8List.fromList(utf8.encode(csv)),
      'google-play-testers.csv',
      'text/csv',
    );
    if (mounted && saved) {
      notice = '已导出当前筛选的邮箱。导入 Play Console 会覆盖所选名单，请先检查是否包含已有测试者。';
    }
  }

  Future<void> update(Map row, String next) async {
    final id = '${row['id']}';
    await request('/${Uri.encodeComponent(id)}/status', {
      'status': next,
      'checklist': {for (final k in checks[id] ?? <String>{}) k: true},
      'resolution': receipts[id] ?? '',
    });
    if (!mounted) return;
    checks.remove(id);
    receipts.remove(id);
    await load(page);
  }

  Widget button(
    String label,
    Future<void> Function() action, {
    bool enabled = true,
  }) => OutlinedButton(
    onPressed: busy || !enabled ? null : () => run(action),
    child: Text(label),
  );
  Widget field(
    String label,
    TextEditingController ctrl, {
    int max = 300,
    ValueChanged<String>? changed,
  }) => TextField(
    controller: ctrl,
    enabled: !busy,
    maxLength: max,
    onChanged: changed,
    decoration: InputDecoration(labelText: label, counterText: ''),
  );
  Widget check(String label, bool value, ValueChanged<bool> select) =>
      CheckboxListTile(
        title: Text(label),
        value: value,
        onChanged: busy ? null : (v) => setState(() => select(v == true)),
      );
  Widget deletion(Map row) {
    final id = '${row['id']}',
        selected = checks.putIfAbsent(id, () => {}),
        status = row['status'];
    return NativeSiteSection(
      title: "${row['username'] ?? '账号已移除'} · ${statuses[status] ?? status}",
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectableText('编号 $id\n核验邮箱 ${row['email'] ?? '请查阅受控处理回执'}'),
          Text(
            '收到 ${dateText(row['requested_at'])} · 预计处理 ${dateText(row['due_at'])}',
          ),
          if ({'pending', 'processing'}.contains(status) &&
              (DateTime.tryParse('${row['due_at']}')
                      ?.isBefore(DateTime.now()) ??
                  false))
            const Text('已逾期，请优先联系'),
          if (status == 'pending')
            button('开始核验处理', () => update(row, 'processing')),
          if (status == 'processing') ...[
            const Text('先保存受控的数据清理清单，再处理账号。请勿填写密码、密钥、身份证或聊天内容。'),
            for (final c in checklist.entries)
              check(c.value, selected.contains(c.key), (v) {
                if (v) {
                  selected.add(c.key);
                } else {
                  selected.remove(c.key);
                }
              }),
            TextFormField(
              key: ValueKey(id),
              initialValue: receipts[id] ?? '',
              enabled: !busy,
              maxLength: 2000,
              onChanged: (s) => setState(() => receipts[id] = s),
              decoration: const InputDecoration(
                labelText: '处理回执摘要（至少 10 字，说明保留依据与期限）',
              ),
            ),
            if (row['user_id'] != null) const Text('账号仍存在，清理前无法登记完成。'),
            button(
              '登记已核验完成',
              () => update(row, 'completed'),
              enabled:
                  row['user_id'] == null &&
                  selected.length == checklist.length &&
                  (receipts[id] ?? '').trim().length >= 10,
            ),
          ] else if (textOf(row, 'resolution').isNotEmpty)
            Text(textOf(row, 'resolution')),
        ],
      ),
    );
  }

  Widget application(Map row) {
    final id = '${row['id']}',
        delivery = mapOf(row['delivery']),
        prev = mapOf(row['previousDelivery']);
    return NativeSiteSection(
      title: "${row['email']} · ${playStatuses[row['status']] ?? ''}",
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "${row['device'] ?? '未填写设备'} · ${row['android_version'] ?? '未填写 Android 版本'}",
          ),
          Text(
            '申请时间 ${dateText(row['created_at'])} · 同意说明版本 ${row['consent_version']}',
          ),
          if (delivery.isNotEmpty)
            Text(
              [
                deliveryLabels[delivery['status']] ?? '未知',
                textOf(delivery, 'result'),
                if (delivery['sent_at'] != null) dateText(delivery['sent_at']),
              ].join(' · '),
            )
          else if (prev.isNotEmpty)
            Text(
              '此前邀请使用其他链接 ${prev['action_url']} · ${deliveryLabels[prev['status']] ?? prev['status']}',
            )
          else if (row['status'] == 'invited')
            const SiteText('此前仅登记了邀请状态，本站没有这封邀请的发送记录。'),
          Wrap(
            spacing: 8,
            children: [
              button(
                delivery['status'] == 'sent'
                    ? '查看已发送邀请'
                    : delivery['status'] == 'failed'
                    ? '重试发送邀请'
                    : prev.isNotEmpty
                    ? '发送当前链接邀请'
                    : '查看邀请邮件',
                () => inspect(id),
                enabled: !{'sending', 'unknown'}.contains(delivery['status']),
              ),
              TextButton(
                onPressed: busy || delivery['status'] == 'sending'
                    ? null
                    : () => setState(() => deleteId = id),
                child: const Text('删除申请资料'),
              ),
            ],
          ),
          if (deleteId == id) ...[
            Text(
              "永久删除 ${row['email']} 的申请及设备信息？请先核验删除请求或确认是无效记录。此操作不会退出 Google Play。",
            ),
            Wrap(
              children: [
                TextButton(
                  onPressed: busy ? null : () => setState(() => deleteId = ''),
                  child: const Text('取消'),
                ),
                button('确认删除申请资料', () async {
                  await request('/${Uri.encodeComponent(id)}', {
                    'confirmation': 'DELETE_APPLICATION',
                  }, 'DELETE');
                  if (mounted) {
                    await load(page);
                    notice = '申请资料已删除，请同步处理已导出的名单与 Google Play 名单。';
                  }
                }),
              ],
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final options = play ? playStatuses : statuses;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (error.isNotEmpty) Text(error),
        if (notice.isNotEmpty) Text(notice),
        if (busy && !previewOpen) const LinearProgressIndicator(),
        if (!authorized)
          button('重新读取', () => load(1))
        else ...[
          if (play) ...[
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 8,
              children: [
                SiteText(
                  'Google Play 测试申请',
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                TextButton.icon(
                  onPressed: busy ? null : () => widget.onGo('/apply'),
                  icon: const SiteIcon('arrowUpRight', size: 16),
                  label: const SiteText('打开公开报名页'),
                ),
              ],
            ),
            const SizedBox(height: 14),
            field('筛选邮箱 / 设备', search, max: 100),
          ],
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              DropdownButton<String>(
                value: filter,
                items: [
                  for (final e in options.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: busy
                    ? null
                    : (v) {
                        if (v != null) {
                          filter = v;
                          run(() => load(1));
                        }
                      },
              ),
              button(play ? '查询' : '刷新', () => load(1)),
              if (play) button('导出筛选邮箱', export),
              Text("共 ${result['total'] ?? 0} 条"),
            ],
          ),
          if (rowsOf(result['items']).isEmpty && !busy) const Text('暂无此条件的申请。'),
          for (final row in rowsOf(result['items']))
            play ? application(row) : deletion(row),
          if ((result['totalPages'] ?? 1) > 1)
            Wrap(
              spacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                button('上一页', () => load(page - 1), enabled: page > 1),
                Text("$page / ${result['totalPages'] ?? 1}"),
                button(
                  '下一页',
                  () => load(page + 1),
                  enabled: page < (result['totalPages'] ?? 1),
                ),
              ],
            ),
          if (play) ...[
            NativeSiteSection(
              title: '邀请邮件链接',
              subtitle: '支持 Google Play 内部测试链接或本应用的封闭测试加入链接。保存链接不会发送邮件。',
              child: Column(
                children: [
                  field(
                    'Google Play 邀请链接',
                    mailLink,
                    changed: (_) => setState(() {}),
                  ),
                  button(
                    '保存邀请链接',
                    saveLink,
                    enabled:
                        mailLink.text.trim().isNotEmpty &&
                        mailLink.text.trim() != savedMail,
                  ),
                ],
              ),
            ),
            const SiteText(
              '发送前请将收件邮箱加入该链接对应的 Google Play 测试名单，并确认版本已发布、链接可用。内部测试不计入封闭测试的连续 14 天。',
            ),
            ExpansionTile(
              title: const Text('报名开关与封闭测试公开链接'),
              children: [
                check('开放报名', registration, (v) => registration = v),
                field(
                  '封闭测试加入链接（未就绪时留空）',
                  join,
                  changed: (_) => setState(() => published = false),
                ),
                check(
                  '我已确认封闭测试版本发布、名单已配置，并验证此链接可用。',
                  published,
                  (v) => published = v,
                ),
                button('保存设置', () async {
                  await request('/settings', {
                    'registrationOpen': registration,
                    'joinUrl': join.text.trim(),
                    'confirmPublished': published,
                  });
                  if (mounted) await load(page);
                }, enabled: join.text.trim().isEmpty || published),
              ],
            ),
          ],
        ],
      ],
    );
  }
}
