import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsukuyomi_space_app/features/site/fushi_connect_page.dart';

import 'site_archive_pages_test.dart'
    show ArchiveSite, archiveController, mountArchive;
import 'support/fakes.dart';

const origin = 'https://yachiyo.hk';
final state = 's' * 43;
final callback = Uri.parse('$origin/fushi/astrbot/callback');
Uri request([String scope = 'fushi:read']) => Uri(
  path: '/fushi/connect',
  queryParameters: {
    'client_id': 'tsukuyomi-fushi-astrbot',
    'redirect_uri': '$callback',
    'scope': scope,
    'state': state,
    'response_type': 'code',
    'code_challenge_method': 'S256',
    'code_challenge': 'x' * 43,
    'resource': '$origin/api/fushi',
  },
);
Map<String, dynamic> result({
  bool approved = true,
  String? otherState,
  Uri? url,
}) => {
  'success': true,
  'data': {
    'redirect': (url ?? callback)
        .replace(
          queryParameters: {
            if (approved) 'code': 'b' * 43 else 'error': 'access_denied',
            'state': otherState ?? state,
            'iss': origin,
          },
        )
        .toString(),
  },
};

void main() {
  final confirm = find.byKey(const Key('fushi-confirm'));
  final consent = find.byKey(const Key('fushi-accept'));
  final cancel = find.byKey(const Key('fushi-cancel'));
  Future<void> click(WidgetTester tester, Finder button) async {
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'show only requested scopes and require checked consent before one request',
    (tester) async {
      final pending = Completer<Map<String, dynamic>>();
      final site = ArchiveSite((method, path, body) async => pending.future);
      final c = await archiveController(site, account: 'alice');
      addTearDown(c.dispose);
      final moves = <String>[];
      await mountArchive(
        tester,
        FushiConnectPage(room: c, path: request(), onGo: moves.add),
        width: 320,
      );
      expect(find.text('读取与 Fushi 有关的公开回复与上下文'), findsOneWidget);
      expect(find.text('查询回复的保存状态'), findsOneWidget);
      expect(find.text('以 Fushi 身份提交普通回复，接受站点审核'), findsNothing);
      expect(find.text('订阅已通过审核的回复事件'), findsNothing);
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await click(tester, find.text('授权期限与撤销'));
      expect(find.textContaining('180 天'), findsOneWidget);
      await click(tester, consent);
      await click(tester, confirm);
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      expect(tester.widget<OutlinedButton>(cancel).onPressed, isNull);
      expect(site.calls, ['POST /api/fushi/oauth/authorize']);
      expect(site.bodies.single, {
        ...request().queryParameters,
        'approve': true,
      });
      pending.complete(result());
      await tester.pumpAndSettle();
      expect(
        fushiConfirmation(Uri.parse(moves.single), Uri.parse(origin)),
        startsWith('/Fushi确认 '),
      );
      expect(find.byKey(const Key('fushi-confirm')), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'refusal requires no consent and is bound to the requesting client and state',
    (tester) async {
      var calls = 0;
      final site = ArchiveSite((method, path, body) async {
        calls++;
        return switch (calls) {
          1 => result(approved: false, otherState: 'not-the-same'),
          2 => result(
            approved: false,
            url: Uri.parse('https://other.invalid/'),
          ),
          _ => result(approved: false),
        };
      });
      final c = await archiveController(site, account: 'alice');
      addTearDown(c.dispose);
      final moves = <String>[];
      await mountArchive(
        tester,
        FushiConnectPage(
          room: c,
          path: request('fushi:events'),
          onGo: moves.add,
        ),
      );
      expect(find.text('订阅已通过审核的回复事件'), findsOneWidget);
      expect(find.text('查询回复的保存状态'), findsNothing);
      for (var i = 0; i < 2; i++) {
        await click(tester, cancel);
        expect(moves, isEmpty);
        expect(find.text('授权返回地址无效'), findsOneWidget);
      }
      await click(tester, cancel);
      expect(Uri.parse(moves.single).queryParameters['error'], 'access_denied');
      expect(site.bodies.every((b) => b!['approve'] == false), isTrue);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'missing or unknown requests are informational and do not grant anything',
    (tester) async {
      final site = ArchiveSite(
        (_, _, _) async => fail('unexpected authorization'),
      );
      final c = await archiveController(site, account: 'alice');
      addTearDown(c.dispose);
      for (final path in [
        Uri.parse('/fushi/connect'),
        request('fushi:write'),
        Uri.parse('${request()}&scope=fushi:reply'),
      ]) {
        await mountArchive(
          tester,
          FushiConnectPage(
            room: c,
            path: path,
            onGo: (_) => fail('unexpected redirect'),
          ),
        );
        expect(find.textContaining('没有待确认的连接'), findsOneWidget);
        expect(confirm, findsNothing);
        expect(consent, findsNothing);
      }
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'switching accounts clears consent and ignores an old authorization result',
    (tester) async {
      final pending = Completer<Map<String, dynamic>>();
      final site = ArchiveSite((_, _, _) async => pending.future);
      final c = await archiveController(site, account: 'alice');
      addTearDown(c.dispose);
      final moves = <String>[];
      await mountArchive(
        tester,
        FushiConnectPage(room: c, path: request(), onGo: moves.add),
      );
      await click(tester, consent);
      await click(tester, confirm);
      await c.login('bob', 'fixture-only');
      pending.complete(result());
      await tester.pumpAndSettle();
      expect(moves, isEmpty);
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      expect(tester.widget<CheckboxListTile>(consent).value, isFalse);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'callback keeps a one-use command in a read-only field and clears it on user change',
    (tester) async {
      final storage = MemoryStorage();
      final site = ArchiveSite(
        (_, _, _) async => fail('callback must be local'),
      );
      final c = await archiveController(
        site,
        account: 'alice',
        storage: storage,
      );
      addTearDown(c.dispose);
      final link = Uri.parse(result()['data']['redirect'] as String);
      await mountArchive(
        tester,
        FushiConnectPage(room: c, path: link, onGo: (_) {}),
      );
      final finder = find.byKey(const Key('fushi-confirmation-code'));
      final field = tester.widget<TextField>(finder);
      expect(field.readOnly, isTrue);
      final token = field.controller!.text.split(' ').last;
      expect(
        jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(token)))),
        link.queryParameters,
      );
      expect(storage.drafts.values.any((v) => v.contains(token)), isFalse);
      await c.login('bob', 'fixture-only');
      await tester.pumpAndSettle();
      expect(finder, findsNothing);
      expect(site.calls, isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
