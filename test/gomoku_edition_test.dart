import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsukuyomi_space_app/core/llm_client.dart';
import 'package:tsukuyomi_space_app/core/model_runtime.dart';
import 'package:tsukuyomi_space_app/core/models.dart';
import 'package:tsukuyomi_space_app/features/game/gomoku.dart';
import 'package:tsukuyomi_space_app/features/game/gomoku_board.dart';
import 'package:tsukuyomi_space_app/features/game/gomoku_companion.dart';
import 'package:tsukuyomi_space_app/features/game/gomoku_page.dart';
import 'package:tsukuyomi_space_app/features/site/site_guide.dart';

import 'hub_page_test.dart' show HubSite, controller;
import 'support/fakes.dart';

class _Chat implements ChatService {
  final calls = <Map<String, dynamic>>[];
  final contexts = <List<ChatTurn>>[];
  StreamController<String>? pending;
  @override
  void cancel() {}
  @override
  Stream<String> reply(RoomSettings s, List<ChatTurn> context, String message) {
    calls.add(jsonDecode(message));
    contexts.add(context);
    expect(
      ModelRuntime(s).resolveParameters()['maxOutputTokens']['value'],
      1024,
    );
    return pending?.stream ??
        Stream.value('<think>hidden</think>[ACT:smile]看这里。');
  }
}

void main() {
  test(
    'visible board replies and legal candidate positions follow the website',
    () {
      final g = Gomoku()..play(112);
      expect(g.context(hint: 112)['lastMove'], {
        'color': 'black',
        'point': 'H8',
      });
      expect(g.context(hint: 112)['hint'], isNull);
      expect(g.context(hint: 999)['hint'], isNull);
      expect(g.context(hint: 113)['hint'], 'I8');
      expect(visibleGomokuReply('hello<think>still hidden'), 'hello');
      expect(visibleGomokuReply('hello[DELAY:'), 'hello');
      expect(visibleGomokuReply('a<think>a</think>b[ACT:none]'), 'ab');
      const source = RoomSettings(model: 'test');
      expect(
        ModelRuntime(gomokuSettings(source))
            .resolveParameters()['maxOutputTokens']['value'],
        1024,
      );
      expect(source.options, isEmpty);
      final limit = source.copyWith(
        options: {
          'runtimeConfig': {
            'models': {
              ModelRuntime(source).modelKey: {
                'parameters': {'maxOutputTokens': 512},
              },
            },
          },
        },
      );
      expect(
        ModelRuntime(gomokuSettings(limit))
            .resolveParameters()['maxOutputTokens']['value'],
        512,
      );
    },
  );
  test(
    'companion ignores stale generation and successful history is bounded',
    () async {
      final store = MemoryStorage()..value = const RoomSettings(model: 'mock');
      final c = await controller(
        HubSite((a, b, d) async => {'success': true, 'data': {}}),
        storage: store,
      );
      addTearDown(c.dispose);
      await c.login('alice', 'placeholder');
      final chat = _Chat(), g = Gomoku();
      final talk = GomokuCompanion(c, client: chat);
      addTearDown(talk.dispose);
      for (int i = 0; i < 10; i++) {
        await talk.send(g, 'chat', text: '第$i手');
      }
      expect(chat.contexts.last, hasLength(8));
      expect(talk.latest, '看这里。');
      talk.setAuto(false);
      await talk.send(g, 'hint', hint: 112);
      expect(chat.calls, hasLength(10));
      chat.pending = StreamController();
      final answer = talk.send(g, 'chat', text: '你好');
      await c.login('bob', 'placeholder');
      chat.pending!.add('仅供旧账号查看');
      await chat.pending!.close();
      await answer;
      expect(talk.latest, isEmpty);
      expect(talk.turns, isEmpty);
      expect(talk.canRetry, isFalse);
    },
  );
  for (final width in [320.0, 1280.0]) {
    testWidgets(
      'shared board switches independently, offers one-ply undo, prompts restart and resumes at $width',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 900);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final site = HubSite((m, p, b) async => {'success': true, 'data': {}});
        final storage = MemoryStorage()
          ..value = const RoomSettings(model: 'mock');
        final chat = _Chat(),
            solo = Gomoku()
              ..play(112)
              ..play(113);
        storage.drafts['gomoku:v1'] = solo.save();
        final room = await controller(site, storage: storage);
        addTearDown(room.dispose);
        Future<void> mount() async {
          await tester.pumpWidget(
            MaterialApp(
              home: GomokuPage(
                controller: room,
                onGo: (_) {},
                loadNative: false,
                path: '/game/gomoku?mode=local',
                chat: chat,
              ),
            ),
          );
          await tester.pumpAndSettle();
        }

        Future<void> tap(String name) async {
          final target = find.byKey(Key('gomoku-$name'));
          await tester.ensureVisible(target);
          await tester.pumpAndSettle();
          await tester.tap(target);
          await tester.pumpAndSettle();
        }

        List<int> moves() =>
            Gomoku.restore(storage.drafts['gomoku:v1.local']!)!.moves;
        await mount();
        // Same-screen games keep the generic guide but never bind the AI
        // game companion or send the other player's board.
        expect(find.byType(SiteGuideButton), findsOneWidget);
        expect(find.byType(SitePet), findsOneWidget);
        if (width <= 480) {
          final frame = tester.getRect(find.byType(GomokuBoard));
          expect(frame.left, 3);
          expect(frame.right, width - 3);
        }
        await tap('cell-112');
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(moves(), [112, 113]);
        await tap('undo');
        expect(moves(), [112]);
        await tap('restart');
        await tap('keep');
        expect(moves(), [112]);
        await tap('solo');
        expect(find.byType(SiteGuideButton), findsNothing);
        expect(find.byType(SitePet), findsOneWidget);
        expect(find.text('2 手'), findsOneWidget);
        await tap('local');
        expect(find.text('1 手'), findsOneWidget);
        for (final i in [0, 111, 1, 110, 2, 109, 3, 108]) {
          await tap('cell-$i');
        }
        expect(find.text('黑棋获胜'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        await mount();
        expect(find.text('黑棋获胜'), findsOneWidget);
        await tap('restart');
        expect(moves(), isEmpty);
        expect(storage.drafts['gomoku:v1'], solo.save());
        expect(chat.calls, isEmpty);
        expect(site.calls.where((s) => s.startsWith('POST')), isEmpty);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('undo while a solo opponent is thinking cancels that move', (
    tester,
  ) async {
    final c = await controller(HubSite((a, b, c) async => {'data': {}}));
    addTearDown(c.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: GomokuPage(controller: c, onGo: (_) {}, loadNative: false),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('gomoku-cell-112')));
    await tester.pump();
    expect(find.text('八千代正在想下一步…'), findsOneWidget);
    final undo = find.byKey(const Key('gomoku-undo'));
    await tester.ensureVisible(undo);
    await tester.pump();
    await tester.tap(undo);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('0 手'), findsOneWidget);
    expect(find.text('轮到你落子'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
