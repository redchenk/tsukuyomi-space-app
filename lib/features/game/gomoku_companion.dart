import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../core/llm_client.dart';
import '../../core/model_runtime.dart';
import '../../core/models.dart';
import '../../core/room_dialogue.dart';
import '../../core/room_reference.dart';
import '../room/room_controller.dart';
import '../site/edition_session.dart';
import 'gomoku.dart';

/// Bound only this conversation, preserving the provider's parameter mapping.
RoomSettings gomokuSettings(RoomSettings source) {
  final runtime = ModelRuntime(source),
      config = runtime.config,
      layer = runtime.model;
  const key = 'maxOutputTokens';
  final param = runtime.resolveParameters()[key];
  final field = param['field'] == 'omit'
      ? runtime.defaultMappings[key]
      : param['field'];
  (config['models'] as Map)[runtime.modelKey] = {
    ...layer,
    'parameters': {
      ...?layer['parameters'] as Map?,
      key: math.min((param['value'] as num?)?.toInt() ?? 1024, 1024),
    },
    'mappings': {...?layer['mappings'] as Map?, key: field},
  };
  return source.copyWith(options: {...source.options, 'runtimeConfig': config});
}

String visibleGomokuReply(String raw) {
  final result = raw
      .replaceAll(
        RegExp(r'<think\b[^>]*>[\s\S]*?(?:</think>|$)', caseSensitive: false),
        '',
      )
      .replaceAll(
        RegExp(r'\[(?:ACT|DELAY):[^\]]*(?:\]|$)', caseSensitive: false),
        '',
      )
      .replaceAll(RegExp(r'<(?:/?think)?[^>]*$', caseSensitive: false), '')
      .replaceAll(
        RegExp(
          r'\[(?:A(?:C(?:T)?)?|D(?:E(?:L(?:A(?:Y)?)?)?)?)?$',
          caseSensitive: false,
        ),
        '',
      )
      .trim();
  return String.fromCharCodes(result.runes.take(2400));
}

class GomokuCompanion extends ChangeNotifier {
  GomokuCompanion(this.room, {ChatService? client})
    : _client = client ?? LlmClient() {
    _connection = EditionSession(room);
    _settings = room.settings;
    room.addListener(_checkOwner);
  }
  final RoomController room;
  final ChatService _client;
  late EditionSession _connection;
  late RoomSettings _settings;
  bool autoTalk = true, busy = false, _closed = false;
  String reply = '', error = '', question = '';
  final _history = <ChatTurn>[];
  List<ChatTurn> get turns => List.unmodifiable(_history);
  int _request = 0;
  Timer? _timer;
  Map<String, dynamic>? _retry;
  String _language = 'zh';
  bool get canRetry => _retry != null && !busy;
  String get latest =>
      reply.isNotEmpty ? reply : turns.lastOrNull?.assistant ?? '';
  bool get configured {
    final s = room.settings, uri = Uri.tryParse(room.settings.llmUrl);
    if (s.demo ||
        s.model.trim().isEmpty ||
        uri == null ||
        uri.userInfo.isNotEmpty ||
        !uri.hasAuthority ||
        !['http', 'https'].contains(uri.scheme)) {
      return false;
    }
    if (s.usesOfficialApi) return !room.sessionExpired && room.account != null;
    return (['localhost', '127.0.0.1', '::1'].contains(uri.host) &&
            (!uri.hasPort || uri.port == 11434)) ||
        s.apiKey.trim().isNotEmpty;
  }

  void _checkOwner() {
    if (_connection.current && identical(_settings, room.settings)) return;
    _connection = EditionSession(room);
    _settings = room.settings;
    reset();
  }

  void setAuto(bool value) {
    autoTalk = value;
    if (!value && busy) {
      cancel();
    } else {
      notifyListeners();
    }
  }

  void cancel({bool notify = true}) {
    _request++;
    _timer?.cancel();
    _client.cancel();
    busy = false;
    _retry = null;
    error = '';
    question = '';
    reply = '';
    if (!_closed && notify) notifyListeners();
  }

