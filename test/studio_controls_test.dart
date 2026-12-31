import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsukuyomi_space_app/features/live2d/studio_controls.dart';
import 'package:tsukuyomi_space_app/features/live2d/live2d_director_controller.dart';
import 'package:tsukuyomi_space_app/features/live2d/live2d_page.dart';
import 'package:tsukuyomi_space_app/features/room/room_display.dart';
import 'package:tsukuyomi_space_app/live2d/room_animation.dart';
import 'package:tsukuyomi_space_app/live2d/character_stage.dart';

import 'support/fakes.dart';
import 'live2d_director_test.dart' show directorRoom, DirectorChat;

class _Delayed extends MemoryStorage {
  final stored = Completer<String>();
  bool offline = false;
  @override
  Future<String> draft(String scope) =>
      scope == StudioControls.key ? stored.future : super.draft(scope);
  @override
  Future<void> saveDraft(String scope, String v) async {
    if (offline) throw StateError('storage not available');
    await super.saveDraft(scope, v);
  }
}

void main() {
  test(
    'all studio choices generate one native pose and retain face and timing',
    () {
      final ctrl = StudioControls(MemoryStorage());
      addTearDown(ctrl.dispose);
      ctrl.adjust(strength: 71, duration: 2200);
      for (final expression in rehearsalFaces.keys) {
        ctrl.expression = expression;
        for (final pose in rehearsalPoses.keys) {
          ctrl.pose = pose;
          final animation = RoomAnimation()..ready = true;
          animation.custom(ctrl.command());
          final step = animation.queue.single;
          expect(step['expression'], expression);
          expect(step['durationMs'], 2200);
          expect(step['intensity'], closeTo(.71, .0001));
          expect(step['bodyPose'], isEmpty);
          final motions = (step['behaviorActions'] as List).where(
            (a) => a['type'] == pose,
          );
          expect(motions, hasLength(1), reason: '$expression + $pose');
          expect(motions.single['durationMs'], 2200);
          expect(motions.single['intensity'], closeTo(.71, .0001));
          animation.advance(.45);
          expect(animation.current, isNotNull);
          animation.dispose();
        }
      }
      expect(
        ctrl.command(faceOnly: true).containsKey('behaviorActions'),
        isFalse,
      );
    },
  );
  test('a delayed settings read cannot undo current controls, failed writes can be retried', () async {
    final storage = _Delayed();
    final ctrl = StudioControls(storage);
    addTearDown(ctrl.dispose);
    final pending = ctrl.restore();
    ctrl.zoom(108);
    storage.stored.complete(jsonEncode({'scale': 140, 'hold': 8000}));
    await pending;
    await ctrl.pending;
    expect(ctrl.scale, 108);
    expect(ctrl.hold, 2400);
    storage.offline = true;
    ctrl.adjust(strength: 0, duration: 9900);
    await ctrl.pending;
    expect(ctrl.saved, isFalse);
    expect(ctrl.hold, 8000);
    expect(ctrl.intensity, 10);
    storage.offline = false;
    ctrl.zoom(500);
    await ctrl.pending;
    expect(ctrl.scale, 145);
    expect(ctrl.saved, isTrue);
    ctrl.zoom(1);
    expect(ctrl.scale, 66);
  });
  test('untrusted stored choices cannot change model targets', () async {
    final storage = MemoryStorage();
    storage.drafts[StudioControls.key] = jsonEncode({
      'pose': 'invalid',
      'scale': 500,
      'expression': 'invalid',
      'intensity': '70',
      'hold': -1,
    });
    final ctrl = StudioControls(storage);
    addTearDown(ctrl.dispose);
    await ctrl.restore();
    expect(ctrl.scale, 100);
    expect(ctrl.pose, 'nod');
    expect(ctrl.expression, 'neutral');
    expect(ctrl.hold, 2400);
    expect(ctrl.intensity, 70);
  });
  testWidgets(
    'preview light is temporary, composition and 108% zoom reopen and reset',
    (tester) async {
      final storage = MemoryStorage();
      final room = directorRoom(storage: storage);
      final d = Live2DDirectorController(room, chat: DirectorChat());
      addTearDown(room.dispose);
      addTearDown(d.dispose);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Future<void> mount() async {
        d.animation.ready = true;
        await tester.pumpWidget(
          MaterialApp(
            home: Live2DPage(
              controller: room,
              onGo: (_) {},
              loadNative: false,
              director: d,
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await mount();
      await tap(find.byTooltip('预览日景'));
      expect(find.byTooltip('预览夜景'), findsOneWidget);
      expect(storage.drafts[RoomDisplayController.key], isNull);
      await tap(find.byTooltip('放大模型'));
      expect(find.text('108%'), findsOneWidget);
      await tap(find.byKey(const Key('studio-smile')));
      expect(d.animation.queue.last['expression'], 'smile');
      await tap(find.byKey(const Key('studio-lean_left')));
      tester
          .widget<Slider>(find.byKey(const Key('studio-intensity')))
          .onChanged!(71);
      tester
          .widget<Slider>(find.byKey(const Key('studio-duration')))
          .onChanged!(2200);
      await tester.pumpAndSettle();
      await tap(find.byKey(const Key('studio-preview')));
      final step = d.animation.queue.last;
      expect(step['expression'], 'smile');
      expect(step['durationMs'], 2200);
      expect(
        (step['behaviorActions'] as List).first,
        containsPair('type', 'lean_left'),
      );
      expect(step['intensity'], closeTo(.71, .0001));
      expect(jsonDecode(storage.drafts[StudioControls.key]!), {
        'scale': 108,
        'expression': 'smile',
        'pose': 'lean_left',
        'intensity': 71,
        'hold': 2200,
      });
      await tester.pumpWidget(const SizedBox());
      await mount();
      expect(find.byTooltip('预览日景'), findsOneWidget);
      expect(find.text('108%'), findsOneWidget);
      expect(find.text('71%'), findsOneWidget);
      expect(find.text('2.2 秒'), findsOneWidget);
      expect(
        tester
            .widget<CharacterStage>(find.byType(CharacterStage))
            .rehearsalScale,
        1.08,
      );
      await tap(find.byTooltip('复位模型'));
      expect(find.text('100%'), findsOneWidget);
      await tap(find.byKey(const Key('live2d-first-action')));
      expect(find.text('点头指令已发送'), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
