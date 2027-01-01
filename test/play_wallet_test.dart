import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsukuyomi_space_app/core/distribution.dart';
import 'package:tsukuyomi_space_app/core/models.dart';
import 'package:tsukuyomi_space_app/core/payments.dart';

import 'payments_page_test.dart' show mount;
import 'support/payment_site.dart';

void main() {
  group('Play distribution', () {
    test('blocks catalog, purchase, pending checkout and external launcher', () async {
      final site = PaymentFixtureSite();
      final service = PaymentService(site, 'https://example.invalid');
      for (final call in [
        ('GET', '/catalog'),
        ('POST', '/orders'),
        ('POST', '/orders/TSold/checkout'),
      ]) {
        await expectLater(
          service.request(call.$1, call.$2),
          throwsA(isA<ApiFailure>()),
        );
      }
      expect(site.calls, isEmpty);
      var opened = false;
      final launcher = AlipayCheckoutLauncher(open: (_) async => opened = true);
      await expectLater(
        launcher.launch(
          'https://openapi.alipay.com/gateway.do?method=alipay.trade.page.pay',
        ),
        throwsA(isA<ApiFailure>()),
      );
      expect(opened, isFalse);
    });
    for (final channel in ['app', 'web', 'mobile']) {
      testWidgets('balance, usage and $channel order without checkout', (
        tester,
      ) async {
        final site = PaymentFixtureSite()
          ..order = {
            'id': 'TSold',
            'title': '历史订单',
            'amount': '1.00',
            'status': 'pending',
            'channel': channel,
          };
        await mount(tester, site);
        expect(find.byKey(const Key('wallet-available')), findsOneWidget);
        expect(find.text('用量账单'), findsWidgets);
        expect(find.text('deepseek-chat'), findsOneWidget);
        expect(find.text('历史订单 · ¥1.00'), findsOneWidget);
        expect(find.byKey(const Key('wallet-topup')), findsNothing);
        expect(find.byKey(const Key('payment-link-topup')), findsNothing);
        expect(find.text('使用支付宝支付'), findsNothing);
        final review = find.text('查看并核对');
        await tester.ensureVisible(review);
        await tester.tap(review);
        await tester.pumpAndSettle();
        expect(find.text('前往支付宝付款'), findsNothing);
        expect(find.textContaining('网页收银台'), findsNothing);
        expect(
          site.calls,
          containsAll([
            'GET /api/payments/wallet',
            'GET official/api/dashboard',
            'POST /api/payments/orders/TSold/refresh',
          ]),
        );
        expect(site.calls, isNot(contains('GET /api/payments/catalog')));
        expect(site.checkoutBodies, isEmpty);
        expect(site.keys, isEmpty);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
    }
  }, skip: !isGooglePlayBuild);
}
