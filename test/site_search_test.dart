import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsukuyomi_space_app/core/site_client.dart';
import 'package:tsukuyomi_space_app/features/room/room_controller.dart';
import 'package:tsukuyomi_space_app/features/site/site_search.dart';

import 'support/fakes.dart';

class SearchFake extends FakeSite implements SiteDataService {
  final calls = <Uri>[], replies = <Completer<Map<String, dynamic>>>[];
  @override
  Future<Map<String, dynamic>> request(
    String site,
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) {
    calls.add(Uri.parse(path));
    final reply = Completer<Map<String, dynamic>>();
    replies.add(reply);
    return reply.future;
  }
}

void main() {
  testWidgets(
    'landscape keyboard keeps the compact search field usable at large text sizes',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(740, 360);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetViewInsets);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final c = RoomController(
        storage: MemoryStorage(),
        site: SearchFake(),
        chat: FakeChat(),
        voice: SilentVoice(),
      );
      await c.initialize();
      addTearDown(c.dispose);
      final paths = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showSiteSearch(context, c, paths.add),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 245);
      await tester.pumpAndSettle();
      expect(find.byType(TextField).hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(paths, ['/stage']);
    },
  );

  test('search aliases use every term and never expose backend pages', () {
    expect(
      searchSitePages('wiki 角色', authenticated: false).single.key,
      '/wiki',
    );
    expect(searchSitePages('admin', authenticated: true), isEmpty);
    expect(searchSitePages('terminal', authenticated: true), isEmpty);
    expect(searchSitePages('profile', authenticated: false), isEmpty);
    expect(searchSitePages('profile', authenticated: true).single.key, '/user');
  });
  testWidgets(
    'public search debounces and discards stale results before native navigation',
    (tester) async {
      final site = SearchFake();
      final c = RoomController(
        storage: MemoryStorage(),
        chat: FakeChat(),
        site: site,
        voice: SilentVoice(),
      );
      await c.initialize();
      addTearDown(c.dispose);
      final paths = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showSiteSearch(context, c, paths.add),
                child: const Text('打开搜索'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开搜索'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '第一篇');
      await tester.pump(const Duration(milliseconds: 150));
      expect(site.calls, isEmpty);
      await tester.enterText(find.byType(TextField), '第二篇');
      await tester.pump(const Duration(milliseconds: 301));
      expect(site.calls.single.queryParameters, {
        'search': '第二篇',
        'limit': '4',
      });
      await tester.enterText(find.byType(TextField), '最终文章');
      site.replies.first.complete({
        'success': true,
        'data': {
          'articles': [
            {'id': 1, 'title': '过时结果'},
          ],
        },
      });
      await tester.pump(const Duration(milliseconds: 301));
      expect(find.text('过时结果'), findsNothing);
      site.replies.last.complete({
        'success': true,
        'data': {
          'articles': [
            {'id': 7, 'title': '最终公开文章'},
          ],
        },
      });
      await tester.pumpAndSettle();
      await tester.tap(find.text('最终公开文章'));
      await tester.pumpAndSettle();
      expect(paths, ['/articles/7']);
      expect(find.text('想找些什么？'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'indexes follow the website guest and signed-in catalogs in all languages',
    () {
      List<String> catalog(
        String value, {
        bool signed = false,
        String language = 'zh',
      }) => searchSitePages(
        value,
        authenticated: signed,
        language: language,
      ).map((e) => e.key).toList();
      expect(
        catalog(''),
        containsAll([
          '/login',
          '/register',
          '/room/settings',
          '/picks',
          '/about',
          '/pages',
        ]),
      );
      expect(catalog(''), isNot(contains('/mine')));
      expect(
        catalog('', signed: true),
        containsAll(['/mine', '/attachments', '/growth', '/user']),
      );
      expect(catalog('', signed: true), isNot(contains('/login')));
      expect(catalog('潮镜 多人'), ['/roam/']);
      expect(catalog('月契成長', language: 'ja', signed: true), ['/growth']);
      expect(catalog('linux download', language: 'en'), ['/download']);
      expect(catalog('Android ダウンロード', language: 'ja'), ['/download']);
      expect(catalog('五目並べ'), ['/game']);
      expect(catalog('余额 billing'), ['/payments']);
    },
  );

  for (final size in const [Size(320, 720), Size(900, 650), Size(932, 390)]) {
    testWidgets(
      'search cover order, focus loop, IME and article slug at $size',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final api = SearchFake(), destinations = <String>[];
        final c = RoomController(
          storage: MemoryStorage(),
          chat: FakeChat(),
          voice: SilentVoice(),
          site: api,
        );
        await c.initialize();
        addTearDown(c.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showSiteSearch(context, c, destinations.add),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        );
        Future<void> open() async {
          await tester.tap(find.text('open'));
          await tester.pumpAndSettle();
        }

        await open();
        for (final p in ['stage', 'gallery', 'wiki', 'plaza']) {
          expect(find.byKey(ValueKey('search-option-/$p')), findsOneWidget);
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(destinations, ['/gallery']);
        await open();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(destinations.last, '/register');
        await open();
        tester.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: 'xing',
            selection: TextSelection.collapsed(offset: 4),
            composing: TextRange(start: 0, end: 4),
          ),
        );
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(destinations, hasLength(2));
        await tester.enterText(find.byType(TextField), '星夜');
        await tester.pump(const Duration(milliseconds: 301));
        api.replies.last.complete({
          'data': {
            'articles': [
              {'id': 88, 'title': '星夜散步', 'slug': 'night-walk'},
            ],
          },
        });
        await tester.pumpAndSettle();
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
        expect(destinations.last, '/articles/88/night-walk');
        await open();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byType(TextField), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
