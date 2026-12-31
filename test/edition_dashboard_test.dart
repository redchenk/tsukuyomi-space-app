import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsukuyomi_space_app/core/models.dart';
import 'package:tsukuyomi_space_app/features/site/management_page.dart';
import 'package:tsukuyomi_space_app/features/site/mail_campaign_manager.dart';
import 'package:tsukuyomi_space_app/features/site/edition_dashboard.dart';

import 'hub_page_test.dart' show HubSite, controller;

Future<void> _click(WidgetTester t, Finder target) async {
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

Map<String, dynamic> _success(dynamic data) => {'success': true, 'data': data};
void main() {
  testWidgets(
    'a site moderator only uses moderation endpoints and never loads inbox recipients',
    (tester) async {
      final site = HubSite(
        (method, path, body) async => _success(switch (Uri.parse(path).path) {
          '/api/auth/terminal-session' => {
            'scope': 'moderation',
            'role': 'admin',
            'id': 'u',
          },
          '/api/moderation/articles' => {'items': []},
          _ => [],
        }),
      );
      final c = await controller(site);
      addTearDown(c.dispose);
      c.account = const Account('u', 'Staff', role: 'admin');
      await tester.pumpWidget(
        MaterialApp(
          home: ManagementPage(
            controller: c,
            path: '/terminal?panel=site-messages',
            onGo: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(site.calls, contains('POST /api/auth/terminal-session'));
      expect(
        site.calls.any((s) => s.startsWith('GET /api/moderation/articles')),
        true,
      );
      expect(site.calls.any((s) => s.contains('/api/admin/')), false);
      expect(find.byType(MailCampaignManager), findsNothing);
    },
  );
  testWidgets('terminal overview uses daily records and review links', (
    tester,
  ) async {
    final site = HubSite(
      (method, path, body) async => _success(switch (Uri.parse(path).path) {
        '/api/auth/terminal-session' => {
          'scope': 'admin',
          'role': 'super_admin',
          'id': 'u',
        },
        '/api/admin/stats' => {
          'users': 2,
          'todayViews': 9,
          'daily': [
            {'day': '2026-12-30', 'accounts': 5, 'visits': 29},
            {'day': '2026-12-31', 'accounts': 6, 'visits': 31},
          ],
        },
        '/api/admin/content-analysis/overview' => {'enabled': false},
        _ => [],
      }),
    );
    final c = await controller(site);
    addTearDown(c.dispose);
    c.account = const Account('u', 'Staff', role: 'admin');
    final routes = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: ManagementPage(
          controller: c,
          path: '/terminal',
          onGo: routes.add,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(EditionDashboard), findsOneWidget);
    expect(site.calls, contains('GET /api/admin/stats?trend=1'));
    expect(find.text('2026-12-31    31'), findsOneWidget);
    await _click(tester, find.text('新增账号'));
    expect(find.text('2026-12-31    6'), findsOneWidget);
    await _click(tester, find.text('图片评论'));
    expect(routes, ['/admin?tab=galleryComments']);
  });
  testWidgets(
    'inbox preview requires a second confirmation and uses a server batch ID',
    (tester) async {
      final sent = <Map<String, dynamic>>[],
          previews = <Map<String, dynamic>>[];
      const user = {'id': 'fixture', 'nickname': 'Fixture', 'username': 'test'};
      final site = HubSite((method, path, body) async {
        switch (Uri.parse(path).path) {
          case '/api/auth/terminal-session':
            return _success({
              'scope': 'admin',
              'role': 'super_admin',
              'id': 'u',
            });
          case '/api/admin/site-messages/recipients':
            return _success({
              'items': [user],
              'page': 1,
              'totalPages': 1,
              'total': 1,
            });
          case '/api/admin/site-messages/preview':
            previews.add(body!);
            return _success({
              'campaign': {...body, 'id': 'server-batch', 'total': 1},
              'recipients': [user],
            });
          case '/api/admin/site-messages/server-batch/send':
            sent.add(body!);
            return _success({'total': 1});
          default:
            throw StateError('Unexpected path $path');
        }
      });
      final c = await controller(site);
      addTearDown(c.dispose);
      c.account = const Account('u', 'Staff', role: 'admin');
      await tester.pumpWidget(
        MaterialApp(
          home: ManagementPage(
            controller: c,
            path: '/terminal?panel=site-messages',
            onGo: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(MailCampaignManager), findsOneWidget);
      await _click(tester, find.text('@test'));
      for (final (label, value) in [
        ('站内信标题', '本地预览'),
        ('站内信正文', '仅本地模拟'),
        ('站内链接（选填）', '/wiki'),
      ]) {
        final field = find.widgetWithText(TextField, label);
        await tester.ensureVisible(field);
        await tester.enterText(field, value);
      }
      await _click(tester, find.text('预览并确认收件人'));
      expect(previews.single, {
        'subject': '本地预览',
        'body': '仅本地模拟',
        'actionUrl': '/wiki',
        'audience': {
          'mode': 'selected',
          'userIds': ['fixture'],
        },
      });
      expect(sent, isEmpty);
      await _click(tester, find.text('返回编辑'));
      expect(sent, isEmpty);
      await _click(tester, find.text('预览并确认收件人'));
      await _click(tester, find.text('确认发送给 1 人'));
      expect(sent, [{}]);
      expect(find.text('已向 1 人发送站内信。'), findsOneWidget);
      expect(site.calls.where((s) => s.contains('mail-campaigns')), isEmpty);
    },
  );
}
