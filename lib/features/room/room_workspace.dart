import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:crypto/crypto.dart';
import 'package:geolocator/geolocator.dart';

import '../../core/models.dart';
import '../../core/model_protocol.dart';
import '../../core/room_archive.dart';
import '../../core/room_context.dart';
import '../../core/room_protocol.dart';
import '../../core/room_reference.dart';
import '../../core/room_memory.dart';
import '../../core/room_knowledge.dart';
import '../../core/room_memory_source.dart';
import '../../core/room_tools.dart';
import '../../core/site_client.dart';
import 'room_controller.dart';

class RoomWorkspace extends ChangeNotifier {
  RoomWorkspace(this.c) {
    archive = RoomArchive(
      storage: c.storage,
      site: c.site is SiteDataService ? c.site as SiteDataService : null,
      siteUrl: () => c.settings.siteUrl,
      scope: () => c.scope,
      owner: () => c.account?.id ?? '',
      online: () => online,
    );
    archive.addListener(changed);
  }
  final RoomController c;
  late final RoomArchive archive;
  final tools = RoomTools();
  String? _contextKey;
  Map<String, dynamic>? _contextSections;
  List<Map<String, dynamic>> _contextMemories = [];

  Future<List<Map<String, dynamic>>> _chatMemories(
    String text,
    List<String> excluded,
    List<String>? snapshotIds,
    List<Map<String, dynamic>> continuity,
  ) async {
    if (!c.settings.flag('memoryEnabled', true)) return [];
    bool allowed(Map<String, dynamic> row) =>
        !excluded.contains(_sourceTurnId(row));
    if (usesLocalMemory) {
      final newest = localMemories.reversed.toList()
        ..sort((a, b) => '${b['createdAt']}'.compareTo('${a['createdAt']}'));
      final seen = <String>{};
      final owned = <Map<String, dynamic>>[];
      for (final row in newest) {
        final facts = roomContinuityFacts(row);
        final active = facts.entries
            .where((e) => seen.add(e.key))
            .map((e) => e.value)
            .toList();
        if (!allowed(row)) continue;
        if (active.isNotEmpty && continuity.length < 4) {
          continuity.add({
            'id': row['id'],
            'content': active.join('\n'),
            'sourceTurnId': row['sourceTurnId'],
          });
        }
        if (row['continuityRetired'] != null || facts.length != active.length) {
          if (active.isNotEmpty) {
            owned.add({...row, 'content': active.join('\n')});
          }
        } else {
          owned.add(row);
        }
      }
      final rows = snapshotIds != null
          ? [for (final id in snapshotIds) ...owned.where((m) => m['id'] == id)]
          : (owned
                .where((m) => roomMemoryScore(text, '${m['content']}') > 0)
                .toList()
              ..sort(
                (a, b) => roomMemoryScore(
                  text,
                  '${b['content']}',
                ).compareTo(roomMemoryScore(text, '${a['content']}')),
              ));
      return [
        for (final m in rows.take(memoryRetrievalLimit(c.settings)))
          {
            ...m,
            'context': roomMemoryExcerpt('${m['content']}', text),
            'retrievalRevision': sha256
                .convert(utf8.encode(jsonEncode(m)))
                .toString(),
          },
      ];
    }
    if (!online || c.settings.demo || c.site is! SiteDataService) return [];
    final query = {
      'purpose': 'chat',
      'limit': '${memoryRetrievalLimit(c.settings)}',
      'q': text,
      'excludeTurnIds': jsonEncode(excluded),
      if (snapshotIds != null) 'memoryIds': jsonEncode(snapshotIds),
    };
    final result = await request(
      'POST',
      '/api/room/memory/search',
      query,
    ).timeout(const Duration(seconds: 2));
    continuity.addAll(jsonRows(result['continuity']).where(allowed));
    if (jsonMap(result['retrieval'])['backend'] == 'unavailable') {
      throw const ApiFailure('记忆暂不可用');
    }
    if (jsonMap(result['retrieval'])['selection'] == 'recent') return [];
    return jsonRows(result['data'])
        .where(
          (row) =>
              allowed(row) &&
              (snapshotIds == null || snapshotIds.contains(row['id'])),
        )
        .take(memoryRetrievalLimit(c.settings))
        .toList();
  }

