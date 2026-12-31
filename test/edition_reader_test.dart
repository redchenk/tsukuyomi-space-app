import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsukuyomi_space_app/features/site/edition_reader.dart';
import 'package:tsukuyomi_space_app/features/site/reader_photo.dart';

import 'support/fakes.dart';

void main() {
  test(
    'only unsigned artwork uses a supported server thumbnail resolution',
    () {
      for (final s in [
        '/api/assets/proxy/b/2?signature=iAmSigned',
        '/api/assets/local/hero.jpg#anchor',
        'https://e.example/assets/uploads/cat.png',
        '//e.example/assets/uploads/cat.png',
        '/api/assets/download/28',
        '/api/assets/proxy/',
        'data:image/jpeg;base64,AA==',
      ]) {
        expect(artworkPreview(s, 960), s);
      }
      for (final s in [
        '/api/assets/proxy/banner',
        '/api/assets/local/hero.jpg',
        '/assets/uploads/cat.png',
      ]) {
        expect(artworkPreview(s, 300), '$s?thumb=320');
        expect(artworkPreview(s, 550), '$s?thumb=640');
        expect(artworkPreview(s, 961), '$s?thumb=960');
        expect(artworkPreview(s, 1800, large: true), '$s?thumb=1200');
      }
    },
  );

  testWidgets(
    'reader stores bounded typography and restores after invalid data',
    (tester) async {
      final storage = MemoryStorage();
      expect(await readerPreferences(storage), readerDefaults);
      await storage.saveDraft('edition.reading.v1', '{"size":150,"serif":"a"}');
      expect(await readerPreferences(storage), readerDefaults);
      var value = readerDefaults;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => TextButton(
                onPressed: () => showReaderOptions(
                  ctx,
                  storage,
                  value,
                  '好久不见',
                  (val) => value = val,
                ),
                child: const Text('设置'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('设置'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('黑体'));
      for (var i = 0; i < 5; i++) {
        await tester.tap(find.byTooltip('增大字号'));
        await tester.pump();
      }
      expect(value, (size: 23, serif: false));
      Navigator.of(tester.element(find.text('黑体'))).pop();
      await tester.pumpAndSettle();
      expect(await readerPreferences(storage), value);
    },
  );

  testWidgets(
    'reader opens the unscaled original and offers keyboard zoom and close',
    (tester) async {
      final bytes = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReaderPhoto(
              source: '/api/assets/proxy/image',
              site: 'https://image.example',
              alt: '月光',
              inlineBytes: bytes,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(ReaderPhoto));
      await tester.pumpAndSettle();
      final controller = tester
          .widget<InteractiveViewer>(find.byType(InteractiveViewer))
          .transformationController!;
      expect(
        tester
            .widgetList<Image>(find.byType(Image))
            .any((w) => w.image is MemoryImage),
        isTrue,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.equal);
      await tester.pump();
      expect(controller.value.getMaxScaleOnAxis(), greaterThan(1));
      await tester.sendKeyEvent(LogicalKeyboardKey.digit0);
      await tester.pump();
      expect(controller.value.getMaxScaleOnAxis(), 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsNothing);
    },
  );
}
