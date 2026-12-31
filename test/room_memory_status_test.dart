import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsukuyomi_space_app/core/models.dart';
import 'package:tsukuyomi_space_app/core/site_client.dart';
import 'package:tsukuyomi_space_app/features/room/room_controller.dart';
import 'package:tsukuyomi_space_app/features/settings/room_memory_manager.dart';
import 'package:tsukuyomi_space_app/features/settings/room_memory_status.dart';

import 'support/fakes.dart';

class _Jobs extends FakeSite implements SiteDataService {
  final calls = <(String, String, Map<String, dynamic>?)>[];
  int failed = 2;
  bool drift = false, failRead = false, failRetry = false;
  Completer<void>? nextPage, retry;
  String owner = 'alice';
  Map<String, dynamic> record(int id) => {
    'turnId': 'turn-$id',
    'reason': '$owner · 互动 $id',
    'createdAt': '2026-12-30 08:09:10',
    'delta': 1,
    'scoreBefore': id - 1,
    'scoreAfter': id,
  };
  Map<String, dynamic> ledger({bool more = false}) => {
    'ledgerRevision': drift ? 'b' : 'a',
    'totalRecords': 13,
    'totalDelta': 13,
    'stage': '相识',
    'score': 13,
    'recentDelta': 12,
    'earlierDelta': 1,
    'todayDelta': 2,
    'pending': 1,
    'records': [record(13), if (more) record(1)],
    'nextCursor': more ? '' : '2026/12?after=9&turn=13',
  };

  @override
  Future<Map<String, dynamic>> request(
    String site,
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    calls.add((method, path, body));
    final uri = Uri.parse(path);
    if (uri.path == '/api/room/memory/status') {
      if (failRead) throw const ApiFailure('internal detail');
      return {
        'success': true,
        'data': {
          'count': 22,
          'vectorSync': {'pending': 1, 'failed': failed},
          'localIntelligence': {
            'ready': true,
            'indexed': 21,
            'analysisFailed': failed,
            'relationship': ledger(),
          },
        },
      };
    }
    if (uri.path == '/api/room/relationship') {
      final data = ledger(more: true);
      if (nextPage != null) await nextPage!.future;
      return {'success': true, 'data': data};
    }
    if (uri.path == '/api/room/memory/local/retry') {
      if (retry != null) await retry!.future;
      if (failRetry) throw const ApiFailure('retry detail');
      failed = 0;
      return {
        'success': true,
        'data': {'indexed': 2, 'analyzed': 2},
      };
    }
    if (uri.path == '/api/room/memory/vector-sync') {
      return {
        'success': true,
        'data': {
          'sync': {'failed': 1},
        },
      };
    }
    return {
      'success': true,
      'data': {'items': [], 'total': 0, 'hasMore': false},
    };
  }
}

Future<(RoomController, _Jobs)> setup(
  WidgetTester t, {
  bool signedIn = true,
  bool manager = false,
}) async {
  final jobs = _Jobs();
  final room = RoomController(
    storage: MemoryStorage(),
    site: jobs,
    chat: FakeChat(),
    voice: SilentVoice(),
  );
  await room.initialize();
  if (signedIn) await room.login('alice', 'pw');
  jobs.calls.clear();
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(340, 780);
  addTearDown(t.view.resetDevicePixelRatio);
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(room.dispose);
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: manager
              ? RoomMemoryManager(controller: room)
              : RoomMemoryStatus(controller: room),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  return (room, jobs);
}

Future<void> click(WidgetTester t, String key, {bool settle = true}) async {
  final finder = find.byKey(Key(key));
  await t.ensureVisible(finder);
  await t.pumpAndSettle();
  await t.tap(finder);
  if (settle) {
    await t.pumpAndSettle();
  } else {
    await t.pump();
  }
}