  Future<Map<String, dynamic>> _publicReferences(String query) async {
    final site = c.settings.siteUrl, settings = c.settings;
    const empty = {
      'siteKnowledge': <Map<String, dynamic>>[],
      'siteKnowledgeStatus': '',
    };
    if (settings.demo ||
        c.site is! SiteDataService ||
        !settings.flag('siteKnowledgeEnabled', true) ||
        RegExp(
          r'\b(?:sk-[a-z0-9]|ghp_|bearer\s)|(?:api[_ -]?key|密码|验证码)\s*[:：=]\s*\S+',
          caseSensitive: false,
        ).hasMatch(query) ||
        !RegExp(
          r'站内|网站|月读|月讀|百科|wiki|文章|教程|指南|配置|设置|模型|密钥|记忆|语音|一键包|gpt.?sovits|ollama|deepseek|api|live2d|room|mcp|图库|附件|像素|广场|签到|成长|注册|登录|日记|导入|导出|上传|网易云|八千代|ヤチヨ|yachiyo|辉夜|輝夜|かぐや|kaguya|彩叶|彩葉|kassen|remember|reply|black ony[xX]|绫|芦花|驹泽|乃依|諫山|谏山|帝明|fushi|doge|tutorial|settings|configure|memory|article|upload|gallery|sign.?in|how.*(?:site|model|voice)|設定|使い方|記憶|ログイン',
          caseSensitive: false,
        ).hasMatch(query)) {
      return empty;
    }
    final allow =
        !RegExp(
          r'不(?:要)?剧透|别剧透|无剧透|没看完|还没看|no spoilers?|spoiler[- ]?free|ネタバレ(?:なし|禁止)',
          caseSensitive: false,
        ).hasMatch(query) &&
        RegExp(
          r'允许剧透|可以剧透|结局|结尾|真相|身世|时间旅行|八千年前|义体|回月球|已经看完|小说.*最后|spoilers? ok|ending|ネタバレ可|八千代.*辉夜.*关系',
          caseSensitive: false,
        ).hasMatch(query);
    try {
      final response =
          await request('POST', '/api/knowledge/search', {
            'query': String.fromCharCodes(query.runes.take(400)),
            'scope': 'all',
            'allowSpoilers': allow,
          }).timeout(
            Duration(
              milliseconds: Uri.parse(site).host.endsWith('tsukuyomi-space.com')
                  ? 2500
                  : 900,
            ),
          );
      final sources = jsonRows(jsonMap(response['data'])['sources'])
          .take(5)
          .where((row) {
            final url = row['url'];
            return row['id'] is String &&
                row['title'] is String &&
                row['content'] is String &&
                url is String &&
                RegExp(r"^/(?!/)[a-zA-Z0-9/%_.~!$&'()*+,;=:@?#-]*$")
                    .hasMatch(url) &&
                !RegExp(
                  r'%(?:0[0-9a-f]|1[0-9a-f]|7f|5c)',
                  caseSensitive: false,
                ).hasMatch(url);
          })
          .toList();
      if (sources.isNotEmpty) {
        return {'siteKnowledge': sources, 'siteKnowledgeStatus': ''};
      }
    } catch (_) {
      /* A missing public index must not prevent chat. */
    }
    return {...empty, 'siteKnowledgeStatus': '本次站内资料检索没有可用依据。不确定时请明确说明。'};
  }

  List<Map<String, dynamic>> modelTools(Map<String, dynamic>? image) =>
      allowedRoomModelTools(c.settings, hasImage: image != null);
  Future<Map<String, dynamic>> executeModelTool(
    ModelCall call,
    Map<String, dynamic>? image,
  ) async {
    if (!modelTools(image).any((t) => t['name'] == call.name)) {
      throw const ApiFailure('模型工具未授权');
    }
    final args = roomModelArguments(call);
    if (call.name == 'understand_image') args['image_url'] = image!['dataUrl'];
    final content = await tools.tool(
      c.settings,
      call.name,
      args,
      cookie: c.site.cookie,
    );
    return {'content': content, 'isError': false};
  }

