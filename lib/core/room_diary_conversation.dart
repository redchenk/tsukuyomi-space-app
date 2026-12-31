import 'dart:convert';

import 'models.dart';

/// A server-issued boundary for the complete, private conversation. It is
/// stored with the pending recording, never in a diary or a public share.
class DiarySnapshot {
  const DiarySnapshot(this.lastId, this.digest);
  final String lastId, digest;

  static DiarySnapshot? parse(Object? raw) {
    if (raw is! Map) return null;
    final last = raw['lastId'], hash = raw['digest'];
    if (last is! String ||
        last.isEmpty ||
        last.length > 128 ||
        hash is! String ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(hash)) {
      return null;
    }
    return DiarySnapshot(last, hash);
  }

  Map<String, String> toJson() => {'lastId': lastId, 'digest': digest};
  bool matches(DiarySnapshot? other) =>
      other?.lastId == lastId && other?.digest == digest;
}

typedef DiaryMessage = ({String id, String role, String content});
typedef DiaryConversation = ({
  List<DiaryMessage> messages,
  DiarySnapshot? snapshot,
});
typedef DiaryRequest = Future<Map<String, dynamic>> Function(
  String method,
  String path, [
  Map<String, dynamic>? body,
]);

/// Reads the same snapshot protocol as roomConversationSync.js. Ordinary
/// chat history is only a short tail and must never be used for this request.
class RoomDiaryReader {
  const RoomDiaryReader(this.owner, this.request, this.checkSession);
  final String owner;
  final DiaryRequest request;
  final void Function() checkSession;

  Future<Map> _page(String? cursor, DiarySnapshot? snapshot) async {
    final path = Uri(
      path: '/api/room/chat/diary',
      queryParameters: cursor == null
          ? null
          : {'cursor': cursor, ...?snapshot?.toJson()},
    ).toString();
    checkSession();
    final doc = await request('GET', path);
    checkSession();
    final data = doc['data'];
    if (doc['success'] == false ||
        data is! Map ||
        data['userId'] != owner ||
        data['messages'] is! List) {
      throw const ApiFailure('完整对话同步结果无效，对话已保留');
    }
    if (snapshot != null &&
        !snapshot.matches(DiarySnapshot.parse(data['snapshot']))) {
      throw const ApiFailure('读取期间对话已改变，请重试', status: 409);
    }
    return data;
  }

  Future<DiaryConversation> read() async {
    final rows = <DiaryMessage>[], seen = <String>{}, cursors = <String>{};
    DiarySnapshot? snapshot;
    String? cursor;
    int? total;
    do {
      final data = await _page(cursor, snapshot);
      final count = data['total'];
      if (count is! int ||
          count < 0 ||
          count > 10000 ||
          (total != null && total != count)) {
        throw const ApiFailure('完整对话条数异常，已保留原对话');
      }
      total = count;
      final messages = data['messages'] as List;
      final next = data['nextCursor'];
      if (total == 0 &&
          messages.isEmpty &&
          data['snapshot'] == null &&
          next == null) {
        return (messages: const <DiaryMessage>[], snapshot: null);
      }
      snapshot ??= DiarySnapshot.parse(data['snapshot']);
      if (snapshot == null ||
          messages.isEmpty ||
          rows.length + messages.length > total) {
        throw const ApiFailure('完整对话分页不完整，请重新读取会话');
      }
      for (final item in messages) {
        if (item is! Map) throw const ApiFailure('完整对话分页结果无效，请重试');
        final id = item['id'], role = item['role'], content = item['content'];
        if (id is! String ||
            id.isEmpty ||
            !seen.add(id) ||
            content is! String ||
            role is! String ||
            !const {'user', 'assistant'}.contains(role)) {
          throw const ApiFailure('完整对话分页结果无效，请重试');
        }
        rows.add((id: id, role: role, content: content));
      }
      if (next != null &&
          (next is! String ||
              next != rows.last.id ||
              next.length > 128 ||
              !cursors.add(next))) {
        throw const ApiFailure('日记分页位置异常，请重新读取会话');
      }
      cursor = next as String?;
    } while (cursor != null);
    if (rows.length != total || rows.last.id != snapshot.lastId) {
      throw const ApiFailure('完整对话尚未同步，请重试');
    }
    return (
      messages: List<DiaryMessage>.unmodifiable(rows),
      snapshot: snapshot,
    );
  }

  /// Re-read the end of the same snapshot before saving the generated entry.
  Future<void> validate(DiarySnapshot snapshot) async {
    final page = await _page(snapshot.lastId, snapshot);
    if ((page['messages'] as List).isNotEmpty || page['nextCursor'] != null) {
      throw const ApiFailure('会话边界已改变，请重新读取', status: 409);
    }
  }

