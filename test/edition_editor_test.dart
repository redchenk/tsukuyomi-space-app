import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsukuyomi_space_app/core/models.dart';
import 'package:tsukuyomi_space_app/core/article_categories.dart';
import 'package:tsukuyomi_space_app/core/site_client.dart';
import 'package:tsukuyomi_space_app/features/room/room_controller.dart';
import 'package:tsukuyomi_space_app/features/site/editor_page.dart';
import 'package:tsukuyomi_space_app/features/site/native_article_editor.dart';

import 'support/fakes.dart';

class _Api extends FakeSite implements SiteDataService {
  bool enabled = true;
  bool? automatic;
  String remote = '站点正文';
  final submitted = <Map<String, dynamic>>[];
  Completer<void>? gate;

  @override
  Future<Map<String, dynamic>> request(
    String site,
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    if (method != 'GET') {
      submitted.add(Map.of(body!));
      await gate?.future;
      return {
        'success': true,
        'data': {'id': 9},
      };
    }
    final data = switch (path) {
      '/api/content-analysis/status' => {'enabled': enabled},
      '/api/content-analysis/items/article/9' =>
        automatic == null
            ? throw const ApiFailure('unavailable')
            : {'automatic': automatic},
      '/api/user/profile' => {'role': 'user'},
      '/api/article-categories' => [
        {'name': '其他'},
        {'name': '技术'},
        {'name': '公告'},
      ],
      '/api/user/articles/9' => {
        'title': '站点文章',
        'content': remote,
        'category': '技术',
      },
      _ => [],
    };
    return {'success': true, 'data': data};
  }
}

Future<RoomController> _roomFor(_Api api) async {
  final room = RoomController(
    storage: MemoryStorage(),
    site: api,
    chat: FakeChat(),
    voice: SilentVoice(),
  );
  await room.initialize();
  await room.login('alice', 'demo');
  addTearDown(room.dispose);
  return room;
}

Future<NativeArticleEditor> desk(
  RoomController c, [
  String path = '/editor',
]) async {
  final form = NativeArticleEditor(c, path);
  addTearDown(form.dispose);
  await form.initialize();
  return form;
}

class _VersionedApi extends _Api {
  final watched = <String>[];
  final replies = <Completer<Map<String, dynamic>>>[];
  bool snapshotNow = true;
  Map<String, dynamic> snapshot(int revision, String name) => {
    'revision': '$revision',
    'data': [
      {'name': '其他'},
      {'name': name},
      {'name': '公告'},
    ],
  };
  @override
  Future<Map<String, dynamic>> request(
    String site,
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    if (path.startsWith('/api/article-categories')) {
      if (snapshotNow && path == '/api/article-categories') {
        return snapshot(11, '技术');
      }
      watched.add(path);
      final response = Completer<Map<String, dynamic>>();
      replies.add(response);
      return response.future;
    }
    return super.request(site, method, path, body);
  }
}

