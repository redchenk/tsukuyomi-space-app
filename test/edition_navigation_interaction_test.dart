import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsukuyomi_space_app/features/settings/settings_page.dart';
import 'package:tsukuyomi_space_app/features/site/edition_directory.dart';
import 'package:tsukuyomi_space_app/features/site/edition_journal.dart';
import 'package:tsukuyomi_space_app/features/site/site_mobile_navigation.dart';

import 'hub_page_test.dart' show HubSite, controller;

void viewport(WidgetTester tester, double width) {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets(
    'only page scroll hides the dock until reversal, focus or 650 ms of rest',
    (tester) async {
      final scroll = ScrollController(), inner = ScrollController();
      final focus = FocusNode();
      addTearDown(() {
        scroll.dispose();
        inner.dispose();
        focus.dispose();
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SiteDockViewport(
              dock: TextButton(
                focusNode: focus,
                onPressed: () {},
                child: const Text('dock'),
              ),
              child: SingleChildScrollView(
                controller: scroll,
                child: Column(
                  children: [
                    SizedBox(
                      height: 200,
                      child: ListView(
                        controller: inner,
                        children: const [SizedBox(height: 1000)],
                      ),
                    ),
                    const SizedBox(height: 2500),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      Offset offset() => tester
          .widget<AnimatedSlide>(find.byKey(const Key('site-dock-slide')))
          .offset;
      inner.jumpTo(180);
      await tester.pump();
      expect(offset(), Offset.zero);
      scroll.jumpTo(119);
      await tester.pump();
      expect(offset(), Offset.zero);
      scroll.jumpTo(125);
      await tester.pump();
      expect(offset(), Offset.zero);
      scroll.jumpTo(142);
      await tester.pump();
      expect(offset(), const Offset(0, 1));
      await tester.pump(const Duration(milliseconds: 649));
      expect(offset(), const Offset(0, 1));
      await tester.pump(const Duration(milliseconds: 1));
      expect(offset(), Offset.zero);
      scroll.jumpTo(202);
      await tester.pump();
      expect(offset(), const Offset(0, 1));
      scroll.jumpTo(176);
      await tester.pump();
      expect(offset(), Offset.zero);
      scroll.jumpTo(301);
      await tester.pump();
      focus.requestFocus();
      await tester.pumpAndSettle();
      expect(offset(), Offset.zero);
      scroll.jumpTo(580);
      await tester.pump();
      expect(offset(), Offset.zero);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final width in [320.0, 390.0, 1280.0]) {
    testWidgets('directory links, group filtering and path lookup at $width', (
      tester,
    ) async {
      viewport(tester, width);
      final c = await controller(
        HubSite((m, p, b) async => {'success': true, 'data': {}}),
      );
      addTearDown(c.dispose);
      final to = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: EditionDirectoryPage(
            controller: c,
            path: '/pages',
            onGo: to.add,
          ),
        ),
      );
      await tester.pumpAndSettle();
      Finder link(String path) => find.byKey(ValueKey('atlas-link-$path'));
      expect(link('/admin'), findsNothing);
      expect(link('/login'), findsOneWidget);
      expect(link('/register'), findsOneWidget);
      expect(link('/roam/'), findsOneWidget);
      final group = find.byKey(const ValueKey('atlas-group-创作与交流'));
      await tester.ensureVisible(group);
      await tester.tap(group);
      await tester.pumpAndSettle();
      expect(link('/hub'), findsNothing);
      expect(link('/editor'), findsOneWidget);
      final search = find.byKey(const Key('atlas-find'));
      await tester.enterText(search, 'wiki walk');
      await tester.pumpAndSettle();
      expect(link('/editor'), findsNothing);
      expect(link('/wiki?chapter=walk'), findsOneWidget);
      await tester.tap(link('/wiki?chapter=walk'));
      expect(to.single, '/wiki?chapter=walk');
      await tester.tap(search);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(link('/stage'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
    testWidgets(
      'journal search expands on touch, keyboard clear keeps focus then restores sort at $width',
      (tester) async {
        viewport(tester, width);
        final search = TextEditingController();
        addTearDown(search.dispose);
        final submissions = <String>[];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(18),
                child: EditionToolbar(
                  categories: const {
                    '': '全部',
                    'news': '公告',
                    'collection': '原创作品',
                  },
                  orders: const {'latest': '最新', 'oldest': '最早'},
                  order: 'latest',
                  category: '',
                  search: search,
                  hint: '搜索文章',
                  onCategory: (_) {},
                  onOrder: (_) {},
                  onSearch: (_) {},
                  onSubmit: () => submissions.add(search.text),
                ),
              ),
            ),
          ),
        );
        final field = find.byKey(const Key('stage-search'));
        final sort = find.byKey(const Key('stage-sort'));
        expect(tester.getSize(field).width, 44);
        expect(
          (tester.getCenter(field).dy - tester.getCenter(sort).dy).abs(),
          lessThan(3),
        );
        await tester.tap(field);
        await tester.pumpAndSettle();
        expect(tester.getSize(field).width, greaterThan(230));
        await tester.enterText(field, '月下');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
        expect(submissions, ['月下']);
        expect(sort, findsOneWidget);
        await tester.tap(field);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(submissions, ['月下', '']);
        expect(sort, findsNothing);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(sort, findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'room settings only docks overview, and frees space while typing',
    (tester) async {
      viewport(tester, 390);
      final c = await controller(
        HubSite((m, p, b) async => {'success': true, 'data': {}}),
      );
      addTearDown(c.dispose);
      await tester.pumpWidget(
        MaterialApp(home: RoomSettingsPage(controller: c)),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SiteMobileDock), findsOneWidget);
      tester.view.viewInsets = const FakeViewPadding(bottom: 334);
      await tester.pumpAndSettle();
      expect(find.byType(SiteMobileDock), findsNothing);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(find.byType(SiteMobileDock), findsOneWidget);
      await tester.pumpWidget(
        MaterialApp(
          home: RoomSettingsPage(
            key: const Key('settings'),
            controller: c,
            initialSection: 'model',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SiteMobileDock), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
