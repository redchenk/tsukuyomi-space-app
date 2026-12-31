import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../core/agent/agent_types.dart';
import '../../core/models.dart';
import '../../core/article_categories.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../room/room_controller.dart';
import 'article_draft_store.dart';
import 'edition_topics.dart';
import 'native_asset_service.dart';
import 'site_widgets.dart';

class NativeArticleEditor extends ChangeNotifier implements AgentArticleDraft {
  NativeArticleEditor(this.room, this.path, {NativeAssetService? service})
    : assets = service ?? NativeAssetService(room) {
    _scope = assets.scope;
    _baseline = Map.of(fields);
    room.addListener(_accountChanged);
    room.articleDrafts[draftKey] = this;
  }
  final RoomController room;
  final NativeAssetService assets;
  late final _categoryWatch = ArticleCategoryWatch(_categoriesChanged);
  set categoriesVisible(bool visible) => _categoryWatch.visible = visible;

  void _categoriesChanged(List<Map<String, dynamic>> items) {
    if (_disposed || published || _scope != assets.scope) return;
    categories = items;
    final before = fields['category'];
    if (before != '' &&
        !allowedCategories.any((item) => item['name'] == before)) {
      final fallback = allowedCategories.any((item) => item['name'] == '其他')
          ? '其他'
          : allowedCategories.firstOrNull?['name'] ?? '';
      fields['category'] = fallback;
      if (_baseline['category'] == before) _baseline['category'] = fallback;
      if (!loading && !submitting && dirty) {
        _queueSave();
        return;
      }
    }
    _changed();
  }

  final String path;
  @override
  final fields = <String, dynamic>{
    'title': '',
    'category': '其他',
    'read_time': '5 min',
    'excerpt': '',
    'content': '',
    'content_format': 'markdown',
    'cover_image': null,
    'cover_image_asset_id': null,
    'status': 'published',
  };
  List<Map<String, dynamic>> categories = [];
  Map<String, dynamic> _baseline = {};
  bool loading = true,
      submitting = false,
      summarizing = false,
      moderator = false;
  String error = '', notice = '', summaryMessage = '', _scope = '';
  int _request = 0, _summary = 0, _draftRevision = 0;
  bool _disposed = false;
  ArticleDraftStore? _draft;
  bool automatic = false,
      _preserveCategory = false,
      _categoryChanged = false,
      published = false;
  bool draftFailed = false, draftConflict = false, draftSaving = false;
  String? _previous;
  DateTime? _lastChange;
  Timer? _maxWait;
  final _past = <Map<String, dynamic>>[], _future = <Map<String, dynamic>>[];
  bool get canUndo => _past.isNotEmpty && !loading && !submitting && !published;
  bool get canRedo =>
      _future.isNotEmpty && !loading && !submitting && !published;
  bool get _editable => !_disposed && !loading && !submitting && !published;
  String get draftLabel => draftConflict
      ? '另一窗口已修改草稿，请导出备份'
      : draftFailed
      ? '本机草稿未保存，请导出备份'
      : draftSaving
      ? '正在保存'
      : notice == '草稿已保存到本机' || notice == '已恢复本机草稿'
      ? '已存本机'
      : '本机草稿';
  String get exportText => [
    if (textOf(fields, 'title').isNotEmpty) '# ${fields['title']}',
    if (textOf(fields, 'excerpt').isNotEmpty) '> ${fields['excerpt']}',
    textOf(fields, 'content'),
  ].join('\n\n');
  String get exportName {
    final title = textOf(fields, 'title').trim();
    final base = String.fromCharCodes(
      (title.isEmpty ? '本机草稿' : title).runes.take(100),
    );
    return '${base.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '-')}.md';
  }

  void _record(String? field) {
    final now = DateTime.now();
    if (field == null ||
        _previous != field ||
        _lastChange == null ||
        now.difference(_lastChange!).inMilliseconds > 650) {
      _past.add(Map.of(fields));
      if (_past.length > 40) _past.removeAt(0);
    }
    _previous = field;
    _lastChange = now;
    _future.clear();
  }

  void moveHistory({bool redo = false}) {
    if (redo ? !canRedo : !canUndo) return;
    (redo ? _past : _future).add(Map.of(fields));
    fields.addAll((redo ? _future : _past).removeLast());
    _previous = null;
    _queueSave();
  }

