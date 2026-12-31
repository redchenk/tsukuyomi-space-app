import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/site_localization.dart';
import '../../core/site_theme.dart';
import '../room/room_controller.dart';
import 'edition_session.dart';
import 'native_site_shell.dart';

/// Public URLs and excerpts matching services/socialShare.js and qqShare.js.
class PublicShare {
  PublicShare({
    required String url,
    required String title,
    String text = '',
    String imageUrl = '',
  }) : url = _url(url),
       title = _oneLine(title, 140).isEmpty ? '月读空间' : _oneLine(title, 140),
       text = _oneLine(text, 280),
       imageUrl = _url(imageUrl);
  final String url, title, text, imageUrl;
  static String _oneLine(String input, int maximum) => String.fromCharCodes(
    input.replaceAll(RegExp(r'\s+'), ' ').trim().runes.take(maximum),
  );
  static String _url(String input) {
    final uri = Uri.tryParse(input.trim());
    if (uri == null ||
        !const {'https', 'http'}.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return '';
    }
    return uri.toString();
  }

  String get qqUrl {
    if (url.isEmpty) return '';
    final uri = Uri.parse(url);
    final id =
        RegExp(r'^/articles/(\d+)(?:/|$)').firstMatch(uri.path)?.group(1) ??
        (uri.path == '/article' ? uri.queryParameters['id'] : null);
    return id != null && RegExp(r'^\d+$').hasMatch(id)
        ? '${uri.origin}/articles/$id'
        : url;
  }

  String get copyText => '$title\n$url';
  String get systemText => [title, if (text.isNotEmpty) text, url].join('\n');
  Uri composer(String platform) {
    if (url.isEmpty) throw const FormatException('分享链接无效');
    final words = [title, if (text.isNotEmpty) text];
    final link = switch (platform) {
      'qq' => ('connect.qq.com', '/widget/shareqq/index.html'),
      'qzone' => ('sns.qzone.qq.com', '/cgi-bin/qzshare/cgi_qzshare_onekey'),
      'weibo' => ('service.weibo.com', '/share/share.php'),
      'x' => ('twitter.com', '/intent/tweet'),
      'telegram' => ('t.me', '/share/url'),
      _ => throw ArgumentError.value(platform),
    };
    return Uri.https(link.$1, link.$2, {
      'url': url,
      if (platform == 'qq' || platform == 'qzone') ...{
        'title': title,
        'summary': text,
        if (platform == 'qq') 'site': '月读空间',
        if (imageUrl.isNotEmpty) 'pics': imageUrl,
      } else if (platform == 'weibo') ...{
        'title': words.join(' '),
        if (imageUrl.isNotEmpty) 'pic': imageUrl,
      } else
        'text': words.join(platform == 'telegram' ? '\n' : ' '),
    });
  }

  Uri get qqApp {
    if (url.isEmpty) throw const FormatException('分享链接无效');
    String b64(String value) => base64Encode(utf8.encode(value));
    final cover = imageUrl.isNotEmpty
        ? imageUrl
        : '${Uri.parse(url).origin}/assets/icons/icon-512.png';
    return Uri(
      scheme: 'mqqapi',
      host: 'share',
      path: '/to_fri',
      queryParameters: {
        'src_type': 'web',
        'version': '1',
        'file_type': 'news',
        'share_id': '1904951941',
        'req_type': '1',
        'shareType': '0',
        'cflag': '0',
        'url': b64(qqUrl),
        'title': b64(_oneLine(title, 128)),
        'description': b64(_oneLine(text.isEmpty ? title : text, 50)),
        'image_url': b64(cover),
        'previewimageUrl': b64(cover),
        'thirdAppDisplayName': b64('月读空间'),
        'app_name': b64('月读空间'),
      },
    );
  }
}

Future<void> showPublicShare(
  BuildContext context,
  RoomController room,
  PublicShare data, {
  Widget? preview,
  Future<void> Function()? save,
}) {
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 660),
    builder: (context) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: SiteText(
                  '分享',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close),
                tooltip: siteTranslate(context, '关闭'),
              ),
            ],
          ),
          if (preview != null || data.imageUrl.isNotEmpty)
            Container(
              height: MediaQuery.sizeOf(context).width <= 480 ? 120 : 160,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                color: SitePalette.of(context).soft,
              ),
              clipBehavior: Clip.antiAlias,
              margin: const EdgeInsets.symmetric(vertical: 15),
              child:
                  preview ??
                  nativeSiteImage(
                    room.settings.siteUrl,
                    data.imageUrl,
                    fit: BoxFit.contain,
                    fallback: const Icon(Icons.photo_outlined),
                  ),
            ),
          Text(
            data.title,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
          if (data.text.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                data.text,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: SitePalette.of(context).muted),
              ),
            ),
          const SizedBox(height: 18),
          PublicShareActions(controller: room, data: data, save: save),
        ],
      ),
    ),
  );
}

class PublicShareActions extends StatefulWidget {
  const PublicShareActions({
    super.key,
    required this.controller,
    required this.data,
    this.save,
  });
  final RoomController controller;
  final PublicShare data;
  final Future<void> Function()? save;
  @override
  State<PublicShareActions> createState() => _ShareButtons();
}

