import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:tsukuyomi_space_app/core/site_client.dart';
import 'package:tsukuyomi_space_app/features/site/device_login.dart';

import 'support/site_fixture.dart';

void main() {
  test('real backend accepts native QR inspection and approval only for the initiating browser', () async {
    final app = SiteClient(), browser = http.Client();
    addTearDown(browser.close);
    final origin = siteFixtureOrigin;
    expect(Uri.parse(origin).host, anyOf('localhost', '127.0.0.1'));
    final who = await app.login(origin, 'e2e-user', 'e2e-password');
    Future<http.Response> post(String action, Map body, [String? cookie]) =>
        browser.post(
          Uri.parse('$origin/api/auth/device/$action'),
          headers: {
            'Origin': origin,
            'X-Requested-With': 'XMLHttpRequest',
            'Content-Type': 'application/json',
            'Cookie': ?cookie,
          },
          body: jsonEncode(body),
        );
    final qr = await post('start', {'kind': 'qr'});
    final data = jsonDecode(qr.body)['data'];
    final cookie = qr.headers['set-cookie']!.split(';').first;
    final payload = {'id': loginQrId('tsukuyomi://login/${data['id']}')};
    final inspect = await app.request(
      origin,
      'POST',
      '/api/auth/device/inspect',
      payload,
    );
    expect(inspect['data']['code'], data['code']);
    await app.request(origin, 'POST', '/api/auth/device/approve', {
      ...payload,
      'allow': true,
      'code': data['code'],
    });
    expect((await post('consume', payload)).statusCode, 410);
    final response = await post('consume', payload, cookie);
    expect(jsonDecode(response.body)['data']['user']['id'], who.id);
    expect((await post('consume', payload, cookie)).statusCode, 410);
  }, skip: Platform.environment['RUN_SITE_FIXTURE'] != '1');
}
