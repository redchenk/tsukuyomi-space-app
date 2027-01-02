import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tsukuyomi_space_app/core/models.dart';
import 'package:tsukuyomi_space_app/core/site_client.dart';
import 'package:tsukuyomi_space_app/features/site/device_login.dart';
import 'package:tsukuyomi_space_app/features/site/native_auth_page.dart';

import 'native_auth_test.dart' show authController, authMount, authReply;

const site = 'https://yachiyo.hk';
final id = 'a' * 48, secret = 'b' * 64;
const code = '012345';

void main() {
  test('only accept exact login QR codes, not links or hidden parameters', () {
    expect(loginQrId('tsukuyomi://login/$id'), id);
    for (final text in [
      'https://site.invalid/$id',
      'tsukuyomi://login/$id?a=1',
      'tsukuyomi://login/${id}a',
      'tsukuyomi://login/$id#',
      'tsukuyomi://login/$id\n',
      null,
    ]) {
      expect(loginQrId(text), isNull);
    }
    expect(
      () => appPasskeyLink('https://yachiyo.hk.example.org', id),
      throwsA(isA<ApiFailure>()),
    );
  });

  for (final allow in [false, true]) {
    testWidgets(
      'QR shows the account, site and code before explicit decision $allow',
      (t) async {
        await authMount(t, const Scaffold(body: Text('test')));
        final calls = <Map<String, dynamic>>[];
        final answer = confirmWebLogin(
          t.element(find.text('test')),
          'Alice',
          id,
          {'site': site, 'code': code},
          (action, body) async {
            calls.add({'action': action, ...body});
            return {};
          },
        );
        await t.pumpAndSettle();
        expect(calls, isEmpty);
        for (final text in ['Alice', site, code]) {
          expect(find.text(text), findsOneWidget);
        }
        await t.tap(find.text(allow ? '确认登录' : '拒绝'));
        await t.pumpAndSettle();
        expect(await answer, allow);
        expect(calls, [
          {'action': 'approve', 'id': id, 'code': code, 'allow': allow},
        ]);
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'app opens a public link only and retains a private proof until approval',
    (t) async {
      await authMount(t, const Scaffold(body: Text('test')));
      Uri? url;
      final answer = startAppPasskey(
        t.element(find.text('test')),
        site,
        (action, body) async {
          if (action == 'start') {
            return {'code': code, 'id': id, 'secret': secret};
          }
          expect(action, 'status');
          expect(body, {'id': id, 'secret': secret});
          return {'status': 'approved'};
        },
        open: (uri) async {
          url = uri;
          return true;
        },
      );
      await t.pumpAndSettle();
      expect(find.text(code), findsOneWidget);
      await t.tap(find.text('打开浏览器'));
      await t.pump();
      expect(url.toString(), '$site/login#app-passkey=$id');
      await t.pump(const Duration(seconds: 2));
      await t.pumpAndSettle();
      expect(await answer, {'id': id, 'secret': secret});
    },
  );

  testWidgets(
    'login page starts without a password and cancels an abandoned handoff',
    (t) async {
      final calls = <String>[];
      final c = await authController(
        MockClient((request) async {
          final path = request.url.path;
          if (path.startsWith('/api/auth/device/')) {
            calls.add(path.split('/').last);
          }
          if (path.endsWith('/start')) {
            return authReply({'id': id, 'secret': secret, 'code': code});
          }
          return authReply({});
        }),
      );
      addTearDown(c.dispose);
      await authMount(t, NativeAuthPage(controller: c, onGo: (_) {}));
      final start = find.byKey(const Key('auth-passkey'));
      await t.ensureVisible(start);
      await t.pumpAndSettle();
      await t.tap(start);
      await t.pumpAndSettle();
      expect(find.text(code), findsOneWidget);
      await t.tap(find.text('取消'));
      await t.pumpAndSettle();
      expect(calls, ['start', 'cancel']);
      expect(c.account, isNull);
    },
  );

  test(
    'a device login still has to complete the issuing site challenge',
    () async {
      final cookie = '__Host-tsukuyomi_step=${'d' * 64}';
      final api = SiteClient(
        client: MockClient((r) async {
          if (r.url.path == '/api/auth/device/consume') {
            return http.Response(
              jsonEncode({'success': false, 'twoFactorRequired': true}),
              428,
              headers: {'set-cookie': '$cookie; HttpOnly; Secure; Path=/'},
            );
          }
          expect(r.url.path, '/api/auth/two-factor/complete');
          expect(r.headers['Cookie'], cookie);
          return authReply({
            'user': {'id': '1', 'username': 'Alice'},
          }, cookie: 'tsukuyomi_session=test; HttpOnly; Path=/');
        }),
      );
      SiteLoginChallenge? challenge;
      try {
        await api.authenticate(site, {
          'id': id,
          'secret': secret,
        }, path: '/api/auth/device/consume');
      } on SiteLoginChallenge catch (e) {
        challenge = e;
      }
      expect(challenge, isNotNull);
      expect(api.cookie, isNull);
      final account = await api.authenticate(
        site,
        {'twoFactorCode': code},
        path: '/api/auth/two-factor/complete',
        challenge: challenge,
      );
      expect(account.username, 'Alice');
      expect(api.cookie, 'tsukuyomi_session=test');
    },
  );
}
