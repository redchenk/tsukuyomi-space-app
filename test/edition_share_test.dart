import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:tsukuyomi_space_app/core/models.dart';
import 'package:tsukuyomi_space_app/features/room/room_controller.dart';
import 'package:tsukuyomi_space_app/features/room/room_share_card.dart';
import 'package:tsukuyomi_space_app/features/room/room_share_dialog.dart';
import 'package:tsukuyomi_space_app/features/site/site_social_share.dart';

import 'site_archive_pages_test.dart'
    show ArchiveSite, ArchiveRequest, archiveController;
import 'support/fakes.dart';
import 'support/site_capture_fonts.dart';

final turn = ChatTurn(
  id: 'moon-27',
  user: '今晚一起看月亮吗？',
  assistant: '当然，我会把这一刻记下来。新年的第一缕月光，刚好落在我们窗边。',
  createdAt: DateTime(2026, 12, 31),
);
const world = {
  'city': ' 香港 ',
  'address': ' 海边街\n50号 ',
  'weather': 'clear',
  'timePhase': 'night',
  'season': 'winter',
  'temperature': '16',
  'windSpeed': 'bad',
  'longitude': 20,
  'latitude': 3,
  'provider': 'private',
  'apiKey': 'private',
};
const link = {
  'shareKey': 'shared_27',
  'path': '/room/shared/shared_27',
  'ogImageUrl': '/api/assets/card',
};
final draft = RoomCardDraft(
  turn: turn,
  title: '香港 · 与八千代的一次对话',
  scene: world,
  location: RoomShareLocation.city,
);
final image = img.encodeJpg(img.Image(width: 8, height: 8));

Future<(ArchiveSite, RoomController)> init({
  ArchiveRequest? onRequest,
  bool widget = false,
}) async {
  final site = ArchiveSite((method, path, body) async {
    if (path == '/api/assets' && method == 'POST') {
      return {
        'data': {'id': 'owned-card'},
      };
    }
    if (onRequest != null && path.startsWith('/api/room/shares')) {
      return onRequest(method, path, body);
    }
    if (method == 'POST' && path == '/api/room/shares') return {'data': link};
    return {'data': <String, dynamic>{}};
  })..data[turn.id] = turn;
  final c = await archiveController(
    site,
    storage: MemoryStorage()..value = const RoomSettings(demo: false),
    account: 'alice',
  );
  c.workspace.world = Map.of(world);
  if (!widget) addTearDown(c.dispose);
  return (site, c);
}

