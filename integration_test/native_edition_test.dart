// Run only on a disposable simulator against the local website fixture.
// Only the optional member suite uses a seeded, local test account.
// No persistent user settings, microphone or external chat provider is used.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:tsukuyomi_space_app/core/models.dart';
import 'package:tsukuyomi_space_app/core/site_client.dart';
import 'package:tsukuyomi_space_app/core/season_theme.dart';
import 'package:tsukuyomi_space_app/features/live2d/live2d_page.dart';
import 'package:tsukuyomi_space_app/features/room/room_controller.dart';
import 'package:tsukuyomi_space_app/features/site/asset_library_page.dart';
import 'package:tsukuyomi_space_app/features/site/hub_page.dart';
import 'package:tsukuyomi_space_app/features/site/site_page.dart';
import 'package:tsukuyomi_space_app/features/site/shrine_surface.dart';
import 'package:tsukuyomi_space_app/features/site/shrine_celebration.dart';
import 'package:tsukuyomi_space_app/features/site/wiki_page.dart';
import 'package:tsukuyomi_space_app/main.dart';

import '../test/support/fakes.dart';
import '../test/support/site_fixture.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('native edition navigation and Cubism rehearsal on a phone', (
    tester,
  ) async {
    final origin = Uri.parse(siteFixtureOrigin);
    expect(origin.scheme, 'http');
    expect(origin.host, '127.0.0.1');
    expect(origin.path, isEmpty);
    expect(origin.userInfo, isEmpty);
    expect(origin.hasQuery || origin.hasFragment, isFalse);
    final site = SiteClient();
    final controller = RoomController(
      storage: MemoryStorage()
        ..value = const RoomSettings(demo: false, siteUrl: siteFixtureOrigin),
      site: site,
      chat: FakeChat(),
      voice: SilentVoice(),
    );
    await controller.initialize();
    final frame = GlobalKey();
    Future<void> waitFor(String name, bool Function() ready) async {
      final deadline = DateTime.now().add(const Duration(seconds: 45));
      while (!ready() && DateTime.now().isBefore(deadline)) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(ready(), isTrue, reason: name);
      await tester.pump(const Duration(milliseconds: 400));
    }

    Future<void> tap(Finder target) async {
      await waitFor('render $target', () => target.evaluate().isNotEmpty);
      await tester.ensureVisible(target);
      await tester.pump(const Duration(milliseconds: 180));
      await tester.tap(target);
      await tester.pump(const Duration(milliseconds: 480));
    }

    Future<void> capture(String name) async {
      expect(tester.takeException(), isNull, reason: name);
      if (!const bool.fromEnvironment('CAPTURE_NATIVE_EDITION')) return;
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump(const Duration(milliseconds: 320));
      final boundary =
          frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2);
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        final path = File(
          '${Directory.systemTemp.path}/native-edition/$name.png',
        );
        await path.parent.create(recursive: true);
        await path.writeAsBytes(bytes!.buffer.asUint8List());
        debugPrint('EDITION_NATIVE_CAPTURE ${path.path}');
      } finally {
        image.dispose();
      }
    }

    try {
      // A real HTTP request must succeed before showing local visual fallbacks.
      final doc = await site.request(
        siteFixtureOrigin,
        'GET',
        '/api/hub-preview?view=home',
      );
      expect(doc['success'], isTrue);
      await tester.pumpWidget(
        RepaintBoundary(
          key: frame,
          child: TsukuyomiApp(controller: controller, initialPath: '/hub'),
        ),
      );
      expect(find.byType(HubPage), findsOneWidget);
      await waitFor(
        'hub selector',
        () => find.byKey(const Key('hub-character')).evaluate().isNotEmpty,
      );
      await capture('hub');
      await tap(find.byKey(const ValueKey('dock-/stage')));
      await waitFor(
        'open stage from dock',
        () => find.byType(SitePage).evaluate().isNotEmpty,
      );
      expect(find.byType(SitePage), findsOneWidget);
      await waitFor(
        'stage',
        () => find.byKey(const Key('stage-new-article')).evaluate().isNotEmpty,
      );
      await capture('stage');
      await tap(find.byTooltip('搜索月读空间').first);
      await tap(find.byKey(const ValueKey('search-option-/gallery')));
      await waitFor(
        'open gallery from search',
        () => find.byType(GalleryPage).evaluate().isNotEmpty,
      );
      expect(find.byType(GalleryPage), findsOneWidget);
      await capture('gallery');
      await tap(find.byKey(const ValueKey('dock-/wiki')));
      await waitFor(
        'open wiki from dock',
        () => find.byType(WikiPage).evaluate().isNotEmpty,
      );
      expect(find.byType(WikiPage), findsOneWidget);
      await capture('wiki');
      final nav = Navigator.of(tester.element(find.byType(WikiPage)));
      nav.pushNamed('/live2d');
      await tester.pump(const Duration(milliseconds: 450));
      await waitFor(
        'studio sheet',
        () => find.byType(Live2DPage).evaluate().isNotEmpty,
      );
      final smile = find.byKey(const Key('studio-smile'));
      await waitFor(
        'native Live2D renderer',
        () =>
            smile.evaluate().isNotEmpty &&
            tester.widget<TextButton>(smile).enabled,
      );
      await capture('studio');
      await tap(smile);
      await tap(find.byKey(const Key('studio-lean_left')));
      await tap(find.byKey(const Key('studio-preview')));
      await tap(find.byKey(const Key('rehearsal-lighting')));
      expect(find.byKey(const Key('live2d-retry')), findsNothing);
      await capture('studio-day');
      nav.pop();
      await tester.pump(const Duration(milliseconds: 550));
      expect(find.byType(WikiPage), findsOneWidget);
      // Exercise an anonymous visit with real fixture data, keeping the
      // Studio smoke test short when no visual comparison was requested.
      if (const bool.fromEnvironment('CAPTURE_NATIVE_SCENES')) {
        nav.pushNamed('/room');
        await tester.pump();
        await waitFor('room model loaded', () => controller.animation.ready);
        await tester.pump(const Duration(seconds: 4));
        expect(find.byKey(const Key('skip-moonlight-entry')), findsNothing);
        await capture('room-test');
        nav.pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 650));
        expect(find.byType(WikiPage), findsOneWidget);
        nav.pushNamed('/game/kaguya-run');
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        await capture('game_kaguya-run');
        nav.pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.byType(WikiPage), findsOneWidget);
        nav.pushNamed('/access');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        final surface = find.byType(ShrineSurface);
        await waitFor(
          'local WebGL scene reported its first frame',
          () =>
              surface.evaluate().isNotEmpty &&
              tester.widget<ShrineSurface>(surface).active,
        );
        // The WebGL canvas is a platform view. Let the simulator host take a
        // full display screenshot including that layer instead of toImage().
        await tester.pump(const Duration(milliseconds: 1500));
        expect(find.byKey(const Key('access-enter')), findsOneWidget);
        debugPrint('EDITION_DEVICE_FRAME access');
        await tester.pump(const Duration(milliseconds: 1500));
        await tap(find.byTooltip('切换到月夜'));
        await tester.pump(const Duration(seconds: 2));
        expect(tester.widget<ShrineSurface>(surface).night, isTrue);
        debugPrint('EDITION_DEVICE_FRAME access-night');
        await tester.pump(const Duration(milliseconds: 1500));
        await tap(find.byTooltip('切换到夕暮'));
        expect(tester.widget<ShrineSurface>(surface).night, isFalse);
        final seasons = tester
            .element(surface)
            .getInheritedWidgetOfExactType<SiteSeasonScope>()!
            .notifier!;
        // Simulate the site's public campaign switch entirely in MemoryStorage.
        final previous = seasons.campaign;
        await seasons.applyNewYearSetting(true);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        await tap(find.byKey(const Key('access-fireworks')));
        await tester.pump(const Duration(milliseconds: 2890));
        expect(find.byType(ShrineCelebration), findsOneWidget);
        expect(tester.widget<ShrineSurface>(surface).arriving, isTrue);
        debugPrint('EDITION_DEVICE_FRAME fireworks');
        await tester.pump(const Duration(milliseconds: 1900));
        expect(find.byType(ShrineCelebration), findsNothing);
        expect(tester.widget<ShrineSurface>(surface).active, isTrue);
        await seasons.applyNewYearSetting(previous);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 550));
        await tap(find.byKey(const Key('access-enter')));
        await waitFor(
          'water mirror reaches the Hub',
          () =>
              find.byType(HubPage).evaluate().isNotEmpty &&
              find.byType(ShrineSurface).evaluate().isEmpty,
        );
        await tester.pump(const Duration(milliseconds: 650));
        expect(find.byKey(const Key('hub-character')), findsOneWidget);
        nav.pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.byType(WikiPage), findsOneWidget);
      }
      if (const bool.fromEnvironment('CAPTURE_SITE_COMPARISON')) {
        for (final route in const [
          '/plaza',
          '/picks',
          '/pages',
          '/online',
          '/about',
          '/login',
          '/register',
          '/room/settings',
          '/download',
          '/reality',
          '/game',
          '/pixel',
          '/wiki?chapter=walk',
          '/apply',
          '/chatroom',
          '/privacy',
          '/drift',
          '/friend-links',
          '/design-system',
        ]) {
          nav.pushNamed(route);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 850));
          expect(
            find.byType(WikiPage),
            route.startsWith('/wiki?') ? findsOneWidget : findsNothing,
            reason: route,
          );
          await capture(route.substring(1).replaceAll('/', '_'));
          nav.pop();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 550));
          expect(find.byType(WikiPage), findsOneWidget, reason: route);
        }
      }
      expect(controller.account, isNull);
      if (const bool.fromEnvironment('CAPTURE_MEMBER_EDITION')) {
        // tests/e2e-server.cjs seeds a disposable account for this local site.
        await controller.login('e2e-user', 'e2e-password');
        expect(controller.account?.username, 'e2e-user');
        await tester.pump(const Duration(milliseconds: 600));
        for (final route in const [
          '/user-center',
          '/mine',
          '/notifications',
          '/growth',
          '/attachments',
          '/payments',
          '/delete-account',
          '/friend-links/apply',
          '/users/e2e-user',
          '/articles/988001',
          '/editor',
          '/gallery/manage',
          '/game/gomoku',
          '/wiki/characters/yachiyo',
          '/fushi/connect',
        ]) {
          nav.pushNamed(route);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 900));
          await capture(route.substring(1).replaceAll('/', '_'));
          nav.pop();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 600));
          await waitFor(
            'return from $route',
            () => find.byType(WikiPage).evaluate().isNotEmpty,
          );
        }
        expect(controller.account?.username, 'e2e-user');
      }
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    }
  }, skip: !const bool.fromEnvironment('RUN_WEBSITE_INTEGRATION'));
}
