import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/models.dart';
import '../../core/site_localization.dart';

typedef DeviceRequest = Future<Map<String, dynamic>> Function(
  String path,
  Map<String, dynamic> body,
);

const _sites = {
  'https://yachiyo.hk',
  'https://www.yachiyo.hk',
  'https://tsukuyomi-space.com',
};

bool canUseDeviceLogin(String site) =>
    !kIsWeb && _sites.contains(endpointUri(site).origin);

bool get hasLoginScanner =>
    !kIsWeb &&
    const {
      TargetPlatform.android,
      TargetPlatform.iOS,
      TargetPlatform.macOS,
    }.contains(defaultTargetPlatform);

// Never follow a URL from the camera. Requests always go to the user's site.
String? loginQrId(String? value) =>
    RegExp(r'^tsukuyomi://login/([0-9a-f]{48})$')
        .firstMatch(value ?? '')
        ?.group(1);

Uri appPasskeyLink(String site, String id) {
  if (!canUseDeviceLogin(site) || !RegExp(r'^[0-9a-f]{48}$').hasMatch(id)) {
    throw const ApiFailure('登录请求无效');
  }
  return Uri.parse(endpointUri(site).origin).resolve('/login#app-passkey=$id');
}

class _LoginScanner extends StatefulWidget {
  const _LoginScanner();
  @override
  State<_LoginScanner> createState() => _LoginScannerState();
}

class _LoginScannerState extends State<_LoginScanner> {
  final camera = MobileScannerController(formats: const [BarcodeFormat.qrCode]);
  bool done = false, invalid = false;

  @override
  void dispose() {
    unawaited(camera.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const SiteText('扫码登录'),
    content: SizedBox(
      width: 340,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SiteText('请扫描本人在月读空间登录页打开的二维码'),
          const SizedBox(height: 14),
          AspectRatio(
            aspectRatio: 1,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: MobileScanner(
                controller: camera,
                errorBuilder: (_, _) =>
                    const Center(child: SiteText('无法打开相机，请检查相机权限')),
                onDetect: (capture) {
                  if (!mounted ||
                      done ||
                      ModalRoute.of(context)?.isCurrent != true) {
                    return;
                  }
                  for (final item in capture.barcodes) {
                    final id = loginQrId(item.rawValue);
                    if (id == null) continue;
                    done = true;
                    Navigator.pop(context, id);
                    return;
                  }
                  if (!invalid) setState(() => invalid = true);
                },
              ),
            ),
          ),
          if (invalid) const SiteText('请使用月读空间登录二维码'),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const SiteText('取消'),
      ),
    ],
  );
}

Future<bool?> scanWebLogin(
  BuildContext context,
  String username,
  DeviceRequest request,
) async {
  final id = await showDialog<String>(
    context: context,
    builder: (_) => const _LoginScanner(),
  );
  if (!context.mounted || id == null) return null;
  final data = await request('inspect', {'id': id});
  if (!context.mounted) return null;
  return confirmWebLogin(context, username, id, data, request);
}

@visibleForTesting
Future<bool?> confirmWebLogin(
  BuildContext context,
  String username,
  String id,
  Map<String, dynamic> data,
  DeviceRequest request,
) async {
  final site = data['site'], code = data['code'];
  if (!_sites.contains(site) ||
      code is! String ||
      !RegExp(r'^[0-9]{6}$').hasMatch(code)) {
    throw const ApiFailure('登录请求无效');
  }
  final allow = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: const SiteText('确认网页登录'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(username, style: Theme.of(context).textTheme.titleMedium),
          Text(site as String),
          const SizedBox(height: 12),
          Text(
            code,
            style: Theme.of(context).textTheme.headlineMedium
                ?.copyWith(letterSpacing: 4),
          ),
          const SizedBox(height: 12),
          const SiteText('请核对网页上的数字。仅确认自己的设备，切勿为他人或截图授权。'),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const SiteText('拒绝'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const SiteText('确认登录'),
        ),
      ],
    ),
  );
  if (allow == null || !context.mounted) return null;
  await request('approve', {'id': id, 'code': code, 'allow': allow});
  return allow;
}

