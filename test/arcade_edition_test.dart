import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsukuyomi_space_app/features/game/game_center_page.dart';
import 'package:tsukuyomi_space_app/features/game/moon_practice.dart';

import 'hub_page_test.dart' show HubSite, controller;

void main() {
  test('practice timing, centre, edge, early, late and slow resume', () {
    final round = MoonRound()..begin();
    expect(round.advance(const Duration(milliseconds: 500), tap: true), true);
    expect(round.feedback, '早了一点');
    expect(round.advance(const Duration(milliseconds: 1480), tap: true), true);
    expect(round.score, 60);
    expect(round.advance(const Duration(milliseconds: 2546), tap: true), true);
    expect(round.score, 160);
    expect(round.streak, 2);
    expect(round.advance(const Duration(milliseconds: 3750)), false);
    expect(round.advance(const Duration(milliseconds: 3760)), true);
    expect(round.streak, 0);
    expect(round.feedback, '错过了');
    final slow = MoonRound()
      ..slow = true
      ..begin()
      ..pause(const Duration(seconds: 1));
    expect(slow.advance(const Duration(seconds: 20)), false);
    slow.begin();
    slow.advance(const Duration(milliseconds: 544), tap: true);
    expect(slow.score, 100);
    for (int i = 1; i <= 11; i++) {
      slow.advance(Duration(milliseconds: 544 + i * 1544), tap: true);
    }
    expect(slow.phase, MoonPhase.finished);
    expect(slow.score, 1200);
    expect(slow.advance(const Duration(seconds: 40)), false);
    slow.begin();
    expect(slow.score, 0);
    expect(slow.completed, 0);
  });
  for (final size in [
    const Size(320, 660),
    const Size(844, 390),
    const Size(1280, 900),
  ]) {
    testWidgets('practice at $size is local and pauses on focus loss', (
      tester,
    ) async {
      final site = HubSite((m, p, b) async => {'data': {}});
      final room = await controller(site);
      addTearDown(room.dispose);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final paths = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: GameCenterPage(controller: room, onGo: paths.add),
        ),
      );
      await tester.pumpAndSettle();
      for (final id in ['arcade-full', 'arcade-board', 'arcade-practice']) {
        final button = find.byKey(Key(id));
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
      }
      expect(paths, [
        '/game/kaguya-run?play=1',
        '/game/gomoku',
        '/game/kaguya-run',
      ]);
      await tester.pumpWidget(
        MaterialApp(
          home: MoonPracticePage(controller: room, onGo: paths.add),
        ),
      );
      await tester.pumpAndSettle();
      final start = find.byKey(const Key('practice-start')),
          track = find.byKey(const Key('practice-track'));
      await tester.ensureVisible(start);
      await tester.tap(start);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 550));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('已暂停'), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.ensureVisible(start);
      await tester.tap(start);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 516));
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(find.text('100'), findsOneWidget);
      for (int i = 0; i < 11; i++) {
        await tester.pump(const Duration(milliseconds: 1066));
        await tester.tap(track);
        await tester.pump();
      }
      expect(find.text('1200 分'), findsOneWidget);
      expect(await room.storage.draft(MoonPracticePage.bestKey), '1200');
      expect(site.calls.where((p) => p.contains('/api/game')), isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