  void replaceFields(Map<String, dynamic> next) {
    if (!_editable || next.keys.any((key) => !fields.containsKey(key))) return;
    _record(null);
    fields.addAll(next);
    if (next.containsKey('category')) _categoryChanged = true;
    _queueSave();
  }

  void _cancelSave() {
    _draftTimer?.cancel();
    _maxWait?.cancel();
    _maxWait = null;
    draftSaving = false;
  }

  String _draftData() => dirty
      ? jsonEncode({
          'fields': Map.of(fields),
          'savedAt': DateTime.now().toUtc().toIso8601String(),
          'categoryChanged': _categoryChanged,
          if (id.isNotEmpty)
            'origin': sha256
                .convert(utf8.encode(jsonEncode(_baseline)))
                .toString(),
        })
      : '';
  void _resetState() {
    _categoryWatch.reset();
    _cancelSave();
    _past.clear();
    _future.clear();
    _previous = null;
    _draft = null;
    _previousDraft = null;
    _categoryChanged = _preserveCategory = automatic = draftConflict =
        draftFailed = published = false;
    summaryMessage = '';
  }

  Timer? _draftTimer;
  String get id => Uri.parse(path).queryParameters['id'] ?? '';
  @override
  String get draftKey =>
      'article-editor:${assets.scope}:${id.isEmpty ? 'new' : id}';
  @override
  String get revision =>
      sha256.convert(utf8.encode(jsonEncode(fields))).toString();

  @override
  void applyAgentDraft(String expectedRevision, Map<String, dynamic> changes) {
    if (!_editable) {
      throw const ApiFailure('文章正在操作，请稍后重试');
    }
    if (expectedRevision != revision) {
      throw const ApiFailure('草稿已被修改，请重新读取并比较差异', status: 409);
    }
    if (changes.keys.any((key) => !fields.containsKey(key))) {
      throw const ApiFailure('文章字段无效');
    }
    for (final entry in changes.entries) {
      if (!{'cover_image', 'cover_image_asset_id'}.contains(entry.key) &&
          entry.value is! String) {
        throw const ApiFailure('文章字段必须是文本');
      }
    }
    replaceFields(changes);
  }

  bool get dirty => jsonEncode(fields) != jsonEncode(_baseline);
  List<Map<String, dynamic>> get allowedCategories =>
      categories.where((item) => moderator || item['name'] != '公告').toList();
  String get articleReadPath =>
      '${moderator ? '/api/moderation/articles' : '/api/user/articles'}/${Uri.encodeComponent(id)}';
  void _changed() {
    if (!_disposed) notifyListeners();
  }

  void _accountChanged() {
    if (_scope == assets.scope || _disposed) return;
    final draft = _draft;
    if (dirty && draft != null && !draftConflict && !hasPreviousDraft) {
      unawaited(draft.write(_draftData()).catchError((_) => false));
    }
    _resetState();
    final oldKey = 'article-editor:$_scope:${id.isEmpty ? 'new' : id}';
    if (identical(room.articleDrafts[oldKey], this)) {
      room.articleDrafts.remove(oldKey);
    }
    _scope = assets.scope;
    room.articleDrafts[draftKey] = this;
    _request++;
    _summary++;
    _draftRevision++;
    _draftTimer?.cancel();
    fields.updateAll(
      (key, value) => switch (key) {
        'read_time' => '5 min',
        'category' => '其他',
        'content_format' => 'markdown',
        'status' => 'published',
        'cover_image' || 'cover_image_asset_id' => null,
        _ => '',
      },
    );
    _baseline = Map.of(fields);
    moderator = false;
    categories = [];
    notice = '';
    error = '';
    submitting = false;
    summarizing = false;
    initialize();
  }

