import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsukuyomi_space_app/features/site/edition_library.dart';
import 'package:tsukuyomi_space_app/features/site/site_widgets.dart';

import 'hub_page_test.dart' show HubSite, controller;

Map<String, dynamic> _library(int count, {int page = 1, String? title}) => {
  'success': true,
  'data': {
    'totals': {'saved': count, 'liked': 2, 'works': 1},
    'pages': 2,
    'page': page,
    'items': [
      if (title != null)
        {
          'kind': 'article',
          'id': 73,
          'title': title,
          'author_username': 'writer',
        },
    ],
  },
};

void main() {
  for (final width in [320.0, 402.0, 1280.0]) {
    testWidgets(
      'library adapts the identity, switches collections and discards a late page at $width',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = Size(width, 890);
        addTearDown(t.view.resetDevicePixelRatio);
        addTearDown(t.view.resetPhysicalSize);
        final next = Completer<Map<String, dynamic>>();
        final site = HubSite((method, path, body) async {
          if (path == '/api/user/library?tab=saved&page=2') return next.future;
          if (path.startsWith('/api/user/library')) return _library(13);
          return {'success': true, 'data': {}};
        });
        final c = await controller(site);
        addTearDown(c.dispose);
        await c.login('reader', 'test-only');
        final destinations = <String>[];
        await t.pumpWidget(
          MaterialApp(
            home: EditionLibraryPage(
              controller: c,
              path: '/mine',
              onGo: destinations.add,
            ),
          ),
        );
        await t.pumpAndSettle();
        final first = t.getRect(find.byKey(const Key('library-avatar')));
        final name = t.getRect(find.byKey(const Key('library-identity')));
        if (width < 680) {
          expect(name.top, greaterThan(first.bottom));
          expect(name.left, closeTo(first.left, 1));
        } else {
          expect(name.left, greaterThan(first.right));
        }
        expect(
          t
              .widget<SiteAvatar>(find.byKey(const Key('library-avatar')))
              .fushiFallback,
          isTrue,
        );
        expect(find.text('还没有收藏任何作品'), findsOneWidget);
        final pager = find.byTooltip('下一页');
        await t.ensureVisible(pager);
        await t.pumpAndSettle();
        await t.tap(pager);
        await t.pump();
        expect(site.calls, contains('GET /api/user/library?tab=saved&page=2'));
        await t.tap(find.byKey(const Key('library-count-works')));
        await t.pumpAndSettle();
        expect(site.calls, contains('GET /api/user/library?tab=works&page=1'));
        expect(find.text('还没有发布作品'), findsOneWidget);
        next.complete(_library(91, page: 2, title: '上一标签的过迟回应'));
        await t.pumpAndSettle();
        expect(find.text('91'), findsNothing);
        expect(find.text('上一标签的过迟回应'), findsNothing);
        await t.tap(find.text('画廊管理'));
        expect(destinations, ['/gallery/manage']);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets('the second reader never sees a response from the old library', (
    t,
  ) async {
    final old = Completer<Map<String, dynamic>>();
    var count = 0;
    final site = HubSite((method, path, body) async {
      if (!path.startsWith('/api/user/library')) {
        return {'success': true, 'data': {}};
      }
      if (++count == 1) return old.future;
      return _library(24, title: '新账号可见');
    });
    final c = await controller(site);
    addTearDown(c.dispose);
    await c.login('alice', 'test-only');
    await t.pumpWidget(
      MaterialApp(
        home: EditionLibraryPage(
          controller: c,
          path: '/mine?tab=liked&page=2',
          onGo: (_) {},
        ),
      ),
    );
    await t.pump();
    expect(site.calls, contains('GET /api/user/library?tab=liked&page=2'));
    await c.logout();
    await t.pumpAndSettle();
    expect(find.text('登录后即可同步收藏、喜欢与作品'), findsOneWidget);
    await c.login('new', 'test-only');
    await t.pumpAndSettle();
    old.complete(_library(811, page: 2, title: '只属于上一个账号'));
    await t.pumpAndSettle();
    expect(site.calls, contains('GET /api/user/library?tab=liked&page=1'));
    expect(find.text('新账号可见'), findsOneWidget);
    expect(find.text('只属于上一个账号'), findsNothing);
    expect(find.text('811'), findsNothing);
    expect(find.text('24'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
  });
}
