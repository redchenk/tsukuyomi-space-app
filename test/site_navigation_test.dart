import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsukuyomi_space_app/core/site_client.dart';
import 'package:tsukuyomi_space_app/features/room/room_controller.dart';
import 'package:tsukuyomi_space_app/features/room/room_page.dart';
import 'package:tsukuyomi_space_app/features/settings/settings_page.dart';
import 'package:tsukuyomi_space_app/features/site/hub_page.dart';
import 'package:tsukuyomi_space_app/features/site/editor_page.dart';
import 'package:tsukuyomi_space_app/features/site/wiki_page.dart';
import 'package:tsukuyomi_space_app/features/site/friend_links_page.dart';
import 'package:tsukuyomi_space_app/features/site/site_navigation.dart';
import 'package:tsukuyomi_space_app/features/site/site_page.dart';
import 'package:tsukuyomi_space_app/features/site/native_rich_text.dart';
import 'package:tsukuyomi_space_app/features/site/user_center_page.dart';
import 'package:tsukuyomi_space_app/features/site/user_profile_page.dart';
import 'package:tsukuyomi_space_app/main.dart';

import 'support/fakes.dart';

class NavigationSite extends FakeSite implements SiteDataService {
  final calls = <String>[];
  final fixtures = <String, Map<String, dynamic>>{};
  @override
  Future<Map<String, dynamic>> request(
    String site,
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    calls.add('$method $path');
    final canonical = path.replaceFirst(RegExp(r'^/api/live/\d+'), '/api');
    if (fixtures.containsKey(canonical)) return fixtures[canonical]!;
    if (path.endsWith('/articles/42')) {
      return {
        'success': true,
        'data': {
          'id': 42,
          'title': '路由回归文章',
          'content_format': 'markdown',
          'content': '[个人中心](https://yachiyo.hk/user-center)',
        },
      };
    }
    return {'success': true, 'data': <String, dynamic>{}};
  }
}

