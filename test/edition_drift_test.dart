import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsukuyomi_space_app/core/models.dart';
import 'package:tsukuyomi_space_app/features/drift/drift_page.dart';
import 'package:tsukuyomi_space_app/features/drift/drift_lantern_scene.dart';
import 'package:tsukuyomi_space_app/features/site/site_widgets.dart';

import 'site_archive_pages_test.dart'
    show ArchiveSite, archiveController, mountArchive;

void main() {
  testWidgets(
    'Only the recipient stars private mail, saved shelf updates and polling preserves the reply',
    (t) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      var saved = false;
      final data = <String, dynamic>{
        'id': 8,
        'nickname': '收信的人',
        'content': '纸上的落樱',
        'user_id': 'bob',
        'recipient_id': 'alice',
        'status': 'approved',
      };
      final site = ArchiveSite((method, path, body) async {
        final b = {...data, 'bookmarked': saved ? 1 : 0};
        if (path.endsWith('/bookmark')) saved = method == 'POST';
        return {
          'data': switch (path) {
            '/api/drift/8' => {'bottle': b, 'replies': []},
            '/api/drift/8/bookmark' => {'bookmarked': saved},
            _ => {
              'page': 1,
              'totalPages': 1,
              'items': [if (saved || !path.contains('filter=saved')) b],
            },
          },
        };
      });
      final c = await archiveController(site, account: 'alice');
      addTearDown(c.dispose);
      await mountArchive(t, DriftPage(controller: c, onGo: (_) {}));
      expect(site.calls, contains('GET /api/drift?page=1&filter=received'));
      Future<void> tap(Finder f) async {
        await t.ensureVisible(f);
        await t.tap(f);
        await t.pumpAndSettle();
      }

      final letter = find.byKey(const ValueKey('drift-8'));
      final star = find.byKey(const ValueKey('drift-bookmark'));
      await tap(letter);
      await tap(star);
      expect(site.calls, contains('POST /api/drift/8/bookmark'));
      final reply = find.byWidgetPredicate(
        (w) => w is TextField && w.maxLines == 4,
      );
      await t.enterText(reply, '明天也来湖边吧');
      await t.pump(const Duration(seconds: 21));
      await t.pumpAndSettle();
      expect(
        site.calls.where((s) => s == 'GET /api/drift/8').length,
        greaterThan(1),
      );
      expect(t.widget<TextField>(reply).controller!.text, '明天也来湖边吧');
      await tap(find.byTooltip('收好来信'));
      await tap(find.text('收藏').first);
      expect(site.calls, contains('GET /api/drift?page=1&filter=saved'));
      await tap(letter);
      await tap(star);
      expect(site.calls, contains('DELETE /api/drift/8/bookmark'));
      await tap(find.byTooltip('收好来信'));
      expect(letter, findsNothing);
      expect(find.text('还没收藏来信'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Daily pending retries preserve the exact payload across opening a regular draft. No film before acknowledgement',
    (t) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final requests = <Map<String, dynamic>>[];
      final site = ArchiveSite((method, path, body) async {
        if (path == '/api/drift/daily') {
          requests.add({...body!});
          if (requests.length == 1) {
            throw const ApiFailure(
              '网络断开',
              status: 503,
              code: 'DRIFT_SUBMISSION_UNKNOWN',
            );
          }
          return {
            'data': {'status': 'approved', 'id': 24},
          };
        }
        return {
          'data': path.endsWith('/daily-prompt')
              ? {
                  'id': 'a',
                  'text': {'zh': '今天的月光'},
                  'date': '2026-12-31',
                }
              : {'items': [], 'page': 1},
        };
      });
      final c = await archiveController(site, account: 'alice');
      addTearDown(c.dispose);
      await mountArchive(
        t,
        DriftPage(controller: c, onGo: (_) {}, path: '/drift?daily=1'),
      );
      expect(find.text('今天的月光'), findsOneWidget);
      final daily = find.byKey(const ValueKey('drift-draft-true'));
      await t.enterText(daily, '寄给陌生人的第一封来信');
      await t.pump();
      await t.tap(find.text('发送'));
      await t.pumpAndSettle();
      expect(find.byType(DriftLanternScene), findsNothing);
      expect(requests, hasLength(1));
      await t.tap(find.byTooltip('关闭').last);
      await t.pumpAndSettle();
      await t.tap(find.text('写一封'));
      await t.pumpAndSettle();
      final regular = find.byKey(const ValueKey('drift-draft-false'));
      expect(t.widget<TextField>(regular).controller!.text, isEmpty);
      expect(t.widget<TextField>(regular).readOnly, isFalse);
      await t.enterText(regular, '另外一封信');
      await t.tap(find.byTooltip('关闭').last);
      await t.pumpAndSettle();
      await t.tap(find.text('今日话题'));
      await t.pumpAndSettle();
      expect(t.widget<TextField>(daily).readOnly, isTrue);
      expect(t.widget<TextField>(daily).controller!.text, '寄给陌生人的第一封来信');
      await t.tap(
        find
            .descendant(
              of: find.byType(SiteCard),
              matching: find.byWidgetPredicate((w) => w is FilledButton),
            )
            .last,
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(requests, hasLength(2));
      expect(requests.last, requests.first);
      expect(find.byType(DriftLanternScene), findsOneWidget);
      for (final step in [480, 1450, 930, 420, 400, 612]) {
        await t.pump(Duration(milliseconds: step));
      }
      expect(site.calls, contains('GET /api/drift?page=1&filter=sent'));
      await t.pumpAndSettle();
      expect(find.byType(DriftLanternScene), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );
}
