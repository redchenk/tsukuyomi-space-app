import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsukuyomi_space_app/core/season_theme.dart';
import 'package:tsukuyomi_space_app/features/room/room_display.dart';
import 'package:tsukuyomi_space_app/features/room/room_entrance.dart';
import 'package:tsukuyomi_space_app/features/room/room_sheet.dart';

import 'support/fakes.dart';

class _BlockedStorage extends MemoryStorage {
  @override
  Future<void> saveDraft(String scope, String v) async =>
      throw StateError('disk full');
}

void main() {
  test(
    'chamber defaults stay independent of the studio and ordinary season',
    () async {
      final storage = MemoryStorage();
      storage.secrets['api'] = 'keep';
      final display = RoomDisplayController(storage);
      addTearDown(display.dispose);
      await display.restore();
      expect(display.value.scene, 'classic');
      expect(display.value.daylight(true), false);
      expect(display.value.daylight(false), true);
      expect(display.studio.sky, 'night');
      await display.update({'glass': 94, 'quick': false});
      expect(display.studio.sky, 'night');
      display.linkSeason(true);
      expect(display.value.effectiveScene(SiteSeason.spring), 'spring');
      expect(display.value.sky, 'auto');
      expect(
        display.value.daylight(true, time: DateTime(2027, 1, 2, 12)),
        isTrue,
      );
      await Future.wait([
        display.update({'scene': 'winter'}),
        display.update({'layout': 'right', 'character': 'off', 'sky': 'day'}),
      ]);
      await display.restore();
      expect(display.value.scene, 'winter');
      expect(display.value.right, true);
      expect(display.value.quick, false);
      expect(display.value.character, 'off');
      expect(display.value.glass, 94);
      expect(display.studio.character, 'live');
      expect(display.studio.sky, 'day');
      expect(storage.secrets, {'api': 'keep'});
      expect(storage.drafts.keys, [RoomDisplayController.key]);
    },
  );

  test(
    'invalid display data falls back without persisting it or leaking keys',
    () async {
      final storage = MemoryStorage();
      storage.drafts[RoomDisplayController.key] = jsonEncode({
        'scene': '../../foo',
        'character': false,
        'sky': 'dawn',
        'bubble': -1,
        'secret': 'hidden',
        'glass': 50,
      });
      final display = RoomDisplayController(storage);
      addTearDown(display.dispose);
      await display.restore();
      expect(display.value.toJson(), const RoomDisplay().toJson());
      await display.update({'quick': false});
      expect(
        storage.drafts[RoomDisplayController.key],
        isNot(contains('hidden')),
      );
      final blocked = RoomDisplayController(_BlockedStorage());
      addTearDown(blocked.dispose);
      expect(await blocked.update({'scene': 'autumn'}), isFalse);
      expect(blocked.failed, isTrue);
      expect(blocked.value.scene, 'autumn');
    },
  );

  test(
    'moonlight entry is once per local date and releases an unused claim',
    () async {
      final storage = MemoryStorage();
      final display = RoomDisplayController(storage);
      addTearDown(display.dispose);
      final today = DateTime(2026, 12, 31, 23, 59);
      final tomorrow = DateTime(2027, 1, 1, 0, 1);
      expect(display.claimWelcome(now: today, reducedMotion: true), false);
      expect(display.claimWelcome(now: today), true);
      expect(display.claimWelcome(now: today), false);
      display.finishWelcome(shown: false);
      expect(display.claimWelcome(now: today), true);
      display.finishWelcome(now: today);
      await display.restore();
      expect(display.claimWelcome(now: today), false);
      expect(display.claimWelcome(now: tomorrow), true);
      display.finishWelcome(shown: false);
      await display.update({'skipIntro': true});
      expect(display.claimWelcome(now: tomorrow), false);
    },
  );

  testWidgets(
    'opening can be skipped before assets decode, reduced motion goes straight to chat',
    (tester) async {
      final display = RoomDisplayController(MemoryStorage());
      addTearDown(display.dispose);
      Widget root({bool reduced = false}) => MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: RoomEntrance(
            display: display,
            child: const ColoredBox(color: Colors.red),
          ),
        ),
      );
      await tester.pumpWidget(root());
      expect(find.byKey(const Key('skip-moonlight-entry')), findsOneWidget);
      await tester.tap(find.byKey(const Key('skip-moonlight-entry')));
      await tester.pump();
      expect(find.byKey(const Key('skip-moonlight-entry')), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(root(reduced: true));
      expect(find.byKey(const Key('skip-moonlight-entry')), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'mobile sheet visits three stops and restores after closing keyboard',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      Widget root({double ime = 0}) => MaterialApp(
        home: RoomSheet(
          mobile: true,
          hasUser: false,
          chatWidth: 0,
          rail: 0,
          keyboard: ime,
          display: const RoomDisplay(),
          header: const SizedBox.shrink(),
          body: (_) => const SizedBox.expand(),
        ),
      );
      await tester.pumpWidget(root());
      final sheet = find.byKey(const Key('mobile-conversation')),
          handle = find.byKey(const Key('room-sheet-handle'));
      double y() => tester.getTopLeft(sheet).dy;
      expect(y(), closeTo(341, 1));
      await tester.tap(handle);
      await tester.pumpAndSettle();
      expect(y(), closeTo(245, 1));
      await tester.drag(handle, const Offset(0, -210));
      await tester.pumpAndSettle();
      expect(y(), closeTo(68, 1));
      await tester.tap(handle);
      await tester.pumpAndSettle();
      expect(y(), closeTo(341, 1));
      await tester.pumpWidget(root(ime: 280));
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(sheet).dy, closeTo(564, 1));
      await tester.pumpWidget(root());
      await tester.pumpAndSettle();
      expect(y(), closeTo(341, 1));
    },
  );
}
