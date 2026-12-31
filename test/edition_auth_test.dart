import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tsukuyomi_space_app/core/models.dart';
import 'package:tsukuyomi_space_app/core/site_client.dart';
import 'package:tsukuyomi_space_app/features/site/native_auth_page.dart';
import 'package:tsukuyomi_space_app/features/site/two_factor.dart';
import 'package:tsukuyomi_space_app/features/site/qq_auth.dart';

import 'native_auth_test.dart'
    show authController, authField, authMount, authReply;
import 'support/fakes.dart';

const _origin = 'https://yachiyo.hk';
final _step = '__Host-tsukuyomi_step=${"a" * 64}';
http.Response _needed() => http.Response(
  jsonEncode({'success': false, 'twoFactorRequired': true}),
  428,
  headers: {
    'content-type': 'application/json',
    'set-cookie': '$_step; Secure; HttpOnly; Path=/',
  },
);
http.Response _success() => authReply({
  'user': {'id': 'u', 'username': 'Alice'},
}, cookie: 'tsukuyomi_session=session.value; HttpOnly; Path=/');
Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  test(
    'registration link is issuer constrained and only reads the fragment',
    () {
      for (final path in [
        '/register#verify=abc',
        'https://other.example/register#verify=x',
        '$_origin/login#verify=x',
        '$_origin/register?verify=x',
        'https://x@yachiyo.hk/register#verify=x',
        '$_origin/register#verify=abc&extra=123',
        '//yachiyo.hk/register#verify=abc',
      ]) {
        expect(registrationProof(path, _origin), isNull, reason: path);
      }
      expect(
        registrationProof('$_origin/register#verify=abc-ABC_3', _origin),
        'abc-ABC_3',
      );
    },
  );
  testWidgets(
    'link confirms before signup, never becomes a code or a local draft',
    (tester) async {
      final storage = MemoryStorage();
      final calls = <http.Request>[];
      final c = await authController(
        MockClient((req) async {
          calls.add(req);
          return switch (req.url.path) {
            '/api/auth/register-link' => authReply({
              'email': 'alice@example.test',
            }),
            '/api/auth/register' => _success(),
            _ => authReply([]),
          };
        }),
        storage: storage,
      );
      addTearDown(c.dispose);
      final routes = <String>[];
      await authMount(
        tester,
        NativeAuthPage(
          controller: c,
          onGo: routes.add,
          path: '/register?redirect=%2Fmine#verify=opaque_test_link',
        ),
      );
      expect(calls.where((r) => r.url.path == '/api/auth/register'), isEmpty);
      expect(find.byKey(const Key('auth-code')), findsNothing);
      expect(find.text('更换邮箱'), findsOneWidget);
      await authField(tester, 'name', 'Alice');
      await authField(tester, 'password', 'password!');
      await authField(tester, 'confirm', 'password!');
      await _tap(tester, find.byKey(const Key('auth-submit')));
      expect(routes, ['/mine']);
      final params = jsonDecode(
        calls.singleWhere((r) => r.url.path == '/api/auth/register').body,
      );
      expect(params['registrationToken'], 'opaque_test_link');
      expect(params['email'], 'alice@example.test');
      expect(params.containsKey('emailCode'), false);
      expect(
        calls.any((r) => r.url.toString().contains('opaque_test_link')),
        false,
      );
      expect(
        [storage.drafts, storage.secrets].toString(),
        isNot(contains('opaque_test_link')),
      );
    },
  );

  testWidgets(
    'password step is ephemeral, a failed factor never repeats password login',
    (tester) async {
      final storage = MemoryStorage(), calls = <http.Request>[];
      var attempts = 0;
      final c = await authController(
        MockClient((req) async {
          calls.add(req);
          if (req.url.path == '/api/auth/login') return _needed();
          if (req.url.path.endsWith('/complete')) {
            attempts++;
            if (attempts == 1) return authReply(null, status: 428);
            return _success();
          }
          return authReply([]);
        }),
        storage: storage,
      );
      addTearDown(c.dispose);
      final routes = <String>[];
      await authMount(
        tester,
        NativeAuthPage(
          controller: c,
          onGo: routes.add,
          path: '/login?redirect=%2Fmine',
        ),
      );
      await authField(tester, 'name', 'Alice');
      await authField(tester, 'password', 'password!');
      final submit = find.byKey(const Key('auth-submit'));
      await _tap(tester, submit);
      expect(find.byType(TwoFactorField), findsOneWidget);
      expect(c.account, isNull);
      expect(c.site.cookie, isNull);
      await (c.site as SiteDataService).request(
        _origin,
        'GET',
        '/api/settings',
      );
      expect(calls.last.headers['Cookie'], isNull);
      final code = find.byKey(const Key('two-factor-code'));
      await tester.enterText(code, '912345');
      await _tap(tester, submit);
      expect(routes, isEmpty);
      await _tap(tester, find.text('使用恢复码'));
      await tester.enterText(code, 'abcd-efgh-ijkl-mnop');
      await _tap(tester, submit);
      expect(routes, ['/mine']);
      expect(c.account?.id, 'u');
      expect(calls.where((r) => r.url.path == '/api/auth/login'), hasLength(1));
      for (final request in calls.where(
        (r) => r.url.path.endsWith('/complete'),
      )) {
        expect(request.headers['Cookie'], _step);
        expect((jsonDecode(request.body) as Map).keys, ['twoFactorCode']);
      }
      expect(attempts, 2);
      expect(c.site.cookie, 'tsukuyomi_session=session.value');
      expect(
        [storage.secrets, storage.drafts].toString(),
        isNot(contains('tsukuyomi_step')),
      );
    },
  );
  test(
    'a challenge can only be cancelled or used once by the issuing client',
    () async {
      final calls = <http.Request>[];
      final client = SiteClient(
        client: MockClient((request) async {
          calls.add(request);
          if (request.url.path.endsWith('/login')) return _needed();
          return authReply({});
        }),
      );
      addTearDown(client.dispose);
      SiteLoginChallenge? step;
      try {
        await client.login(_origin, 'a', 'b');
      } on SiteLoginChallenge catch (e) {
        step = e;
      }
      expect(step, isNotNull);
      await expectLater(
        client.authenticate(
          'https://other.test',
          {},
          path: '/api/auth/two-factor/complete',
          challenge: step,
        ),
        throwsA(isA<ApiFailure>()),
      );
      await step!.cancel();
      await step.cancel();
      expect(calls, hasLength(2));
      expect(calls.last.url.path, '/api/auth/two-factor/cancel');
      expect(calls.last.headers['Cookie'], _step);
      await expectLater(
        client.authenticate(
          _origin,
          {},
          path: '/api/auth/two-factor/complete',
          challenge: step,
        ),
        throwsA(isA<ApiFailure>()),
      );
      expect(calls, hasLength(2));
    },
  );
  test('native OAuth completes with the step cookie alone', () async {
    final transport = QQOAuthHttp(
      _origin,
      client: MockClient((req) async {
        if (req.url.path.contains('/native/')) return _needed();
        expect(req.headers['Cookie'], _step);
        return _success();
      }),
    );
    addTearDown(transport.dispose);
    await transport.request('POST', '/api/auth/oauth/qq/native/complete', {});
    expect(transport.hasFactorStep, true);
    expect(transport.sessionCookie, isNull);
    await transport.request('POST', '/api/auth/two-factor/complete', {
      'twoFactorCode': '123456',
    });
    expect(transport.hasFactorStep, false);
    expect(transport.sessionCookie, 'tsukuyomi_session=session.value');
  });
  testWidgets('enrollment and one-time recovery are not persisted as drafts', (
    tester,
  ) async {
    final storage = MemoryStorage();
    final c = await authController(
      MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/setup')) {
          return authReply({
            'uri': 'otpauth://totp/test?secret=EXAMPLE',
            'key': 'EXAMPLE',
          });
        }
        if (path.endsWith('/enable')) {
          return authReply({
            'enabled': true,
            'remaining': 1,
            'codes': ['aaaa-bbbb-cccc-dddd'],
          });
        }
        return authReply({'enabled': false, 'remaining': 0});
      }),
      storage: storage,
    );
    c.account = const Account('u', 'Alice');
    addTearDown(c.dispose);
    await authMount(
      tester,
      Scaffold(
        body: SingleChildScrollView(child: TwoFactorSettings(controller: c)),
      ),
    );
    await _tap(tester, find.text('开启二次验证'));
    await tester.enterText(
      find.byKey(const Key('factor-password')),
      'password!',
    );
    await _tap(tester, find.text('下一步'));
    expect(find.text('EXAMPLE'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('two-factor-code')), '123456');
    await _tap(tester, find.text('确认开启'));
    expect(find.text('aaaa-bbbb-cccc-dddd'), findsOneWidget);
    await _tap(tester, find.text('我已保存'));
    expect(find.text('aaaa-bbbb-cccc-dddd'), findsNothing);
    expect(find.text('关闭二次验证'), findsOneWidget);
    expect(storage.drafts.toString(), isNot(contains('aaaa-bbbb')));
  });
}
