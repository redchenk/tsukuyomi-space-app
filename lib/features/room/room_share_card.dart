import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as image;

import '../../core/models.dart';
import '../site/edition_session.dart';
import '../site/site_widgets.dart' show mapOf, textOf;
import 'room_controller.dart';

enum RoomShareLocation { hidden, city, address }

const roomShareWeather = {
  'clear': '晴朗',
  'cloudy': '多云',
  'rain': '雨',
  'storm': '雷雨',
  'snow': '雪',
  'fog': '雾',
};

String _clean(String value, int limit) {
  final result = value.replaceAll(RegExp(r'[\x00-\x1f\x7f\s]+'), ' ').trim();
  if (result.length <= limit) return result;
  final last = result.codeUnitAt(limit - 1);
  return result.substring(
    0,
    last >= 0xd800 && last <= 0xdbff ? limit - 1 : limit,
  );
}

String _place(Object? raw, int limit) {
  final value = _clean(raw is String ? raw : '', limit);
  return const {'未知', '月读空间', '等待定位授权'}.contains(value) ? '' : value;
}

/// Mirrors services/room/shareScene.mjs. Rebuild from a whitelist even when
/// selecting "address" so coordinates, cache keys and provider fields never
/// reach /api/room/shares. Call once when opening, then filter that snapshot.
Map<String, dynamic> publicRoomScene(
  Map raw,
  RoomShareLocation scope, {
  DateTime? clock,
}) {
  final now = clock ?? DateTime.now();
  final weather = raw['weather'],
      season = raw['season'],
      phase = raw['timePhase'];
  final city = _place(raw['city'], 60), address = _place(raw['address'], 160);
  final music = _clean(
    raw['musicTitle'] is String ? raw['musicTitle'] : '',
    100,
  );
  num? number(String key) {
    final value = raw[key];
    final n = value is num
        ? value
        : value is String
        ? num.tryParse(value.trim())
        : null;
    return n != null && n.isFinite ? n : null;
  }

  return Map.unmodifiable({
    'weather': roomShareWeather.containsKey(weather) ? weather : 'clear',
    'season': const {'spring', 'summer', 'autumn', 'winter'}.contains(season)
        ? season
        : switch (now.month) {
            >= 3 && <= 5 => 'spring',
            >= 6 && <= 8 => 'summer',
            >= 9 && <= 11 => 'autumn',
            _ => 'winter',
          },
    'timePhase': const {'day', 'dawn', 'dusk', 'night'}.contains(phase)
        ? phase
        : switch (now.hour) {
            >= 5 && < 8 => 'dawn',
            >= 8 && < 17 => 'day',
            >= 17 && < 20 => 'dusk',
            _ => 'night',
          },
    if (number('temperature') case final num n) 'temperature': n,
    if (number('windSpeed') case final num n) 'windSpeed': n,
    if (music.isNotEmpty) 'musicTitle': music,
    if (scope != RoomShareLocation.hidden && city.isNotEmpty) 'city': city,
    if (scope == RoomShareLocation.address &&
        address.isNotEmpty &&
        address != city)
      'address': address,
  });
}

class RoomCardDraft {
  RoomCardDraft({
    required this.turn,
    required String title,
    required Map scene,
    required RoomShareLocation location,
  }) : title = _clean(title, 80),
       scene = publicRoomScene(scene, location);
  final ChatTurn turn;
  final String title;
  final Map<String, dynamic> scene;
  String get filename =>
      'tsukuyomi-room-${turn.id.replaceAll(RegExp('[^a-zA-Z0-9_-]'), '_')}.jpg';
  String get place => textOf(scene, 'address', textOf(scene, 'city'));
  Map<String, dynamic> publication(String assetId) => {
    'turnId': turn.id,
    'title': title,
    'ogImageAssetId': assetId,
    'scene': scene,
  };
}

Uint8List _jpeg(Uint8List rgba) {
  final input = image.Image.fromBytes(
    width: 1200,
    height: 630,
    bytes: rgba.buffer,
    bytesOffset: rgba.offsetInBytes,
    numChannels: 4,
    order: image.ChannelOrder.rgba,
  );
  return image.encodeJpg(input, quality: 90);
}