Future<Map<String, dynamic>?> startAppPasskey(
  BuildContext context,
  String site,
  DeviceRequest request, {
  Future<bool> Function(Uri)? open,
}) async {
  if (!canUseDeviceLogin(site)) throw const ApiFailure('登录请求无效');
  final data = await request('start', {'kind': 'app'});
  final id = data['id'], secret = data['secret'], code = data['code'];
  if (id is! String ||
      secret is! String ||
      !RegExp(r'^[a-f0-9]{64}$').hasMatch(secret) ||
      code is! String ||
      !RegExp(r'^[0-9]{6}$').hasMatch(code)) {
    throw const ApiFailure('登录请求无效');
  }
  final link = appPasskeyLink(site, id);
  final proof = {'id': id, 'secret': secret};
  bool accepted = false;
  try {
    if (!context.mounted) return null;
    final result = await showDialog<Object>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PasskeyPrompt(
        code,
        link,
        proof,
        request,
        open ?? (url) => launchUrl(url, mode: LaunchMode.externalApplication),
      ),
    );
    if (result is ApiFailure) throw result;
    accepted = result == true && context.mounted;
    return accepted ? proof : null;
  } finally {
    if (!accepted) {
      unawaited(
        request('cancel', proof).then<void>((_) {}, onError: (Object _) {}),
      );
    }
  }
}

class _PasskeyPrompt extends StatefulWidget {
  const _PasskeyPrompt(
    this.code,
    this.link,
    this.proof,
    this.request,
    this.open,
  );
  final String code;
  final Uri link;
  final Map<String, dynamic> proof;
  final DeviceRequest request;
  final Future<bool> Function(Uri) open;
  @override
  State<_PasskeyPrompt> createState() => _PasskeyPromptState();
}

class _PasskeyPromptState extends State<_PasskeyPrompt>
    with WidgetsBindingObserver {
  Timer? timer;
  bool polling = false, failed = false;
  final expires = DateTime.now().add(const Duration(minutes: 3));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    timer = Timer.periodic(const Duration(seconds: 2), (_) => _check());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_check());
  }

  Future<void> _check() async {
    if (!mounted || polling || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    if (!DateTime.now().isBefore(expires)) {
      Navigator.pop(context, const ApiFailure('登录请求已失效，请重新开始'));
      return;
    }
    polling = true;
    try {
      final state = await widget.request('status', widget.proof);
      if (mounted &&
          ModalRoute.of(context)?.isCurrent == true &&
          state['status'] == 'approved') {
        Navigator.pop(context, true);
      }
    } on ApiFailure catch (error) {
      if (mounted &&
          ModalRoute.of(context)?.isCurrent == true &&
          const {400, 401, 403, 410, 429}.contains(error.status)) {
        Navigator.pop(context, error);
      }
    } catch (_) {
      // Resume polling after a transient interruption while switching apps.
    } finally {
      polling = false;
    }
  }

  Future<void> _open() async {
    var ok = false;
    try {
      ok = await widget.open(widget.link);
    } catch (_) {}
    if (mounted) setState(() => failed = !ok);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const SiteText('通行密钥登录'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(widget.link.host),
        const SizedBox(height: 12),
        Text(
          widget.code,
          style: Theme.of(context).textTheme.headlineMedium
              ?.copyWith(letterSpacing: 4),
        ),
        const SizedBox(height: 12),
        const SiteText('在系统浏览器输入上方核对码，验证通行密钥后返回 App。核对码 3 分钟内有效，请勿转发。'),
        if (failed) const SiteText('无法打开浏览器，请重试'),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const SiteText('取消'),
      ),
      FilledButton(onPressed: _open, child: const SiteText('打开浏览器')),
    ],
  );
}
