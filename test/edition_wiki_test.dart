import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsukuyomi_space_app/features/site/wiki_page.dart';
import 'package:tsukuyomi_space_app/features/site/edition_reader.dart';

import 'site_archive_pages_test.dart'
    show ArchiveSite, archiveController, mountArchive;

void main() {
  testWidgets(
    'entry breadcrumbs fit a phone and desktop article follows the pinned portrait',
    (t) async {
      final site = ArchiveSite(
        (_, _, _) async => {'success': true, 'data': {}},
      );
      final c = await archiveController(site);
      addTearDown(c.dispose);
      final destinations = <String>[];
      await mountArchive(
        t,
        WikiPage(
          controller: c,
          path: '/wiki/characters/yachiyo',
          onGo: destinations.add,
        ),
        width: 390,
      );
      final art = find.byKey(const ValueKey('entry-art'));
      final article = find.byKey(const Key('wiki-entry-article'));
      expect(t.getTopLeft(article).dy, greaterThan(t.getBottomLeft(art).dy));
      final breadcrumb = find.text('月读百科').first;
      expect(
        t.renderObject<RenderParagraph>(breadcrumb).didExceedMaxLines,
        isFalse,
      );
      await t.tap(find.byKey(const Key('entry-chapter-link')));
      expect(destinations, ['/wiki?chapter=characters']);
      t.view.physicalSize = const Size(1280, 900);
      await t.pumpAndSettle();
      final index = find.byKey(const Key('wiki-entry-index'));
      expect(t.getTopLeft(article).dx, greaterThan(t.getTopRight(art).dx));
      expect(t.getTopLeft(index).dy, lessThan(t.getBottomLeft(art).dy));
      final scroll = Scrollable.of(t.element(article)).position;
      scroll.jumpTo(800);
      await t.pumpAndSettle();
      expect(t.getTopLeft(art).dy, inInclusiveRange(96, 119));
      expect(t.getTopLeft(article).dy, lessThan(0));
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );

  for (final mode in [
    'full',
    'story',
    'world',
    'characters',
    'music',
    'staff-cast',
    'release',
    'references',
    'overview',
    'walk',
  ]) {
    testWidgets('The archive opens the $mode chapter without unrelated prose', (
      t,
    ) async {
      final site = ArchiveSite(
        (_, _, _) async => {'success': true, 'data': {}},
      );
      final c = await archiveController(site);
      addTearDown(c.dispose);
      final to = <String>[];
      await mountArchive(
        t,
        WikiPage(controller: c, onGo: to.add, path: '/wiki?chapter=$mode'),
        width: mode == 'full' ? 1280 : 360,
      );
      expect(
        find.text('展开完整剧情与结局剧透'),
        mode == 'full' || mode == 'story' ? findsOneWidget : findsNothing,
      );
      if (mode == 'walk') {
        await t.tap(find.byTooltip('下一站'));
        await t.pumpAndSettle();
        expect(to.last, '/wiki?chapter=walk&stop=town');
        await t.tap(find.byTooltip('欣赏场景大图'));
        await t.pumpAndSettle();
        expect(find.byType(InteractiveViewer), findsOneWidget);
        await t.tap(find.byTooltip('关闭').last);
        await t.pumpAndSettle();
        expect(find.byType(InteractiveViewer), findsNothing);
      }
      if (mode == 'music') {
        await t.enterText(find.byKey(const Key('wiki-music-search')), 'ryo 辉夜');
        await t.pumpAndSettle();
        expect(find.text('Ex-Otogibanashi'), findsOneWidget);
        await t.enterText(
          find.byKey(const Key('wiki-music-search')),
          'no records in the library',
        );
        await t.pumpAndSettle();
        expect(find.text('没有找到曲目'), findsOneWidget);
      }
      expect(site.calls, isEmpty);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
    'Archive search combines names, chapters, songs and walks, preserving legacy anchors',
    (t) async {
      final site = ArchiveSite(
        (_, _, _) async => {'success': true, 'data': {}},
      );
      final c = await archiveController(site);
      addTearDown(c.dispose);
      final to = <String>[];
      await mountArchive(t, WikiPage(controller: c, onGo: to.add));
      final search = find.byKey(const Key('wiki-search'));
      for (final pair in {
        '夏吉 辉夜': '/wiki/characters/kaguya',
        '大阶梯': '/wiki?chapter=walk&stop=stair',
        'Ex-otogibanashi': '/wiki?chapter=music#song-ex-otogibanashi',
        '制作与配音': '/wiki?chapter=staff-cast',
      }.entries) {
        await t.enterText(search, pair.key);
        await t.pumpAndSettle();
        await t.testTextInput.receiveAction(TextInputAction.search);
        await t.pumpAndSettle();
        expect(to.last, pair.value);
      }
      await t.pumpWidget(
        MaterialApp(
          home: WikiPage(
            controller: c,
            onGo: to.add,
            path: '/wiki#song-ex-otogibanashi',
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('展开完整剧情与结局剧透'), findsOneWidget);
      expect(find.text('Ex-Otogibanashi'), findsWidgets);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Archive frame and guide switch without replacing the profile and font size is shared with reader',
    (t) async {
      final site = ArchiveSite(
        (_, _, _) async => {'success': true, 'data': {}},
      );
      final c = await archiveController(site);
      addTearDown(c.dispose);
      await mountArchive(
        t,
        WikiPage(controller: c, path: '/wiki/characters/kaguya', onGo: (_) {}),
      );
      String art() =>
          (t.widget<Image>(find.byKey(const ValueKey('entry-art'))).image
                  as AssetImage)
              .assetName;
      expect(art(), contains('kaguya-tsukuyomi'));
      for (final pair in {
        'frame': 'still-kaguya.webp',
        'guide': 'kaguya.png',
      }.entries) {
        await t.tap(find.byKey(ValueKey('variant-${pair.key}')));
        await t.pumpAndSettle();
        expect(art(), endsWith(pair.value));
      }
      await t.tap(find.byTooltip('增大字号'));
      await t.pumpAndSettle();
      expect((await readerPreferences(c.storage)).size, 19);
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(
        MaterialApp(
          home: WikiPage(
            controller: c,
            path: '/wiki/terms/tsukuyomi',
            onGo: (_) {},
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('19'), findsWidgets);
      await t.pumpWidget(const SizedBox());
    },
  );
}
