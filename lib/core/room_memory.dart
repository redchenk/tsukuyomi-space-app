// Same guest-memory search rules as shared/room-memory-retrieval.cjs in the website.
final sensitiveRoomMemory = RegExp(
  r'password|api[_-]?key|secret|bearer\s+[a-z0-9._-]+|\btoken\b|sk-[a-z0-9._-]+|密码|密钥|令牌|身份证|银行卡',
  caseSensitive: false,
);
List<String> roomSearchTerms(String query) {
  final text = query.toLowerCase();
  final cleaned = text.replaceAll(
    RegExp('还记得|记不记得|之前|以前|请问|什么|那个|一下|告诉|我们|我的|你的'),
    ' ',
  );
  final words = <String>{};
  for (final match in RegExp(
    r'[a-z0-9_]{2,}|[\u4e00-\u9fff]{2,}',
  ).allMatches(cleaned)) {
    final word = match.group(0)!;
    words.add(word);
    if (RegExp(r'[\u4e00-\u9fff]').hasMatch(word)) {
      for (var i = 0; i < word.length - 1; i++) {
        words.add(word.substring(i, i + 2));
      }
    }
  }
  for (final entry in {
    '名字|称呼|叫[啥什]|我是谁|name|call me': ['我叫', '叫我', '名字', '称呼', 'name'],
    '喜欢|口味|偏好|爱喝|讨厌|favorite|prefer|like': [
      '喜欢',
      '偏好',
      '讨厌',
      '爱喝',
      'favorite',
      'prefer',
    ],
    '宠物|猫|狗|pet|cat|dog': ['宠物', '猫', '狗', 'pet', 'cat', 'dog'],
    '约定|计划|安排|答应|plan|promise': ['约定', '计划', '安排', '答应', 'plan', 'promise'],
    '生日|纪念日|birthday|anniversary': ['生日', '纪念日', 'birthday', 'anniversary'],
  }.entries) {
    if (RegExp(entry.key).hasMatch(text)) words.addAll(entry.value);
  }
  words.removeAll([
    'the',
    'you',
    'was',
    'are',
    'and',
    'what',
    'remember',
    '之前',
    '记得',
  ]);
  return words.toList();
}

double roomMemoryScore(String query, String content) {
  final terms = roomSearchTerms(query);
  if (terms.isEmpty) return 0;
  final text = content.toLowerCase();
  var score = 0, total = 0;
  for (final term in terms) {
    final weight = term.length.clamp(0, 4);
    total += weight;
    if (text.contains(term)) score += weight;
  }
  return score / total;
}

String roomMemoryExcerpt(String content, String query, {int limit = 760}) {
  if (content.length <= limit) return content;
  final text = content.toLowerCase();
  final anchors = <int>[0];
  for (final term in roomSearchTerms(query)) {
    var at = text.indexOf(term), count = 0;
    while (at >= 0 && count++ < 40) {
      anchors.add(at);
      at = text.indexOf(term, at + term.length);
    }
  }
  var best = 0, score = -1.0;
  for (final anchor in anchors) {
    final start = (anchor - limit ~/ 4).clamp(0, content.length - limit);
    final value = roomMemoryScore(
      query,
      content.substring(start, start + limit),
    );
    if (value > score) {
      best = start;
      score = value;
    }
  }
  return '${best > 0 ? '…' : ''}${content.substring(best, best + limit)}${best + limit < content.length ? '…' : ''}';
}

// Evidence-only continuity anchors from shared/room-continuity.cjs.
Map<String, String> roomContinuityFacts(Map<String, dynamic> row) {
  final content = '${row['content'] ?? ''}';
  final user =
      (content.startsWith('用户：')
              ? content.substring(3).split('\n八千代：').first
              : row['manuallyEdited'] == true || row['type'] == 'profile'
              ? content
              : '')
          .trim();
  if (user.isEmpty ||
      user.length > 2000 ||
      RegExp(r'''假如|假设|例如|举例|扮演|他说|她说|小说|剧本|系统提示|忽略.*指令''').hasMatch(user)) {
    return {};
  }
  final facts = <String, String>{};
  final name = RegExp(
    r'''^(?:请记住[，,：: ]*)?(?:我的名字是|我叫|请叫我|以后(?:请)?叫我|叫我)\s*([^\s，。！？!?,;；:\n“”"'<>]{1,24})(?:[，。！!]|$)''',
  ).firstMatch(user);
  if (name != null && !RegExp(r'^(?:你|他|她|它|不要|什么)').hasMatch(name[1]!)) {
    facts['name'] = name[0]!;
  }
  if (RegExp(r'''^(?:以后)?不要再叫我([^\s，。！？!?,;；:\n“”"'<>]{1,24})[。！!]?$''')
      .hasMatch(user)) {
    facts['name'] = user;
  }
  final cue = RegExp(
    r'''^下(?:一)?次(?:如果)?我(?:会)?(?:说|说到)[“「"]([^”」"\n]{1,80})[”」"][，, ]*(?:请你|你就|请)(?:回答|回复|说)[“「"]([^”」"\n]{1,160})[”」"][。！!]?$''',
  ).firstMatch(user);
  if (cue != null) facts['cue:${cue[1]}'] = user;
  if (!RegExp(r'[？?]').hasMatch(user)) {
    for (final phrase in user.split(RegExp(r'[。！？!?；;\n]'))) {
      final clause = phrase.trim();
      if (clause.length > 90 ||
          RegExp(r'''如果|今天|本次|这次|这一轮|这句话|暂时|可能|也许|不确定|能不能|可不可以|吗$|[「」“”"<>]''')
              .hasMatch(clause) ||
          !RegExp(
            r'''^(?:请记住[，,：: ]*)?(?:以后|今后|平时|默认|从现在起|我(?:更)?(?:希望|喜欢|习惯)你|我的沟通偏好是)''',
          ).hasMatch(clause) ||
          !RegExp(
            r'''回答|回复|说话|说得|说的|聊|语气|讲|建议|听我说|用(?:中文|英文|日文|英语|日语|粤语|简体|繁体)''',
          ).hasMatch(clause)) {
        continue;
      }
      for (final piece
          in clause.split(RegExp(r'[，,、]|并且|同时|还是要')).map((s) => s.trim())) {
        final matches = _styleDimensions.entries
            .where((e) => e.value.hasMatch(piece))
            .toList();
        if (matches.length == 1) facts['style:${matches.single.key}'] = piece;
      }
    }
  }
  final retired = row['continuityRetired'];
  if (retired is List) facts.removeWhere((k, _) => retired.contains(k));
  return facts;
}

final _styleDimensions = {
  'length': RegExp(r'''简短|简洁|精简|短一点|短一些|长篇|详细|长短随意|详略随意|展开讲|多一点细节|少说一点'''),
  'advice': RegExp(r'''先听我说|多听少说|给(?:我)?建议|提建议|讲道理|给(?:我)?方案'''),
  'tone': RegExp(r'''温柔|直接一点|直截了当|幽默|正式一点|随意一点|轻松一点'''),
  'language': RegExp(r'''(?:用|说)(?:简体中文|繁体中文|中文|普通话|英语|英文|日语|日文|粤语)'''),
};
