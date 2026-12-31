import 'dart:async';

import 'package:tsukuyomi_space_app/features/site/edition_content.dart';

import 'dart:convert';

import 'package:tsukuyomi_space_app/features/site/access_page.dart';

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsukuyomi_space_app/core/models.dart';
import 'package:tsukuyomi_space_app/core/site_client.dart';
import 'package:tsukuyomi_space_app/features/room/room_controller.dart';
import 'package:tsukuyomi_space_app/main.dart';
import 'package:tsukuyomi_space_app/features/room/room_page.dart';
import 'package:tsukuyomi_space_app/features/site/friend_link_application.dart';
import 'package:tsukuyomi_space_app/features/site/friend_links_page.dart';
import 'package:tsukuyomi_space_app/features/site/native_site_shell.dart';
import 'package:tsukuyomi_space_app/features/site/reality_page.dart';
import 'package:tsukuyomi_space_app/features/site/site_widgets.dart';
import 'package:tsukuyomi_space_app/features/site/user_profile_page.dart';
import 'package:tsukuyomi_space_app/features/site/wiki_page.dart';

import 'support/fakes.dart';

typedef ArchiveRequest = Future<Map<String, dynamic>> Function(
  String method,
  String path,
  Map<String, dynamic>? body,
);

class ArchiveSite extends FakeSite implements SiteDataService {
  ArchiveSite(this.handle);
  final ArchiveRequest handle;
  final calls = <String>[];
  final bodies = <Map<String, dynamic>?>[];
  @override
  Future<Map<String, dynamic>> request(
    String site,
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) {
    calls.add('$method $path');
    bodies.add(body);
    return handle(method, path, body);
  }
}

Future<RoomController> archiveController(
  ArchiveSite site, {
  MemoryStorage? storage,
  String? account,
}) async {
  final c = RoomController(
    storage: storage ?? MemoryStorage(),
    site: site,
    chat: FakeChat(),
    voice: SilentVoice(),
  );
  await c.initialize();
  if (account != null) await c.login(account, 'password');
  return c;
}

Future<void> mountArchive(
  WidgetTester tester,
  Widget child, {
  double width = 390,
}) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(home: child));
  await tester.pumpAndSettle();
}

Map<String, dynamic> publicProfile({String name = 'Bob'}) => {
  'success': true,
  'data': {
    'user': {
      'id': name.toLowerCase(),
      'username': name,
      'bio': '月下创作记录',
      'role': 'user',
      'created_at': '2026-01-01',
    },
    'viewer': {'isSelf': false, 'isFollowing': false},
    'stats': {'articles': 1, 'totalViews': 23, 'followers': 7, 'following': 2},
    'articles': [
      {
        'id': 42,
        'slug': 'moon-story',
        'title': '月光故事',
        'excerpt': '记录一段月下的旅程',
        'category': '故事',
        'view_count': 23,
      },
    ],
  },
};

