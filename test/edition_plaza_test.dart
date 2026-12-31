import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsukuyomi_space_app/core/models.dart';
import 'package:tsukuyomi_space_app/features/site/edition_actions.dart';
import 'package:tsukuyomi_space_app/features/site/plaza_feed.dart';
import 'package:tsukuyomi_space_app/features/site/site_page.dart';
import 'package:tsukuyomi_space_app/features/site/stage_discovery.dart';

import 'hub_page_test.dart' show HubSite, controller;

Map<String, dynamic> _ok(dynamic data) => {'success': true, 'data': data};
Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Future<void> _key(WidgetTester t, String key) => _tap(t, find.byKey(Key(key)));

void main() {
  test('plaza reaction waits for private state, chooses DELETE, then ignores an old session', () async {
    final state = Completer<Map<String, dynamic>>();
    final site = HubSite((m, p, b) async {
      if (m == 'GET') return state.future;
      return _ok({'bookmarked': false});
    });
    final c = await controller(site);
    addTearDown(c.dispose);
    c.account = const Account('a', 'a');
    final reactions = PlazaReactions(EditionSession(c), () {});
    final row = {'id': 9};
    final first = reactions.hydrate([row]);
    final next = reactions.toggle(row, save: true);
    expect(site.calls, ['GET /api/messages/liked?ids=9&details=1']);
    state.complete({
      ..._ok([]),
      'saved': [9],
    });
    await first;
    expect(await next, isFalse);
    expect(site.calls.last, 'DELETE /api/messages/9/bookmark');
    c.account = const Account('b', 'b');
    expect(await reactions.toggle(row, save: true), isNull);
    expect(site.calls, hasLength(2));
  });
  testWidgets(
    'server paging, activity anchors, discussion cursor, gallery and private bookmarks',
    (t) async {
      bool saved = false;
      final site = HubSite((m, path, b) async {
        final uri = Uri.parse(
          path.replaceFirst(RegExp(r'^/api/live/\d+'), '/api'),
        );
        final q = uri.queryParameters;
        if (uri.path == '/api/messages/liked') {
          return {..._ok([]), 'saved': ifList(saved)};
        }
        if (uri.path == '/api/messages/91/bookmark') {
          saved = m == 'POST';
          return _ok({'bookmarked': saved});
        }
        if (uri.path == '/api/messages') {
          if (q['view'] == 'thread') {
            return _ok({
              'root_id': 91,
              'replies': [
                {
                  'id': q['before_id'] == null ? 95 : 94,
                  'content': q['before_id'] == null ? '回信一' : '回信二',
                  'parent_id': 91,
                },
              ],
              'has_more': q['before_id'] == null,
              'next_before_id': q['before_id'] == null ? 95 : null,
            });
          }
          return _ok({
            'messages': (q['sort'] == 'saved' && !saved)
                ? []
                : [
                    {
                      'id': 91,
                      'floor_number': 63,
                      'category': 'creative',
                      'content': '一张图\n晚风吹过',
                      'has_title': true,
                      'gallery_id': 'pic',
                      'reply_count': 2,
                      'author': 'alice',
                    },
                    {'id': 95, 'parent_id': 91, 'content': '回信一'},
                  ],
            'activity': [],
            'pagination': {
              'page': q['anchor_id'] == '91' ? 4 : 1,
              'totalPages': 6,
            },
            'anchor_id': q['anchor_id'],
          });
        }
        return _ok([]);
      });
      final c = await controller(site);
      addTearDown(c.dispose);
      c.account = const Account('a', 'a');
      await t.pumpWidget(
        MaterialApp(
          home: SitePage(controller: c, path: '/plaza#msg-91'),
        ),
      );
      await t.pumpAndSettle();
      expect(
        site.calls.any(
          (s) => s.endsWith(
            '/messages?view=plaza&limit=8&page=1&sort=latest&anchor_id=91',
          ),
        ),
        isTrue,
      );
      expect(find.text('第 4 页 / 共 6 页'), findsOneWidget);
      expect(find.byTooltip('查看配图'), findsOneWidget);
      await _key(t, 'plaza-expand-91');
      await _tap(t, find.text('查看更多回复'));
      expect(
        site.calls,
        contains(
          'GET /api/messages?view=thread&thread_id=91&limit=20&before_id=95',
        ),
      );
      expect(find.byKey(const Key('site-message-94')), findsOneWidget);
      await _key(t, 'plaza-bookmark-91');
      expect(saved, isTrue);
      await _key(t, 'plaza-sort');
      await _key(t, 'plaza-sort-saved');
      expect(
        site.calls,
        contains('GET /api/messages?view=plaza&limit=8&page=1&sort=saved'),
      );
      await _key(t, 'plaza-bookmark-91');
      expect(saved, isFalse);
      expect(find.byKey(const Key('site-message-91')), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'compose intent opens an editable card, counts title and body together, publishes one chosen public image',
    (t) async {
      final posts = <Map<String, dynamic>>[];
      final site = HubSite((m, p, b) async {
        if (p == '/api/messages' && m == 'POST') {
          posts.add(b!);
          return _ok({'id': 7, 'status': 'approved'});
        }
        if (p == '/api/content-analysis/status') return _ok({'enabled': true});
        if (p.startsWith('/api/assets/gallery?')) {
          return _ok({
            'assets': [
              {
                'id': 'test-image',
                'metadata': {'title': '星空'},
              },
            ],
          });
        }
        return _ok([]);
      });
      final c = await controller(site);
      addTearDown(c.dispose);
      c.account = const Account('a', 'a');
      await t.pumpWidget(
        MaterialApp(
          home: SitePage(controller: c, path: '/plaza?compose=1'),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('自动分类'), findsOneWidget);
      await t.enterText(find.byKey(const Key('plaza-title')), '夜空');
      await t.enterText(
        find.byKey(const Key('plaza-composer-input')),
        '星' * 299,
      );
      await t.pumpAndSettle();
      expect(
        t.widget<FilledButton>(find.byKey(const Key('plaza-submit'))).onPressed,
        isNull,
      );
      await t.enterText(find.byKey(const Key('plaza-composer-input')), '星辰与月光');
      await _key(t, 'plaza-attach');
      await _key(t, 'plaza-picture-test-image');
      await _key(t, 'plaza-submit');
      expect(posts, [
        {
          'content': '星辰与月光',
          'title': '夜空',
          'category': 'auto',
          'gallery_id': 'test-image',
        },
      ]);
      await t.pumpWidget(const SizedBox());
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'journal records only visible stories after one second and drops attribution across users',
    (t) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final impressions = <List<int>>[];
      final site = HubSite((m, p, b) async {
        if (p.endsWith('/session')) return _ok({'token': 'fixture'});
        if (p.endsWith('/impressions')) {
          impressions.add(List<int>.from(b!['ids']));
        }
        return _ok({});
      });
      final c = await controller(site);
      addTearDown(c.dispose);
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              controller: scroll,
              child: StageDiscovery(
                online: true,
                controller: c,
                scroll: scroll,
                query: const {'page': 1, 'limit': 6},
                articles: [
                  for (var i = 1; i <= 6; i++) {'id': i},
                ],
                builder: (a) =>
                    SizedBox(height: 420, child: Text('story ${a["id"]}')),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.pump(const Duration(milliseconds: 600));
      expect(impressions, isEmpty);
      await t.pump(const Duration(milliseconds: 800));
      expect(impressions, [
        [1],
      ]);
      expect(StageDiscovery.attribution(c, '1'), 'fixture');
      c.account = const Account('b', 'b');
      expect(StageDiscovery.attribution(c, '1'), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
}

List<int> ifList(bool saved) => saved ? [91] : [];
