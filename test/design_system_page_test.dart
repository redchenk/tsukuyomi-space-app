import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsukuyomi_space_app/core/season_theme.dart';
import 'package:tsukuyomi_space_app/core/site_theme.dart';
import 'package:tsukuyomi_space_app/features/room/room_controller.dart';
import 'package:tsukuyomi_space_app/features/site/design_system_page.dart';

import 'support/fakes.dart';

void main() {
  final destinations = <String>[];
  late SeasonThemeController theme;
  void withPage(String label, WidgetTesterCallback body) {
    testWidgets(label, (tester) async {
      try {
        await body(tester);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        theme.dispose();
      }
    });
  }

  Future<void> open(
    WidgetTester tester, {
    double width = 1140,
    String section = '',
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 910);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    destinations.clear();
    final storage = MemoryStorage();
    theme = SeasonThemeController(storage);
    final c = RoomController(
      storage: storage,
      site: FakeSite(),
      chat: FakeChat(),
      voice: SilentVoice(),
    );
    await c.initialize();
    addTearDown(c.dispose);
    await tester.pumpWidget(
      SiteSeasonScope(
        controller: theme,
        child: ListenableBuilder(
          listenable: theme,
          builder: (context, child) => MaterialApp(
            theme: siteTheme(
              false,
              season: theme.season,
              newYear: theme.isNewYear,
            ),
            home: DesignSystemPage(
              controller: c,
              onGo: destinations.add,
              section: section,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pump();
    await tester.tap(target);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
  }

  withPage(
    'form examples change language and preview a long custom action without editing a room',
    (tester) async {
      await open(tester, width: 390);
      await tap(tester, find.byType(DropdownButton<String>));
      await tap(tester, find.text('English').last);
      expect(find.text('Yachiyo’s room'), findsOneWidget);
      await tap(tester, find.text('窄栏预览'));
      await tap(tester, find.text('忙碌状态'));
      expect(find.byType(CircularProgressIndicator), findsNWidgets(2));
      await tap(tester, find.text('忙碌状态'));
      await tester.enterText(find.byType(TextFormField), 'Rain on the lake');
      final long = '自定义操作文字' * 55;
      await tester.enterText(find.byType(TextField).last, long);
      await tester.pump();
      expect(
        tester
            .widget<TextField>(find.byType(TextField).last)
            .controller!
            .text
            .length,
        320,
      );
      final submit = find.widgetWithText(FilledButton, long.substring(0, 320));
      await tap(tester, submit);
      expect(
        tester.widget<Text>(find.byKey(const Key('design-feedback'))).data,
        'Rain on the lake',
      );
      expect(destinations, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
  withPage('keyboard selection, state card retry and narrow reading examples', (
    tester,
  ) async {
    await open(tester);
    final first = find.widgetWithText(ChoiceChip, '全部').first;
    await tester.ensureVisible(first);
    final focus = Focus.of(tester.element(find.text('全部').first));
    focus.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(
      tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '未读')).selected,
      isTrue,
    );
    await tap(tester, find.text('前往登录'));
    expect(destinations, ['/login?redirect=/notifications']);
    await tap(tester, find.text('加载失败'));
    await tap(tester, find.text('重试示例'));
    expect(find.text('还没有站内信'), findsOneWidget);
    await tap(tester, find.widgetWithText(ChoiceChip, '账号帮助'));
    await tap(tester, find.text('试读窄栏'));
    expect(find.text('新版试读宽度 220 px。'), findsOneWidget);
    await tap(tester, find.text('进入支付中心'));
    expect(destinations.last, '/payments');
    expect(tester.takeException(), isNull);
  });
  withPage(
    'a fragment lands on the season controls, including the campaign when enabled',
    (tester) async {
      await open(tester, width: 390, section: 'palette');
      expect(find.text('下一季').hitTestable(), findsOneWidget);
      await tap(tester, find.text('下一季'));
      expect(theme.mode, 'summer');
      await theme.applyNewYearSetting(true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(theme.isNewYear, isTrue);
      await tap(tester, find.text('下一季'));
      expect(theme.mode, 'spring');
      await theme.applyNewYearSetting(false);
      await tester.pump();
      expect(theme.mode, 'summer');
      expect(tester.takeException(), isNull);
    },
  );
}