Future<void> mount(
  WidgetTester t,
  RoomController c, {
  Future<Uint8List> Function(RoomCardDraft, String Function(String))? render,
}) async {
  t.view.physicalSize = const Size(360, 780);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: RoomShareDialog(
          controller: c,
          turn: turn,
          render: render ?? (draft, translate) async => image,
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  test('room preview freezes an allowlist while masking unavailable and precise positions', () {
    final private = publicRoomScene(world, RoomShareLocation.hidden);
    expect(private, {
      'weather': 'clear',
      'timePhase': 'night',
      'season': 'winter',
      'temperature': 16,
    });
    expect(draft.scene, {...private, 'city': '香港'});
    expect(publicRoomScene(world, RoomShareLocation.address), {
      ...private,
      'city': '香港',
      'address': '海边街 50号',
    });
    expect(() => draft.scene['city'] = 'changed', throwsUnsupportedError);
    expect(
      publicRoomScene({
        ...world,
        'city': '等待定位授权',
        'address': '未知',
      }, RoomShareLocation.address),
      private,
    );
    expect(
      publicRoomScene({
        ...world,
        'city': '香港',
        'address': '香港',
      }, RoomShareLocation.address),
      draft.scene,
    );
    expect(jsonEncode(draft.publication('card')), isNot(contains('private')));
  });

  test(
    'share payloads preserve public URLs, QQ uses the stable article path',
    () {
      const url = 'https://yachiyo.hk/articles/79/moon?ref=5#part-2';
      final data = PublicShare(
        title: '星空\n 香港',
        url: url,
        text: '一起看月亮吧',
        imageUrl: 'https://assets.example.org/a.jpg',
      );
      expect(data.title, '星空 香港');
      expect(data.qqUrl, 'https://yachiyo.hk/articles/79');
      expect(
        utf8.decode(base64Decode(data.qqApp.queryParameters['url']!)),
        data.qqUrl,
      );
      expect(data.qqApp.scheme, 'mqqapi');
      for (final key in ['qq', 'qzone', 'x', 'weibo', 'telegram']) {
        expect(data.composer(key).queryParameters['url'], url);
        expect(data.composer(key).scheme, 'https');
      }
      expect(
        data.composer('telegram').queryParameters['text'],
        '星空 香港\n一起看月亮吧',
      );
      expect(
        PublicShare(
          title: '画',
          url: 'https://yachiyo.hk/pixel?art=1#pixel-art-1',
        ).qqUrl,
        contains('#pixel-art-1'),
      );
      expect(PublicShare(title: '', url: 'file:///private').url, isEmpty);
      expect(PublicShare(title: '', url: 'https://a:b@host').url, isEmpty);
      for (final path in [
        'https://other.invalid/room/shared/shared_27',
        '/room/shared/other',
        '/room/shared/shared_27?q=1',
        'file:///etc',
      ]) {
        expect(
          () =>
              RoomShareLink.read({...link, 'path': path}, 'https://yachiyo.hk'),
          throwsA(isA<ApiFailure>()),
        );
      }
    },
  );

  test(
    'owner can upload the exact preview once and revoke using the returned key',
    () async {
      final (site, c) = await init();
      final snapshots = <String>[];
      final publisher = RoomSharePublisher(c);
      final result = await publisher.publish(
        draft,
        image,
        phase: snapshots.add,
      );
      expect(result.key, 'shared_27');
      expect(result.imageUrl, endsWith('/api/assets/card'));
      expect(snapshots, hasLength(3));
      final upload = site.bodies[site.calls.indexOf('POST /api/assets')]!;
      expect(
        upload['dataUrl'],
        'data:image/jpeg;base64,${base64Encode(image)}',
      );
      expect(upload['collection'], 'share-card');
      expect(
        site.bodies[site.calls.indexOf('POST /api/room/shares')],
        draft.publication('owned-card'),
      );
      await publisher.revoke(result);
      expect(site.calls.last, 'DELETE /api/room/shares/shared_27');
    },
  );

  for (final status in [400, 408, 503, null]) {
    test(
      'only a definitive rejection rolls back the new image ($status)',
      () async {
        final (site, c) = await init(
          onRequest: (method, path, body) async =>
              throw ApiFailure('failure', status: status),
        );
        await expectLater(
          RoomSharePublisher(c).publish(draft, image),
          throwsA(isA<ApiFailure>()),
        );
        expect(site.calls, contains('POST /api/room/shares'));
        expect(
          site.calls.contains('DELETE /api/assets/owned-card'),
          status == 400,
        );
      },
    );
  }

  test(
    'edited turn and switched account block publishing or revoking',
    () async {
      final (site, c) = await init();
      final publisher = RoomSharePublisher(c);
      site.data[turn.id] = ChatTurn(
        id: turn.id,
        user: turn.user,
        assistant: '新版内容',
        createdAt: turn.createdAt,
      );
      await expectLater(
        publisher.publish(draft, image),
        throwsA(isA<ApiFailure>()),
      );
      expect(site.calls, isNot(contains('POST /api/assets')));
      final saved = RoomShareLink.read(link, c.settings.siteUrl);
      await c.logout();
      await expectLater(publisher.revoke(saved), throwsA(isA<ApiFailure>()));
      expect(site.calls, isNot(contains('DELETE /api/room/shares/shared_27')));
    },
  );

  testWidgets(
    'location selection, automatic title, private edits and revoke use one frozen preview',
    (t) async {
      final (site, c) = await init(widget: true);
      await mount(t, c);
      String title() =>
          t.widget<TextField>(find.byType(TextField)).controller!.text;
      Future<void> choose(String old, String next) async {
        await t.tap(find.text(old).first);
        await t.pumpAndSettle();
        await t.tap(find.text(next).last);
        await t.pumpAndSettle();
      }

      expect(title(), '香港 · 与八千代的一次对话');
      expect(find.text('将显示 香港'), findsOneWidget);
      expect(site.calls, isNot(contains('POST /api/assets')));
      c.workspace.world['address'] = '后台刷新后的地址';
      await choose('只显示城市', '显示详细地点');
      expect(find.text('将显示 海边街 50号'), findsOneWidget);
      await choose('显示详细地点', '隐藏地点');
      expect(title(), '与八千代的一次对话');
      await t.enterText(find.byType(TextField), '月影');
      await t.pump(const Duration(milliseconds: 350));
      await t.pumpAndSettle();
      await choose('隐藏地点', '只显示城市');
      expect(title(), '月影');
      await t.ensureVisible(find.text('创建公开链接'));
      await t.tap(find.text('创建公开链接'));
      await t.pumpAndSettle();
      expect(site.bodies[site.calls.indexOf('POST /api/room/shares')], {
        ...draft.publication('owned-card'),
        'title': '月影',
      });
      expect(find.byType(PublicShareActions), findsOneWidget);
      expect(
        await c.storage.draft('${c.scope}.share.${turn.id}'),
        isNot(contains('海边街')),
      );
      await t.ensureVisible(find.text('撤销公开链接'));
      await t.tap(find.text('撤销公开链接'));
      await t.pumpAndSettle();
      expect(site.calls, contains('DELETE /api/room/shares/shared_27'));
      expect(await c.storage.draft('${c.scope}.share.${turn.id}'), '');
      expect(find.text('创建公开链接'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      c.dispose();
    },
  );

  testWidgets('restoring a link shares only the historical public snapshot', (
    t,
  ) async {
    final (_, c) = await init(
      widget: true,
      onRequest: (method, path, body) async => {
        'data': {
          ...link,
          'userMessage': '上周的公开问题',
          'assistantMessage': '上周的公开回答',
          'title': '上周',
          'scene': {'city': '海口'},
        },
      },
    );
    await c.storage.saveDraft(
      '${c.scope}.share.${turn.id}',
      jsonEncode({'shareKey': 'shared_27', 'link': '/room/shared/shared_27'}),
    );
    await mount(t, c);
    final data = t
        .widget<PublicShareActions>(find.byType(PublicShareActions))
        .data;
    expect(data.text, '上周的公开回答');
    expect(data.title, '上周');
    expect(find.text('只显示城市'), findsNothing);
    await c.logout();
    await t.pumpAndSettle();
    expect(find.byType(PublicShareActions), findsNothing);
    await t.pumpWidget(const SizedBox());
    c.dispose();
  });

  testWidgets(
    'late images cannot overwrite the new title or re-expose a hidden city',
    (t) async {
      final (_, c) = await init(widget: true);
      final stale = Completer<Uint8List>();
      var calls = 0;
      await mount(
        t,
        c,
        render: (data, tr) async => ++calls == 2 ? stale.future : image,
      );
      await t.enterText(find.byType(TextField), '中途标题');
      await t.pump(const Duration(milliseconds: 300));
      expect(calls, 2);
      await t.enterText(find.byType(TextField), '最后标题');
      await t.pump(const Duration(milliseconds: 300));
      await t.pumpAndSettle();
      stale.complete(img.encodeJpg(img.Image(width: 7, height: 5)));
      await t.pumpAndSettle();
      final shown =
          t.widget<Image>(find.byType(Image).first).image as MemoryImage;
      expect(shown.bytes, same(image));
      await t.pumpWidget(const SizedBox());
      c.dispose();
    },
  );

  testWidgets(
    'render a real 1200 x 630 JPEG with the bundled portrait and fonts',
    (t) async {
      await t.runAsync(() async {
        await loadSiteCaptureFonts();
        final bytes = await renderRoomShareCard(draft, (s) => s);
        final decoded = img.decodeJpg(bytes)!;
        expect((decoded.width, decoded.height), (1200, 630));
        const dir = String.fromEnvironment(
          'CAPTURE_DIR',
          defaultValue: 'artifacts/room-parity',
        );
        final file = File('$dir/room-share.jpg');
        await file.parent.create(recursive: true);
        await file.writeAsBytes(bytes);
      });
    },
    skip: !const bool.fromEnvironment('CAPTURE_UI'),
  );
}
