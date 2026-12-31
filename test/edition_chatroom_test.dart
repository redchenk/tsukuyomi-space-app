import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsukuyomi_space_app/features/chatroom/chatroom_page.dart';
import 'package:tsukuyomi_space_app/features/chatroom/chatroom_session.dart';

import 'hub_page_test.dart' show HubSite, controller;

void main() {
  test('channel validates Unicode codepoints before a send', () async {
    int writes = 0;
    final site = HubSite((m, p, b) async {
      if (m == 'POST') writes++;
      return {
        'success': true,
        'data': {
          'message': {'id': 1},
        },
      };
    });
    final room = await controller(site);
    addTearDown(room.dispose);
    await room.login('alice', 'test');
    final session = ChatroomSession(room, 'lobby');
    addTearDown(session.dispose);
    session.draft.text = '🌕' * 2001;
    await session.send();
    expect(writes, 0);
    session.draft.text = '🌕' * 2000;
    await session.send();
    expect(writes, 1);
  });
  testWidgets(
    'closing search restores the previous reversed timeline even after zero matches',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final site = HubSite(
        (m, p, b) async => {
          'success': true,
          'data': p.contains('/sync')
              ? {
                  'cursor': 'timeline',
                  'packets': [
                    {
                      'type': 'snapshot',
                      'messages': [
                        for (var i = 1; i <= 40; i++)
                          {
                            'id': i,
                            'nickname': '小月',
                            'userId': 'moon',
                            'content': '星图第 $i 张',
                          },
                      ],
                    },
                  ],
                }
              : {},
        },
      );
      final room = await controller(site);
      addTearDown(room.dispose);
      await room.login('alice', 'test');
      await tester.pumpWidget(
        MaterialApp(
          home: ChatroomPage(controller: room, onGo: (_) {}),
        ),
      );
      await tester.pumpAndSettle();
      final list = find.byWidgetPredicate((w) => w is ListView && w.reverse);
      ScrollController feed() => tester.widget<ListView>(list).controller!;
      feed().jumpTo(758);
      await tester.pumpAndSettle();
      final before = feed().offset;
      expect(before, greaterThan(700));
      for (final phrase in ['39 张', 'no match']) {
        await tester.tap(find.byKey(const Key('channel-find')));
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(const Key('channel-query')), phrase);
        await tester.pumpAndSettle();
        if (phrase == 'no match') {
          expect(list, findsNothing);
          await tester.tap(find.text('返回本频道'));
        } else {
          expect(find.text('星图第 39 张'), findsOneWidget);
          expect(feed().offset, 0);
          await tester.tap(find.byKey(const Key('channel-find')));
        }
        await tester.pumpAndSettle();
        expect(feed().offset, closeTo(before, .5));
      }
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final width in [320.0, 390.0, 820.0, 1280.0]) {
    testWidgets('channel search, roster, reply and draft at $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final submissions = <Map<String, dynamic>>[];
      final site = HubSite((m, p, b) async {
        if (m == 'POST') {
          submissions.add(b!);
          return {
            'success': true,
            'data': {
              'message': {
                'id': 9,
                'userId': 'alice',
                'nickname': 'Alice',
                'content': b['content'],
              },
              'growth': {
                'award': {'awarded': true, 'xp': 5},
              },
            },
          };
        }
        if (!p.contains('/sync')) return {'success': true, 'data': {}};
        return {
          'success': true,
          'data': {
            'cursor': 'a',
            'packets': [
              {
                'type': 'snapshot',
                'messages': [
                  {
                    'id': 1,
                    'nickname': 'Alpha',
                    'userId': 'alpha',
                    'content': '寻一盏灯',
                    'level': 2,
                  },
                  {
                    'id': 2,
                    'nickname': '月光',
                    'userId': 'moon',
                    'content': 'Room Two',
                  },
                  {
                    'id': 3,
                    'nickname': 'Moon',
                    'userId': 'moon',
                    'content': '撤回的灯',
                    'removed': true,
                  },
                ],
              },
              {
                'type': 'presence',
                'members': [
                  {'id': 'alice', 'name': 'Alice'},
                ],
              },
              {'type': 'activity', 'channel': 'games'},
            ],
          },
        };
      });
      final room = await controller(site);
      addTearDown(room.dispose);
      await room.login('alice', 'test');
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.macOS),
          home: ChatroomPage(controller: room, onGo: (_) {}),
        ),
      );
      await tester.pumpAndSettle();
      Finder key(String name) => find.byKey(Key('channel-$name'));
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      expect(find.text('寻一盏灯'), findsOneWidget);
      expect(find.text('撤回的灯'), findsNothing);
      await tap(key('find'));
      await tester.enterText(key('query'), 'ALPHA');
      await tester.pumpAndSettle();
      expect(find.text('Room Two'), findsNothing);
      expect(find.text('寻一盏灯'), findsOneWidget);
      await tester.enterText(key('query'), '灯');
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(key('hits')).data, '1');
      await tester.enterText(key('query'), 'not found');
      await tester.pumpAndSettle();
      expect(find.text('没有找到消息'), findsOneWidget);
      await tap(find.text('返回本频道'));
      expect(find.text('Room Two'), findsOneWidget);
      if (width < 1100) await tap(key('members'));
      expect(find.text('Alice'), findsOneWidget);
      await tap(find.text('月见八千代'));
      expect(tester.widget<TextField>(key('input')).controller!.text, '@八千代 ');
      await tap(key('mention'));
      expect(tester.widget<TextField>(key('input')).controller!.text, '@八千代 ');
      await tester.enterText(key('input'), '原来的草稿');
      await tap(find.text('AI 交流').first);
      expect(tester.widget<TextField>(key('input')).controller!.text, isEmpty);
      await tap(find.text('月读大厅').first);
      expect(tester.widget<TextField>(key('input')).controller!.text, '原来的草稿');
      await tap(key('reply-1'));
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: '拼音',
          selection: TextSelection.collapsed(offset: 2),
          composing: TextRange(start: 0, end: 2),
        ),
      );
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(submissions, isEmpty);
      await tester.enterText(key('input'), '收到');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(submissions, hasLength(1));
      expect(submissions.single['replyTo'], 1);
      expect(submissions.single['content'], '收到');
      expect(find.text('已获得 +5 XP'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