  /// POST is intentional. Some proxies discard DELETE bodies, which would
  /// turn a bounded operation into an unconditional reset on older servers.
  Future<int> finish(DiarySnapshot snapshot) async {
    checkSession();
    final doc = await request('POST', '/api/room/chat/finish', {
      'snapshot': snapshot.toJson(),
    });
    checkSession();
    final data = doc['data'];
    if (doc['success'] == false ||
        data is! Map ||
        data['deletedCount'] is! int ||
        data['remainingCount'] is! int ||
        (data['remainingCount'] as int) < 0 ||
        (data['deletedCount'] as int) <= 0) {
      throw const ApiFailure('结束会话的结果尚未确认，请重新同步');
    }
    return data['remainingCount'] as int;
  }
}

/// Use the website's total budget across the full chronology. The opening
/// messages therefore survive even in conversations longer than 60 exchanges.
String _compact(String text, int limit) {
  final value = text.replaceAll('\r\n', '\n').trim();
  if (value.length <= limit) return value;
  final end = (value.codeUnitAt(limit - 1) & 0xfc00) == 0xd800
      ? limit - 1
      : limit;
  return '${value.substring(0, end)}…';
}

List<DiaryMessage> normalizeDiaryMessages(Iterable<DiaryMessage> rows) {
  final result = <DiaryMessage>[];
  for (final row in rows) {
    if (!const {'user', 'assistant'}.contains(row.role)) continue;
    final content = _compact(row.content, 1500);
    if (content.isEmpty ||
        (result.isNotEmpty &&
            result.last.role == row.role &&
            result.last.content == content)) {
      continue;
    }
    result.add((id: row.id, role: row.role, content: content));
  }
  if (result.isEmpty) return result;
  final budget = (180000 ~/ result.length).clamp(1, 1500);
  return [
    for (final row in result)
      (id: row.id, role: row.role, content: _compact(row.content, budget)),
  ];
}

String diaryTimestamp(DateTime time) =>
    '${time.year}年${time.month}月${time.day}日${time.hour}点${time.minute == 0 ? "" : "${time.minute}分"}';

String diaryInstructions(Map<String, dynamic> persona, num? outputTokens) {
  final name = persona['name'] ?? '角色';
  final max = outputTokens == null || !outputTokens.isFinite
      ? 900
      : (outputTokens * .4).floor().clamp(20, 900);
  final min = (max * .65).floor().clamp(1, 400);
  return [
    '你是「$name」，请以「$name」的第一人称，把刚刚结束的这段对话写成一篇私人日记。',
    for (final field in const [
      ('description', '角色设定', 1600),
      ('personality', '性格与口吻', 1200),
      ('scenario', '相处背景', 800),
      ('creator_notes', '补充设定', 1200),
    ])
      if ((persona[field.$1] ?? '').toString().trim().isNotEmpty)
        '${field.$2}：${_compact(persona[field.$1].toString(), field.$3)}',
    '写作要求：',
    '1. 严格只输出日记正文，不要输出 JSON、Markdown 代码块、标题行、写作说明或额外解释。',
    '2. 用第一人称写，语气、称呼和说话习惯必须和角色设定一致。',
    '3. 只依据提供的对话内容来写，可以合理补足环境、动作与心理描写，但不要编造对话里不存在的重要事件或新角色。',
    '4. 篇幅以 $min 到 $max 字为宜，分成若干自然段。允许使用少量颜文字，不要每段都加。',
    '5. 不要在正文里写日期标题、时间戳或「日记书写时间」这类附加行，系统会统一补上。',
  ].join('\n');
}

String diaryPrompt(List<DiaryMessage> messages, String name, DateTime now) => [
  '以下是刚刚结束的对话记录：',
  '<对话开始>',
  for (final row in messages)
    '${row.role == "user" ? "对方" : name}：${row.content}',
  '<对话结束>',
  '\n现在是 ${diaryTimestamp(now)}，请写这一天的日记。',
  '请直接输出日记正文。',
].join('\n');

String cleanDiaryContent(String text) {
  var s = text.trim();
  s =
      RegExp(
        r'^\x60{3}(?:json|markdown|md|text)?\s*([\s\S]*?)\s*\x60{3}$',
        caseSensitive: false,
      ).firstMatch(s)?.group(1) ??
      s;
  if (s.trim().startsWith('{')) {
    try {
      final envelope = jsonDecode(s);
      if (envelope is Map) {
        for (final key in const ['diary', 'content', 'text', 'reply']) {
          final body = envelope[key];
          if (body is String && body.trim().isNotEmpty) {
            s = body;
            break;
          }
        }
      }
    } on FormatException {
      /* Plain prose can also start with a brace. */
    }
  }
  return s
      .replaceAll(
        RegExp(r'<think>[\s\S]*?(?:</think>|$)', caseSensitive: false),
        '',
      )
      .replaceFirst(RegExp(r'^\s*(?:【日记】|日记[：:]\s*)\s*'), '')
      .replaceAll(RegExp(r'[ \t]+$', multiLine: true), '')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .replaceFirst(RegExp(r'\n*【日记书写时间为[^】]*】\s*$'), '')
      .replaceFirst(RegExp(r'\n*(?:日记书写时间|书写时间)[：:][^\n]*$'), '')
      .trim();
}
