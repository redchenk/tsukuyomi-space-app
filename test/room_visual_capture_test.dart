import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsukuyomi_space_app/features/room/room_controller.dart';
import 'package:tsukuyomi_space_app/main.dart';
import 'package:tsukuyomi_space_app/live2d/character_stage.dart';
import 'package:tsukuyomi_space_app/features/live2d/studio_controls.dart';
import 'package:tsukuyomi_live2d/tsukuyomi_live2d.dart';

import 'support/fakes.dart';
import 'support/site_capture_fonts.dart';

import 'package:tsukuyomi_space_app/core/models.dart';

// Opt-in local visual QA: real Cubism and system fonts, never Ahem screenshots.
// CI does not have the locally licensed model/SDK or macOS fonts.
void main() {
  testWidgets(
    'capture real studio expression and motion on mobile and desktop',
    (tester) async {
      await tester.runAsync(loadSiteCaptureFonts);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      for (final size in [const Size(1280, 900), const Size(390, 844)]) {
        tester.view.physicalSize = size;
        final storage = MemoryStorage();
        final rehearsal = StudioControls(storage);
        rehearsal.expression = 'smile';
        rehearsal.pose = 'lean_left';
        rehearsal.adjust(strength: 71, duration: 2200);
        await rehearsal.pending;
        rehearsal.dispose();
        final c = RoomController(
          storage: storage,
          chat: FakeChat(),
          site: FakeSite(),
          voice: SilentVoice(),
        );
        await c.initialize();
        final model = await tester.runAsync(() => loadLive2D());
        expect(model, isNotNull);
        await tester.pumpWidget(
          RepaintBoundary(
            key: const Key('capture'),
            child: TsukuyomiApp(
              controller: c,
              initialPath: '/live2d',
              modelLoader: () async => model!,
            ),
          ),
        );
        Future<void> frames(int n) async {
          for (var i = 0; i < n; i++) {
            await tester.pump(const Duration(milliseconds: 34));
          }
        }

        await tester.runAsync(
          () => Future<void>.delayed(const Duration(seconds: 1)),
        );
        await frames(2);
        final animation = tester
            .widget<CharacterStage>(find.byType(CharacterStage))
            .animation!;
        expect(animation.ready, isTrue);
        expect(animation.usesStudio, isTrue);
        await tester.runAsync(() async {
          for (final img in tester.widgetList<Image>(find.byType(Image))) {
            if (img.image is! NetworkImage) {
              await precacheImage(
                img.image,
                tester.element(find.byType(TsukuyomiApp)),
              );
            }
          }
        });
        await frames(8);
        final form = size.width > 860 ? 'desktop' : 'mobile';
        await _capture(tester, 'studio-$form');
        final before = Map.of(model!.parameterOverrides);
        final preview = find.byKey(const Key('studio-preview'));
        await tester.ensureVisible(preview);
        await frames(2);
        await tester.tap(preview);
        await frames(3);
        await tester.ensureVisible(find.byType(CharacterStage));
        await frames(16);
        final event = animation.history.first;
        expect(event['expression'], 'smile');
        expect(event['durationMs'], 2200);
        expect(
          (event['behaviorActions'] as List).first,
          containsPair('type', 'lean_left'),
        );
        expect(event['intensity'], closeTo(.71, .001));
        expect(
          model.parameterOverrides.entries.where(
            (e) => (e.value - (before[e.key] ?? 0)).abs() > .01,
          ),
          isNotEmpty,
        );
        expect(tester.takeException(), isNull);
        await _capture(tester, 'studio-motion-$form');
        await tester.tap(find.byTooltip('预览日景'));
        await tester.tap(find.byTooltip('放大模型'));
        await frames(3);
        expect(find.text('108%'), findsOneWidget);
        await tester.runAsync(() async {
          for (final img in tester.widgetList<Image>(find.byType(Image))) {
            if (img.image is! NetworkImage) {
              await precacheImage(
                img.image,
                tester.element(find.byType(TsukuyomiApp)),
              );
            }
          }
        });
        await frames(10);
        await _capture(tester, 'studio-day-$form');
        await tester.pumpWidget(const SizedBox.shrink());
        c.dispose();
      }
    },
    skip: !const bool.fromEnvironment('CAPTURE_UI'),
  );

  testWidgets('capture desktop and mobile Room with native model', (
    tester,
  ) async {
    await tester.runAsync(loadSiteCaptureFonts);
    final shadows = debugDisableShadows;
    debugDisableShadows = false;
    addTearDown(() => debugDisableShadows = shadows);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    for (final size in [const Size(1280, 900), const Size(390, 844)]) {
      final c = RoomController(
        storage: MemoryStorage()
          ..value = const RoomSettings(
            demo: false,
            llmUrl: 'https://api.openai.com/v1/chat/completions',
          ),
        chat: FakeChat(),
        site: FakeSite(),
        voice: SilentVoice(),
      );
      await c.initialize();
      final model = await tester.runAsync(() => loadLive2D());
      expect(model, isNotNull);
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        RepaintBoundary(
          key: const Key('capture'),
          child: TsukuyomiApp(controller: c, modelLoader: () async => model!),
        ),
      );
      // Asset decoding/native initialization run outside the test's fake clock.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(seconds: 1)),
      );
      await tester.pump(const Duration(milliseconds: 50));
      // Wait for the first Canvas raster and the new backdrop/brand assets.
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 650));
        for (final img in tester.widgetList<Image>(find.byType(Image))) {
          if (img.image is! NetworkImage) {
            await precacheImage(
              img.image,
              tester.element(find.byType(TsukuyomiApp)),
            );
          }
        }
      });
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 34));
      }
      final form = size.width > 860 ? 'desktop' : 'mobile';
      if (find.byKey(const Key('skip-moonlight-entry')).evaluate().isNotEmpty) {
        await _capture(tester, 'native-door-$form');
        await tester.pump(const Duration(milliseconds: 1500));
        await _capture(tester, 'native-entrance-$form');
        await tester.pump(const Duration(milliseconds: 1500));
        await tester.pump();
      }
      expect(tester.takeException(), isNull);
      await _capture(tester, 'native-room-$form');
      await tester.ensureVisible(find.byTooltip('稍后设置'));
      await tester.tap(find.byTooltip('稍后设置'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('room-quick-setup')), findsNothing);
      await _capture(tester, 'native-room-ready-$form');
      await tester.tap(
        size.width > 860 ? find.byTooltip('更多') : find.byTooltip('探索'),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      await _capture(tester, 'native-menu-$form');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      if (size.width > 860) {
        await tester.tap(find.byTooltip('Agent').first);
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.takeException(), isNull);
        await _capture(tester, 'native-agent-desktop');
        expect(
          await tester.binding.handleRequestAppExit(),
          ui.AppExitResponse.exit,
        );
      }
      await tester.pumpWidget(const SizedBox.shrink());
      c.dispose();
    }
    debugDisableShadows = shadows;
  }, skip: !const bool.fromEnvironment('CAPTURE_UI'));
}

Future<void> _capture(WidgetTester tester, String name) async {
  final boundary = tester.firstRenderObject<RenderRepaintBoundary>(
    find.byKey(const Key('capture')),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    const dir = String.fromEnvironment(
      'CAPTURE_DIR',
      defaultValue: 'artifacts/room-parity',
    );
    final file = File('$dir/$name.png');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}
