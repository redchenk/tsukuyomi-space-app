import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../core/models.dart';
import '../../core/site_client.dart';
import '../room/room_controller.dart';
import '../site/site_widgets.dart' show mapOf, rowsOf;
import 'pixel_document.dart';
import '../site/edition_session.dart';

class PixelSession extends ChangeNotifier {
  PixelSession(this.controller) {
    _scope = _accountScope;
    controller.addListener(_accountChanged);
    document.addListener(_documentChanged);
  }
  final RoomController controller;
  final document = PixelDocument();
  String title = '', description = '', sort = 'latest', error = '', notice = '';
  String? editingId;
  List<Map<String, dynamic>> artworks = [];
  bool loading = false, working = false, ownOnly = false;
  int page = 1, total = 0, _request = 0;
  int get totalPages => (total / 12).ceil().clamp(1, 100000);
  bool _disposed = false, _restoring = false;
  bool initialArt = false, draftSaved = true, draftSaveFailed = false;
  bool _guestDrawing = false;
  int _serial = 0, _lastDocument = 0;
  String exampleTitle = '月光小屋', exampleDescription = '月光落在湖面，小屋的窗户还亮着。';
  String? _entryId;
  // After the login sheet closes, keep publishing the visible guest canvas.
  // The signed-in user's separate draft must survive this hand-off.
  String? _carriedDraft;
  bool get unsaved => !draftSaved && !initialArt;
  bool get isGuest => controller.account == null || controller.sessionExpired;

  late String _scope;
  String get _accountScope =>
      '${endpointUri(controller.settings.siteUrl).origin}:${controller.sessionExpired ? 'guest' : controller.account?.id ?? 'guest'}';
  Timer? _draftTimer;
  Future<void> _saveQueue = Future.value();
  String get draftKey => _carriedDraft ?? 'pixel-draft:$_scope';
  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> initialize(String path) async {
    final query = Uri.parse(path).queryParameters;
    _entryId = query['edit'];
    final scope = _scope, serial = _serial;
    final gallery = loadGallery();
    if (query.containsKey('edit')) {
      if (_entryId!.isNotEmpty) await editArtwork(_entryId!);
    } else {
      final restored = await restoreDraft();
      if (!restored &&
          !_disposed &&
          _scope == scope &&
          serial == _serial &&
          !document.stroking &&
          document.paintedCount == 0 &&
          title.isEmpty &&
          description.isEmpty) {
        example(initial: true);
      }
    }
    await gallery;
  }

  void example({bool initial = false}) {
    if (document.stroking) return;
    _entryId = null;
    _restoring = true;
    document.moonExample(initial: initial);
    editingId = null;
    title = exampleTitle;
    description = exampleDescription;
    _lastDocument = document.revision;
    _restoring = false;
    initialArt = initial;
    if (initial) {
      draftSaved = true;
      _changed();
    } else {
      _dirty();
    }
  }

  void newCanvas(int width, int height) {
    _entryId = null;
    _carriedDraft = null;
    final reset = initialArt;
    _restoring = true;
    document.startCanvas(width, height, resetPalette: reset);
    title = description = '';
    editingId = null;
    _lastDocument = document.revision;
    _restoring = false;
    _dirty();
  }

  void keepVisibleDraftForLogin() {
    if (isGuest && _entryId == null && !initialArt) _guestDrawing = true;
  }

  void _accountChanged() {
    if (_scope == _accountScope) return;
    final migrate =
        _scope.endsWith(':guest') &&
        _guestDrawing &&
        !isGuest &&
        _accountScope.startsWith(_scope.substring(0, _scope.length - 5));
    unawaited(saveDraft(explicit: false));
    _carriedDraft = migrate ? draftKey : null;
    _scope = _accountScope;
    _request++;
    _serial++;
    _guestDrawing = false;
    working = false;
    loading = false;
    artworks = [];
    editingId = null;
    ownOnly = false;
    page = 1;
    total = 0;
    error = notice = '';
    draftSaveFailed = false;
    if (migrate) {
      _dirty();
      unawaited(loadGallery());
      return;
    }
    _restoring = true;
    document.load(
      PixelSnapshot(
        width: 192,
        height: 108,
        pixels: List.filled(192 * 108, -1),
        palette: pixelPresetPalette,
        background: '#ffffff',
      ),
    );
    document.selected = 3;
    title = description = '';
    initialArt = false;
    draftSaved = true;
    _lastDocument = document.revision;
    _restoring = false;
    final edit = _entryId;
    unawaited(
      initialize(
        edit != null
            ? '/pixel?edit=${Uri.encodeQueryComponent(edit)}'
            : '/pixel',
      ),
    );
  }