  Future<void> initialize() async {
    if (_disposed || submitting) return;
    final ticket = ++_request, scope = assets.scope;
    if (!loading && dirty && _draft != null && !await saveDraft()) return;
    if (_disposed || ticket != _request || scope != assets.scope) return;
    _resetState();
    if (_baseline.isNotEmpty) fields.addAll(_baseline);
    notice = '';
    loading = true;
    error = '';
    _changed();
    bool current() => !_disposed && ticket == _request && scope == assets.scope;
    if (room.account == null || room.sessionExpired) {
      loading = false;
      _changed();
      return;
    }
    try {
      final analysis = EditionAnalysis.of(room);
      final status = analysis.available();
      final selection = analysis
          .details('article', id)
          .timeout(const Duration(milliseconds: 1800), onTimeout: () => null);
      final results = await Future.wait([
        assets.request('GET', '/api/user/profile'),
        assets.request('GET', '/api/article-categories'),
      ]);
      final enabled = await status, info = await selection;
      if (!current()) return;
      automatic = enabled == true || info?['automatic'] == true;
      _preserveCategory = id.isEmpty ? enabled == null : info == null;
      final role = mapOf(results[0]['data'])['role'];
      moderator = role == 'admin' || role == 'super_admin';
      categories = _categoryWatch.seed(
        assets.repository.api,
        room.settings.siteUrl,
        results[1],
      );
      if (id.isNotEmpty) {
        final response = await assets.request('GET', articleReadPath);
        if (!current()) return;
        final article = mapOf(response['data']);
        for (final key in fields.keys) {
          if (article.containsKey(key)) fields[key] = article[key];
        }
      }
      if (!allowedCategories.any(
        (item) => item['name'] == fields['category'],
      )) {
        fields['category'] =
            allowedCategories.any((item) => item['name'] == '其他')
            ? '其他'
            : allowedCategories.firstOrNull?['name'] ?? '';
      }
      if (automatic && (id.isEmpty || info?['automatic'] == true)) {
        fields['category'] = '';
      }
      _baseline = Map.of(fields);
      final revision = _draftRevision,
          draft = ArticleDraftStore(room.storage, draftKey);
      _draft = draft;
      String saved;
      try {
        saved = await draft.open();
      } catch (_) {
        if (current()) draftFailed = true;
        return;
      }
      if (!current() || revision != _draftRevision) return;
      if (saved.isNotEmpty) {
        try {
          final data = mapOf(jsonDecode(saved)), form = mapOf(data['fields']);
          if (id.isNotEmpty &&
              data['origin'] !=
                  sha256
                      .convert(utf8.encode(jsonEncode(_baseline)))
                      .toString()) {
            notice = '站点内容已有更新，保留了原本机草稿，可从工具中恢复';
            _previousDraft = form;
            return;
          }
          _restore(form);
          _categoryChanged = data['categoryChanged'] == true;
          notice = '已恢复本机草稿';
        } catch (_) {
          notice = '本机草稿无法读取，已保留站点内容';
        }
      }
    } catch (e) {
      if (current()) error = '$e';
    } finally {
      if (current()) {
        loading = false;
        _changed();
      }
    }
  }

  Map<String, dynamic>? _previousDraft;
  bool get hasPreviousDraft => _previousDraft != null;
  void _restore(Map<String, dynamic> form) {
    for (final key in fields.keys) {
      final v = form[key];
      if (key == 'category' &&
          !allowedCategories.any((i) => i['name'] == v) &&
          !(automatic && v == '')) {
        continue;
      }
      if (key == 'status' && !moderator) continue;
      if (key == 'content_format' && !['html', 'markdown'].contains(v)) {
        continue;
      }
      if (v is String ||
          (key.startsWith('cover_image') &&
              form.containsKey(key) &&
              v == null)) {
        fields[key] = v;
      }
    }
  }

  void restorePreviousDraft() {
    if (!_editable || _previousDraft == null) return;
    _record(null);
    _restore(_previousDraft!);
    _previousDraft = null;
    notice = '已恢复本机草稿';
    _queueSave();
  }

  void change(String key, dynamic value) {
    if (!_editable || !fields.containsKey(key)) return;
    if (key == 'category') _categoryChanged = true;
    if (fields[key] == value) return;
    _record(key);
    fields[key] = value;
    _queueSave();
  }

  void _queueSave() {
    _draftRevision++;
    _draftTimer?.cancel();
    draftSaving = true;
    _changed();
    final scope = assets.scope;
    void store() {
      if (!_disposed && scope == assets.scope && !submitting && !published) {
        unawaited(saveDraft());
      }
    }

    _draftTimer = Timer(const Duration(milliseconds: 460), store);
    _maxWait ??= Timer(const Duration(seconds: 2), store);
  }

