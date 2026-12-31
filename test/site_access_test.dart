import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsukuyomi_space_app/core/site_theme.dart';
import 'package:tsukuyomi_space_app/features/site/access_page.dart';
import 'package:tsukuyomi_space_app/features/site/shrine_surface.dart';
import 'package:tsukuyomi_space_app/features/site/shrine_celebration.dart';

void main() {
  test('shrine is one self-contained canvas with no network access', () {
    final markup = File(ShrineSurface.asset).readAsStringSync();
    final script = markup.split('<script>').last.split('</script>').first;
    final hash = base64.encode(sha256.convert(utf8.encode(script)).bytes);
    expect(markup, contains("default-src 'none'; script-src 'sha256-$hash'"));
    expect(markup, contains("connect-src 'none'"));
    expect(markup, isNot(contains('<script src=')));
    expect(RegExp('data:image/webp;base64,').allMatches(markup).length, 8);
    expect(markup, contains('tsukuyomiSky'));
    for (final night in [true, false]) {
      for (final aspect in [2.38, 1.35, .76, .46]) {
        expect(File(shrinePoster(aspect, night: night)).existsSync(), true);
      }
    }
  });
  for (final size in [
    const Size(320, 660),
    const Size(390, 844),
    const Size(844, 390),
    const Size(1280, 900),
  ]) {
    testWidgets('controls, camera preview, 2027 strokes and skip at $size', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      final visits = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: siteTheme(false, newYear: true),
          home: AccessPage(onGo: visits.add, loadNative: false),
        ),
      );
      await tester.pump();
      await tester.tap(find.byTooltip('隐藏界面'));
      await tester.pump();
      expect(find.byKey(const Key('access-enter')), findsNothing);
      await tester.tap(find.byTooltip('显示界面'));
      await tester.pump();
      await tester.tap(find.byTooltip('切换到月夜'));
      await tester.pump();
      expect(find.byTooltip('切换到夕暮'), findsOneWidget);
      await tester.tap(find.byKey(const Key('access-fireworks')));
      await tester.pump();
      for (final ms in [875, 482, 557, 364, 803, 667]) {
        await tester.pump(Duration(milliseconds: ms));
        expect(tester.takeException(), isNull);
      }
      expect(find.byType(ShrineCelebration), findsOneWidget);
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();
      expect(visits, isEmpty);
      await tester.tap(find.byKey(const Key('access-enter')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('access-skip')));
      await tester.pump();
      expect(visits, ['/hub']);
      await tester.pumpWidget(const SizedBox());
    });
  }
  testWidgets(
    'explore links, direct entry and reduced motion do not require a video surface',
    (tester) async {
      final visits = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: siteTheme(false, newYear: true),
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: AccessPage(onGo: visits.add, loadNative: true),
          ),
        ),
      );
      expect(find.byType(ShrineFilm), findsNothing);
      expect(find.byType(ShrineSurface), findsNothing);
      expect(find.byKey(const Key('access-fireworks')), findsNothing);
      await tester.tap(find.byKey(const Key('access-explore')));
      await tester.pumpAndSettle();
      for (final route in [
        '/room',
        '/drift',
        '/stage',
        '/gallery',
        '/plaza',
        '/wiki',
        '/pixel',
        '/chatroom',
        '/editor',
        '/room/settings',
        '/download',
        '/login',
      ]) {
        expect(find.byKey(Key('access-go-$route')), findsOneWidget);
      }
      await tester.tap(find.byKey(const Key('access-go-/room')));
      await tester.pumpAndSettle();
      expect(visits, ['/room']);
      await tester.tap(find.byKey(const Key('access-enter')));
      await tester.pump();
      expect(visits, ['/room', '/hub']);
    },
  );
}