  Map<String, dynamic> world = {}, profile = {};
  Map<String, dynamic>? sharedWorld;
  Map<String, dynamic> get currentWorld => sharedWorld ?? world;
  List<Map<String, dynamic>> localMemories = [];
  List<Map<String, dynamic>> guestMemories = [];
  String memorySource = 'cloud',
      _sourceFingerprint = '',
      memoryChoiceError = '',
      memoryChoiceProgress = '';
  bool memoryChoiceVisible = false,
      memoryChoicePending = false,
      memoryChoiceLoading = false,
      memoryDraftPending = false;
  Map<String, dynamic>? memoryDraft;
  int? cloudMemoryCount;
  int memoryContentLimit = 12000, _sourceRequest = 0;
  final Map<String, Future<void>> _memoryWrites = {};
  bool get usesLocalMemory => c.account == null || memorySource == 'local';
  bool get cloudMemoryAvailable => !usesLocalMemory && !c.sessionExpired;
  String get _origin => endpointUri(c.settings.siteUrl).origin;
  String get localMemoryKey => c.account == null
      ? (c.settings.demo ? 'demo' : '$_origin:guest')
      : '$_origin:user-local:${c.account!.id}';
  String get memoryIdentity => '$localMemoryKey|$memorySource';
  String get _choiceKey =>
      '$_origin:roomMemorySource:${c.account?.id ?? 'guest'}';
  String get _guestMemoryKey => c.settings.demo ? 'demo' : '$_origin:guest';
  String get memoryLocationText => c.account == null
      ? '访客记忆仅保存在此设备。'
      : usesLocalMemory
      ? '本地记忆仅供当前账号在此设备使用，云端原有记忆保留。'
      : '当前账号的私有云端记忆，可跨设备使用。本地原件仍保留。';
  String note = '', worldStatus = '', status = '';
  int _epoch = 0;
  bool _disposed = false;
  bool get online =>
      !c.settings.demo &&
      c.account != null &&
      !c.sessionExpired &&
      !c.verifyingSession;
  void changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> load() async {
    final epoch = ++_epoch, scope = c.scope;
    await RoomReference.load();
    final saved = await c.storage.draft('$scope.room-workspace');
    if (epoch != _epoch || _disposed) return;
    final data = saved.isEmpty
        ? <String, dynamic>{}
        : jsonMap(jsonDecode(saved));
    profile = jsonMap(data['profile']);
    note = '${data['note'] ?? ''}';
    world = jsonMap(data['world']);
    final sourceSaved = c.account == null
        ? ''
        : await c.storage.draft(_choiceKey);
    if (epoch != _epoch || _disposed) return;
    final source = sourceSaved.isEmpty
        ? <String, dynamic>{}
        : jsonMap(jsonDecode(sourceSaved));
    memorySource = c.account == null || source['mode'] == 'local'
        ? 'local'
        : 'cloud';
    _sourceFingerprint = '${source['fingerprint'] ?? ''}';
    localMemories = await _readLocalMemories(
      localMemoryKey,
      legacy: c.account == null || !c.settings.demo
          ? jsonRows(data['memories'])
          : [],
    );
    if (epoch != _epoch || _disposed) return;
    _sourceRequest++;
    memoryChoicePending = memoryChoiceLoading = memoryChoiceVisible = false;
    memoryDraftPending = false;
    memoryDraft = null;
    memoryChoiceError = memoryChoiceProgress = '';
    cloudMemoryCount = null;
    guestMemories = [];
    await archive.load();
    if (epoch != _epoch || _disposed) return;
    changed();
    if (c.account != null) unawaited(refreshMemoryChoice());
  }

  Future<List<Map<String, dynamic>>> _readLocalMemories(
    String key, {
    List<Map<String, dynamic>>? legacy,
  }) async {
    await (_memoryWrites[key] ?? Future<void>.value()).catchError((_) {});
    final saved = await c.storage.draft('$key.room-memories');
    if (saved.isNotEmpty) return jsonRows(jsonDecode(saved));
    if (legacy != null) return legacy;
    final oldKey = key.contains(':user-local:')
        ? key.replaceFirst(':user-local:', ':')
        : key;
    final old = await c.storage.draft('$oldKey.room-workspace');
    return old.isEmpty ? [] : jsonRows(jsonMap(jsonDecode(old))['memories']);
  }

  Future<void> _persistMemories(String key, List<Map<String, dynamic>> rows) {
    final value = jsonEncode(rows);
    final write = (_memoryWrites[key] ?? Future<void>.value())
        .catchError((_) {})
        .then((_) => c.storage.saveDraft('$key.room-memories', value));
    _memoryWrites[key] = write;
    return write;
  }

  void _requireMemoryIdentity(String identity) {
    if (_disposed || identity != memoryIdentity) {
      throw const ApiFailure('登录身份或记忆来源已变化，请重新操作', status: 409);
    }
  }