  @override
  Future<bool> saveDraft() async {
    final draft = _draft, rev = _draftRevision;
    if (draft == null || published || _disposed || loading) return false;
    _cancelSave();
    if (_previousDraft != null) {
      draftConflict = true;
      _changed();
      return false;
    }
    final changed = dirty;
    try {
      final saved = await draft.write(_draftData());
      if (!_disposed && draft == _draft && rev == _draftRevision) {
        draftConflict = !saved;
        draftFailed = false;
        notice = saved && changed ? '草稿已保存到本机' : '';
        _changed();
      }
      return saved && rev == _draftRevision;
    } catch (_) {
      if (!_disposed && draft == _draft) {
        draftFailed = true;
        _changed();
      }
      return false;
    }
  }

  Future<void> discardDraft() async {
    final draft = _draft;
    if (!_editable || draft == null) return;
    _cancelSave();
    final revision = ++_draftRevision;
    try {
      final ok = await draft.write('');
      if (_disposed || draft != _draft || revision != _draftRevision) return;
      if (!ok) {
        draftConflict = true;
        return;
      }
      _previousDraft = null;
      draftFailed = draftConflict = false;
      _record(null);
      fields.addAll(_baseline);
      _categoryChanged = false;
      notice = '已恢复站点内容';
    } catch (_) {
      if (!_disposed && draft == _draft) draftFailed = true;
    } finally {
      if (!_disposed && draft == _draft) _changed();
    }
  }

  Future<void> summarize() async {
    if (summarizing || submitting || loading) return;
    final content = '${fields['content']}'.trim(),
        excerpt = '${fields['excerpt']}',
        format = fields['content_format'];
    if (content.isEmpty) {
      summaryMessage = '先写下正文再生成摘要';
      _changed();
      return;
    }
    final scope = assets.scope, ticket = ++_summary;
    summarizing = true;
    summaryMessage = '';
    _changed();
    try {
      final result = await assets.request('POST', '/api/articles/summarize', {
        'content': content,
        'content_format': format,
      });
      if (_disposed || scope != assets.scope || ticket != _summary) return;
      if (content != '${fields['content']}'.trim() ||
          excerpt != fields['excerpt'] ||
          format != fields['content_format']) {
        summaryMessage = '正文或摘要已变化，请重新生成';
        return;
      }
      change('excerpt', textOf(mapOf(result['data']), 'excerpt'));
      summaryMessage = '摘要已生成';
    } catch (e) {
      if (!_disposed && scope == assets.scope && ticket == _summary) {
        summaryMessage = '$e';
      }
    } finally {
      if (!_disposed && scope == assets.scope && ticket == _summary) {
        summarizing = false;
        _changed();
      }
    }
  }

  @override
  Future<Map<String, dynamic>?> submit() async {
    if (!_editable || summarizing) return null;
    if (room.account == null || room.sessionExpired) {
      error = '请先登录';
      _changed();
      return null;
    }
    if ([
      'title',
      if (!automatic) 'category',
      'read_time',
      'content',
    ].any((key) => '${fields[key] ?? ''}'.trim().isEmpty)) {
      error = '请填写标题、分类、阅读时长与正文';
      _changed();
      return null;
    }
    if (!(automatic && fields['category'] == '') &&
        !allowedCategories.any((item) => item['name'] == fields['category'])) {
      error = '请选择有效的文章分类';
      _changed();
      return null;
    }
    final scope = assets.scope, draft = _draft;
    submitting = true;
    _changed();
    final saved = await saveDraft();
    if (_disposed || scope != assets.scope || draft != _draft) return null;
    error = '';
    _changed();
    try {
      final body = {
        ...fields,
        'title': '${fields['title']}'.trim(),
        'content': '${fields['content']}'.trim(),
      };
      if (_preserveCategory &&
          !_categoryChanged &&
          fields['category'] == _baseline['category']) {
        body.remove('category');
      }
      final endpoint = id.isEmpty
          ? '/api/articles'
          : moderator
          ? '$articleReadPath/save'
          : articleReadPath;
      final result = await assets.request(
        id.isEmpty || moderator ? 'POST' : 'PUT',
        endpoint,
        body,
      );
      if (_disposed || scope != assets.scope) return null;
      published = true;
      _baseline = Map.of(fields);
      if (saved && draft != null) {
        try {
          await draft.write('');
        } catch (_) {
          if (!_disposed && scope == assets.scope) draftFailed = true;
        }
      }
      if (_disposed || scope != assets.scope) return null;
      notice =
          automatic &&
              fields['category'] == '' &&
              fields['status'] == 'published'
          ? '已保存，AI 正在分类'
          : id.isEmpty
          ? '文章已发布'
          : '文章已保存';
      _changed();
      return result;
    } catch (e) {
      if (!_disposed && scope == assets.scope) {
        error = '$e';
        _changed();
      }
      return null;
    } finally {
      if (!_disposed && scope == assets.scope) {
        submitting = false;
        _changed();
      }
    }
  }