/// Use the website's 1200x630 layout and one immutable JPEG for the preview,
/// local download and upload. No dependence on window dimensions or text zoom.
Future<Uint8List> renderRoomShareCard(
  RoomCardDraft draft,
  String Function(String) translate,
) async {
  final you = translate('你'), host = translate('八千代');
  final title = draft.title.isEmpty ? translate('与八千代的一次对话') : draft.title;
  final conditions = [
    if (draft.place.isNotEmpty) draft.place,
    if (draft.scene['temperature'] != null) '${draft.scene['temperature']}°C',
    translate(roomShareWeather[draft.scene['weather']] ?? '晴朗'),
  ].join(' · ');
  const surface = Rect.fromLTWH(0, 0, 1200, 630);
  final recorder = ui.PictureRecorder(), paint = Paint();
  final canvas = Canvas(recorder);
  canvas.drawRect(surface, paint..color = const Color(0xff10182c));
  ui.Image? photo;
  try {
    final bytes = await rootBundle.load('assets/images/yachiyo-hub-stand.png');
    final codec = await ui.instantiateImageCodec(
      bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
    );
    try {
      photo = (await codec.getNextFrame()).image;
      final ratio = math.max(1200 / photo.width, 630 / photo.height);
      canvas.drawImageRect(
        photo,
        Rect.fromLTWH(0, 0, photo.width.toDouble(), photo.height.toDouble()),
        Rect.fromCenter(
          center: surface.center,
          width: photo.width * ratio,
          height: photo.height * ratio,
        ),
        Paint()..filterQuality = FilterQuality.medium,
      );
    } finally {
      codec.dispose();
    }
  } catch (_) {
    /* Keep the text card available on a failed background decode. */
  }
  canvas.drawRect(
    surface,
    Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        const Offset(1200, 0),
        const [Color(0xf0060c1a), Color(0xb8081022), Color(0x29081022)],
        const [0, .68, 1],
      ),
  );

  int line(
    String text,
    double y,
    double size,
    Color color, {
    double width = 750,
    int lines = 1,
    double height = 48,
    bool right = false,
    FontWeight weight = FontWeight.w700,
  }) {
    final source = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (source.isEmpty) return 1;
    final tp = TextPainter(
      text: TextSpan(
        text: source,
        style: TextStyle(
          color: color,
          fontFamily: 'Outfit',
          fontFamilyFallback: const [
            'TsukiSC1',
            'TsukiSC2',
            'TsukiSC3',
            'PingFang SC',
            'Microsoft YaHei',
            'sans-serif',
          ],
          fontWeight: weight,
          fontSize: size,
          height: height / size,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: lines,
      ellipsis: '…',
    )..layout(maxWidth: width);
    try {
      tp.paint(
        canvas,
        Offset(
          right ? 1128 - tp.width : 72,
          y - tp.computeDistanceToActualBaseline(TextBaseline.alphabetic),
        ),
      );
      return math.max(1, tp.computeLineMetrics().length);
    } finally {
      tp.dispose();
    }
  }

  line(
    'TSUKUYOMI SPACE · ROOM MEMORY',
    58,
    18,
    const Color(0xffaef2ff),
    weight: FontWeight.w900,
  );
  line(title, 112, 43, Colors.white, width: 760, weight: FontWeight.w900);
  line(you, 172, 22, const Color(0xff9ee2cf), weight: FontWeight.w800);
  final rows = line(
    draft.turn.user,
    222,
    34,
    const Color(0xfff7fbff),
    lines: 2,
  );
  final y = 248.0 + rows * 48;
  line(host, y, 22, const Color(0xffffb7d4), weight: FontWeight.w800);
  line(draft.turn.assistant, y + 50, 34, const Color(0xfff7fbff), lines: 3);
  line(conditions, 582, 20, const Color(0xc7ebf7ff), width: 820);
  line('yachiyo.hk', 582, 20, const Color(0xadebf7ff), width: 220, right: true);
  final picture = recorder.endRecording();
  try {
    final frame = await picture.toImage(1200, 630);
    try {
      final data = (await frame.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      return await compute(
        _jpeg,
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
    } finally {
      frame.dispose();
    }
  } finally {
    picture.dispose();
    photo?.dispose();
  }
}

class RoomShareLink {
  const RoomShareLink(this.key, this.url, this.imageUrl);
  final String key, url, imageUrl;
  factory RoomShareLink.read(Map raw, String site) {
    final key = textOf(raw, 'shareKey');
    final origin = endpointUri(site);
    final path = textOf(raw, 'path', textOf(raw, 'link'));
    final target = origin.resolve(path);
    if (!RegExp(r'^[A-Za-z0-9_-]{1,80}$').hasMatch(key) ||
        !target.hasAuthority ||
        target.scheme != origin.scheme ||
        target.origin != origin.origin ||
        target.userInfo.isNotEmpty ||
        target.path != '/room/shared/$key' ||
        target.hasQuery ||
        target.hasFragment) {
      throw const ApiFailure('分享链接无效');
    }
    final cover = textOf(raw, 'ogImageUrl');
    final uri = cover.isEmpty ? null : origin.resolve(cover);
    return RoomShareLink(
      key,
      target.toString(),
      uri != null &&
              uri.userInfo.isEmpty &&
              ['https', 'http'].contains(uri.scheme)
          ? uri.toString()
          : '',
    );
  }
}

class RoomSharePublisher {
  RoomSharePublisher(this.controller) : owner = EditionSession(controller);
  final EditionSession owner;
  final RoomController controller;
  bool get current => owner.current;
  void _check(RoomCardDraft draft) {
    if (!current || !controller.workspace.online) {
      throw const ApiFailure('请登录并联网后创建分享链接');
    }
    final actual = controller.turns
        .where((turn) => turn.id == draft.turn.id)
        .firstOrNull;
    if (actual == null ||
        actual.user != draft.turn.user ||
        actual.assistant != draft.turn.assistant) {
      throw const ApiFailure('对话已更新，请重新打开分享');
    }
    if (actual.pending) throw const ApiFailure('请先完成对话同步');
  }

  Future<RoomShareLink> publish(
    RoomCardDraft draft,
    Uint8List jpeg, {
    ValueChanged<String>? phase,
  }) async {
    if (draft.title.isEmpty) throw const ApiFailure('请填写分享标题');
    if (!current || !controller.workspace.online) {
      throw const ApiFailure('请登录并联网后创建分享链接');
    }
    phase?.call('正在同步');
    await controller.sync();
    _check(draft);
    phase?.call('正在上传分享卡');
    final file = mapOf(
      (await owner.request('POST', '/api/assets', {
        'dataUrl': 'data:image/jpeg;base64,${base64Encode(jpeg)}',
        'fileName': draft.filename,
        'mimeType': 'image/jpeg',
        'alt': draft.title,
        'storage': 'auto',
        'collection': 'share-card',
      }))['data'],
    );
    final id = textOf(file, 'id');
    if (id.isEmpty) throw const ApiFailure('分享卡上传失败');
    var sent = false;
    try {
      _check(draft);
      phase?.call('图片已保存，正在创建分享链接…');
      sent = true;
      final response = await owner.request(
        'POST',
        '/api/room/shares',
        draft.publication(id),
      );
      return RoomShareLink.read(mapOf(response['data']), owner.site);
    } catch (e) {
      // A network failure might mask a successful publish. Never delete the
      // cover for an ambiguous response, or with a changed account.
      final status = e is ApiFailure ? e.status : null;
      final rejected =
          status != null && status >= 400 && status < 500 && status != 408;
      if (current && (!sent || rejected)) {
        try {
          await owner.request(
            'DELETE',
            '/api/assets/${Uri.encodeComponent(id)}',
          );
        } catch (_) {}
      }
      rethrow;
    }
  }

  Future<void> revoke(RoomShareLink share) async {
    await owner.request(
      'DELETE',
      '/api/room/shares/${Uri.encodeComponent(share.key)}',
    );
  }
}
