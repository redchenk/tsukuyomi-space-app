import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:image/image.dart' as im;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsukuyomi_space_app/core/models.dart';
import 'package:tsukuyomi_space_app/core/site_client.dart';
import 'package:tsukuyomi_space_app/features/pixel/pixel_document.dart';
import 'package:tsukuyomi_space_app/features/pixel/pixel_page.dart';
import 'package:tsukuyomi_space_app/features/pixel/pixel_image.dart';
import 'package:tsukuyomi_space_app/features/pixel/pixel_session.dart';
import 'package:tsukuyomi_space_app/features/room/room_controller.dart';

import 'support/fakes.dart';

class PixelApi extends FakeSite implements SiteDataService {
  final calls = <(String, String, Map<String, dynamic>?)>[];
  Completer<Map<String, dynamic>>? pending, pendingEdit;
  Map<String, dynamic> artwork = {
    ...PixelDocument().snapshot.toJson(),
    'id': 'a',
    'title': '月',
    'author_id': 'alice',
    'author': 'alice',
    'likes': 0,
    'viewer_liked': false,
  };
  @override
  Future<Map<String, dynamic>> request(
    String site,
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    calls.add((method, path, body));
    if (pendingEdit != null && path.startsWith('/api/pixel-art/manage/')) {
      return pendingEdit!.future;
    }
    if (pending != null && method == 'POST') return pending!.future;
    if (method == 'GET' &&
        (path.contains('/gallery?') || path.contains('/manage?'))) {
      return {
        'data': [artwork],
        'pagination': {'total': 25},
      };
    }
    if (path.endsWith('/like')) {
      artwork = {
        ...artwork,
        'viewer_liked': method == 'POST',
        'likes': method == 'POST' ? 1 : 0,
      };
      return {'data': artwork};
    }
    if (method == 'POST' || method == 'PUT') {
      artwork = {...artwork, ...?body};
      return {'data': artwork};
    }
    return {'data': artwork};
  }
}

class _FailDraft extends MemoryStorage {
  bool fail = true;
  @override
  Future<void> saveDraft(String scope, String value) async {
    if (fail && scope.startsWith('pixel-draft:')) {
      throw const ApiFailure('out of space');
    }
    await super.saveDraft(scope, value);
  }
}