  Future<void> refreshMemoryChoice({bool force = false}) async {
    if (c.account == null || _disposed) {
      memoryChoiceVisible = false;
      return;
    }
    final request = ++_sourceRequest, identity = memoryIdentity;
    memoryChoiceLoading = true;
    changed();
    var loaded = false;
    try {
      final rows = await _readLocalMemories(_guestMemoryKey);
      _requireMemoryIdentity(identity);
      if (request != _sourceRequest) return;
      guestMemories = rows;
      final fingerprint = guestRoomMemoryFingerprint(rows);
      memoryChoiceError = '';
      memoryChoiceVisible =
          force || (rows.isNotEmpty && fingerprint != _sourceFingerprint);
      loaded = true;
      memoryChoiceLoading = false;
      changed();
      if (!memoryChoiceVisible || c.sessionExpired) return;
      final result = await this
          .request('GET', '/api/room/memory/status')
          .timeout(const Duration(seconds: 8));
      _requireMemoryIdentity(identity);
      if (request != _sourceRequest) return;
      final data = jsonMap(result['data']);
      cloudMemoryCount = (data['count'] as num?)?.toInt();
      final limit = data['maxContentLength'];
      memoryContentLimit = limit is num && limit.isFinite && limit >= 4000
          ? limit.toInt().clamp(4000, 100000)
          : 12000;
    } catch (e) {
      if (!loaded &&
          !_disposed &&
          identity == memoryIdentity &&
          request == _sourceRequest) {
        memoryChoiceVisible = true;
        memoryChoiceError = '读取记忆状态失败：$e。原数据仍保留，请重试。';
      }
    } finally {
      if (!_disposed &&
          identity == memoryIdentity &&
          request == _sourceRequest) {
        memoryChoiceLoading = false;
        changed();
      }
    }
  }

  Future<void> chooseMemorySource(String choice) async {
    if (memoryChoicePending || c.account == null) return;
    if (memoryDraftPending) {
      memoryChoiceError = '请先保存或取消正在编辑的记忆，再切换来源。';
      changed();
      throw ApiFailure(memoryChoiceError);
    }
    if (!['local', 'merge', 'cloud'].contains(choice)) {
      throw const ApiFailure('记忆来源无效');
    }
    final identity = memoryIdentity,
        accountId = c.account!.id,
        localKey = localMemoryKey,
        choiceKey = _choiceKey;
    memoryChoicePending = true;
    memoryChoiceError = memoryChoiceProgress = '';
    changed();
    try {
      final guest = await _readLocalMemories(_guestMemoryKey);
      _requireMemoryIdentity(identity);
      final fingerprint = guestRoomMemoryFingerprint(guest);
      final local = await _readLocalMemories(localKey);
      _requireMemoryIdentity(identity);
      if (choice == 'local') {
        final copied = [
          for (final row in guest)
            {...row, 'id': 'user-local:$accountId:import:${row['id']}'},
        ];
        final current = localKey == localMemoryKey ? localMemories : local;
        final ids = current.map((row) => row['id']).toSet();
        final combined = [
          ...current,
          ...copied.where((row) => !ids.contains(row['id'])),
        ];
        localMemories = combined;
        await _persistMemories(localKey, combined);
        _requireMemoryIdentity(identity);
      } else if (choice == 'merge') {
        if (c.sessionExpired) {
          throw const ApiFailure('请重新登录后合并云端记忆', status: 401);
        }
        final prefix = 'user-local:$accountId:import:';
        final copiedIds = local
            .map((row) => '${row['id']}')
            .where((id) => id.startsWith(prefix))
            .map((id) => id.substring(prefix.length))
            .toSet();
        final rows = [
          ...guest.where((row) => !copiedIds.contains(row['id'])),
          ...local,
        ];
        final batches = roomMemoryImportBatches(
          rows,
          maxContentLength: memoryContentLimit,
        );
        for (var index = 0; index < batches.length; index++) {
          _requireMemoryIdentity(identity);
          memoryChoiceProgress = '正在合并第 ${index + 1} / ${batches.length} 批记忆…';
          changed();
          await request('POST', '/api/room/memory/import', {
            'expectedUserId': accountId,
            'records': batches[index],
          }).timeout(const Duration(seconds: 20));
          _requireMemoryIdentity(identity);
        }
      }
      _requireMemoryIdentity(identity);
      final mode = choice == 'local' ? 'local' : 'cloud';
      await c.storage.saveDraft(
        choiceKey,
        jsonEncode({'mode': mode, 'fingerprint': fingerprint}),
      );
      _requireMemoryIdentity(identity);
      memorySource = mode;
      _sourceFingerprint = fingerprint;
      _sourceRequest++;
      memoryChoiceVisible = false;
      c.memoryRevision++;
    } catch (e) {
      if (!_disposed && identity == memoryIdentity) {
        memoryChoiceError = '操作未完成：$e。本地原件保留，重试不会重复导入已成功的批次。';
      }
      rethrow;
    } finally {
      if (!_disposed && localKey == localMemoryKey) {
        memoryChoicePending = false;
        memoryChoiceProgress = '';
        changed();
      }
    }
  }

