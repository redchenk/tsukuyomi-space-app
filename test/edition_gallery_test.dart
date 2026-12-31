import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as image;
import 'package:flutter_test/flutter_test.dart';
import 'package:tsukuyomi_space_app/core/models.dart';
import 'package:tsukuyomi_space_app/features/site/asset_library_page.dart';
import 'package:tsukuyomi_space_app/features/site/edition_actions.dart';
import 'package:tsukuyomi_space_app/features/site/gallery_discussion.dart';

import 'hub_page_test.dart' show HubSite, controller;

Map<String, dynamic> _ok(dynamic data) => {'success': true, 'data': data};
Map<String, dynamic> _asset(String id) => {
  'id': id,
  'owner_id': 'writer',
  'metadata': {'title': '画布$id', 'category': 'scene', 'categorySource': 'auto'},
};
Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'desktop drops validate the first item, require confirmation and stay with their account',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      try {
        final writes = <String>[];
        final site = HubSite((m, path, b) async {
          if (m != 'GET') writes.add('$m $path');
          return _ok(switch (Uri.parse(path).path) {
            '/api/user/profile' => {'role': 'user'},
            '/api/assets/gallery' => {
              'assets': [_asset('mine')],
            },
            '/api/content-analysis/status' => {'enabled': true},
            _ => [],
          });
        });
        final c = await controller(site);
        addTearDown(c.dispose);
        c.account = const Account('writer', 'writer');
        await tester.pumpWidget(
          MaterialApp(
            home: AssetLibraryPage(
              controller: c,
              path: '/gallery/manage',
              gallery: true,
              onGo: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        final drop = tester
            .widget<DropTarget>(find.byType(DropTarget))
            .onDragDone!;
        final png = DropItemFile.fromData(
          image.encodePng(image.Image(width: 18, height: 18)),
          mimeType: 'image/png',
          lastModified: DateTime.utc(2026),
          path: 'example.png',
        );
        final txt = DropItemFile.fromData(
          Uint8List.fromList([65]),
          mimeType: 'text/plain',
          lastModified: DateTime.utc(2026),
          path: 'example.txt',
        );
        DropDoneDetails event(List<DropItem> files) => DropDoneDetails(
          files: files,
          globalPosition: Offset.zero,
          localPosition: Offset.zero,
        );
        drop(event([txt, png]));
        await tester.pumpAndSettle();
        expect(find.textContaining('请选择图片文件'), findsOneWidget);
        const submit = Key('gallery-art-submit');
        expect(find.byKey(submit), findsNothing);
        await tester.runAsync(() async {
          drop(event([png, txt]));
          drop(event([png]));
        });
        for (var i = 0; i < 100 && find.byKey(submit).evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 40));
        }
        await tester.pumpAndSettle();
        expect(find.byKey(submit), findsOneWidget);
        expect(find.byType(DropTarget), findsOneWidget);
        expect(
          tester.widget<DropTarget>(find.byType(DropTarget)).enable,
          isFalse,
        );
        await _tap(tester, find.byTooltip('关闭').last);
        // Give the platform codec's real event loop a chance to finish
        // the dialog Future before checking whether the target re-enabled.
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pumpAndSettle();
        expect(find.byKey(submit), findsNothing);
        expect(writes, isEmpty);
        expect(
          tester.widget<DropTarget>(find.byType(DropTarget)).enable,
          isTrue,
        );
        await c.logout();
        await tester.pumpAndSettle();
        drop(event([txt]));
        await tester.pumpAndSettle();
        expect(find.textContaining('请选择图片文件'), findsNothing);
        expect(find.byKey(submit), findsNothing);
        expect(tester.takeException(), isNull);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );
  test('a retry reuses only the original comment request ID and never crosses accounts', () async {
    final bodies = <Map<String, dynamic>>[];
    final site = HubSite((m, p, b) async {
      bodies.add(b!);
      if (bodies.length <= 3) throw const ApiFailure('offline');
      return _ok({
        'item': {'id': 1, 'status': 'approved'},
        'total': 1,
      });
    });
    final c = await controller(site);
    addTearDown(c.dispose);
    c.account = const Account('writer', 'writer');
    final draft = PhotoDraft()..text = '试写';
    addTearDown(draft.dispose);
    final owner = EditionSession(c);
    const path = '/api/assets/gallery/photo/comments';
    await draft.send(owner, path);
    await draft.send(owner, path);
    expect(bodies[0]['request_id'], isNotEmpty);
    expect(bodies[0], bodies[1]);
    draft.target({'id': 7});
    await draft.send(owner, path);
    expect(bodies[2]['request_id'], isNot(bodies[0]['request_id']));
    expect(bodies[2]['reply_to_id'], 7);
    c.account = const Account('someone', 'another');
    await draft.send(owner, path);
    expect(bodies, hasLength(3));
    expect(draft.text, '试写');
  });
  testWidgets(
    'a linked picture outside page 1 locates the anchor once and can reply, delete and bookmark',
    (tester) async {
      final bodies = <Map<String, dynamic>?>[];
      final root = {
        'id': 42,
        'user_id': 'u',
        'username': 'poster',
        'content': '指定的一条评论',
        'status': 'approved',
        'like_count': 0,
      };
      final site = HubSite((m, path, b) async {
        final u = Uri.parse(path);
        if (m != 'GET') bodies.add(b);
        return _ok(switch ((m, u.path)) {
          ('GET', '/api/assets/gallery') => {
            'assets': [_asset('cover')],
          },
          ('GET', '/api/assets/gallery/linked') => _asset('linked'),
          ('GET', '/api/assets/gallery-likes') => [
            for (final id in u.queryParameters['ids']!.split(','))
              {
                'id': id,
                'viewer_liked': false,
                'viewer_bookmarked': false,
                'like_count': 0,
              },
          ],
          ('GET', '/api/assets/gallery/linked/comments') => {
            'anchor': root,
            'items': [root],
            'total': 1,
          },
          ('POST', '/api/assets/gallery/linked/comments') => {
            'item': {
              'id': 79,
              'user_id': 'writer',
              'username': 'writer',
              'content': b!['content'],
              'status': 'approved',
            },
            'total': 2,
          },
          ('DELETE', '/api/assets/gallery/linked/comments/79') => {'total': 1},
          ('POST', '/api/assets/gallery/linked/bookmark') => {
            'viewer_bookmarked': true,
          },
          ('GET', '/api/content-analysis/status') => {'enabled': false},
          _ => [],
        });
      });
      final c = await controller(site);
      addTearDown(c.dispose);
      c.account = const Account('writer', 'writer');
      await tester.pumpWidget(
        MaterialApp(
          home: AssetLibraryPage(
            controller: c,
            path: '/gallery?image=linked&comment=42',
            gallery: true,
            onGo: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        site.calls,
        contains('GET /api/assets/gallery/linked/comments?anchor=42'),
      );
      expect(find.text('指定的一条评论'), findsOneWidget);
      await _tap(tester, find.text('回复'));
      await tester.enterText(
        find.byKey(const Key('gallery-comment-body')),
        '一条回复',
      );
      await tester.pumpAndSettle();
      await _tap(tester, find.text('发表回复'));
      expect(bodies.first!['reply_to_id'], 42);
      expect(find.text('一条回复'), findsOneWidget);
      await _tap(tester, find.text('删除'));
      expect(
        site.calls,
        isNot(contains('DELETE /api/assets/gallery/linked/comments/79')),
      );
      await _tap(tester, find.text('确认删除'));
      expect(
        site.calls,
        contains('DELETE /api/assets/gallery/linked/comments/79'),
      );
      expect(find.text('一条回复'), findsNothing);
      await _tap(tester, find.byTooltip('收藏图片').last);
      expect(site.calls, contains('POST /api/assets/gallery/linked/bookmark'));
      expect(find.byTooltip('取消收藏'), findsOneWidget);
      await c.logout();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('gallery-viewer')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'editing a caption preserves automatic classification and hiding retains the link warning',
    (tester) async {
      final posts = <String, Map<String, dynamic>>{};
      final site = HubSite((m, path, b) async {
        if (m == 'POST') posts[path] = b!;
        return _ok(switch (Uri.parse(path).path) {
          '/api/user/profile' => {'role': 'user'},
          '/api/assets/gallery' => {
            'assets': [_asset('mine')],
          },
          '/api/content-analysis/status' => {'enabled': true},
          _ => [],
        });
      });
      final c = await controller(site);
      addTearDown(c.dispose);
      c.account = const Account('writer', 'writer');
      await tester.pumpWidget(
        MaterialApp(
          home: AssetLibraryPage(
            controller: c,
            path: '/gallery/manage',
            gallery: true,
            onGo: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _tap(tester, find.byKey(const Key('gallery-edit-mine')));
      expect(find.text('自动分类'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('gallery-art-description')),
        '纸上的青空',
      );
      await tester.pumpAndSettle();
      await _tap(tester, find.byKey(const Key('gallery-art-submit')));
      expect(posts['/api/assets/gallery/mine/details'], {
        'title': '画布mine',
        'description': '纸上的青空',
      });
      await _tap(tester, find.byKey(const Key('gallery-listing-mine')));
      expect(posts['/api/assets/gallery/mine/listing'], {'listing': 'hidden'});
      expect(find.text('已从画廊隐藏，原图链接仍可访问。'), findsOneWidget);
      await _tap(tester, find.byKey(const Key('gallery-listing-mine')));
      expect(posts['/api/assets/gallery/mine/listing'], {'listing': 'listed'});
      expect(tester.takeException(), isNull);
    },
  );
}
