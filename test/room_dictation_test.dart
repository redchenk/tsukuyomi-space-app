import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsukuyomi_space_app/features/room/room_composer.dart';
import 'package:tsukuyomi_space_app/features/room/room_controller.dart';
import 'package:tsukuyomi_space_app/features/room/room_dictation.dart';

import 'support/fakes.dart';

class _Device implements RoomDictation {
  ValueChanged<String>? text;
  ValueChanged<String?>? done;
  int cancelled = 0;
  String? locale;
  Completer<void>? permission;
  @override
  Future<void> start({
    required String language,
    required ValueChanged<String> onText,
    required ValueChanged<String?> onDone,
  }) async {
    locale = language;
    text = onText;
    done = onDone;
    await permission?.future;
  }

  @override
  Future<void> stop() async => done?.call(null);
  @override
  Future<void> cancel() async {
    cancelled++;
  }
}

void main() {
  test('interim recognition joins words without adding spaces inside CJK', () {
    expect(joinDictation('hello  ', 'moon'), 'hello moon');
    expect(joinDictation('今天', ' 不错 '), '今天不错');
    expect(joinDictation('', ' hello '), 'hello');
    expect(joinDictation('draft ', ' '), 'draft ');
  });
  late _Device device;
  late RoomController room;
  late MemoryStorage storage;
  setUp(() async {
    device = _Device();
    storage = MemoryStorage();
    room = RoomController(
      storage: storage,
      chat: FakeChat(),
      site: FakeSite(),
      voice: SilentVoice(),
      dictation: device,
    );
    await room.initialize();
  });
  tearDown(() => room.dispose());
  test('partial results replace hypotheses and never send a message', () async {
    await room.saveComposerDraft('Hello');
    await room.toggleVoiceInput(language: 'en');
    expect(device.locale, 'en');
    expect(room.recordingInput, isTrue);
    expect(room.canSend, isFalse);
    device.text!('m');
    device.text!('moon');
    expect(room.draft, 'Hello moon');
    await room.toggleVoiceInput();
    expect(room.canSend, isTrue);
    expect(room.turns, isEmpty);
    expect(await storage.draft(room.scope), 'Hello moon');
    device.text!('late');
    expect(room.draft, 'Hello moon');
  });
  test(
    'a cancelled permission request cannot take over a later composer',
    () async {
      device.permission = Completer<void>();
      final started = room.toggleVoiceInput();
      expect(room.inputBusy, isTrue);
      room.resetInput();
      device.permission!.complete();
      await started;
      device.text!('stale text');
      device.done!('stale error');
      expect(room.draft, isEmpty);
      expect(room.error, isEmpty);
      expect(room.canSend, isTrue);
    },
  );
  test(
    'late results preserve manual changes and partial recordings stop on pause',
    () async {
      await room.toggleVoiceInput();
      await room.saveComposerDraft('manual');
      device.text!('old');
      expect(room.draft, 'manual');
      expect(room.dictating, isFalse);
      await room.toggleVoiceInput();
      device.text!('extension');
      room.pause();
      device.text!('old');
      expect(room.draft, 'manual extension');
      expect(room.canSend, true);
      expect(room.turns, isEmpty);
    },
  );
  testWidgets(
    'native microphone leaves an editable draft until the user chooses send',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RoomComposer(controller: room, mobile: true, onAttach: () {}),
          ),
        ),
      );
      await tester.tap(find.byTooltip('语音输入'));
      await tester.pump();
      device.text!('你好');
      await tester.pump();
      expect(find.text('你好'), findsOneWidget);
      expect(room.turns, isEmpty);
      await tester.enterText(find.byKey(const Key('message-input')), '你好，手动输入');
      await tester.pump();
      device.text!('忽略我');
      await tester.pump();
      expect(room.dictating, false);
      expect(room.draft, '你好，手动输入');
      expect(room.turns, isEmpty);
      expect(find.byTooltip('语音输入'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