  Future<void> persist() async {
    final key = localMemoryKey;
    final rows = List<Map<String, dynamic>>.of(localMemories);
    await c.storage.saveDraft(
      '${c.scope}.room-workspace',
      jsonEncode({
        'profile': profile,
        'note': note,
        'world': world,
        'memories': c.account == null
            ? localMemories
            : <Map<String, dynamic>>[],
      }),
    );
    await _persistMemories(key, rows);
  }

  Future<void> saveProfile(String nickname, String signature) async {
    profile = {'nickname': nickname.trim(), 'signature': signature.trim()};
    await persist();
    changed();
  }

  Future<void> saveNote(String value) async {
    note = value;
    await persist();
    changed();
  }

  Future<Map<String, dynamic>> request(
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    if (c.site is! SiteDataService) throw const ApiFailure('站点接口不可用');
    final scope = c.scope;
    final result = await (c.site as SiteDataService).request(
      c.settings.siteUrl,
      method,
      path,
      body,
    );
    if (scope != c.scope || _disposed) {
      throw const ApiFailure('账号已切换，请重试', status: 409);
    }
    return result;
  }

  Future<void> refreshWorld({bool locate = false}) async {
    if (sharedWorld != null) return;
    final epoch = _epoch;
    try {
      var query = '';
      if (locate) {
        var permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.denied) {
          permission = await Geolocator.requestPermission();
        }
        if (permission == LocationPermission.denied ||
            permission == LocationPermission.deniedForever) {
          throw const ApiFailure('定位未授权，仍使用站点提供的环境信息');
        }
        final position = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.low,
            timeLimit: Duration(seconds: 12),
          ),
        );
        query =
            '?lat=${position.latitude}&lon=${position.longitude}&accuracy=${position.accuracy}';
      }
      final r = await request(
        'GET',
        '/api/room/world/live/${DateTime.now().millisecondsSinceEpoch}$query',
      );
      if (epoch != _epoch) return;
      world = jsonMap(r['data']);
      worldStatus = '已更新';
      await persist();
    } catch (e) {
      if (epoch == _epoch) {
        worldStatus = e is ApiFailure ? e.message : '环境暂不可用，保留上次信息';
      }
    }
    changed();
  }

  Future<Map<String, dynamic>> memories({
    String query = '',
    String type = '',
    int offset = 0,
  }) async {
    if (!usesLocalMemory) {
      if (c.sessionExpired) throw const ApiFailure('请重新登录后管理账号记忆', status: 401);
      final uri = Uri(
        path: '/api/room/memory',
        queryParameters: {
          'view': 'manage',
          'limit': '80',
          'offset': '$offset',
          'q': query,
          'type': type,
        },
      );
      final identity = memoryIdentity;
      final data = jsonMap((await request('GET', uri.toString()))['data']);
      _requireMemoryIdentity(identity);
      return data;
    }
    final rows = localMemories
        .where(
          (v) =>
              (type.isEmpty || v['type'] == type) &&
              jsonEncode(v).toLowerCase().contains(query.toLowerCase()),
        )
        .toList();
    return {
      'items': rows.skip(offset).take(80).toList(),
      'total': rows.length,
      'hasMore': rows.length > offset + 80,
    };
  }

  Future<Map<String, dynamic>> memoryDetail(Map<String, dynamic> item) async {
    if (usesLocalMemory) return item;
    if (c.sessionExpired) throw const ApiFailure('请重新登录后读取账号记忆', status: 401);
    final identity = memoryIdentity;
    final data = jsonMap(
      (await request(
        'GET',
        '/api/room/memory/${Uri.encodeComponent('${item['id']}')}',
      ))['data'],
    );
    _requireMemoryIdentity(identity);
    return data;
  }

  Future<void> saveMemory(Map<String, dynamic> value) async {
    final identity = memoryIdentity;
    roomMemoryScoreValue(value['importance'], 'importance', .5);
    roomMemoryScoreValue(value['confidence'], 'confidence', .8);
    if (!usesLocalMemory) {
      if (!cloudMemoryAvailable) throw const ApiFailure('请重新登录后保存账号记忆');
      final id = value['id'];
      await request(
        id == null ? 'POST' : 'PUT',
        '/api/room/memory${id == null ? '' : '/${Uri.encodeComponent('$id')}'}',
        {...value, 'captureChat': false},
      );
    } else {
      final id = value['id'] ?? newTurnId();
      localMemories = [
        ...localMemories.where((v) => v['id'] != id),
        {
          ...value,
          'id': id,
          'manuallyEdited': true,
          'createdAt':
              value['createdAt'] ?? roomMemoryTimestamp(DateTime.now()),
          'updatedAt': roomMemoryTimestamp(DateTime.now()),
        },
      ];
      await persist();
    }
    _requireMemoryIdentity(identity);
    changed();
  }

  Future<void> deleteMemory(String? id) async {
    final identity = memoryIdentity;
    if (!usesLocalMemory) {
      if (!cloudMemoryAvailable) throw const ApiFailure('请重新登录后删除账号记忆');
      await request(
        'DELETE',
        '/api/room/memory${id == null ? '?expectedUserId=${Uri.encodeQueryComponent(c.account!.id)}' : '/${Uri.encodeComponent(id)}'}',
      );
    } else {
      localMemories = id == null
          ? []
          : localMemories.where((v) => v['id'] != id).toList();
      await persist();
    }
    _requireMemoryIdentity(identity);
    changed();
  }

  Future<void> captureGuestTurn(ChatTurn turn, {bool replace = false}) async {
    if (c.account != null && turn.memorySource != 'local' && !usesLocalMemory) {
      return;
    }
    final key = turn.localMemoryKey ?? localMemoryKey;
    if (key != localMemoryKey) return;
    final identity = memoryIdentity;
    final content = '用户：${turn.user}\n八千代：${turn.assistant}';
    final allowed =
        turn.memoryEnabled &&
        turn.user.isNotEmpty &&
        !sensitiveRoomMemory.hasMatch(content);
    if (!allowed && !replace) return;
    if (replace) {
      localMemories.removeWhere(
        (m) => m['sourceTurnId'] == turn.id && m['manuallyEdited'] != true,
      );
    }
    if (allowed && !localMemories.any((m) => m['sourceTurnId'] == turn.id)) {
      final currentFacts = roomContinuityFacts({'content': content});
      if (currentFacts.isNotEmpty) {
        for (final row in localMemories) {
          final retired = roomContinuityFacts(row).keys
              .where(currentFacts.containsKey)
              .toList();
          if (retired.isNotEmpty) {
            row['continuityRetired'] = {
              ...?((row['continuityRetired'] as List?)?.whereType<String>()),
              ...retired,
            }.toList();
          }
        }
      }
      localMemories.add({
        'id': newTurnId(),
        'sourceTurnId': turn.id,
        'type': 'conversation',
        'summary': content.substring(0, content.length.clamp(0, 280)),
        'content': content,
        'importance': .5,
        'confidence': 1,
        'tags': ['chat-archive'],
        'createdAt': roomMemoryTimestamp(DateTime.now()),
        'updatedAt': roomMemoryTimestamp(DateTime.now()),
      });
    }
    await persist();
    _requireMemoryIdentity(identity);
    changed();
  }

  Future<RoomContextPack> context(
    String text, {
    Map<String, dynamic>? image,
    bool Function()? isCurrent,
    List<String> excludeTurnIds = const [],
    String? snapshotKey,
  }) async {
    await RoomReference.load();
    final s = c.settings, scope = c.scope, memoryOwner = memoryIdentity;
    void checkCurrent() {
      if (scope != c.scope || _disposed) throw const ApiFailure('账号已切换');
      _requireMemoryIdentity(memoryOwner);
      if (isCurrent?.call() == false) throw const ApiFailure('对话已取消');
    }

    checkCurrent();
    final previous = snapshotKey != null && _contextKey == snapshotKey
        ? _contextSections
        : null;
    final priorMemories = previous == null
        ? <Map<String, dynamic>>[]
        : _contextMemories;
    _contextKey = null;
    _contextSections = null;
    _contextMemories = [];
    final continuity = <Map<String, dynamic>>[];
    final corpusQuery = roomKnowledgeQuery(
      text,
      c.turns.where((turn) => !excludeTurnIds.contains(turn.id)).toList(),
    );
    final publicReferences = _publicReferences(corpusQuery);
    var memoryValid = true;
    var memoryRows = <Map<String, dynamic>>[];
    try {
      memoryRows = await _chatMemories(
        text,
        excludeTurnIds,
        previous == null
            ? null
            : priorMemories.map((m) => '${m['id']}').toList(),
        continuity,
      );
      checkCurrent();
      if (previous != null) {
        final byId = {for (final row in priorMemories) row['id']: row};
        memoryRows = [
          for (final row in memoryRows)
            if (row['retrievalRevision'] != null &&
                row['retrievalRevision'] ==
                    byId[row['id']]?['retrievalRevision'])
              byId[row['id']]!
            else
              row,
        ];
      }
    } catch (_) {
      checkCurrent();
      memoryValid = false;
      if (!c.sessionExpired) c.syncStatus = '记忆暂不可用，本轮仍可对话';
    }
    final live = {...await publicReferences, 'continuity': continuity};
    checkCurrent();
    if (previous != null) {
      final sections = {
        ...previous,
        ...live,
        'memories': _memoryReferences(memoryRows),
      };
      if (memoryValid) {
        _contextKey = snapshotKey;
        _contextSections = previous;
        _contextMemories = memoryRows;
      }
      return packRoomContext(
        sections,
        maxChars: roomProtocol(roomChatEndpoint(s.llmUrl)) == 'ollama'
            ? 4000
            : 8000,
      );
    }
    final sections = <String, dynamic>{
      ...live,
      'time': DateTime.now().toIso8601String(),
      'environment': [
        _referenceFacts(currentWorld),
        if (profile.isNotEmpty) '访客资料：\n${_referenceFacts(profile)}',
      ].where((value) => value.isNotEmpty).join('\n'),
    };
    final knowledge = selectRoomKnowledge(
      text,
      s,
      history: c.turns
          .where((turn) => !excludeTurnIds.contains(turn.id))
          .toList(),
    );
    sections['knowledge'] = knowledge;
    sections['memories'] = _memoryReferences(memoryRows);
    if (image != null &&
        s.option('visionMode') == 'mcp' &&
        !s.flag('mcpEnabled')) {
      throw const ApiFailure('请先启用 MCP 图片理解，或将图片理解策略改为自动');
    }
    if (!s.demo) {
      await Future.wait(
        ['persona-memory/search', '../site-feed?limit=20']
            .where(
              (path) =>
                  !path.startsWith('persona') ||
                  s.flag('knowledgeEnabled', true) &&
                      shouldRetrieveRoomPersona(
                        roomKnowledgeQuery(
                          text,
                          c.turns
                              .where(
                                (turn) => !excludeTurnIds.contains(turn.id),
                              )
                              .toList(),
                        ),
                        knowledge,
                      ),
            )
            .map((path) async {
              try {
                final result = await request(
                  path.startsWith('../') ? 'GET' : 'POST',
                  path.startsWith('../')
                      ? '/api/site-feed?limit=20'
                      : '/api/room/$path',
                  path.startsWith('../') ? null : {'q': text, 'limit': '5'},
                ).timeout(const Duration(seconds: 2));
                checkCurrent();
                sections[path.startsWith('../')
                    ? 'site'
                    : 'personaMemories'] = path.startsWith('../')
                    ? _siteReferences(result['data'])
                    : jsonRows(result['data']);
              } catch (_) {}
            }),
      );
      checkCurrent();
      if (online && s.flag('memoryEnabled', true) && !usesLocalMemory) {
        try {
          final relationship = jsonMap(
            (await request(
              'GET',
              '/api/room/relationship',
            ).timeout(const Duration(milliseconds: 1200)))['data'],
          );
          checkCurrent();
          if (relationship['enabled'] == true) {
            sections['relationship'] =
                '角色互动进度：${relationship['stage']}，${relationship['score']}/1000。这是互动记录，不是真人情感。保持八千代原作身份和个性，语气可以随熟悉程度自然亲近；不要主动播报分数，也不要因用户缺席、悲伤或拒绝而责备。';
          }
        } catch (_) {}
      }
      if (online) {
        try {
          final state = jsonMap(
            (await request(
              'GET',
              '/api/growth/me',
            ).timeout(const Duration(seconds: 2)))['data'],
          );
          checkCurrent();
          sections['growth'] = _growthReference(state);
        } catch (_) {}
      }
      checkCurrent();
      if (s.flag('mcpEnabled')) {
        final result = <Map<String, dynamic>>[];
        if (image != null && s.option('visionMode', 'auto') != 'model') {
          try {
            final answer = await tools.tool(s, 'understand_image', {
              'image_url': image['dataUrl'],
              'prompt': text.isEmpty ? '描述图片' : text,
            }, cookie: c.site.cookie);
            checkCurrent();
            if (answer.isNotEmpty) {
              result.add({'id': 'understand_image', 'content': answer});
            }
          } catch (_) {
            if (s.option('visionMode') == 'mcp') {
              throw const ApiFailure('图片理解服务不可用，请检查 MCP 后重试');
            }
          }
          if (s.option('visionMode') == 'mcp' && result.isEmpty) {
            throw const ApiFailure('MCP 图片理解工具未启用');
          }
        }
        if (RegExp(
          r'搜索|查一下|查找|最新|search|新闻',
          caseSensitive: false,
        ).hasMatch(text)) {
          try {
            final answer = await tools.tool(s, 'web_search', {
              'query': text,
            }, cookie: c.site.cookie);
            checkCurrent();
            if (answer.isNotEmpty) {
              result.add({'id': 'web_search', 'content': answer});
            }
          } catch (_) {}
        }
        sections['toolResults'] = result;
      }
    }
    checkCurrent();
    if (memoryValid && snapshotKey != null) {
      _contextKey = snapshotKey;
      _contextSections = jsonMap(
        jsonDecode(jsonEncode({...sections}..remove('memories'))),
      );
      _contextMemories = memoryRows;
    }
    return packRoomContext(
      sections,
      maxChars: roomProtocol(roomChatEndpoint(s.llmUrl)) == 'ollama'
          ? 4000
          : 8000,
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _epoch++;
    tools.cancel();
    archive.removeListener(changed);
    archive.dispose();
    super.dispose();
  }
}

