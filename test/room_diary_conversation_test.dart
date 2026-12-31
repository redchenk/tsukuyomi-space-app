import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsukuyomi_space_app/core/models.dart';
import 'package:tsukuyomi_space_app/core/room_diary_conversation.dart';
import 'package:tsukuyomi_space_app/features/room/room_actions.dart';
import 'package:tsukuyomi_space_app/features/room/room_controller.dart';

import 'room_parity_test.dart' show ArchiveSite;
import 'support/fakes.dart';

const body = '今天晚上，我在窗边听见淅淅沥沥的小雨。我们聊了月色，也约好等晴天一起看星星。';
ChatTurn sample(String id) => ChatTurn(
  id: id,
  user: '对话$id',
  assistant: '回应$id',
  createdAt: DateTime.now(),
);

class Writer extends FakeChat {
  Writer({this.during});
  final void Function()? during;
  final prompts = <String>[];
  @override
  Stream<String> reply(
    RoomSettings settings,
    List<ChatTurn> history,
    String message,
  ) async* {
    prompts.add(message);
    during?.call();
    yield body;
  }
}

Future<RoomController> room(
  ArchiveSite site,
  FakeChat writer, {
  MemoryStorage? saved,
}) async {
  final storage =
      saved ??
      (MemoryStorage()..value = const RoomSettings(demo: false, model: 'test'));
  final c = RoomController(
    storage: storage,
    site: site,
    chat: FakeChat(),
    voice: SilentVoice(),
    diaryClientFactory: () => writer,
  );
  await c.initialize();
  if (c.account == null) await c.login('alice', 'pass');
  return c;
}