void main() {
  Future<(RoomController, NavigationSite)> mount(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final site = NavigationSite();
    final c = RoomController(
      storage: MemoryStorage(),
      chat: FakeChat(),
      site: site,
      voice: SilentVoice(),
    );
    await c.initialize();
    addTearDown(c.dispose);
    await tester.pumpWidget(TsukuyomiApp(controller: c, loadNative: false));
    await tester.pumpAndSettle();
    return (c, site);
  }

  testWidgets('Room 中枢 opens native Hub and Room button stays in the app', (
    tester,
  ) async {
    final (_, site) = await mount(tester);
    var launches = 0;
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      launches++;
      return true;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('site-explore-/room')));
    await tester.pumpAndSettle();
    expect(find.byType(RoomPage), findsOneWidget);
    expect(launches, 0);
    await tester.tap(find.byKey(const Key('site-brand-title')));
    await tester.pumpAndSettle();
    expect(find.byType(HubPage), findsOneWidget);
    expect(find.byType(SitePage), findsNothing);
    expect(site.calls.any((call) => call.contains('/api/hub-preview')), isTrue);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const ValueKey('hub-enter-room')));
    await tester.pumpAndSettle();
    expect(find.byType(RoomPage), findsOneWidget);
    expect(find.byType(HubPage), findsNothing);
    expect(launches, 0);
  });

  testWidgets(
    'Main Stage new post enters the native editor without launching a browser',
    (tester) async {
      final (c, _) = await mount(tester);
      await c.login('alice', 'test');
      var launches = 0;
      const channel = MethodChannel('plugins.flutter.io/url_launcher');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        launches++;
        return true;
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );
      Navigator.of(tester.element(find.byType(RoomPage))).pushNamed('/stage');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('stage-new-article')));
      await tester.pumpAndSettle();
      expect(find.byType(EditorPage), findsOneWidget);
      expect(find.byType(SitePage), findsNothing);
      expect(launches, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'article desktop margins pin beside centered text and hand off to one mobile outline',
    (tester) async {
      final (_, site) = await mount(tester);
      final text = List.filled(
        45,
        'The reader keeps its place when the sides collapse.',
      ).join('\n\n');
      site.fixtures['/api/articles/42'] = {
        'success': true,
        'data': {
          'id': 42,
          'title': '一次阅读测试',
          'content_format': 'markdown',
          'content':
              '## 打开第一节\n\n$text\n\n### 跳到第二节\n\n$text\n\n## 最后读到这里\n\n$text',
        },
      };
      Navigator.of(tester.element(find.byType(RoomPage)))
          .pushNamed('/articles/42');
      await tester.pumpAndSettle();
      final outline = find.byKey(const Key('reader-contents-rail'));
      final select = find.byKey(const Key('reader-link-article-section-2'));
      final options = find.byKey(const Key('reader-margin-type'));
      final bar = find.byKey(const Key('reading-bar'));
      final prose = find.byType(NativeRichText).first;
      expect(outline, findsOneWidget);
      expect(options, findsOneWidget);
      expect(bar, findsNothing);
      expect(tester.getCenter(prose).dx, closeTo(720, 1));
      final reader = tester.state<NativeRichTextState>(prose);
      final scroll = Scrollable.of(tester.element(prose)).position;
      scroll.jumpTo(1100);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(outline).dy, closeTo(96, 3));
      expect(tester.getTopLeft(options).dy, closeTo(96, 3));
      expect(tester.getTopRight(outline).dx, lessThan(350));
      expect(tester.getTopLeft(options).dx, greaterThan(1090));
      await tester.tap(select);
      await tester.pumpAndSettle();
      expect(reader.activeHeading.value, 'article-section-2');
      expect(reader.readingProgress.value, greaterThan(.18));
      expect(tester.getTopLeft(outline).dy, closeTo(96, 3));
      await tester.tap(find.byKey(const Key('reader-contents-toggle')));
      await tester.pumpAndSettle();
      expect(select, findsNothing);
      await tester.tap(options);
      await tester.pumpAndSettle();
      expect(find.text('阅读设置'), findsWidgets);
      Navigator.of(tester.element(prose)).pop();
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(1000, 960);
      await tester.pumpAndSettle();
      expect(outline, findsNothing);
      expect(options, findsNothing);
      expect(bar, findsOneWidget);
      await tester.tap(find.descendant(of: bar, matching: find.text('目录')));
      await tester.pumpAndSettle();
      expect(find.text('文章目录'), findsOneWidget);
      expect(find.text('最后读到这里'), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('article author and interaction totals match source navigation', (
    tester,
  ) async {
    final (_, site) = await mount(tester);
    site.fixtures['/api/articles/42'] = {
      'success': true,
      'data': {
        'id': 42,
        'title': '作者主页入口',
        'author_username': 'alice',
        'author_nickname': '月下创作者',
        'content_format': 'markdown',
        'content': '正文',
        'like_count': 7,
        'bookmark_count': 3,
      },
    };
    Navigator.of(tester.element(find.byType(RoomPage)))
        .pushNamed('/articles/42');
    await tester.pumpAndSettle();
    expect(find.text('点赞 7'), findsOneWidget);
    expect(find.text('收藏 3'), findsOneWidget);
    await tester.tap(find.byKey(const Key('article-author-profile')));
    await tester.pumpAndSettle();
    expect(find.byType(UserProfilePage), findsOneWidget);
    expect(
      tester.widget<UserProfilePage>(find.byType(UserProfilePage)).path,
      '/users/alice',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Plaza friend-link entry stays native', (tester) async {
    await mount(tester);
    Navigator.of(tester.element(find.byType(RoomPage))).pushNamed('/plaza');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('广场周边'));
    await tester.tap(find.text('广场周边'));
    await tester.pumpAndSettle();
    final entry = find.byKey(const Key('plaza-friend-links'));
    await tester.ensureVisible(entry);
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.byType(FriendLinksPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Growth deep-link task preserves the native Wiki entry and query',
    (tester) async {
      final (c, site) = await mount(tester);
      await c.login('alice', 'test');
      site.fixtures['/api/growth/me'] = {
        'success': true,
        'data': {
          'level': {'level': 1, 'title': '初次连接'},
          'today': {
            'total': 1,
            'completed': 0,
            'tasks': [
              {
                'key': 'wiki',
                'label': '阅读词条',
                'path': '/wiki/characters/yachiyo?from=%2Fgrowth',
                'completed': false,
                'xp': 5,
              },
            ],
          },
        },
      };
      Navigator.of(tester.element(find.byType(RoomPage))).pushNamed('/growth');
      await tester.pumpAndSettle();
      final entry = find.byKey(const Key('growth-task-wiki'));
      await tester.ensureVisible(entry);
      await tester.tap(entry);
      await tester.pumpAndSettle();
      expect(find.byType(WikiPage), findsOneWidget);
      expect(
        ModalRoute.of(tester.element(find.byType(WikiPage)))!.settings.name,
        '/wiki/characters/yachiyo?from=%2Fgrowth',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'settings alias opens the requested section and Hub returns to the same settings',
    (tester) async {
      await mount(tester);
      final room = tester.element(find.byType(RoomPage));
      Navigator.of(room).pushNamed('/room-settings?section=memory');
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<RoomSettingsPage>(find.byType(RoomSettingsPage))
            .initialSection,
        'memory',
      );
      final state = tester.state(find.byType(RoomSettingsPage));
      await tester.tap(find.byKey(const Key('site-brand-title')));
      await tester.pumpAndSettle();
      expect(find.byType(HubPage), findsOneWidget);
      Navigator.of(tester.element(find.byType(HubPage))).pop();
      await tester.pumpAndSettle();
      expect(tester.state(find.byType(RoomSettingsPage)), same(state));
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('site-explore-/room')));
      await tester.pumpAndSettle();
      expect(find.byType(RoomPage), findsOneWidget);
      expect(find.byType(RoomSettingsPage), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'article alias loads the actual ID and same-origin body links stay native',
    (tester) async {
      final (c, site) = await mount(tester);
      await c.login('alice', 'test');
      final room = tester.element(find.byType(RoomPage));
      Navigator.of(room).pushNamed('/article?id=42&from=%2Fstage');
      await tester.pumpAndSettle();
      expect(find.text('路由回归文章'), findsOneWidget);
      expect(
        tester.widget<SitePage>(find.byType(SitePage)).path,
        '/articles/42?from=%2Fstage',
      );
      expect(site.calls.any((call) => call.endsWith('/articles/42')), isTrue);
      final link = find.text('个人中心', findRichText: true).last;
      await tester.ensureVisible(link);
      // Rich-text paragraphs occupy the full article width; hit the linked
      // glyphs rather than the empty center of the paragraph's layout box.
      final paragraph = tester.renderObject<RenderParagraph>(link);
      final box = paragraph
          .getBoxesForSelection(
            const TextSelection(baseOffset: 0, extentOffset: 4),
          )
          .first;
      await tester.tapAt(paragraph.localToGlobal(box.toRect().center));
      await tester.pumpAndSettle();
      expect(find.byType(UserCenterPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('unknown named routes cannot silently request or show articles', (
    tester,
  ) async {
    final (_, site) = await mount(tester);
    final room = tester.element(find.byType(RoomPage));
    Navigator.of(room).pushNamed('/not-implemented');
    await tester.pumpAndSettle();
    expect(find.byType(SiteRouteFallback), findsOneWidget);
    expect(find.text('此页面暂未提供原生版本'), findsOneWidget);
    expect(find.byType(SitePage), findsNothing);
    expect(site.calls.where((call) => call.contains('/api/articles')), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('native navigation protects unsaved settings before leaving', (
    tester,
  ) async {
    await mount(tester);
    Navigator.of(tester.element(find.byType(RoomPage)))
        .pushNamed('/room/settings');
    await tester.pumpAndSettle();
    if (find.byKey(const Key('settings-category-llm')).evaluate().isNotEmpty) {
      await tester.tap(find.byKey(const Key('settings-category-llm')));
      await tester.pumpAndSettle();
    }
    final model = find.widgetWithText(TextField, '模型 Model');
    await tester.ensureVisible(model);
    await tester.enterText(model, 'unsaved-model');
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('site-brand-title')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('site-brand-title')));
    await tester.pumpAndSettle();
    expect(find.text('设置尚未保存'), findsOneWidget);
    expect(find.byType(HubPage), findsNothing);
    await tester.tap(find.text('继续编辑'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(model).controller!.text, 'unsaved-model');
    await tester.ensureVisible(find.byKey(const Key('site-brand-title')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('site-brand-title')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('放弃并离开'));
    await tester.pumpAndSettle();
    expect(find.byType(HubPage), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('hub-enter-room')));
    await tester.pumpAndSettle();
    expect(find.byType(RoomPage), findsOneWidget);
    expect(find.byType(RoomSettingsPage), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'OS brightness updates the room until a manual mode is selected',
    (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      final (c, _) = await mount(tester);
      Brightness current() =>
          Theme.of(tester.element(find.byType(RoomPage))).brightness;
      expect(current(), Brightness.dark);
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      await tester.pumpAndSettle();
      expect(current(), Brightness.light);
      await tester.tap(find.byTooltip('切换深色主题'));
      await tester.pumpAndSettle();
      expect(current(), Brightness.dark);
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await tester.pump();
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      await tester.pumpAndSettle();
      expect(current(), Brightness.dark);
      expect((c.storage as MemoryStorage).drafts['app-theme'], 'dark');
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      final system = find.byKey(const Key('appearance-system'));
      await tester.ensureVisible(system);
      await tester.tap(system);
      await tester.pumpAndSettle();
      expect((c.storage as MemoryStorage).drafts['app-theme'], 'system');
      expect(current(), Brightness.light);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('theme toggles are shared and survive recreating the app', (
    tester,
  ) async {
    final (c, _) = await mount(tester);
    expect(
      Theme.of(tester.element(find.byType(RoomPage))).brightness,
      Brightness.light,
    );
    await tester.tap(find.byTooltip('切换深色主题'));
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.byType(RoomPage))).brightness,
      Brightness.dark,
    );
    expect((c.storage as MemoryStorage).drafts['app-theme'], 'dark');
    await tester.tap(find.byKey(const Key('site-brand-title')));
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.byType(HubPage))).brightness,
      Brightness.dark,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(TsukuyomiApp(controller: c, loadNative: false));
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.byType(RoomPage))).brightness,
      Brightness.dark,
    );
    expect(tester.takeException(), isNull);
  });

  for (final save in [false, true]) {
    testWidgets(
      'settings Room action returns through multiple routes (save=$save)',
      (tester) async {
        final (c, _) = await mount(tester);
        Navigator.of(tester.element(find.byType(RoomPage))).pushNamed('/stage');
        await tester.pumpAndSettle();
        Navigator.of(tester.element(find.byType(SitePage)))
            .pushNamed('/room/settings');
        await tester.pumpAndSettle();
        if (save) {
          if (find
              .byKey(const Key('settings-category-llm'))
              .evaluate()
              .isNotEmpty) {
            await tester.tap(find.byKey(const Key('settings-category-llm')));
            await tester.pumpAndSettle();
          }
          if (find
              .byKey(const Key('settings-category-llm'))
              .evaluate()
              .isNotEmpty) {
            await tester.tap(find.byKey(const Key('settings-category-llm')));
            await tester.pumpAndSettle();
          }
          final model = find.widgetWithText(TextField, '模型 Model');
          await tester.ensureVisible(model);
          await tester.enterText(model, 'saved-model');
          await tester.pump();
          await tester.tap(find.byTooltip('返回房间'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('保存并离开'));
        } else {
          await tester.tap(find.byTooltip('返回房间'));
        }
        await tester.pumpAndSettle();
        expect(find.byType(RoomPage), findsOneWidget);
        expect(find.byType(SitePage), findsNothing);
        expect(find.byType(RoomSettingsPage), findsNothing);
        if (save) expect(c.settings.model, 'saved-model');
        expect(tester.takeException(), isNull);
      },
    );
  }
}