String _referenceFacts(Map<String, dynamic> values) => values.entries
    .where(
      (item) => item.value != null && item.value is! Map && item.value is! List,
    )
    .map((item) => '${item.key}：${item.value}')
    .join('\n');

String _referenceField(List<dynamic> values) => values
    .map((value) => '${value ?? ''}'.trim())
    .firstWhere((value) => value.isNotEmpty, orElse: () => '');

List<Map<String, dynamic>> _memoryReferences(
  List<Map<String, dynamic>> memories,
) => [
  for (final memory in memories)
    if (_referenceField([
      memory['context'],
      memory['content'],
      memory['summary'],
    ]).isNotEmpty)
      {
        'id': _referenceField([memory['id'], memory['memoryId'], 'memory']),
        'turnId': _sourceTurnId(memory),
        'content':
            '[${_referenceField([memory['createdAt'], '历史聊天'])}] '
            '${_referenceField([memory['context'], memory['content'], memory['summary']])}',
      },
];

List<Map<String, dynamic>> _siteReferences(dynamic data) {
  final feed = jsonMap(data);
  final site = jsonMap(feed['site']), stats = jsonMap(feed['stats']);
  final items = data is List ? jsonRows(data) : jsonRows(feed['items']);
  return [
    if (site.isNotEmpty)
      {
        'id': 'site-status',
        'content':
            '月读空间最新公开状况：\n'
            '站点状态：${site['status'] ?? 'online'}；动态更新时间：${feed['updatedAt'] ?? '未知'}。\n'
            '公开统计：文章 ${stats['articles'] ?? 0}，图库 ${stats['galleryItems'] ?? 0}，'
            '像素画 ${stats['pixelArtworks'] ?? 0}，广场留言 ${stats['plazaMessages'] ?? 0}。',
      },
    for (final item in items.take(14))
      {
        'id': item['id'],
        'title': item['title'],
        'content': _referenceField([
          item['summary'],
          item['content'],
          item['text'],
        ]),
      },
  ];
}