void main() {
  test('website reading duration uses full prose or supplied minutes only', () {
    expect(editionReadingMinutes({'read_time': '1.1 minutes'}), 2);
    expect(editionReadingMinutes({'read_time': '2 分钟'}), 2);
    expect(editionReadingMinutes({'read_time': '3分'}), 3);
    expect(
      editionReadingMinutes({
        'read_time': '0min',
        'excerpt': '月' * 360,
        'word_count': 420,
      }),
      isNull,
    );
    expect(editionReadingMinutes({'read_time': '3 小时'}), isNull);
    expect(
      editionReadingMinutes({
        'read_time': '4',
      }, text: 'は' * 175 + 'hello ' * 110),
      1,
    );
    expect(editionReadingMinutes({}, text: '月' * 176 + 'hello ' * 110), 2);
  });
  testWidgets(
    'public works filter uncategorized stories, sort, search and reset',
    (tester) async {
      final site = ArchiveSite((method, path, body) async {
        if (path.startsWith('/api/growth/')) {
          return {'success': true, 'data': []};
        }
        final result = publicProfile();
        final data = result['data'] as Map;
        data['stats']['articles'] = 5;
        data['articles'][0]['published_at'] = '2026-12-31';
        data['articles'].add({
          'id': 46,
          'title': '未归档的旅程',
          'view_count': 85,
          'published_at': '2026-12-10',
          'read_time': '3 min',
        });
        return result;
      });
      final c = await archiveController(site, account: 'Alice');
      addTearDown(c.dispose);
      await mountArchive(
        tester,
        UserProfilePage(controller: c, path: '/users/Bob', onGo: (_) {}),
      );
      expect(find.text('本页最新'), findsOneWidget);
      expect(find.text('约 3 分钟'), findsOneWidget);
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap(find.byKey(const Key('profile-popular')));
      expect(find.text('本页最新'), findsNothing);
      expect(
        tester.getTopLeft(find.text('未归档的旅程')).dy,
        lessThan(tester.getTopLeft(find.text('月光故事')).dy),
      );
      await tap(find.text('未分类 1'));
      expect(find.text('月光故事'), findsNothing);
      await tester.enterText(find.byKey(const Key('profile-search')), '没有找到');
      await tester.pumpAndSettle();
      await tap(find.text('清除筛选'));
      expect(find.text('本页最新'), findsOneWidget);
      expect(find.text('月光故事'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  test(
    'complete original Wiki archive includes every entry and local image',
    () {
      final wiki = SiteArchive.wiki;
      expect(SiteArchive.entries.length, 19);
      expect(
        SiteArchive.entries.where((e) => e['kind'] == 'character').length,
        12,
      );
      expect(SiteArchive.entries.where((e) => e['kind'] == 'term').length, 7);
      expect(rowsOf(wiki['music']).length, 16);
      expect(wiki['staff'], hasLength(18));
      expect(wiki['cast'], hasLength(16));
      expect(rowsOf(wiki['references']).length, 9);
      expect(rowsOf(wiki['tocEntries']).length, 8);
      expect(rowsOf(wiki['walk']), hasLength(5));
      for (final id in [
        'overview',
        'story',
        'world',
        'music',
        'release',
        'references',
      ]) {
        expect(wiki['sectionProse'][id], isNotEmpty);
      }
      expect(wiki['sectionProse']['story'], isNot(contains('考察边界')));
      expect(
        wiki['sectionProse']['overview'],
        isNot(contains('Cosmic Princess Kaguya!')),
      );
      expect(
        wiki['englishProse']['overview'],
        contains('Cosmic Princess Kaguya!'),
      );
      expect(SiteArchive.entries.where((e) => e['source'] != null).length, 8);
      for (final entry in SiteArchive.entries) {
        expect(
          entry['sections'] as List,
          isNotEmpty,
          reason: '${entry['slug']}',
        );
        expect(rowsOf(entry['sourceLinks']), isNotEmpty);
        if (entry['source'] != null) {
          final source = mapOf(entry['source']);
          expect(rowsOf(source['sections']).length, 5);
          for (final section in rowsOf(source['sections'])) {
            expect(textOf(section, 'html'), isNotEmpty);
          }
        }
      }
      final paths = RegExp(
        r'/assets/images/wiki/[a-zA-Z0-9_./-]+\.(?:webp|png|jpg|gif)',
      ).allMatches(jsonEncode(wiki)).map((m) => m[0]!).toSet();
      expect(paths.length, greaterThan(80));
      for (final path in paths) {
        expect(
          File(SiteArchive.imageAsset(path)!).existsSync(),
          isTrue,
          reason: path,
        );
      }
      expect(
        SiteArchive.imageAsset('/assets/images/wiki/../secret.png'),
        isNull,
      );
      expect(SiteArchive.imageAsset('https://example.com/photo.png'), isNull);
      expect(rowsOf(SiteArchive.reality['privacyRows']).length, 5);
      expect(rowsOf(SiteArchive.reality['rightsCards']).length, 3);
      expect(SiteArchive.reality['attributions'], hasLength(8));
    },
  );

  test('friend application enforces the actual backend field contracts', () {
    expect(FriendLinkApplication.validate('name', '月'), isNotNull);
    expect(FriendLinkApplication.validate('description', '简介'), isNotNull);
    expect(
      FriendLinkApplication.validate('url', 'javascript:alert(1)'),
      isNotNull,
    );
    expect(
      FriendLinkApplication.validate('url', 'https://user:pass@example.com'),
      isNotNull,
    );
    expect(
      FriendLinkApplication.validate('avatar_url', 'http://example.com/a.png'),
      isNotNull,
    );
    expect(FriendLinkApplication.validate('name', '<script>'), isNotNull);
    expect(FriendLinkApplication.validate('backlink_url', ''), isNull);
    expect(FriendLinkApplication.validate('avatar_url', ''), isNull);
    expect(
      FriendLinkApplication.body({
        'name': '  月下\n 故事  ',
        'url': ' https://example.com/ ',
        'description': ' 一段\n月下的故事 ',
      }),
      {
        'name': '月下 故事',
        'description': '一段 月下的故事',
        'url': 'https://example.com/',
        'avatar_url': '',
        'backlink_url': '',
        'note': '',
      },
    );
  });

  for (final width in [320.0, 1280.0]) {
    testWidgets('Wiki total directory has complete native sections at $width', (
      tester,
    ) async {
      final site = ArchiveSite(
        (_, _, _) async => {'success': true, 'data': {}},
      );
      final c = await archiveController(site);
      addTearDown(c.dispose);
      final destinations = <String>[];
      await mountArchive(
        tester,
        WikiPage(controller: c, onGo: destinations.add),
        width: width,
      );
      expect(find.text('月读百科'), findsWidgets);
      expect(find.text('登场人物'), findsWidgets);
      expect(find.text('完整百科'), findsWidgets);
      expect(find.text('展开完整剧情与结局剧透'), findsNothing);
      expect(site.calls, isEmpty);
      await tester.ensureVisible(find.byKey(const Key('wiki-search')));
      await tester.enterText(
        find.byKey(const Key('wiki-search')),
        'Black onyX',
      );
      await tester.pumpAndSettle();
      final result = find.widgetWithText(ListTile, 'Black onyX').first;
      await tester.ensureVisible(result);
      await tester.tap(result);
      expect(destinations.last, '/wiki/terms/black-onyx');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('Wiki character detail renders full source and image variants', (
    tester,
  ) async {
    final site = ArchiveSite((_, _, _) async => {'success': true, 'data': {}});
    final c = await archiveController(site);
    addTearDown(c.dispose);
    await mountArchive(
      tester,
      WikiPage(controller: c, path: '/wiki/characters/kaguya', onGo: (_) {}),
    );
    expect(find.text('辉夜'), findsWidgets);
    expect(find.byKey(const ValueKey('variant-tsukuyomi')), findsOneWidget);
    expect(find.byKey(const ValueKey('variant-frame')), findsOneWidget);
    expect(find.byKey(const Key('entry-chapter-link')), findsOneWidget);
    expect(find.byType(ExpansionTile), findsWidgets);
    expect(site.calls, isEmpty);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'friend directory reads monitor contracts and links to the actual destination',
    (tester) async {
      final site = ArchiveSite(
        (_, _, _) async => {
          'success': true,
          'data': [
            {
              'name': '月下站点',
              'url': 'https://example.com/',
              'description': '创作与分享的站点',
              'monitor_status': 'online',
              'response_time_ms': 123,
              'has_backlink': true,
              'last_checked_at': '2026-09-30',
            },
          ],
        },
      );
      final c = await archiveController(site);
      addTearDown(c.dispose);
      final destinations = <String>[];
      await mountArchive(
        tester,
        FriendLinksPage(controller: c, onGo: destinations.add),
        width: 320,
      );
      expect(site.calls, ['GET /api/friend-links']);
      expect(find.text('在线 · 123ms'), findsNothing);
      final search = find.byKey(const Key('friend-search'));
      await tester.enterText(search, '月下 EXAMPLE 分享');
      await tester.pumpAndSettle();
      expect(find.text('example.com'), findsOneWidget);
      await tester.enterText(search, '月下 其他');
      await tester.pumpAndSettle();
      expect(find.text('找不到这个站点'), findsOneWidget);
      await tester.enterText(search, '');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('example.com'));
      await tester.tap(find.text('example.com'));
      await tester.pumpAndSettle();
      expect(find.text('在线 · 123ms'), findsOneWidget);
      expect(destinations, isEmpty);
      await tester.ensureVisible(find.text('月下站点'));
      await tester.tap(find.text('月下站点'));
      expect(destinations.last, 'https://example.com/');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'guest preview is inert, login carries visible fields, manual avatar wins a race and submit is explicit',
    (tester) async {
      final pending = Completer<Map<String, dynamic>>();
      final site = ArchiveSite((method, path, body) async {
        if (path.endsWith('/discover-avatar')) return pending.future;
        if (method == 'POST') return {'success': true, 'message': '等待审核'};
        return {'success': true, 'data': []};
      });
      final c = await archiveController(site);
      addTearDown(c.dispose);
      final moves = <String>[];
      await mountArchive(
        tester,
        FriendLinksPage(
          controller: c,
          path: '/friend-links/apply',
          onGo: moves.add,
        ),
        width: 1030,
      );
      Future<void> fill(String key, String value) async {
        final field = find.byKey(Key('friend-$key'));
        await tester.ensureVisible(field);
        await tester.enterText(field, value);
        await tester.pumpAndSettle();
      }

      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      final submit = find.byKey(const Key('friend-submit'));
      await fill('name', '星野来信');
      await fill('url', 'https://preview.invalid/');
      await fill('description', '一起望向月亮和湖面');
      await tap(find.text('preview.invalid'));
      expect(moves, isEmpty);
      expect(site.calls, isEmpty);
      expect(find.byKey(const Key('friend-note')), findsNothing);
      await tap(submit);
      expect(site.calls.where((call) => call.startsWith('POST')), isEmpty);
      await c.login('alice', 'fake-pass');
      Navigator.of(tester.element(find.byType(Dialog).last)).pop();
      await tester.pumpAndSettle();
      expect(find.text('星野来信'), findsNWidgets(2));
      await fill('avatar_url', 'http://preview.invalid/icon.png');
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      await fill('avatar_url', '');
      await tap(find.text('自动获取'));
      await fill('avatar_url', 'https://preview.invalid/manual.png');
      pending.complete({
        'success': true,
        'data': {'avatar_url': 'https://preview.invalid/from-server.png'},
      });
      await tester.pumpAndSettle();
      expect(find.text('https://preview.invalid/manual.png'), findsOneWidget);
      await tap(submit);
      expect(
        site.calls.where((call) => call == 'POST /api/friend-links'),
        hasLength(1),
      );
      expect(find.text('等待审核'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'application keeps draft after failed submit and sends exactly one write',
    (tester) async {
      final site = ArchiveSite((method, path, body) async {
        if (method == 'POST') throw const ApiFailure('服务器拒绝重复申请', status: 409);
        return {
          'success': true,
          'data': [
            {
              'name': '过去的申请',
              'url': 'https://old.example/',
              'status': 'pending',
            },
          ],
        };
      });
      final storage = MemoryStorage();
      final c = await archiveController(
        site,
        storage: storage,
        account: 'Alice',
      );
      addTearDown(c.dispose);
      await mountArchive(
        tester,
        FriendLinksPage(
          controller: c,
          path: '/friend-links/apply',
          onGo: (_) {},
        ),
      );
      for (final entry in {
        'name': '月下站点',
        'url': 'https://example.com/',
        'description': '创作与分享的站点',
      }.entries) {
        final finder = find.byKey(Key('friend-${entry.key}'));
        await tester.ensureVisible(finder);
        await tester.enterText(finder, entry.value);
      }
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('friend-submit')));
      await tester.tap(find.byKey(const Key('friend-submit')));
      await tester.pumpAndSettle();
      expect(
        site.calls.where((call) => call == 'POST /api/friend-links').length,
        1,
      );
      expect(find.textContaining('服务器拒绝重复申请'), findsOneWidget);
      expect(find.text('月下站点'), findsNWidgets(2));
      expect(
        storage.drafts.entries
            .where((e) => e.key.startsWith('friend-link-application:'))
            .single
            .value,
        contains('https://example.com/'),
      );
      expect(find.text('审核中'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'public profile follows and unfollows using actual API and opens article slug',
    (tester) async {
      final site = ArchiveSite((method, path, body) async {
        if (path.startsWith('/api/growth/public')) {
          return {'success': true, 'data': []};
        }
        if (path.startsWith('/api/user/follow/')) {
          return {
            'success': true,
            'data': {
              'isFollowing': method == 'POST',
              'followers': method == 'POST' ? 8 : 7,
              'following': 2,
            },
          };
        }
        return publicProfile();
      });
      final c = await archiveController(site, account: 'Alice');
      addTearDown(c.dispose);
      final destinations = <String>[];
      await mountArchive(
        tester,
        UserProfilePage(
          controller: c,
          path: '/users/Bob',
          onGo: destinations.add,
        ),
      );
      await tester.ensureVisible(find.byKey(const Key('profile-follow')));
      await tester.tap(find.byKey(const Key('profile-follow')));
      await tester.pumpAndSettle();
      expect(find.text('取消关注'), findsOneWidget);
      await tester.tap(find.byKey(const Key('profile-follow')));
      await tester.pumpAndSettle();
      expect(find.text('关注作者'), findsOneWidget);
      expect(
        site.calls,
        containsAll([
          'GET /api/user/public/Bob',
          'POST /api/user/follow/bob',
          'DELETE /api/user/follow/bob',
        ]),
      );
      await tester.ensureVisible(find.text('月光故事').first);
      await tester.tap(find.text('月光故事').first);
      expect(destinations.last, '/articles/42/moon-story');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'late profile response cannot appear after navigation to another user',
    (tester) async {
      final late = Completer<Map<String, dynamic>>();
      final site = ArchiveSite((_, path, _) async {
        if (path == '/api/user/public/Bob') return late.future;
        if (path.startsWith('/api/growth/')) {
          return {'success': true, 'data': []};
        }
        return publicProfile(name: 'Carol');
      });
      final c = await archiveController(site);
      addTearDown(c.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: UserProfilePage(
            controller: c,
            path: '/users/Bob',
            onGo: (_) {},
          ),
        ),
      );
      await tester.pump();
      await tester.pumpWidget(
        MaterialApp(
          home: UserProfilePage(
            controller: c,
            path: '/users/Carol',
            onGo: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      late.complete(publicProfile());
      await tester.pumpAndSettle();
      expect(find.text('Carol'), findsOneWidget);
      expect(find.text('Bob'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Reality carries full privacy, rights and original attributions at mobile width',
    (tester) async {
      final site = ArchiveSite(
        (_, _, _) async => {'success': true, 'data': {}},
      );
      final c = await archiveController(site);
      addTearDown(c.dispose);
      await mountArchive(
        tester,
        RealityPage(controller: c, path: '/reality#project-info', onGo: (_) {}),
        width: 320,
      );
      expect(find.byType(SelectableText), findsWidgets);
      expect(find.textContaining('Mem0', findRichText: true), findsWidgets);
      expect(site.calls, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final path in ['/', '/access.html', '/room']) {
    testWidgets(
      'native entry $path honours an explicit destination even offline',
      (tester) async {
        final site = ArchiveSite(
          (_, _, _) async => throw const ApiFailure('offline'),
        );
        final room = await archiveController(site);
        await tester.pumpWidget(
          TsukuyomiApp(controller: room, loadNative: false, initialPath: path),
        );
        expect(
          find.byType(RoomPage),
          path == '/room' ? findsOneWidget : findsNothing,
        );
        expect(
          find.byType(AccessPage),
          path == '/room' ? findsNothing : findsOneWidget,
        );
        if (path == '/room') {
          expect(find.byKey(const Key('access-enter')), findsNothing);
        }
        await tester.pumpWidget(const SizedBox());
        room.dispose();
      },
    );
  }
}