void main() {
  test(
    'complete chronology with more than 200 messages and encoded cursors',
    () async {
      final digest = 'a' * 64;
      final log = <Uri>[];
      final reader = RoomDiaryReader('me', (method, path, [body]) async {
        expect(method, 'GET');
        final uri = Uri.parse(path);
        log.add(uri);
        final page = log.length;
        if (page > 1) {
          expect(uri.queryParameters, {
            'digest': digest,
            'lastId': 'm:401',
            'cursor': page == 4 ? 'm:401' : 'm:${(page - 1) * 200}',
          });
        }
        return {
          'data': {
            'userId': 'me',
            'total': 401,
            'snapshot': {'lastId': 'm:401', 'digest': digest},
            'messages': [
              for (
                int i = (page - 1) * 200 + 1;
                i <= page * 200 && i <= 401;
                i++
              )
                {
                  'id': 'm:$i',
                  'role': i.isOdd ? 'user' : 'assistant',
                  'content': '$i${"好" * 1800}',
                },
            ],
            'nextCursor': page < 3 ? 'm:${page * 200}' : null,
          },
        };
      }, () {});
      final record = await reader.read();
      await reader.validate(record.snapshot!);
      expect(log.length, 4);
      final normalized = normalizeDiaryMessages(record.messages);
      expect(normalized.length, 401);
      expect(normalized.first.content, startsWith('1好'));
      expect(normalized.last.content, startsWith('401好'));
      expect(normalized.last.content.length, 180000 ~/ 401 + 1);
      final transcript = diaryPrompt(
        normalized,
        '八千代',
        DateTime(2026, 12, 31, 22),
      );
      expect(transcript, contains('八千代：2好'));
      expect(transcript, contains('22点，'));
      expect(diaryInstructions({'name': '小月'}, 256), contains('66 到 102 字'));
      expect(
        cleanDiaryContent(
          jsonEncode({
            'content': '<think>跳过</think>【日记】\n\n$body\n\n【日记书写时间为今天】',
          }),
        ),
        body,
      );
    },
  );

  test(
    'incomplete, cross-account, repeated or edited snapshots fail closed',
    () async {
      for (final problem in [
        'account',
        'count',
        'cursor',
        'id',
        'digest',
        'last',
        'role',
        'empty',
        'bound',
      ]) {
        var page = 0;
        final reader = RoomDiaryReader('me', (method, path, [body]) async {
          page++;
          expect(page, lessThanOrEqualTo(2));
          return {
            'data': {
              'userId': problem == 'account' ? 'other' : 'me',
              'total': problem == 'count'
                  ? 3
                  : problem == 'bound'
                  ? 10001
                  : 2,
              'snapshot': {
                'lastId': problem == 'last' ? 'stale' : 'm2',
                'digest': (problem == 'digest' && page == 2 ? 'a' : 'b') * 64,
              },
              'messages': [
                if (problem != 'empty')
                  {
                    'id': problem == 'id' ? 'm1' : 'm$page',
                    'role': problem == 'role' ? 'system' : 'user',
                    'content': '本地测试',
                  },
              ],
              'nextCursor': problem == 'cursor'
                  ? 'm1'
                  : page == 1
                  ? 'm1'
                  : null,
            },
          };
        }, () {});
        await expectLater(
          reader.read(),
          throwsA(isA<ApiFailure>()),
          reason: problem,
        );
      }
    },
  );
  test(
    'a remote edit during generation aborts both archive and clear',
    () async {
      final site = ArchiveSite();
      final writer = Writer(during: () => site.snapshotHash = 'a' * 64);
      final c = await room(site, writer);
      addTearDown(c.dispose);
      site.data['web'] = sample('web');
      await expectLater(
        c.finishDiary(),
        throwsA(isA<ApiFailure>().having((e) => e.status, 'status', 409)),
      );
      expect(writer.prompts.single, contains('对话web'));
      expect(site.data, hasLength(1));
      expect(c.pendingDiary, isNull);
      expect(c.workspace.archive.entries, isEmpty);
      expect(site.finishes, 0);
    },
  );
  test('loss of a finish receipt across restart never clears a new session or regenerates', () async {
    final site = ArchiveSite()..loseFinish = true;
    final store = MemoryStorage()
      ..value = const RoomSettings(demo: false, model: 'test');
    final writer = Writer();
    final c = await room(site, writer, saved: store);
    await c.send('原会话');
    await expectLater(c.finishDiary(), throwsA(isA<ApiFailure>()));
    final id = c.pendingDiary!['diaryId'];
    expect(site.finishes, 1);
    expect(site.data, isEmpty);
    c.dispose();
    site.loseFinish = false;
    site.data['later'] = sample('later');
    final restored = await room(site, writer, saved: store);
    addTearDown(restored.dispose);
    expect(restored.pendingDiary?['diaryId'], id);
    expect((await restored.finishDiary())?['diaryId'], id);
    expect(writer.prompts, hasLength(1));
    expect(restored.turns.single.id, 'later');
    expect(site.data.keys, ['later']);
    expect(site.finishes, 1);
    expect(restored.pendingDiary, isNull);
    expect(site.diaries, hasLength(1));
    expect(jsonEncode(site.diaries), isNot(contains('digest')));
  });
  test('cancelling an in-progress diary keeps both histories intact', () async {
    final site = ArchiveSite();
    final writer = FakeChat()..controlled = true;
    final c = await room(site, writer);
    addTearDown(c.dispose);
    await c.send('月亮');
    final run = c.finishDiary();
    for (var i = 0; i < 50 && writer.stream == null; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(writer.stream, isNotNull);
    c.cancelDiary();
    await expectLater(run, throwsA(isA<ApiFailure>()));
    expect(c.recording, hasLength(1));
    expect(site.finishes, 0);
    expect(site.data, hasLength(1));
  });
  testWidgets(
    'end chat displays the cloud count and opens the actual saved diary on demand',
    (tester) async {
      final site = ArchiveSite();
      final c = await room(site, Writer());
      addTearDown(c.dispose);
      c.pause();
      site.data['web'] = sample('web');
      var opened = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () =>
                    endRoomConversation(context, c, () => opened++),
                child: const Text('结束'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('结束'));
      await tester.pumpAndSettle();
      expect(find.textContaining('完整的 2 条'), findsOneWidget);
      await tester.tap(find.text('确认结束并写日记'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        // Let the async generator finish closing its stream outside fake time.
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      }
      expect(
        find.text(body),
        findsOneWidget,
        reason: '${c.diaryStatus} ${c.workspace.archive.status}',
      );
      expect(
        find.text('导出存档'),
        findsOneWidget,
        reason:
            '${c.diaryStatus}, ${c.workspace.archive.status}, ${site.diaryRequests.length}, ${c.busy}, ${tester.widgetList<Text>(find.byType(Text)).map((x) => x.data).toList()}',
      );
      expect(opened, 0);
      await tester.tap(find.text('打开日记本'));
      await tester.pumpAndSettle();
      expect(opened, 1);
      expect(site.finishes, 1);
    },
  );
}
