import 'package:url_launcher/url_launcher.dart';

import 'distribution.dart';
import 'models.dart';
import 'site_client.dart';

String paymentStatus(Map order) => switch (order['status']) {
  'paid' => '已支付',
  'closed' => '已关闭',
  _ => order['expired'] == true ? '已到期，待确认' : '待支付',
};

Uri checkoutDestination(String value) {
  final uri = Uri.tryParse(value);
  if (value.length > 32768 ||
      uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasFragment ||
      !{
        'https://openapi.alipay.com',
        'https://openapi-sandbox.dl.alipaydev.com',
      }.contains(uri.origin) ||
      uri.path != '/gateway.do' ||
      !{
        'alipay.trade.page.pay',
        'alipay.trade.wap.pay',
      }.contains(uri.queryParameters['method'])) {
    throw const ApiFailure('支付链接无效，请刷新订单后重试');
  }
  return uri;
}

class AlipayCheckoutLauncher {
  AlipayCheckoutLauncher({Future<bool> Function(Uri)? open})
    : _open =
          open ??
          ((uri) => launchUrl(uri, mode: LaunchMode.externalApplication));

  final Future<bool> Function(Uri) _open;

  Future<void> launch(String value) async {
    if (isGooglePlayBuild) throw const ApiFailure('此版本不支持外部付款');
    final uri = checkoutDestination(value);
    if (!await _open(uri)) {
      throw const ApiFailure('无法打开支付宝收银台，请检查系统浏览器后重试');
    }
  }
}

class PaymentService {
  PaymentService(this.client, this.site);
  final SiteDataService client;
  final String site;
  Future<Map<String, dynamic>> request(
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    // Google Play is consumption-only. Reconciliation checks an existing
    // order's status and cannot create an order or launch a cashier.
    if (isGooglePlayBuild) {
      final read =
          method == 'GET' &&
          (path == '/wallet' ||
              RegExp(r'^/orders(?:[?]page=[0-9]+|/[A-Za-z0-9]+)$')
                  .hasMatch(path));
      final reconcile =
          method == 'POST' &&
          RegExp(r'^/orders/[A-Za-z0-9]+/refresh$').hasMatch(path);
      if (body != null || !(read || reconcile)) {
        throw const ApiFailure('此版本仅支持查询余额与订单');
      }
    }
    final result = await client.request(
      site,
      method,
      '/api/payments$path',
      body,
    );
    if (result['data'] is! Map) throw const ApiFailure('支付服务响应异常');
    return Map<String, dynamic>.from(result['data'] as Map);
  }
}
