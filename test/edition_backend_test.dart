import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:tsukuyomi_space_app/core/models.dart';
import 'package:tsukuyomi_space_app/core/site_client.dart';
import 'package:tsukuyomi_space_app/features/room/room_controller.dart';
import 'package:tsukuyomi_space_app/features/room/room_share_card.dart';
import 'package:tsukuyomi_space_app/features/site/edition_actions.dart';
import 'package:tsukuyomi_space_app/features/site/gallery_discussion.dart';
import 'package:tsukuyomi_space_app/features/site/site_widgets.dart';

import 'support/fakes.dart';
import 'support/site_fixture.dart';

const base = siteFixtureOrigin;
final jpg = image.encodeJpg(
  image.fill(
    image.Image(width: 1200, height: 630),
    color: image.ColorRgb8(71, 120, 170),
  ),
);

Future<RoomController> _writer() async {
  final parsed = Uri.parse(base);
  if (parsed.scheme != 'http' ||
      parsed.host != '127.0.0.1' ||
      parsed.path.isNotEmpty) {
    throw StateError('Run only on the local site_room_fixture.');
  }
  final c = RoomController(
    site: SiteClient(),
    voice: SilentVoice(),
    chat: FakeChat(),
    storage: MemoryStorage()
      ..value = const RoomSettings(demo: false, siteUrl: base),
  );
  addTearDown(c.dispose);
  await c.initialize();
  await c.login('nickname-own-mobile', 'mem0-test-password');
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final original = HttpOverrides.current;
  setUp(() => HttpOverrides.global = null);
  tearDown(() => HttpOverrides.global = original);
  group('Website edition with isolated SQLite, local fake providers and real routing', () {
    test('room upload and public excerpt use the sanitized scene and become unavailable on revoke', () async {
      final c = await _writer();
      final turn = ChatTurn(
        id: newTurnId(),
        user: '今夜月色如何？',
        assistant: '月亮正升起。',
        createdAt: DateTime.now(),
        memoryEnabled: false,
      );
      await c.site.saveTurn(base, turn);
      await c.sync();
      final current = c.turns.firstWhere((t) => t.id == turn.id);
      final draft = RoomCardDraft(
        turn: current,
        title: '月下片刻',
        location: RoomShareLocation.city,
        scene: const {
          'city': '香港',
          'address': '仅限本机',
          'weather': 'clear',
          'temperature': 17,
          'provider': 'private',
        },
      );
      final publisher = RoomSharePublisher(c);
      final link = await publisher.publish(draft, jpg);
      final path = '/api/room/shares/${link.key}';
      final guest = SiteClient();
      addTearDown(guest.dispose);
      try {
        final shared = mapOf((await guest.request(base, 'GET', path))['data']);
        expect(shared['userMessage'], turn.user);
        expect(shared['assistantMessage'], turn.assistant);
        expect(shared['path'], Uri.parse(link.url).path);
        expect(shared['ogImageUrl'], Uri.parse(link.imageUrl).path);
        expect(shared.containsKey('userId'), false);
        final scene = mapOf(shared['scene']);
        expect(scene['city'], '香港');
        // Website normalizes omitted address to the empty string.
        expect(scene['address'], '');
        expect(jsonEncode(shared), isNot(contains('仅限本机')));
        expect(scene.containsKey('provider'), false);
      } finally {
        await publisher.revoke(link);
      }
      await expectLater(
        guest.request(base, 'GET', path),
        throwsA(isA<ApiFailure>().having((e) => e.status, 'status', 404)),
      );
    });

    test('gallery comments, reactions and all three authenticated library tabs use live contracts', () async {
      final c = await _writer(), actions = EditionActions(c, (_) {});
      addTearDown(actions.dispose);
      final session = actions.session;
      final doc = await session.request('POST', '/api/assets', {
        'fileName': 'sky.jpg',
        'mimeType': 'image/jpeg',
        'collection': 'gallery',
        'alt': '月下',
        'dataUrl': 'data:image/jpeg;base64,${base64Encode(jpg)}',
        'artwork': {'title': '月下', 'description': '一幅练习', 'category': 'auto'},
      });
      final id = textOf(mapOf(doc['data']), 'id');
      expect(id, isNotEmpty);
      final path = '/api/assets/gallery/${Uri.encodeComponent(id)}';
      try {
        final post = PhotoDraft()..text = '这片天空真美。';
        addTearDown(post.dispose);
        await post.send(session, '$path/comments');
        expect(post.error, isEmpty);
        expect(mapOf(post.published?['item'])['id'], isNotNull);
        expect(
          mapOf(await session.get('$path/comments'))['items'],
          isA<List>(),
        );
        await session.request('POST', '$path/like');
        await session.request('POST', '$path/bookmark');
        final reaction = actions.entry((image: true, id: id), {});
        await reaction.loading?.future;
        expect(reaction.ready, isTrue);
        expect(reaction.liked, isTrue);
        expect(reaction.saved, isTrue);
        for (final tab in ['saved', 'liked', 'works']) {
          final library = mapOf(
            await session.get('/api/user/library?tab=$tab&page=1'),
          );
          expect(library['totals'], isA<Map>());
          expect(library['items'], isA<List>());
          expect(jsonEncode(library['items']), contains(id), reason: tab);
        }
        await session.request('DELETE', '$path/bookmark');
        await session.request('DELETE', '$path/like');
      } finally {
        await session.request(
          'DELETE',
          '/api/assets/${Uri.encodeComponent(id)}',
        );
      }
    });
  }, skip: !const bool.fromEnvironment('RUN_WEBSITE_INTEGRATION'));
}