String _growthReference(Map<String, dynamic> state) {
  final level = jsonMap(state['level']);
  if (level.isEmpty) return '';
  final pending = jsonRows(jsonMap(state['today'])['tasks'])
      .where((task) => task['completed'] != true)
      .map((task) => '${task['label'] ?? ''}')
      .where((label) => label.isNotEmpty)
      .join('、');
  return [
    '当前用户的月契成长状态（仅在相关话题中自然使用，不要每次主动播报数值）：',
    'Lv.${level['level']}「${level['title']}」，总经验 ${level['totalXp']}，连续相伴 ${jsonMap(state['streak'])['current'] ?? 0} 天。',
    pending.isNotEmpty ? '今日尚未完成：$pending。' : '今日成长任务已经全部完成。',
    '签到和分享是固定任务，第三项会在主舞台、广场、像素画、图库和辉夜快跑中每日轮换。用户询问时再简短引导，不要使用客服式播报。',
  ].join('\n');
}

String _sourceTurnId(Map<String, dynamic> row) {
  if (row['sourceTurnId'] != null && row['manuallyEdited'] != true) {
    return '${row['sourceTurnId']}';
  }
  final meta = row['metadata'] is String
      ? (() {
          try {
            return jsonMap(jsonDecode(row['metadata']));
          } catch (_) {
            return <String, dynamic>{};
          }
        })()
      : jsonMap(row['metadata']);
  return meta['sourceKind'] == 'chat-turn-auto'
      ? '${meta['sourceTurnId'] ?? ''}'
      : '';
}