void main() {
  Future<RoomController> controller(
    MemoryStorage storage,
    PixelApi api, {
    bool signed = false,
  }) async {
    final c = RoomController(
      storage: storage,
      chat: FakeChat(),
      site: api,
      voice: SilentVoice(),
    );
    await c.initialize();
    if (signed) c.account = const Account('alice', 'alice');
    addTearDown(c.dispose);
    return c;
  }

  test('all example cells come from the 192x108 website PNG and viewing it leaves no draft', () async {
    final storage = MemoryStorage();
    final c = await controller(storage, PixelApi());
    final session = PixelSession(c);
    await session.initialize('/pixel');
    final doc = session.document;
    expect(session.initialArt, isTrue);
    expect(session.title, '月光小屋');
    expect(doc.paintedCount, 192 * 108);
    expect(doc.canUndo, isFalse);
    final original = im.decodePng(
      File('assets/edition/pixel/moon-house.png').readAsBytesSync(),
    )!;
    expect((doc.width, doc.height), (original.width, original.height));
    final colors = doc.palette
        .map((v) => int.parse(v.substring(1), radix: 16))
        .toList();
    for (final cell in original) {
      final rgb = cell.r.toInt() << 16 | cell.g.toInt() << 8 | cell.b.toInt();
      if (colors[doc.pixels[cell.y * doc.width + cell.x]] != rgb) {
        fail('Wrong color at ${cell.x} ${cell.y}');
      }
    }
    doc.chooseColor(7);
    doc.configureBrush(size: 6);
    session.dispose();
    await Future<void>.delayed(Duration.zero);
    expect(storage.drafts.containsKey(session.draftKey), isFalse);
  });
  test('intentional blank and explicit example save survive reopen, previews do not displace local drafts', () async {
    final storage = MemoryStorage();
    final c = await controller(storage, PixelApi());
    final first = PixelSession(c);
    await first.initialize('/pixel');
    first.newCanvas(64, 36);
    expect(first.document.palette, pixelPresetPalette);
    expect(first.document.canUndo, isTrue);
    expect(first.title, isEmpty);
    await first.saveDraft(explicit: false);
    first.dispose();
    final next = PixelSession(c);
    await next.initialize('/pixel');
    expect(next.initialArt, isFalse);
    expect(next.document.width, 64);
    expect(next.document.paintedCount, 0);
    next.example();
    await next.saveDraft();
    next.dispose();
    final restored = PixelSession(c);
    addTearDown(restored.dispose);
    await restored.initialize('/pixel');
    expect(restored.title, '月光小屋');
    expect(restored.document.paintedCount, 192 * 108);
    expect(restored.initialArt, isFalse);
  });
  test('only a verified edit fetch may update a post, including when legacy drafts name an id', () async {
    final storage = MemoryStorage(), api = PixelApi();
    final c = await controller(storage, api, signed: true);
    final edit = PixelSession(c);
    await edit.initialize('/pixel?edit=a');
    expect(edit.editingId, 'a');
    expect(edit.title, '月');
    edit.dispose();
    final raw =
        jsonDecode(storage.drafts[edit.draftKey]!) as Map<String, dynamic>;
    storage.drafts[edit.draftKey] = jsonEncode({...raw, 'editingId': 'a'});
    final restored = PixelSession(c);
    addTearDown(restored.dispose);
    await restored.initialize('/pixel');
    expect(restored.editingId, isNull);
    restored.document.beginStroke(0, 0);
    restored.document.endStroke();
    expect(await restored.publish(), isTrue);
    expect(api.calls.last.$1, 'POST');
  });
  test(
    'a delayed edit and a delayed publish never discard the current drawing',
    () async {
      final api = PixelApi()..pendingEdit = Completer();
      final c = await controller(MemoryStorage(), api, signed: true);
      final s = PixelSession(c);
      addTearDown(s.dispose);
      final loading = s.initialize('/pixel?edit=a');
      s.newCanvas(32, 18);
      s.document.beginStroke(2, 2);
      s.document.endStroke();
      s.updateDetails('新画', '第一版');
      api.pendingEdit!.complete({'data': api.artwork});
      await loading;
      expect(s.editingId, isNull);
      expect(s.document.width, 32);
      api.pending = Completer();
      final sending = s.publish();
      s.updateDetails('新画修订', '第二版');
      api.pending!.complete({'data': api.artwork});
      expect(await sending, isTrue);
      expect(s.title, '新画修订');
      expect(s.description, '第二版');
      expect(s.unsaved, isTrue);
    },
  );
  test(
    'signing in to post the guest canvas preserves a different account draft',
    () async {
      final storage = MemoryStorage(), api = PixelApi();
      final c = await controller(storage, api);
      final s = PixelSession(c);
      addTearDown(s.dispose);
      await s.initialize('/pixel');
      final guest = s.draftKey,
          account = guest.replaceFirst(RegExp(r'guest$'), 'alice');
      storage.drafts[account] = 'untouched';
      s.newCanvas(48, 27);
      s.updateDetails('访客作品', '');
      s.document.beginStroke(0, 0);
      s.document.endStroke();
      s.keepVisibleDraftForLogin();
      await c.login('alice', 'development-only');
      expect(s.title, '访客作品');
      expect(s.draftKey, guest);
      await s.saveDraft();
      expect(storage.drafts[account], 'untouched');
      expect(await s.publish(), isTrue);
      expect(api.calls.last.$3!['title'], '访客作品');
      expect(storage.drafts[account], 'untouched');
    },
  );
  test('failed local writes are visible and recover on retry', () async {
    final storage = _FailDraft();
    final c = await controller(storage, PixelApi());
    final s = PixelSession(c);
    addTearDown(s.dispose);
    await s.initialize('/pixel');
    await s.saveDraft();
    expect(s.draftSaveFailed, isTrue);
    expect(s.unsaved, isTrue);
    storage.fail = false;
    await s.saveDraft();
    expect(s.draftSaveFailed, isFalse);
    expect(s.draftSaved, isTrue);
    expect(s.notice, isEmpty);
  });
  test('eyedropper samples a stroke or its background without painting and restores the tool', () {
    final doc = PixelDocument();
    addTearDown(doc.dispose);
    doc.brushSize = 8;
    doc.beginStroke(14, 14);
    doc.endStroke();
    expect(doc.paintedCount, 64);
    doc.chooseColor(0);
    doc.chooseTool(PixelTool.eraser);
    doc.chooseTool(PixelTool.picker);
    doc.beginStroke(14, 14);
    doc.endStroke();
    expect(doc.selected, 3);
    expect(doc.tool, PixelTool.eraser);
    doc.chooseTool(PixelTool.picker);
    doc.beginStroke(0, 0);
    doc.endStroke();
    expect(doc.palette[doc.selected], doc.background);
    expect(doc.paintedCount, 64);
    doc.undo();
    expect(doc.paintedCount, 0);
  });
  test('192×108 indexed canvas preserves continuous strokes and one undo per stroke', () {
    final doc = PixelDocument();
    addTearDown(doc.dispose);
    expect((doc.width, doc.height), (192, 108));
    expect(doc.pixels, hasLength(20736));
    doc.beginStroke(2, 3);
    doc.continueStroke(20, 3);
    doc.endStroke();
    for (var x = 2; x <= 20; x++) {
      expect(doc.pixels[3 * 192 + x], 3);
    }
    expect(doc.paintedCount, 19);
    doc.undo();
    expect(doc.paintedCount, 0);
    doc.redo();
    expect(doc.paintedCount, 19);
  });
  test('fill stays inside connected boundary; eraser is transparent and reversible', () {
    final doc = PixelDocument();
    addTearDown(doc.dispose);
    doc.resize(32, 18);
    doc.beginStroke(4, 0);
    doc.continueStroke(4, 17);
    doc.endStroke();
    doc.chooseTool(PixelTool.fill);
    doc.chooseColor(5);
    doc.beginStroke(0, 0);
    expect(doc.pixels[0], 5);
    expect(doc.pixels[4], 3);
    expect(doc.pixels[5], -1);
    doc.chooseTool(PixelTool.eraser);
    doc.beginStroke(4, 8);
    doc.endStroke();
    expect(doc.pixels[8 * 32 + 4], -1);
    doc.undo();
    expect(doc.pixels[8 * 32 + 4], 3);
  });
  test('pressure brush clamps edges and fill never wraps between rows', () {
    final doc = PixelDocument();
    addTearDown(doc.dispose);
    doc.brushSize = 4;
    doc.beginStroke(0, 0, pen: true, pressure: 1);
    doc.endStroke();
    expect(doc.pixels.last, -1);
    expect(doc.paintedCount, 16);
    expect(doc.cellIndex(-1, 0), isNull);
    expect(doc.cellIndex(192, 0), isNull);
  });
  test('palette, background and dimensions participate in undo history', () {
    final doc = PixelDocument();
    addTearDown(doc.dispose);
    doc.setBackground('#172033');
    doc.resize(32, 18);
    doc.undo();
    expect((doc.width, doc.height), (192, 108));
    expect(doc.background, '#172033');
    doc.undo();
    expect(doc.background, '#ffffff');
    for (var i = 0; i < 52; i++) {
      doc.addColor('#${(0x100000 + i).toRadixString(16)}');
    }
    expect(doc.palette, hasLength(64));
    expect(() => doc.addColor('#fffffe'), throwsA(isA<ApiFailure>()));
  });
  test(
    'RGBA import quantizes channels, preserves transparency and is undoable',
    () {
      final doc = PixelDocument();
      addTearDown(doc.dispose);
      doc.resize(32, 18);
      final bytes = Uint8List(32 * 18 * 4);
      bytes.setRange(0, 8, [255, 10, 50, 255, 250, 0, 0, 10]);
      doc.importRgba(bytes);
      expect(doc.palette[doc.pixels.first], '#ff0040');
      expect(doc.pixels[1], -1);
      expect(doc.palette.length, lessThanOrEqualTo(44));
      doc.undo();
      expect(doc.paintedCount, 0);
    },
  );
  test(
    'malformed or hostile snapshots cannot corrupt palette-index rendering',
    () {
      final valid = PixelDocument().snapshot.toJson();
      expect(
        () => PixelSnapshot.fromJson({...valid, 'width': 100000}),
        throwsA(isA<ApiFailure>()),
      );
      expect(
        () => PixelSnapshot.fromJson({
          ...valid,
          'pixels': [1],
        }),
        throwsA(isA<ApiFailure>()),
      );
      expect(
        () => PixelSnapshot.fromJson({
          ...valid,
          'palette': ['red', 'blue'],
        }),
        throwsA(isA<ApiFailure>()),
      );
    },
  );
  test(
    'publish, update, like and gallery pagination use original API contracts',
    () async {
      final api = PixelApi();
      final c = RoomController(
        storage: MemoryStorage(),
        chat: FakeChat(),
        site: api,
        voice: SilentVoice(),
      );
      await c.initialize();
      c.account = const Account('alice', 'alice');
      final session = PixelSession(c);
      addTearDown(session.dispose);
      addTearDown(c.dispose);
      await session.loadGallery(nextPage: 2);
      expect(
        api.calls.last.$2,
        '/api/pixel-art/gallery?sort=latest&limit=12&offset=12',
      );
      expect(session.totalPages, 3);
      session.document.beginStroke(1, 1);
      session.document.endStroke();
      session.title = '月';
      session.description = '星光';
      expect(await session.publish(), true);
      final posted = api.calls.last;
      expect(posted.$1, 'POST');
      expect(posted.$2, '/api/pixel-art');
      expect(posted.$3!['pixels'], hasLength(20736));
      expect(posted.$3!['width'], 192);
      expect(posted.$3!['height'], 108);
      await session.editArtwork('a');
      session.title = '新月';
      await session.publish();
      expect(api.calls.last.$1, 'PUT');
      expect(api.calls.last.$2, '/api/pixel-art/a');
      await session.like(api.artwork);
      expect(api.calls.last.$2, '/api/pixel-art/a/like');
      await session.like(api.artwork);
      expect(api.calls.last.$1, 'DELETE');
      expect(api.artwork['likes'], 0);
    },
  );
  test(
    'draft restores artwork and details without using secret storage',
    () async {
      final storage = MemoryStorage();
      final c = RoomController(
        storage: storage,
        chat: FakeChat(),
        site: PixelApi(),
        voice: SilentVoice(),
      );
      await c.initialize();
      addTearDown(c.dispose);
      final first = PixelSession(c);
      first.document.moonExample();
      first.title = '本机草稿';
      await first.saveDraft();
      first.dispose();
      final restored = PixelSession(c);
      addTearDown(restored.dispose);
      await restored.restoreDraft();
      expect(restored.document.paintedCount, greaterThan(0));
      expect(restored.title, '本机草稿');
      expect(storage.secrets, isEmpty);
    },
  );
  testWidgets('two and three finger taps undo and redo without stray pixels', (
    tester,
  ) async {
    final c = RoomController(
      storage: MemoryStorage(),
      chat: FakeChat(),
      site: PixelApi(),
      voice: SilentVoice(),
    );
    await c.initialize();
    final blank = PixelSession(c)..newCanvas(192, 108);
    await blank.saveDraft();
    blank.dispose();
    await tester.pumpWidget(
      MaterialApp(
        home: PixelPage(controller: c, onGo: (_) {}),
      ),
    );
    await tester.pumpAndSettle();
    final canvas = find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter is PixelPainter,
    );
    final center = tester.getCenter(canvas);
    int painted() =>
        (tester.widget<CustomPaint>(canvas).painter! as PixelPainter)
            .snapshot
            .pixels
            .where((v) => v >= 0)
            .length;
    await tester.tapAt(center);
    await tester.pump();
    expect(painted(), 1);
    Future<void> fingers(int count) async {
      final touches = <TestGesture>[];
      for (var i = 0; i < count; i++) {
        touches.add(
          await tester.startGesture(
            center + Offset(15.0 * i, 10),
            pointer: 20 + i,
          ),
        );
      }
      for (final touch in touches) {
        await touch.up();
      }
      await tester.pump();
    }

    await fingers(2);
    expect(painted(), 0);
    await fingers(3);
    expect(painted(), 1);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });
  testWidgets(
    'compact dark studio fits and zooms below one, mobile controls can change custom ink',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final c = await controller(MemoryStorage(), PixelApi());
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: PixelPage(controller: c, onGo: (_) {}),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('25%'), findsOneWidget);
      await tester.tap(find.byTooltip('缩放 +'));
      await tester.pumpAndSettle();
      expect(find.text('33%'), findsOneWidget);
      await tester.tap(find.byTooltip('适应屏幕'));
      await tester.pumpAndSettle();
      expect(find.text('25%'), findsOneWidget);
      await tester.tap(find.byTooltip('前景色（画笔颜色）'));
      await tester.pumpAndSettle();
      expect(find.byType(TabBar), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, '#CC40A1');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('存入色板').first);
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(18, 65));
      await tester.pumpAndSettle();
      expect(find.byTooltip('#CC40A1'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  for (final width in [320.0, 390.0, 1280.0]) {
    testWidgets('pixel native tools and publish form fit width $width', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(Size(width, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final c = RoomController(
        storage: MemoryStorage(),
        chat: FakeChat(),
        site: PixelApi(),
        voice: SilentVoice(),
      );
      await c.initialize();
      await tester.pumpWidget(
        MaterialApp(
          home: PixelPage(controller: c, onGo: (_) {}),
        ),
      );
      await tester.pumpAndSettle();
      for (final tool in PixelTool.values) {
        final button = find.byKey(ValueKey('pixel-tool-${tool.name}'));
        expect(button, findsOneWidget);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(tester.widget<IconButton>(button).isSelected, isTrue);
      }
      await tester.tap(find.byIcon(Icons.more_horiz).last);
      await tester.pumpAndSettle();
      expect(find.textContaining('PNG'), findsWidgets);
      if (width <= 760) {
        expect(
          find.byKey(const ValueKey('pixel-actual-pixels')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('pixel-focus')));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.fullscreen_exit));
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.more_horiz), findsWidgets);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });
  }
}