class _ShareButtons extends State<PublicShareActions> {
  late final owner = EditionSession(widget.controller);
  bool busy = false;
  String message = '';
  Future<void> _record(String platform) async {
    if (!owner.current || owner.accountId == null || owner.expired) return;
    try {
      await owner.request('POST', '/api/growth/actions/share', {
        'platform': platform,
      });
    } catch (_) {
      /* The user action succeeded independently. */
    }
  }

  Future<void> _perform(String platform) async {
    if (!owner.current || busy || widget.data.url.isEmpty) return;
    final data = widget.data;
    setState(() {
      busy = true;
      message = '';
    });
    try {
      if (platform == 'save') {
        await widget.save?.call();
        return;
      }
      if (platform == 'copy' || platform == 'text') {
        await Clipboard.setData(
          ClipboardData(text: platform == 'copy' ? data.url : data.copyText),
        );
        message = platform == 'copy' ? '链接已复制' : '标题和链接已复制，请粘贴到 QQ 聊天后发送。';
        unawaited(_record('copy'));
      } else if (platform == 'native' ||
          platform == 'qq' && defaultTargetPlatform == TargetPlatform.iOS) {
        final box = context.findRenderObject() as RenderBox?;
        final result = await SharePlus.instance.share(
          ShareParams(
            title: data.title,
            text: platform == 'qq'
                ? [
                    data.title,
                    if (data.text.isNotEmpty) data.text,
                    data.qqUrl,
                  ].join('\n')
                : data.systemText,
            sharePositionOrigin: box == null
                ? null
                : box.localToGlobal(Offset.zero) & box.size,
          ),
        );
        if (result.status == ShareResultStatus.success) {
          message = '请在所选应用中确认接收方并发送。';
          unawaited(_record(platform));
        } else if (result.status == ShareResultStatus.unavailable) {
          message = '当前设备不支持系统分享，请复制链接。';
        }
      } else {
        final androidQQ =
            platform == 'qq' &&
            (defaultTargetPlatform == TargetPlatform.android ||
                defaultTargetPlatform.name == 'ohos');
        var opened = false;
        if (androidQQ) {
          try {
            opened = await launchUrl(
              data.qqApp,
              mode: LaunchMode.externalApplication,
            );
          } catch (_) {}
        }
        if (!opened && mounted && owner.current) {
          opened = await launchUrl(
            data.composer(platform),
            mode: LaunchMode.externalApplication,
          );
        }
        message = opened ? '请在打开的分享页中选择接收方并发送。' : '无法打开分享页面，请复制链接。';
      }
    } catch (_) {
      message = platform == 'copy' || platform == 'text'
          ? '复制未成功，请选中下方链接手动复制。'
          : '分享失败，请重试';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = SitePalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (ctx, b) {
            final large = MediaQuery.textScalerOf(ctx).scale(14) > 18;
            final cols = b.maxWidth > 468 && !large
                ? 4
                : b.maxWidth < 240 || large
                ? 1
                : 2;
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final row in [
                  ('native', '系统分享'),
                  ('qq', 'QQ'),
                  ('qzone', 'QQ 空间'),
                  ('weibo', '微博'),
                  ('x', 'X'),
                  ('telegram', 'Telegram'),
                  ('copy', '复制链接'),
                  ('text', '复制分享内容'),
                  if (widget.save != null) ('save', '保存图片'),
                ])
                  SizedBox(
                    width: (b.maxWidth - (cols - 1) * 8) / cols,
                    child: FilledButton(
                      key: Key('share-${row.$1}'),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 10,
                        ),
                        backgroundColor: row.$1 == 'native'
                            ? p.primary
                            : p.soft,
                        foregroundColor: row.$1 == 'native'
                            ? p.onPrimary
                            : p.ink,
                      ),
                      onPressed:
                          busy || !owner.current || widget.data.url.isEmpty
                          ? null
                          : () => _perform(row.$1),
                      child: SiteText(
                        row.$2,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        if (message.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Semantics(
              liveRegion: true,
              child: SiteText(
                message,
                style: TextStyle(color: p.accent, fontSize: 14),
              ),
            ),
          ),
        const SizedBox(height: 12),
        SiteText('分享链接', style: TextStyle(fontSize: 13, color: p.muted)),
        const SizedBox(height: 5),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: p.line),
          ),
          child: SelectableText(
            widget.data.url,
            style: TextStyle(color: p.ink, fontSize: 14),
          ),
        ),
        const SizedBox(height: 8),
        SiteText(switch (defaultTargetPlatform) {
          TargetPlatform.iOS => 'iPhone、iPad 会打开系统分享面板，请选择 QQ，再选择好友发送文章卡片。',
          TargetPlatform.android => '点击 QQ 打开好友选择页，选好友后点发送，即可分享文章卡片。',
          _ => '用手机 QQ 扫描分享页的二维码，再选择好友发送。',
        }, style: TextStyle(color: p.muted, fontSize: 12)),
      ],
    );
  }
}