  @override
  void dispose() {
    if (identical(room.articleDrafts[draftKey], this)) {
      room.articleDrafts.remove(draftKey);
    }
    _categoryWatch.dispose();
    _disposed = true;
    _request++;
    _summary++;
    _cancelSave();
    room.removeListener(_accountChanged);
    super.dispose();
  }
}

const nativeMarkdownTemplates = {
  '表格': '| 项目 | 说明 |\n| :--- | :--- |\n| 月读空间 | 写下你的内容 |',
  '任务清单': '- [ ] 待完成的事项\n- [x] 已完成的事项',
  '提示框': '::: tip 小提示\n这里可以使用 **加粗**、列表和链接。\n:::',
  'GitHub 提示': '> [!IMPORTANT]\n> 请注意这条信息。',
  '折叠内容': '::: details 点击展开\n这里是可折叠的正文。\n:::',
  '代码块': '```javascript title="example.js"\nconst message = "Hello, Tsukuyomi!";\nconsole.log(message);\n```',
  '数学公式': '\$\$\nE = mc^2\n\$\$',
  '脚注': '需要说明的内容[^note]\n\n[^note]: 写下补充说明或资料来源。',
  '图片画廊': '::: gallery\n![图片说明](https://example.com/image-1.jpg)\n\n![图片说明](https://example.com/image-2.jpg)\n:::',
  '缩写释义': '*[SSR]: Server-Side Rendering\n\nSSR 可以让正文更早呈现。',
  '下标': 'H~2~O',
  '上标': 'x^2^',
};

class NativeMarkdownListFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (!oldValue.selection.isCollapsed ||
        !newValue.composing.isCollapsed ||
        !oldValue.selection.isValid ||
        newValue.text.length != oldValue.text.length + 1) {
      return newValue;
    }
    final cursor = oldValue.selection.start;
    if (newValue.text != oldValue.text.replaceRange(cursor, cursor, '\n')) {
      return newValue;
    }
    final lineStart = cursor == 0
        ? 0
        : oldValue.text.lastIndexOf('\n', cursor - 1) + 1;
    String? fence;
    for (final previous in oldValue.text.substring(0, lineStart).split('\n')) {
      final match = RegExp(r'^ {0,3}(`{3,}|~{3,})(.*)$').firstMatch(previous);
      if (match == null) continue;
      final delimiter = match.group(1)!;
      if (fence == null) {
        fence = delimiter;
      } else if (delimiter[0] == fence[0] &&
          delimiter.length >= fence.length &&
          match.group(2)!.trim().isEmpty) {
        fence = null;
      }
    }
    if (fence != null) return newValue;
    final line = oldValue.text.substring(lineStart, cursor);
    final match = RegExp(
      r'^(\s*)(?:([-+*])\s+(\[[ xX]\]\s+)?|(\d+)([.)])\s+|([>])\s+)(.*)$',
    ).firstMatch(line);
    if (match == null) return newValue;
    if (match.group(7)!.trim().isEmpty) {
      return TextEditingValue(
        text: oldValue.text.replaceRange(lineStart, cursor, ''),
        selection: TextSelection.collapsed(offset: lineStart),
      );
    }
    final prefix = match.group(2) != null
        ? '${match.group(2)} ${match.group(3) != null ? '[ ] ' : ''}'
        : match.group(4) != null
        ? '${int.parse(match.group(4)!) + 1}${match.group(5)} '
        : '${match.group(6)} ';
    final insertion = '\n${match.group(1)}$prefix';
    return TextEditingValue(
      text: oldValue.text.replaceRange(cursor, cursor, insertion),
      selection: TextSelection.collapsed(offset: cursor + insertion.length),
    );
  }
}