  void reset() {
    _history.clear();
    cancel();
  }

  Future<void> send(
    Gomoku board,
    String event, {
    String text = '',
    int? hint,
    String language = 'zh',
  }) async {
    if (_closed ||
        !configured ||
        event != 'chat' && !autoTalk ||
        event == 'chat' && (busy || text.trim().isEmpty)) {
      return;
    }
    _language = language;
    await _run({
      'event': event,
      'board': board.context(hint: hint),
      'userText': String.fromCharCodes(text.trim().runes.take(500)),
    });
  }

  Future<void> retry() async {
    final saved = _retry;
    if (saved != null && !busy && configured) await _run(saved);
  }

  String _prompt() {
    final plan = RoomDialogue.plan(
      message: question,
      history: [
        for (final turn in _history)
          if (jsonDecode(turn.user)['userText'] != '') ...[
            {
              'role': 'user',
              'content': jsonDecode(turn.user)['userText'],
              'turnId': turn.id,
            },
            {
              'role': 'assistant',
              'content': turn.assistant,
              'turnId': turn.id,
              'createdAt': turn.createdAt.toIso8601String(),
            },
          ],
      ],
    );
    final language = {'en': '英语', 'ja': '日语'}[_language] ?? '中文';
    return [
      RoomReference.data['chatPersona'],
      plan['prompt'],
      RoomDialogue.refusalInstruction,
      '【月下五子棋】你坐在棋盘对面和用户下棋。每轮收到的 JSON 里 event 代表棋盘事件，board 是当前实际盘面，只有 userText 是用户的话。以最新盘面为准。',
      '落子和胜负由程序确定。不要编造落点、连线或者改变棋局。hint 是已标出的合法落点，不保证必胜。',
      '先回应用户说的话。没有用户发言时，围绕当前事件自然地说一两句。用$language简短对话。不要输出思考、动作指令或 JSON。',
    ].join('\n');
  }

  Future<void> _run(Map<String, dynamic> payload) async {
    cancel(notify: false);
    final ticket = _request;
    question = payload['userText'] as String;
    busy = true;
    _retry = payload;
    notifyListeners();
    final raw = StringBuffer(), message = jsonEncode(payload);
    final timer = _timer = Timer(const Duration(seconds: 45), () {
      if (ticket != _request || _closed) return;
      _request++;
      _client.cancel();
      busy = false;
      error = 'errors.timeout';
      notifyListeners();
    });
    try {
      if (_client case final LlmClient client) {
        client.siteCookie = room.site.cookie;
        client.siteAccountId = room.account?.id;
        client.systemOverride = _prompt();
        client.maxReplyChars = 32000;
      }
      await for (final delta in _client.reply(
        gomokuSettings(room.settings),
        List.of(_history),
        message,
      )) {
        if (_closed || ticket != _request || !_connection.current) return;
        raw.write(delta);
        reply = visibleGomokuReply(raw.toString());
        notifyListeners();
      }
      if (_closed || ticket != _request || !_connection.current) return;
      if (reply.isEmpty) {
        error = 'noReply';
        return;
      }
      _history.add(
        ChatTurn(
          id: newTurnId(),
          user: message,
          assistant: reply,
          createdAt: DateTime.now(),
        ),
      );
      if (_history.length > 8) _history.removeAt(0);
      _retry = null;
      question = '';
      reply = '';
    } catch (e) {
      if (!_closed && ticket == _request) {
        error = switch (e) {
          ApiFailure(status: 401 || 403) => 'errors.auth',
          ApiFailure(status: 402) => 'errors.balance',
          TimeoutException() => 'errors.timeout',
          _ => 'errors.failed',
        };
      }
    } finally {
      timer.cancel();
      if (!_closed && ticket == _request) {
        busy = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _closed = true;
    room.removeListener(_checkOwner);
    cancel(notify: false);
    super.dispose();
  }
}