void main() {
  testWidgets(
    'cloud manager queues failed work once and syncs the same batch size as the website',
    (t) async {
      final (_, jobs) = await setup(t, manager: true);
      expect(find.textContaining('21 条已索引'), findsOneWidget);
      expect(find.textContaining('2 轮分析暂未完成'), findsOneWidget);
      expect(find.textContaining('好感度 13/1000'), findsOneWidget);
      expect(find.textContaining('今日 +2/10'), findsOneWidget);
      expect(jobs.calls.where((c) => c.$1 == 'POST'), isEmpty);
      jobs.retry = Completer<void>();
      await click(t, 'memory-status-retry', settle: false);
      final retry = find.byKey(const Key('memory-status-retry'));
      expect(t.widget<OutlinedButton>(retry).onPressed, isNull);
      await t.tap(retry);
      expect(
        jobs.calls.where((c) => c.$2 == '/api/room/memory/local/retry'),
        hasLength(1),
      );
      jobs.retry!.complete();
      await t.pumpAndSettle();
      expect(retry, findsNothing);
      expect(find.text('已将失败任务重新加入后台队列'), findsOneWidget);
      await click(t, 'memory-status-sync');
      expect(
        jobs.calls
            .where((c) => c.$2 == '/api/room/memory/vector-sync')
            .single
            .$3,
        {'limit': 500},
      );
      expect(find.textContaining('向量同步部分失败'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'older interaction pages encode cursors and ignore duplicate turns',
    (t) async {
      final (_, jobs) = await setup(t);
      await click(t, 'memory-interactions');
      await click(t, 'memory-status-older');
      expect(
        Uri.parse(jobs.calls.last.$2).queryParameters['before'],
        '2026/12?after=9&turn=13',
      );
      expect(find.textContaining('互动 13 · +1 · 12 → 13'), findsOneWidget);
      expect(find.textContaining('互动 1 · +1 · 0 → 1'), findsOneWidget);
      expect(find.text('查看更早记录'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'a changed ledger invalidates the cursor and refreshes the current totals',
    (t) async {
      final (_, jobs) = await setup(t);
      await click(t, 'memory-interactions');
      jobs.drift = true;
      await click(t, 'memory-status-older');
      expect(find.textContaining('互动 1 ·'), findsNothing);
      expect(find.text('互动记录已更新，请重新查看。'), findsOneWidget);
      expect(jobs.calls.last.$2, '/api/room/memory/status');
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('late interactions cannot cross logout and a different account', (
    t,
  ) async {
    final (room, jobs) = await setup(t);
    jobs.nextPage = Completer<void>();
    await click(t, 'memory-interactions');
    await click(t, 'memory-status-older', settle: false);
    await room.logout();
    await t.pumpAndSettle();
    expect(find.text('同步与存储'), findsNothing);
    jobs.owner = 'bob';
    await room.login('bob', 'pw');
    await t.pumpAndSettle();
    jobs.nextPage!.complete();
    await t.pumpAndSettle();
    await click(t, 'memory-interactions');
    expect(find.textContaining('alice · 互动'), findsNothing);
    expect(find.textContaining('bob · 互动 13'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'failed retry remains available but successful retry plus failed refresh cannot double submit',
    (t) async {
      final (_, jobs) = await setup(t);
      jobs.failRetry = true;
      await click(t, 'memory-status-retry');
      expect(find.textContaining('暂时无法重新处理'), findsOneWidget);
      jobs.failRetry = false;
      jobs.failRead = true;
      await click(t, 'memory-status-retry');
      expect(find.text('已将失败任务重新加入后台队列'), findsOneWidget);
      expect(find.textContaining('处理状态暂时不可用'), findsOneWidget);
      expect(find.textContaining('detail'), findsNothing);
      expect(find.byKey(const Key('memory-status-retry')), findsNothing);
      jobs.failRead = false;
      await click(t, 'memory-status-refresh');
      expect(jobs.calls.where((c) => c.$1 == 'POST'), hasLength(2));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'guest and device-only memory sources never query private status',
    (t) async {
      final (room, jobs) = await setup(t, signedIn: false);
      expect(jobs.calls, isEmpty);
      await room.login('alice', 'pw');
      await t.pumpAndSettle();
      expect(find.text('同步与存储'), findsOneWidget);
      await room.workspace.chooseMemorySource('local');
      await t.pumpAndSettle();
      jobs.calls.clear();
      room.memoryRevision++;
      await t.pumpAndSettle();
      expect(find.text('同步与存储'), findsNothing);
      expect(jobs.calls, isEmpty);
      expect(t.takeException(), isNull);
    },
  );
}