  void _documentChanged() {
    if (_restoring || _disposed) return;
    if (_lastDocument == document.revision) {
      _changed();
      return;
    }
    _lastDocument = document.revision;
    _dirty();
  }

  void _dirty() {
    if (_disposed) return;
    _serial++;
    _guestDrawing = isGuest;
    initialArt = false;
    draftSaved = false;
    draftSaveFailed = false;
    _draftTimer?.cancel();
    _draftTimer = Timer(
      const Duration(milliseconds: 350),
      () => unawaited(saveDraft(explicit: false)),
    );
    _changed();
  }

  void updateDetails(String nextTitle, String nextDescription) {
    if (title == nextTitle && description == nextDescription) return;
    title = nextTitle;
    description = nextDescription;
    _dirty();
  }

  Future<bool> restoreDraft() async {
    final owner = _scope, serial = _serial;
    try {
      final raw = await controller.storage.draft(draftKey);
      if (_disposed ||
          owner != _scope ||
          _serial != serial ||
          document.stroking ||
          raw.isEmpty) {
        return false;
      }
      final data = mapOf(jsonDecode(raw)),
          saved = PixelSnapshot.fromJson(mapOf(data['snapshot']));
      _restoring = true;
      document.load(saved);
      _lastDocument = document.revision;
      title = String.fromCharCodes(('${data['title'] ?? ''}').runes.take(40));
      description = String.fromCharCodes(
        ('${data['description'] ?? ''}').runes.take(120),
      );
      document.brushSize =
          (data['brushSize'] is int ? data['brushSize'] as int : 1).clamp(
            1,
            maxPixelBrushSize,
          );
      // Only a fresh authenticated /manage/<id> read can enable updating a post.
      editingId = null;
      initialArt = false;
      draftSaved = true;
      draftSaveFailed = false;
      _guestDrawing = false;
      notice = '已恢复本机画稿';
      _changed();
      return true;
    } catch (_) {
      if (!_disposed && owner == _scope) notice = '画稿无法读取，可以重新绘制';
      return false;
    } finally {
      _restoring = false;
    }
  }

  Future<void> saveDraft({bool explicit = true}) {
    _draftTimer?.cancel();
    if (!explicit && !unsaved) return _saveQueue;
    if (explicit) {
      _serial++;
      initialArt = false;
      draftSaved = false;
      _guestDrawing = isGuest;
      _changed();
    }
    final serial = _serial, key = draftKey;
    final value = jsonEncode({
      'snapshot': document.snapshot.toJson(),
      'title': title,
      'description': description,
      'brushSize': document.brushSize,
    });
    _saveQueue = _saveQueue.then((_) async {
      var ok = true;
      try {
        await controller.storage.saveDraft(key, value);
      } catch (_) {
        ok = false;
      }
      if (!_disposed && key == draftKey && serial == _serial) {
        draftSaved = ok;
        draftSaveFailed = !ok;
        if (!ok) {
          notice = '画稿暂未保存，请重试';
        } else if (notice == '画稿暂未保存，请重试') {
          notice = '';
        }
        _changed();
      }
    });
    return _saveQueue;
  }

  Future<Map<String, dynamic>> request(
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    final api = controller.site;
    if (api is! SiteDataService) throw const ApiFailure('站点接口不可用');
    if (method != 'GET' &&
        (controller.account == null || controller.sessionExpired)) {
      throw const ApiFailure('请先登录后继续');
    }
    final owner = _scope, session = EditionSession(controller);
    final result = await (api as SiteDataService).request(
      controller.settings.siteUrl,
      method,
      path,
      body,
    );
    if (_disposed || owner != _scope || !session.current) {
      throw const ApiFailure('账号已切换，请重试');
    }
    if (result['success'] == false) {
      throw ApiFailure(result['message']?.toString() ?? '操作失败，请重试');
    }
    return result;
  }

  Future<void> loadGallery({int? nextPage}) async {
    final ticket = ++_request;
    loading = true;
    error = '';
    _changed();
    final target = (nextPage ?? page).clamp(1, 100000);
    try {
      final result = await request(
        'GET',
        '/api/pixel-art/${ownOnly ? 'manage' : 'gallery'}?sort=$sort&limit=12&offset=${(target - 1) * 12}',
      );
      if (ticket != _request) return;
      final rows = rowsOf(result['data']);
      final api = controller.site;
      if (!ownOnly &&
          rows.isNotEmpty &&
          controller.account != null &&
          !controller.sessionExpired &&
          api is SiteClient &&
          api.translatesContent(controller.settings.siteUrl)) {
        final ids = rows.map((row) => row['id']).join(',');
        final result = await request(
          'GET',
          '/api/pixel-art/like-states?ids=${Uri.encodeQueryComponent(ids)}',
        );
        if (ticket != _request) return;
        final states = {
          for (final state in rowsOf(result['data'])) '${state['id']}': state,
        };
        for (final row in rows) {
          row.addAll(states['${row['id']}'] ?? {});
        }
      }
      artworks = rows;
      page = target;
      total =
          (mapOf(result['pagination'])['total'] as num?)?.toInt() ??
          artworks.length;
    } catch (e) {
      if (ticket == _request) error = e is ApiFailure ? e.message : '作品暂时无法读取';
    } finally {
      if (ticket == _request && !_disposed) {
        loading = false;
        _changed();
      }
    }
  }

