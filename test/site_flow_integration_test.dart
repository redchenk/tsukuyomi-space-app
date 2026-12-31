import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tsukuyomi_space_app/core/models.dart';
import 'package:tsukuyomi_space_app/core/site_client.dart';
import 'package:tsukuyomi_space_app/features/room/room_controller.dart';
import 'package:tsukuyomi_space_app/features/room/shared_room_page.dart';
import 'package:tsukuyomi_space_app/features/site/login_dialog.dart';
import 'package:tsukuyomi_space_app/features/site/native_auth_page.dart';
import 'package:tsukuyomi_space_app/features/site/site_guide.dart';
import 'package:tsukuyomi_space_app/main.dart';

import 'support/fakes.dart';

class _LoadingStorage extends MemoryStorage {
  final gate = Completer<RoomSettings>();
  @override
  Future<RoomSettings> settings() => gate.future;
}

class _ShareSite extends FakeSite implements SiteDataService {
  int reads = 0;
  @override
  Future<Map<String, dynamic>> request(
    String site,
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    if (path.startsWith('/api/room/shares/')) {
      reads++;
      return {
        'success': true,
        'data': {
          'shareKey': 'public-1',
          'author': '公开作者',
          'userMessage': '公开问题',
          'assistantMessage': '公开回答',
          'scene': {'city': '公开月城'},
        },
      };
    }
    return {'success': true, 'data': <String, dynamic>{}};
  }
}

void main() {
  testWidgets('protected actions use full native auth and resume after login', (
    tester,
  ) async {
    final requests = <http.Request>[];
    final c = RoomController(
      storage: MemoryStorage(),
      chat: FakeChat(),
      voice: SilentVoice(),
      site: SiteClient(
        client: MockClient((request) async {
          requests.add(request);
          return http.Response(
            jsonEncode({
              'success': true,
              'data': request.url.path == '/api/auth/login'
                  ? {
                      'user': {
                        'id': 'alice',
                        'username': 'Alice',
                        'role': 'user',
                      },
                    }
                  : <String, dynamic>{},
            }),
            200,
            headers: {
              'content-type': 'application/json',
              if (request.url.path == '/api/auth/login')
                'set-cookie': 'tsukuyomi_session=auth.flow; HttpOnly; Path=/',
            },
          );
        }),
      ),
    );
    await c.initialize();
    addTearDown(c.dispose);
    var resumed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () async {
                await showSiteLogin(context, c);
                resumed = true;
              },
              child: const Text('开始登录'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('开始登录'));
    await tester.pumpAndSettle();
    expect(find.byType(NativeAuthPage), findsOneWidget);
    expect(find.byKey(const Key('auth-qq')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('auth-alternate')));
    await tester.tap(find.byKey(const Key('auth-alternate')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('auth-confirm')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('auth-alternate')));
    await tester.tap(find.byKey(const Key('auth-alternate')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('auth-name')));
    await tester.enterText(find.byKey(const Key('auth-name')), 'Alice');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('auth-password')));
    await tester.enterText(
      find.byKey(const Key('auth-password')),
      'password123',
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('auth-submit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('auth-submit')));
    await tester.pumpAndSettle();
    expect(c.account?.id, 'alice');
    expect(resumed, isTrue);
    expect(find.byType(NativeAuthPage), findsNothing);
    expect(
      requests.where((r) => r.url.path == '/api/auth/login'),
      hasLength(1),
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'public preview leaves the active Room untouched until continued',
    (tester) async {
      final c = RoomController(
        storage: MemoryStorage(),
        site: _ShareSite(),
        chat: FakeChat(),
        voice: SilentVoice(),
      );
      addTearDown(c.dispose);
      await c.initialize();
      String? next;
      await tester.pumpWidget(
        MaterialApp(
          home: SharedRoomPage(
            controller: c,
            shareKey: 'public-1',
            onGo: (path) => next = path,
            loadNative: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(c.sharedConversation, isNull);
      expect(find.text('公开回答'), findsOneWidget);
      expect(find.text('公开作者'), findsNothing);
      await tester.tap(find.text('隐藏署名'));
      await tester.pumpAndSettle();
      expect(find.text('公开作者'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('transcript-filter')),
        '公 回答',
      );
      await tester.pumpAndSettle();
      expect(find.text('公开问题'), findsNothing);
      expect(find.text('公开回答'), findsOneWidget);
      expect(find.text('公开作者'), findsNothing);
      String? clipboard;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard = call.arguments['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await tester.ensureVisible(find.text('复制所选内容'));
      await tester.tap(find.text('复制所选内容'));
      await tester.pumpAndSettle();
      expect(clipboard, '八千代\n公开回答');
      expect(clipboard, isNot(contains('公开月城')));
      expect(c.sharedConversation, isNull);
      await tester.ensureVisible(find.text('在房间继续对话'));
      await tester.tap(find.text('在房间继续对话'));
      expect(next, '/room/shared/public-1?continue=1');
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'shared deep link waits for initialization and restores after account switch',
    (tester) async {
      final storage = _LoadingStorage(), site = _ShareSite();
      final c = RoomController(
        storage: storage,
        site: site,
        chat: FakeChat(),
        voice: SilentVoice(),
      );
      addTearDown(c.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: SharedRoomPage(
            controller: c,
            shareKey: 'public-1',
            continueInRoom: true,
            onGo: (_) {},
            loadNative: false,
          ),
        ),
      );
      expect(site.reads, 0);
      final initialization = c.initialize();
      storage.gate.complete(const RoomSettings());
      await initialization;
      await tester.pumpAndSettle();
      expect(site.reads, 1);
      expect(c.sharedConversation?['shareKey'], 'public-1');
      expect(c.workspace.currentWorld['city'], '公开月城');
      expect(c.turns, isEmpty);
      await c.login('alice', 'password');
      await tester.pumpAndSettle();
      expect(site.reads, 2);
      expect(c.sharedConversation?['shareKey'], 'public-1');
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(c.sharedConversation, isNull);
      c.pause();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'guide opens from More and the floating pet stays out of the private room',
    (tester) async {
      tester.view.physicalSize = const Size(1366, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final c = RoomController(
        storage: MemoryStorage(),
        site: _ShareSite(),
        chat: FakeChat(),
        voice: SilentVoice(),
      );
      await c.initialize();
      addTearDown(c.dispose);
      await tester.pumpWidget(
        TsukuyomiApp(controller: c, initialPath: '/hub', loadNative: false),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SiteGuideButton), findsNothing);
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      final item = find.byKey(const ValueKey('site-explore-guide'));
      await tester.ensureVisible(item);
      await tester.tap(item);
      await tester.pumpAndSettle();
      expect(find.text('八千代向导'), findsWidgets);
      expect(tester.takeException(), isNull);
      final dialog = tester.element(find.byType(Dialog));
      Navigator.of(dialog).pop();
      await tester.pumpAndSettle();
      // The navigation uses the actual app navigator beneath the global overlay.
      final navigator = tester.state<NavigatorState>(
        find.byType(Navigator).first,
      );
      navigator.pushNamed('/room');
      await tester.pumpAndSettle();
      expect(find.byType(SiteGuideButton), findsNothing);
      expect(find.byType(SitePet), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