void main() {
  testWidgets(
    'removed article category changes fallback without replacing the draft',
    (tester) async {
      final api = _VersionedApi()..enabled = false;
      final room = await _roomFor(api);
      final form = NativeArticleEditor(room, '/editor?id=9')
        ..categoriesVisible = true;
      try {
        await form.initialize();
        expect(form.fields['category'], '技术');
        form.change('content', '草稿不能丢');
        await tester.pump(const Duration(milliseconds: 799));
        expect(api.watched, isEmpty);
        await tester.pump(const Duration(milliseconds: 1));
        expect(api.watched.single, endsWith('changes?revision=11'));
        api.replies.single.complete(api.snapshot(12, '翻译'));
        await tester.pump();
        expect(form.fields['category'], '其他');
        expect(form.allowedCategories.map((e) => e['name']), ['其他', '翻译']);
        expect(form.fields['content'], '草稿不能丢');
        expect(form.dirty, isTrue);
        await tester.pump(const Duration(milliseconds: 100));
        form.categoriesVisible = false;
        api.replies.last.complete(api.snapshot(13, '旧响应'));
        await tester.pump();
        expect(form.allowedCategories.last['name'], '翻译');
        form.categoriesVisible = true;
        await tester.pump();
        expect(api.watched.last, endsWith('changes?revision=12'));
      } finally {
        form.dispose();
      }
    },
  );
  testWidgets(
    'poll failure reloads the category snapshot and ignores old revisions',
    (tester) async {
      final api = _VersionedApi()..snapshotNow = false;
      final changes = <String>[];
      final watch = ArticleCategoryWatch((rows) => changes.add(rows[1]['name']))
        ..visible = true;
      try {
        const site = 'https://local.example';
        watch.seed(api, site, api.snapshot(7, '旧分类'));
        await tester.pump(const Duration(milliseconds: 800));
        api.replies.single.completeError(const ApiFailure('offline'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(api.watched.last, '/api/article-categories');
        api.replies.last.complete(api.snapshot(15, '翻译'));
        await tester.pump();
        expect(changes, ['翻译']);
        expect(watch.seed(api, site, api.snapshot(8, '过期'))[1]['name'], '翻译');
        await tester.pump(const Duration(milliseconds: 800));
        expect(api.watched.last, endsWith('changes?revision=15'));
        watch.visible = false;
        api.replies.last.complete(api.snapshot(16, '晚到'));
        await tester.pump(const Duration(seconds: 4));
        expect(changes, ['翻译']);
        expect(api.watched, hasLength(3));
      } finally {
        watch.dispose();
      }
    },
  );
  test('automatic publishing respects an explicit choice and serializes rapid submits', () async {
    final api = _Api()..gate = Completer();
    final c = await _roomFor(api);
    final a = await desk(c);
    expect(a.automatic, isTrue);
    expect(a.fields['category'], '');
    a.replaceFields({'title': ' 沿湖畔/手记 ', 'content': 'a', 'excerpt': 'b'});
    expect(a.exportName, '沿湖畔-手记.md');
    expect(a.exportText, contains('> b\n\na'));
    final result = a.submit();
    expect(await a.submit(), isNull);
    api.gate!.complete();
    expect(await result, isNotNull);
    expect(api.submitted.single['category'], '');
    expect(a.notice, contains('AI'));
    expect(await a.submit(), isNull);
    final b = await desk(c);
    b.replaceFields({'title': '笔记', 'content': '文字', 'category': '技术'});
    await b.submit();
    expect(api.submitted.last['category'], '技术');
  });
  test(
    'a failed optional read keeps the previous classification intact',
    () async {
      final api = _Api();
      final c = await _roomFor(api);
      final a = await desk(c, '/editor?id=9');
      expect(a.fields['category'], '技术');
      a.change('excerpt', '修改摘要');
      await a.submit();
      expect(api.submitted.single, isNot(contains('category')));
      api.automatic = true;
      final b = await desk(c, '/editor?id=9');
      expect(b.fields['category'], '');
      b.change('category', '其他');
      await b.submit();
      expect(api.submitted.last['category'], '其他');
    },
  );
  test('a second draft cannot silently overwrite the first and history does not follow logins', () async {
    final c = await _roomFor(_Api());
    final one = await desk(c), two = await desk(c);
    one.change('title', '我的第一稿');
    two.change('title', '另一个窗口');
    final writes = await Future.wait([one.saveDraft(), two.saveDraft()]);
    expect(writes, [true, false]);
    expect(two.draftConflict, isTrue);
    expect(two.exportText, contains('另一个窗口'));
    expect(await c.storage.draft(one.draftKey), contains('我的第一稿'));
    await c.logout();
    await c.login('bob', 'demo');
    await two.initialize();
    expect(two.canUndo, isFalse);
    expect(two.exportText, isEmpty);
    expect(two.draftConflict, isFalse);
  });
  test('a newer remote revision is shown first and a stale draft is recoverable on request', () async {
    final api = _Api();
    final c = await _roomFor(api);
    final one = await desk(c, '/editor?id=9');
    one.change('content', '旧版草稿');
    expect(await one.saveDraft(), isTrue);
    api.remote = '新版正文';
    final two = await desk(c, '/editor?id=9');
    expect(two.fields['content'], '新版正文');
    expect(two.hasPreviousDraft, isTrue);
    two.restorePreviousDraft();
    expect(two.fields['content'], '旧版草稿');
    two.moveHistory();
    expect(two.fields['content'], '新版正文');
  });
  testWidgets(
    'keyboard history, split resize and keyboard save apply to the whole article',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final c = await _roomFor(_Api());
      final e = NativeArticleEditor(c, '/editor');
      addTearDown(e.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: EditorPage(
            controller: c,
            editor: e,
            onGo: (_) {},
            path: '/editor',
          ),
        ),
      );
      await tester.pumpAndSettle();
      final handle = find.byKey(const Key('editor-resize'));
      final x = tester.getCenter(handle).dx;
      await tester.drag(handle, const Offset(110, 0));
      await tester.pumpAndSettle();
      expect(tester.getCenter(handle).dx, greaterThan(x));
      await tester.enterText(find.byKey(const ValueKey('editor-title')), '晚风');
      await tester.enterText(
        find.byKey(const ValueKey('editor-content')),
        '湖畔',
      );
      await tester.pump();
      Future<void> chord(LogicalKeyboardKey key) async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(key);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
      }

      await chord(LogicalKeyboardKey.keyZ);
      expect(e.fields['content'], '');
      expect(e.fields['title'], '晚风');
      await chord(LogicalKeyboardKey.keyY);
      expect(e.fields['content'], '湖畔');
      await chord(LogicalKeyboardKey.keyS);
      expect(await c.storage.draft(e.draftKey), contains('湖畔'));
      expect(tester.takeException(), isNull);
    },
  );
}