  Future<Map<String, dynamic>> fullArtwork(String id) async => mapOf(
    (await request('GET', '/api/pixel-art/${Uri.encodeComponent(id)}'))['data'],
  );
  Future<void> editArtwork(String id) async {
    if (controller.account == null || controller.sessionExpired) {
      error = '请登录后编辑作品';
      _changed();
      return;
    }
    final serial = _serial;
    await _write(() async {
      final value = mapOf(
        (await request(
          'GET',
          '/api/pixel-art/manage/${Uri.encodeComponent(id)}',
        ))['data'],
      );
      if (serial != _serial || document.stroking) {
        notice = '画布已更改，请重新选择要编辑的作品';
        return;
      }
      final snapshot = PixelSnapshot.fromJson(value);
      _carriedDraft = null;
      document.load(snapshot);
      editingId = id;
      title = '${value['title'] ?? ''}';
      description = '${value['description'] ?? ''}';
      await saveDraft();
      notice = '已载入作品，可以继续编辑';
    });
  }

  Future<bool> publish() async {
    if (title.trim().isEmpty) {
      error = '请给作品取一个名字';
      _changed();
      return false;
    }
    if (document.paintedCount == 0) {
      error = '画布还是空的，先落下一点月光吧';
      _changed();
      return false;
    }
    var success = false;
    final serial = _serial, currentId = editingId;
    await _write(() async {
      final result = await request(
        editingId == null ? 'POST' : 'PUT',
        '/api/pixel-art${editingId == null ? '' : '/${Uri.encodeComponent(editingId!)}'}',
        {
          ...document.snapshot.toJson(),
          'size': document.width,
          'title': title.trim(),
          'description': description.trim(),
        },
      );
      final value = mapOf(result['data']);
      _upsert(value);
      if (serial != _serial || currentId != editingId) {
        success = true;
        notice = '作品已保存，正在编辑的更改已保留';
        return;
      }
      if (editingId != null) {
        editingId = '${value['id'] ?? editingId}';
        notice = '像素画已更新';
      } else {
        title = '';
        description = '';
        notice = '像素画已分享';
      }
      await saveDraft();
      success = true;
    });
    return success;
  }

  Future<void> like(Map<String, dynamic> artwork) async {
    final liked =
        artwork['viewer_liked'] == true || artwork['viewer_liked'] == 1;
    await _write(() async {
      final result = await request(
        liked ? 'DELETE' : 'POST',
        '/api/pixel-art/${Uri.encodeComponent('${artwork['id']}')}/like',
      );
      _upsert({...mapOf(result['data']), 'viewer_liked': !liked});
      notice = liked ? '已取消点赞' : '已点赞';
    });
  }

  Future<void> deleteArtwork(String id) async => _write(() async {
    await request('DELETE', '/api/pixel-art/${Uri.encodeComponent(id)}');
    artworks.removeWhere((item) => '${item['id']}' == id);
    total = (total - 1).clamp(0, 10000000);
    if (editingId == id) editingId = null;
    notice = '作品已删除';
    await saveDraft();
  });
  void _upsert(Map<String, dynamic> value) {
    if (value['id'] == null) return;
    final index = artworks.indexWhere((v) => v['id'] == value['id']);
    if (index < 0) {
      artworks = [value, ...artworks];
      total++;
    } else {
      artworks[index] = {...artworks[index], ...value};
    }
  }

  Future<void> _write(Future<void> Function() action) async {
    if (working) return;
    final owner = _scope;
    working = true;
    error = '';
    notice = '';
    _changed();
    try {
      await action();
    } catch (e) {
      if (!_disposed && owner == _scope) {
        error = e is ApiFailure ? e.message : '操作失败，请重试';
      }
    } finally {
      if (!_disposed && owner == _scope) {
        working = false;
        _changed();
      }
    }
  }

  @override
  void dispose() {
    unawaited(saveDraft(explicit: false));
    _disposed = true;
    _request++;
    _draftTimer?.cancel();
    controller.removeListener(_accountChanged);
    document.removeListener(_documentChanged);
    document.dispose();
    super.dispose();
  }
}
