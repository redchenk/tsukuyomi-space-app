import '../../core/room_conversation.dart';
import '../../core/room_dialogue.dart';
import '../../core/room_protocol.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../core/llm_client.dart';
import '../../core/deepseek.dart';
import '../../core/room_voice_input.dart';
import '../../core/agent/agent_types.dart';
import '../../core/models.dart';
import '../../core/site_client.dart';
import '../../core/storage.dart';
import '../../core/voice_service.dart';
import '../../core/room_archive.dart';
import '../../core/room_events.dart';
import 'room_workspace.dart';
import '../../live2d/room_animation.dart';
import '../../live2d/live2d_semantics.dart';

typedef _RoomSendAttempt = ({bool opener, ChatTurn? replacement});

class RoomController extends ChangeNotifier {
  RoomController({
    required this.storage,
    required this.chat,
    required this.site,
    required this.voice,
    this.diaryClientFactory,
  }) {
    workspace = RoomWorkspace(this);
    workspace.addListener(_changed);
    voice.addListener(_voiceChanged);
    if (site is SiteClient) {
      (site as SiteClient).onUnauthorized = expireSession;
      (site as SiteClient).contentTranslation = () =>
          settings.flag('contentTranslation', true);
      (site as SiteClient).onReaderCookie = (origin, value) {
        unawaited(_writeCredential('reader.$origin', value).catchError((_) {}));
      };
      (site as SiteClient).onVisitorCookie = (origin, value) {
        unawaited(
          _writeCredential('visitor.$origin', value).catchError((_) {}),
        );
      };
      (site as SiteClient).onSessionCookie = (origin, value) {
        unawaited(
          _writeCredential('session.$origin', value).catchError((_) {}),
        );
      };
    }
  }
  bool _voicePlaying = false;
  void _voiceChanged() {
    if (_voicePlaying != voice.playing) {
      _voicePlaying = voice.playing;
      _changed();
    }
  }

  final articleDrafts = <String, AgentArticleDraft>{};
  final RoomStorage storage;
  final ChatService chat;
  final SiteService site;
  final VoiceService voice;
  final Map<String, Future<void>> _credentialWrites = {};
  // Cookie rotations and explicit logout share the same ordered queue. A slow
  // keychain write must never restore credentials after a later logout.
  Future<void> _writeCredential(String key, String? value) {
    final previous = _credentialWrites[key] ?? Future<void>.value();
    final write = previous
        .catchError((_) {})
        .then((_) => storage.writeSecret(key, value));
    _credentialWrites[key] = write;
    return write;
  }

  final ChatService Function()? diaryClientFactory;
  late final RoomWorkspace workspace;
  final animation = RoomAnimation();
  Map<String, dynamic>? attachment;
  final deepseekInput = DeepseekClient();
  final voiceInput = RoomVoiceInput();
  List<Map<String, dynamic>> files = [];
  bool inputBusy = false, recordingInput = false;
  int _inputEpoch = 0;
  bool get deepseekSupported => Deepseek.supported(settings);
  DeepseekReply? get deepseekReply =>
      chat is LlmClient ? (chat as LlmClient).deepseekReply : null;

  void resetInput() {
    interruptedReply = '';
    _retryAttempt = null;
    replyFailureStatus = null;
    _inputEpoch++;
    deepseekInput.cancel();
    unawaited(voiceInput.cancel());
    files = [];
    inputBusy = false;
    recordingInput = false;
  }

  void removeFile(String id) {
    if (!canSend) return;
    files = files.where((f) => f['id'] != id).toList();
    _changed();
  }

  Future<void> toggleDeepseek(String option) async {
    if (!canSend) return;
    await configure(
      settings.copyWith(
        options: {
          ...settings.options,
          option: !settings.flag(option, option == 'deepseekReadUrl'),
        },
      ),
    );
  }

  Future<void> attachDocument(
    List<int> bytes,
    String name,
    String mime, {
    bool ocr = false,
    bool asr = false,
  }) async {
    if (!canSend || !deepseekSupported) return;
    if (!ocr && !asr && files.length >= 5) {
      error = '每次最多附加 5 个文件';
      _changed();
      return;
    }
    final epoch = _inputEpoch,
        owner = scope,
        connection = settings.toJson().toString();
    final config = settings, cookie = site.cookie;
    inputBusy = true;
    error = '';
    _changed();
    bool current() =>
        !_disposed &&
        epoch == _inputEpoch &&
        owner == scope &&
        connection == settings.toJson().toString() &&
        cookie == site.cookie;
    final purpose =
        RegExp(r'\.(pdf|docx?|pptx?)$', caseSensitive: false).hasMatch(name)
        ? 'text_recognition'
        : 'user_data';
    try {
      final result = await deepseekInput.upload(
        config,
        asr
            ? '/v1/tools/asr'
            : ocr
            ? '/v1/tools/ocr'
            : '/files',
        bytes,
        name,
        mime,
        purpose: asr
            ? null
            : ocr
            ? 'text_recognition'
            : purpose,
        cookie: cookie,
        accountId: account?.id,
      );
      if (!current()) return;
      if (ocr || asr) {
        final text = asr
            ? result['text']
            : result['pages'] is List
            ? (result['pages'] as List)
                  .whereType<Map>()
                  .map((p) => p['text'] ?? '')
                  .join('\n\n')
            : null;
        if (text is! String || text.isEmpty) {
          throw const ApiFailure('接口没有返回可读取的文字');
        }
        await saveComposerDraft(
          [draft, text].where((s) => s.isNotEmpty).join('\n\n'),
        );
        if (ocr &&
            (result['pages'] as List).whereType<Map>().any(
              (p) => p['finish_reason'] == 'length',
            )) {
          error = '部分页面文字被截断，请分段识别';
        }
      } else {
        if (!RegExp(r'^[A-Za-z0-9_-]{1,200}$')
            .hasMatch('${result['id'] ?? ''}')) {
          throw const ApiFailure('文件上传未完成');
        }
        files = [
          ...files,
          {
            'id': result['id'],
            'name': name,
            'size': bytes.length,
            'purpose': purpose,
            'endpoint': Deepseek.endpoint(config).toString(),
          },
        ];
      }
    } catch (e) {
      if (current()) error = e is ApiFailure ? e.message : '处理失败，请重试';
    } finally {
      if (epoch == _inputEpoch && !_disposed) {
        inputBusy = false;
        _changed();
      }
    }
  }

  Future<void> toggleVoiceInput() async {
    if (recordingInput) {
      recordingInput = false;
      inputBusy = true;
      _changed();
      final epoch = _inputEpoch;
      try {
        final bytes = await voiceInput.stop();
        if (epoch != _inputEpoch || _disposed) return;
        inputBusy = false;
        await attachDocument(bytes, 'recording.wav', 'audio/wav', asr: true);
      } catch (e) {
        if (epoch == _inputEpoch && !_disposed) {
          error = e is ApiFailure ? e.message : '录音失败，请重试';
        }
      } finally {
        if (epoch == _inputEpoch && !_disposed) {
          inputBusy = false;
          _changed();
        }
      }
      return;
    }
    if (!canSend || !deepseekSupported) return;
    final epoch = _inputEpoch;
    inputBusy = true;
    error = '';
    _changed();
    try {
      await voice.stop();
      await voiceInput.start(() {
        if (recordingInput) unawaited(toggleVoiceInput());
      });
      if (epoch != _inputEpoch || _disposed) return;
      recordingInput = true;
    } catch (e) {
      if (epoch == _inputEpoch && !_disposed) {
        error = e is ApiFailure ? e.message : '无法使用麦克风，请检查设备权限';
      }
    } finally {
      if (epoch == _inputEpoch && !_disposed) {
        inputBusy = false;
        _changed();
      }
    }
  }

  List<ChatTurn> recording = [];
  String diaryText = '', diaryStatus = '';
  Map<String, dynamic>? pendingDiary;
  String? _draftTurnId;
  int? _committingGeneration;
  bool get _committing => _committingGeneration != null;
  void _setSessionCookie(String? value) {
    if (site is SiteClient) {
      (site as SiteClient).setSessionCookie(settings.siteUrl, value);
    } else {
      site.cookie = value;
    }
  }

  Future<void> attach(Map<String, dynamic>? value) async {
    if (!canSend) return;
    attachment = value;
    await storage.saveDraft(
      '$scope.image-draft',
      value == null ? '' : jsonEncode(value),
    );
    _changed();
  }

  Future<void> _saveRecording() => storage.saveDraft(
    '$scope.recording',
    jsonEncode({
      'turns': recording.map((v) => v.toJson()).toList(),
      'pendingDiary': pendingDiary,
    }),
  );

  RoomSettings settings = const RoomSettings();
  final Map<Object, Future<void> Function(bool)> _backgroundMusic = {};
  int _musicSuspensions = 0;
  void registerBackgroundMusic(
    Object owner,
    Future<void> Function(bool) callback,
  ) {
    _backgroundMusic[owner] = callback;
    if (_musicSuspensions > 0) unawaited(callback(true));
  }

  void unregisterBackgroundMusic(Object owner) =>
      _backgroundMusic.remove(owner);
  Future<void> suspendBackgroundMusic() async {
    if (_musicSuspensions++ > 0) return;
    for (final callback in List.of(_backgroundMusic.values)) {
      await callback(true);
    }
  }

  Future<void> resumeBackgroundMusic() async {
    if (_musicSuspensions == 0 || --_musicSuspensions > 0) return;
    for (final callback in List.of(_backgroundMusic.values)) {
      await callback(false);
    }
  }

  Account? account;
  List<ChatTurn> turns = [];
  String draft = '', sendingText = '', error = '', syncStatus = '仅保存在此设备';
  String interruptedReply = '';
  int? replyFailureStatus;
  _RoomSendAttempt? _sendingAttempt, _retryAttempt;
  bool get canRetryReply => canSend && _retryAttempt != null;
  Future<void> retryReply() async {
    final attempt = _retryAttempt;
    if (attempt == null || !canSend) return;
    await send(draft, opener: attempt.opener, replacement: attempt.replacement);
  }

  final _partialBuffer = StringBuffer();
  String? _partialSnapshot = '';

  /// Tokens accumulate without copying the complete reply for each fragment.
  /// The throttled UI takes a shared immutable snapshot only when it reads.
  String get partial => _partialSnapshot ??= _partialBuffer.toString();
  set partial(String value) {
    _partialBuffer.clear();
    _partialBuffer.write(value);
    _partialSnapshot = value;
  }

  bool loading = true, generating = false, busy = false, sessionExpired = false;
  int _generation = 0;
  bool _disposed = false, _syncing = false;
  DateTime? _conversationStart;
  Set<String> _previousConversationIds = {};
  Map<String, dynamic>? sharedConversation;
  ChatTurn? _sharedTurn;
  DateTime? _beforeShareStart;
  Set<String> _beforeShareIds = {};
  Object? _visibleStamp;
  List<ChatTurn> _visible = const [];
  List<ChatTurn> get visibleTurns {
    if (_conversationStart == null && _sharedTurn == null) {
      _visibleStamp = null;
      _visible = const [];
      return turns;
    }
    final stamp = (
      turns,
      turns.length,
      _conversationStart,
      _sharedTurn,
      _previousConversationIds,
    );
    if (_visibleStamp != stamp) {
      _visibleStamp = stamp;
      _visible = List.unmodifiable([
        ?_sharedTurn,
        ...(_conversationStart == null
            ? turns
            : turns.where(
                (t) =>
                    !_previousConversationIds.contains(t.id) &&
                    !t.createdAt.isBefore(_conversationStart!),
              )),
      ]);
    }
    return _visible;
  }

  bool isSharedTurn(ChatTurn turn) => turn.id == _sharedTurn?.id;
  String get scope => settings.demo
      ? 'demo'
      : '${endpointUri(settings.siteUrl).origin}:${account?.id ?? 'guest'}';
  String get _sessionKey => 'session.${endpointUri(settings.siteUrl).origin}';
  bool get canSend =>
      !generating &&
      !busy &&
      !loading &&
      !inputBusy &&
      !recordingInput &&
      !_committing;
  final streamRevision = ValueNotifier<int>(0);
  Timer? _streamRefresh;
  bool sessionVerified = false;
  bool verifyingSession = false;
  void _streamChanged() {
    _streamRefresh ??= Timer(const Duration(milliseconds: 32), () {
      _streamRefresh = null;
      if (!_disposed) streamRevision.value++;
    });
  }

  int get pendingCount => turns.where((t) => t.pending).length;
  void _changed() {
    animation.activity = generating ? 'thinking' : 'idle';
    if (!_disposed) notifyListeners();
  }

  String get _accountKey => 'account.${endpointUri(settings.siteUrl).origin}';
  Timer? _retry;
  void expireSession() {
    if (account == null || sessionExpired) return;
    sessionExpired = true;
    sessionVerified = false;
    _closeEvents();
    syncStatus = '登录已过期，请重新登录；本机内容已保留';
    unawaited(_writeCredential(_sessionKey, null).catchError((_) {}));
    _changed();
  }

  void _startRetry() {
    _retry?.cancel();
    _startEvents();
    if (account == null || settings.demo || _disposed) return;
    _retry = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!generating && !busy && !_committing) {
        unawaited(sync());
        unawaited(workspace.archive.sync());
      }
    });
  }

  Future<void> saveComposerDraft(String value, {bool notify = false}) async {
    if (generating || busy || loading) return;
    draft = value;
    if (notify) _changed();
    await storage.saveDraft(scope, value);
  }

  Future<void> _rememberAccount() async {
    await storage.saveDraft(
      _accountKey,
      account == null
          ? ''
          : jsonEncode({
              'id': account!.id,
              'username': account!.username,
              'nickname': account!.nickname,
              'avatar': account!.avatar,
            }),
    );
  }

  Future<void> updateAccountProfile(Map profile) async {
    final current = account;
    if (_disposed ||
        current == null ||
        '${profile['id']}' != current.id ||
        '${profile['username']}' != current.username) {
      return;
    }
    final name = '${profile['nickname'] ?? current.nickname}'.trim();
    final avatar = '${profile['avatar'] ?? current.avatar}';
    if (name == current.nickname && avatar == current.avatar) return;
    account = Account(
      current.id,
      current.username,
      nickname: name,
      avatar: avatar,
      role: current.role,
      scope: current.scope,
    );
    await _rememberAccount();
    _changed();
  }

  Future<void> initialize() async {
    try {
      settings = await storage.settings();
      if (site is SiteClient) {
        final origin = endpointUri(settings.siteUrl).origin;
        final reader = await storage.readSecret('reader.$origin');
        if (reader != null) (site as SiteClient).readerCookies[origin] = reader;
        final visitor = await storage.readSecret('visitor.$origin');
        if (visitor != null &&
            RegExp(r'^tsukuyomi_visitor=[A-Za-z0-9_-]{20,128}$')
                .hasMatch(visitor)) {
          (site as SiteClient).visitorCookies[origin] = visitor;
        }
      }
      if (!kIsWeb) {
        final hint = await storage.draft(_accountKey);
        if (hint.isNotEmpty) {
          try {
            final j = jsonDecode(hint);
            account = Account(
              j['id'],
              j['username'],
              nickname: '${j['nickname'] ?? ''}',
              avatar: '${j['avatar'] ?? ''}',
            );
          } catch (_) {}
        }
        _setSessionCookie(await storage.readSecret(_sessionKey));
        verifyingSession = site.cookie != null;
        await _loadScope();
        loading = false;
        _changed();
        if (site.cookie != null) {
          try {
            final verified = await site.me(settings.siteUrl);
            if (_disposed) return;
            final differentAccount = account?.id != verified.id;
            if (differentAccount) stop();
            account = verified;
            sessionVerified = true;
            if (differentAccount) await _loadScope();
            await _rememberAccount();
          } on ApiFailure catch (e) {
            if (e.status == 401 || e.status == 403) {
              expireSession();
            }
            error = e.message;
          }
        } else if (account != null) {
          sessionExpired = true;
        }
      }
      verifyingSession = false;
      if (loading) await _loadScope();
      loading = false;
      _changed();
      if (account != null) await sync();
    } catch (_) {
      error = '无法读取本地设置或安全存储，请检查系统密钥环';
    } finally {
      verifyingSession = false;
      loading = false;
      _startRetry();
      _changed();
    }
  }

  Future<void> _loadScope() async {
    leaveSharedConversation();
    _conversationStart = null;
    _previousConversationIds = {};
    resetInput();
    turns = await storage.history(scope);
    draft = await storage.draft(scope);
    final imageDraft = await storage.draft('$scope.image-draft');
    attachment = imageDraft.isEmpty ? null : jsonMap(jsonDecode(imageDraft));
    _draftTurnId = await storage.draft('$scope.pending-id');
    if (_draftTurnId!.isEmpty) _draftTurnId = null;
    final recorded = await storage.draft('$scope.recording');
    final saved = recorded.isEmpty
        ? <String, dynamic>{}
        : jsonMap(jsonDecode(recorded));
    recording = jsonRows(saved['turns']).map(ChatTurn.fromJson).toList();
    pendingDiary = saved['pendingDiary'] is Map
        ? jsonMap(saved['pendingDiary'])
        : null;
    await workspace.load();
    partial = '';
    sendingText = '';
    syncStatus = account == null || settings.demo ? '仅保存在此设备' : '等待同步';
  }

  /// Start a fresh model context while retaining every saved turn in history.
  Future<void> startConversation({bool clearHistory = false}) async {
    if (!canSend) return;
    busy = true;
    _changed();
    try {
      resetInput();
      leaveSharedConversation();
      if (clearHistory && account != null && !settings.demo) {
        if (sessionExpired) throw const ApiFailure('请重新登录后新建云端会话');
        await workspace.request('DELETE', '/api/room/chat');
      }
      if (clearHistory) {
        turns = [];
        recording = [];
        pendingDiary = null;
        attachment = null;
        _draftTurnId = null;
        await storage.saveHistory(scope, []);
        await _saveRecording();
        await storage.saveDraft('$scope.image-draft', '');
        await storage.saveDraft('$scope.pending-id', '');
      }
      await storage.saveDraft(scope, '');
      await voice.stop();
      _conversationStart = DateTime.now();
      // A completed turn can share the same Windows clock tick as this reset.
      // Stable IDs keep that old turn out while allowing new equal-time turns.
      _previousConversationIds = turns.map((turn) => turn.id).toSet();
      draft = '';
      error = '';
    } finally {
      busy = false;
      _changed();
    }
  }

  Future<void> configure(RoomSettings value) async {
    if (generating || busy || _syncing || _committing) {
      throw const ApiFailure('请等待当前操作完成');
    }
    endpointUri(value.siteUrl);
    if (!value.demo) endpointUri(value.llmUrl);
    if (value.speak) {
      if (value.option('ttsProvider') == 'official') {
        if (account == null ||
            !sessionVerified ||
            sessionExpired ||
            account!.scope == 'admin' ||
            account!.id != value.option('officialTtsAccount') ||
            endpointUri(value.siteUrl).origin !=
                value.option('officialTtsOrigin') ||
            endpointUri(value.siteUrl).origin !=
                endpointUri(settings.siteUrl).origin) {
          throw const ApiFailure('请登录后重新保存官方语音设置');
        }
      } else {
        endpointUri(value.ttsUrl);
      }
    }
    busy = true;
    _changed();
    try {
      await voice.stop();
      await storage.saveSettings(value);
      final changedAccount =
          endpointUri(value.siteUrl).origin !=
          endpointUri(settings.siteUrl).origin;
      final changedScope = changedAccount || value.demo != settings.demo;
      if (value.llmUrl != settings.llmUrl ||
          value.model != settings.model ||
          value.apiKey != settings.apiKey ||
          changedScope) {
        resetInput();
      }
      settings = value;
      if (changedAccount) {
        account = null;
        sessionVerified = false;
        _setSessionCookie(null);
        sessionExpired = false;
      }
      if (changedScope) await _loadScope();
      _startRetry();
      error = '';
    } finally {
      busy = false;
      _changed();
    }
  }

  Future<void> login(
    String username,
    String password, {
    Map<String, dynamic>? credentials,
    String authPath = '/api/auth/login',
  }) async {
    if (generating || busy || _syncing || _committing) {
      throw const ApiFailure('请等待当前操作完成');
    }
    if (kIsWeb) throw const ApiFailure('请使用原生应用登录；Web 仅用于界面预览');
    final previousCookie = site.cookie, previousAccount = account;
    final previousExpired = sessionExpired, previousVerified = sessionVerified;
    busy = true;
    error = '';
    _changed();
    try {
      await voice.stop();
      final user = credentials != null && site is SiteClient
          ? await (site as SiteClient).authenticate(
              settings.siteUrl,
              credentials,
              path: authPath,
            )
          : await site.login(settings.siteUrl, username, password);
      await _writeCredential(_sessionKey, site.cookie);
      account = user;
      sessionVerified = true;
      await _rememberAccount();
      sessionExpired = false;
      await _loadScope();
    } catch (_) {
      _setSessionCookie(previousCookie);
      account = previousAccount;
      sessionExpired = previousExpired;
      sessionVerified = previousVerified;
      await _writeCredential(_sessionKey, previousCookie);
      rethrow;
    } finally {
      busy = false;
      _changed();
    }
    _startRetry();
    if (!settings.demo) await sync();
  }

  Future<void> logout() async {
    if (busy || _syncing || _committing) {
      throw const ApiFailure('请等待同步完成');
    }
    stop();
    _closeEvents();
    busy = true;
    _changed();
    try {
      try {
        await site.logout(settings.siteUrl);
      } catch (_) {
        /* Always clear local credentials. */
      }
      _setSessionCookie(null);
      await _writeCredential(_sessionKey, null);
      account = null;
      sessionVerified = false;
      await _rememberAccount();
      sessionExpired = false;
      await _loadScope();
    } finally {
      busy = false;
      _changed();
    }
  }

  void showSharedConversation(Map<String, dynamic> share) {
    if (!canSend ||
        '${share['shareKey'] ?? ''}'.isEmpty ||
        '${share['assistantMessage'] ?? ''}'.isEmpty) {
      throw const ApiFailure('分享内容无效或当前会话正在操作');
    }
    leaveSharedConversation();
    _beforeShareStart = _conversationStart;
    _beforeShareIds = Set.of(_previousConversationIds);
    _conversationStart = DateTime.now();
    _previousConversationIds = turns.map((turn) => turn.id).toSet();
    sharedConversation = Map.of(share);
    _sharedTurn = ChatTurn(
      id: 'shared-${share['shareKey']}',
      user: '${share['userMessage'] ?? ''}',
      assistant: '${share['assistantMessage']}',
      createdAt: DateTime.tryParse('${share['createdAt']}') ?? DateTime.now(),
    );
    workspace.sharedWorld = jsonMap(share['scene']);
    _changed();
  }

  void leaveSharedConversation({String? shareKey, bool notify = true}) {
    if (sharedConversation == null ||
        (shareKey != null && shareKey != sharedConversation!['shareKey'])) {
      return;
    }
    _conversationStart = _beforeShareStart;
    _previousConversationIds = _beforeShareIds;
    _beforeShareIds = {};
    _sharedTurn = null;
    sharedConversation = null;
    workspace.sharedWorld = null;
    if (notify) _changed();
  }

  StreamSubscription<RoomServerEvent>? _events;
  Timer? _eventReconnect, _eventRefresh;
  String? _eventSession;
  int _eventEpoch = 0, memoryRevision = 0;
  bool _paused = false, _refreshChat = false, _refreshMemory = false;
  void _closeEvents() {
    _eventEpoch++;
    _eventSession = null;
    final events = _events;
    if (events != null) {
      // Cancellation may race with the HTTP client closing its SSE socket.
      // The former subscription has already been invalidated by _eventEpoch.
      unawaited(events.cancel().catchError((Object _) {}));
    }
    _events = null;
    _eventReconnect?.cancel();
    _eventReconnect = null;
    _eventRefresh?.cancel();
    _eventRefresh = null;
    _refreshChat = false;
    _refreshMemory = false;
  }

  void _startEvents() {
    if (_disposed ||
        _paused ||
        account == null ||
        settings.demo ||
        sessionExpired ||
        site is! SiteRoomEventService ||
        site.cookie == null) {
      _closeEvents();
      return;
    }
    final session = '$scope:${site.cookie}';
    if (_eventSession == session && _events != null) return;
    _closeEvents();
    _eventSession = session;
    final epoch = _eventEpoch, target = scope;
    void reconnect() {
      if (_disposed || epoch != _eventEpoch || target != scope) return;
      _events = null;
      _eventReconnect = Timer(const Duration(seconds: 3), _startEvents);
    }

    _events = (site as SiteRoomEventService)
        .roomEvents(settings.siteUrl)
        .listen(
          (event) {
            if (_disposed ||
                epoch != _eventEpoch ||
                target != scope ||
                sessionExpired) {
              return;
            }
            if (event.type == 'chat' || event.type == 'ready') {
              _refreshChat = true;
            }
            if (event.type == 'memory' || event.type == 'ready') {
              _refreshMemory = true;
            }
            _scheduleEventRefresh();
          },
          onError: (Object _, StackTrace _) {
            reconnect();
          },
          onDone: reconnect,
          cancelOnError: true,
        );
  }

  void _scheduleEventRefresh() {
    _eventRefresh?.cancel();
    final epoch = _eventEpoch;
    _eventRefresh = Timer(const Duration(milliseconds: 150), () async {
      if (_disposed || epoch != _eventEpoch || sessionExpired) return;
      if (generating || busy || _syncing || _committing) {
        _scheduleEventRefresh();
        return;
      }
      final chat = _refreshChat, memory = _refreshMemory;
      _refreshChat = false;
      _refreshMemory = false;
      if (chat) await sync();
      if (_disposed || epoch != _eventEpoch) return;
      if (memory) {
        memoryRevision++;
        workspace.changed();
      }
    });
  }

  /// Accept only a completed OAuth session from the configured site. The
  /// identity is verified by that site before changing any account scope.
  Future<void> acceptSiteSession(
    String expectedSite,
    String sessionCookie,
  ) async {
    if (generating || busy || _syncing || _committing) {
      throw const ApiFailure('请等待当前操作完成');
    }
    final origin = endpointUri(expectedSite).origin;
    if (origin != endpointUri(settings.siteUrl).origin ||
        !RegExp(r'^tsukuyomi_session=[A-Za-z0-9._~\-]+$')
            .hasMatch(sessionCookie)) {
      throw const ApiFailure('授权会话与当前站点不匹配');
    }
    final previousCookie = site.cookie, previousAccount = account;
    final previousExpired = sessionExpired, previousVerified = sessionVerified;
    busy = true;
    _changed();
    try {
      await voice.stop();
      _setSessionCookie(sessionCookie);
      final verified = await site.me(settings.siteUrl);
      if (origin != endpointUri(settings.siteUrl).origin) {
        throw const ApiFailure('站点已切换，请重新授权');
      }
      await _writeCredential(_sessionKey, site.cookie);
      account = verified;
      sessionExpired = false;
      sessionVerified = true;
      await _rememberAccount();
      await _loadScope();
      error = '';
    } catch (_) {
      _setSessionCookie(previousCookie);
      account = previousAccount;
      sessionExpired = previousExpired;
      sessionVerified = previousVerified;
      await _writeCredential(_sessionKey, previousCookie);
      rethrow;
    } finally {
      busy = false;
      _changed();
    }
    _startRetry();
    if (!settings.demo) await sync();
  }

  Future<void> send(
    String text, {
    bool opener = false,
    ChatTurn? replacement,
  }) async {
    text = text.trim();
    if ((text.isEmpty && attachment == null && files.isEmpty && !opener) ||
        !canSend) {
      return;
    }
    if (replacement != null &&
        (turns.isEmpty ||
            turns.last.id != replacement.id ||
            replacement.image != null ||
            (replacement.deepseek?['user']?['files'] as List? ?? [])
                .isNotEmpty)) {
      error = '只能修改或重新生成最后一轮无图片的对话';
      _changed();
      return;
    }
    if (replacement != null && replacement.pending) {
      error = '请先同步这轮对话再修改';
      _changed();
      return;
    }
    if (opener && replacement == null && visibleTurns.isNotEmpty) return;
    final requestText = opener
        ? '现在由你先开口。结合当前时间，主动说一句自然、简短、符合你身份的话来开启对话。不要复述这条指令。'
        : text.isEmpty
        ? files.isNotEmpty
              ? '请阅读这些文件。'
              : '请看这张图片。'
        : text;
    final history = visibleTurns
        .where((turn) => turn.id != replacement?.id)
        .toList();
    var refusal = opener
        ? ''
        : RoomDialogue.refusalFor(
            requestText,
            previousReply: history.isEmpty ? '' : history.last.assistant,
          );
    final image = replacement == null ? attachment : null;
    var sourceLinks = <String>[];
    final inputFiles = replacement == null
        ? List<Map<String, dynamic>>.of(files)
        : <Map<String, dynamic>>[];
    final turnId = replacement?.id ?? _draftTurnId ?? newTurnId();
    if (replacement == null) _draftTurnId = turnId;
    if (text.length > 12000) {
      error = '消息过长，请控制在 12000 字以内';
      _changed();
      return;
    }
    final generation = ++_generation;
    final targetScope = scope;
    _sendingAttempt = (opener: opener, replacement: replacement);
    _retryAttempt = null;
    replyFailureStatus = null;
    interruptedReply = '';
    generating = true;
    sendingText = opener ? '' : requestText;
    partial = '';
    draft = text;
    error = '';
    _changed();
    try {
      await storage.saveDraft(targetScope, text);
      if (replacement == null) {
        await storage.saveDraft('$targetScope.pending-id', turnId);
      }
      await voice.stop();
      if (generation != _generation || _disposed) return;
      if (refusal.isEmpty && chat is LlmClient) {
        final llm = chat as LlmClient;
        llm.files = inputFiles;
        llm.onDeepseekUpdate = _streamChanged;
        llm.memoryContext = '';
        llm.systemOverride = '';
        llm.referenceContext = '';
        llm.siteCookie = site.cookie;
        llm.siteAccountId = account?.id;
        llm.tools = workspace.modelTools(image);
        llm.executeTool = (call) => workspace.executeModelTool(call, image);
        llm.cancelTools = workspace.tools.cancel;
        llm.image = settings.option('visionMode', 'auto') == 'mcp'
            ? null
            : image;
        final conversation = selectRecentRoomConversation(
          [
            for (final turn in visibleTurns.where(
              (v) => v.id != replacement?.id,
            )) ...[
              {'role': 'user', 'content': turn.user, 'turnId': turn.id},
              {
                'role': 'assistant',
                'content': turn.assistant,
                'turnId': turn.id,
                if (turn.user.isEmpty) 'opener': 'true',
              },
            ],
          ],
          maxChars: roomProtocol(roomChatEndpoint(settings.llmUrl)) == 'ollama'
              ? 4000
              : 6000,
        );
        final context = await workspace.context(
          requestText,
          excludeTurnIds: {
            turnId,
            ...conversation
                .map((m) => m['turnId']!)
                .where((id) => id.isNotEmpty),
          }.toList(),
          snapshotKey: jsonEncode([
            targetScope,
            turnId,
            requestText,
            image,
            conversation,
            settings.toJson(),
            workspace.memoryIdentity,
            site is SiteClient
                ? (site as SiteClient).sessionRevision
                : site.cookie,
          ]),
          image: image,
          isCurrent: () => generation == _generation && !_disposed,
        );
        if (generation != _generation || _disposed || targetScope != scope) {
          return;
        }
        llm.referenceContext = context.text;
        sourceLinks = context.sourceLinks;
      }
      if (generation != _generation || _disposed) return;
      final replies = refusal.isEmpty
          ? chat.reply(settings, history, requestText)
          : Stream.value(refusal);
      try {
        await for (final delta in replies) {
          if (generation != _generation || _disposed) return;
          _partialBuffer.write(delta);
          _partialSnapshot = null;
          _streamChanged();
        }
      } on RoomProviderRefusal {
        if (generation != _generation || _disposed) return;
        refusal = RoomDialogue.providerRefusal(requestText);
        partial = refusal;
        _streamChanged();
      }
      if (generation != _generation || _disposed) return;
      if (partial.trim().isEmpty) throw const ApiFailure('模型没有返回可显示的回复');
      final spoken = cleanRoomReply(partial);
      final label =
          endpointUri(settings.siteUrl).host.endsWith('tsukuyomi-space.com')
          ? 'Reference material'
          : '参考资料';
      final cleaned = refusal.isEmpty && sourceLinks.isNotEmpty
          ? '$spoken\n\n$label：${sourceLinks.join(' · ')}'
          : spoken;
      if (spoken.isEmpty) throw const ApiFailure('模型没有返回可显示的回复');
      Map<String, dynamic>? savedImage = image;
      _committingGeneration = generation;
      if (replacement != null && account != null && !settings.demo) {
        if (sessionExpired) throw const ApiFailure('请重新登录后修改云端对话');
        await workspace.request(
          'PUT',
          '/api/room/chat/turn/${Uri.encodeComponent(replacement.id)}',
          {
            'expectedUserMessage': replacement.user,
            'expectedAssistantMessage': replacement.assistant,
            'userMessage': opener ? '' : requestText,
            'assistantMessage': cleaned,
            if (refusal.isEmpty &&
                chat is LlmClient &&
                (chat as LlmClient).lastDeepseek != null)
              'deepseek': {'assistant': (chat as LlmClient).lastDeepseek},
            'memoryEnabled':
                refusal.isEmpty &&
                !workspace.usesLocalMemory &&
                settings.flag('memoryEnabled', true),
            if (workspace.usesLocalMemory) 'memorySource': 'local',
          },
        );
      }
      final turn = ChatTurn(
        id: turnId,
        user: opener ? '' : requestText,
        assistant: cleaned,
        image: savedImage,
        deepseek:
            refusal.isEmpty &&
                chat is LlmClient &&
                (chat as LlmClient).lastDeepseek != null
            ? {
                'user': Deepseek.metadata({
                  'provider': 'deepseek',
                  'endpoint': Deepseek.endpoint(settings).toString(),
                  'files': inputFiles,
                }),
                'assistant': (chat as LlmClient).lastDeepseek,
              }
            : null,
        memoryEnabled: refusal.isEmpty && settings.flag('memoryEnabled', true),
        memorySource: workspace.usesLocalMemory ? 'local' : 'cloud',
        localMemoryKey: workspace.usesLocalMemory
            ? workspace.localMemoryKey
            : null,
        createdAt: replacement?.createdAt ?? DateTime.now(),
        pending: replacement == null && account != null && !settings.demo,
      );
      final updated = [...turns.where((v) => v.id != turnId), turn];
      // Persist a completed turn before any network upload; its ID is reused on retry.
      await storage.saveHistory(targetScope, updated);
      if (generation != _generation || _disposed) return;
      turns = updated;
      try {
        await workspace.captureGuestTurn(turn, replace: replacement != null);
      } catch (_) {
        syncStatus = '本轮记忆保存失败，对话已保存';
      }
      if (generation != _generation || _disposed || targetScope != scope) {
        return;
      }
      if (!settings.speak || settings.demo) animation.react(cleaned);
      recording = [...recording.where((v) => v.id != turnId), turn];
      pendingDiary = null;
      await _saveRecording();
      if (generation != _generation || _disposed || targetScope != scope) {
        return;
      }
      attachment = null;
      files = [];
      _draftTurnId = null;
      await storage.saveDraft('$targetScope.pending-id', '');
      await storage.saveDraft('$targetScope.image-draft', '');
      await storage.saveDraft(targetScope, '');
      if (generation != _generation || _disposed || targetScope != scope) {
        return;
      }
      draft = '';
      partial = '';
      sendingText = '';
      generating = false;
      _changed();
      if (settings.speak && !settings.demo) unawaited(_speak(turn.assistant));
      if (account != null && !settings.demo) await sync();
    } catch (e) {
      if (generation == _generation && !_disposed) {
        if (!_committing) {
          _retryAttempt = _sendingAttempt;
          replyFailureStatus = e is ApiFailure ? e.status : null;
          if (e is ModelStreamInterrupted) {
            interruptedReply = cleanRoomReply(partial);
          }
        }
        error = e is ApiFailure ? e.message : '连接失败，请检查服务设置后重试';
      }
    } finally {
      if (_committingGeneration == generation) _committingGeneration = null;
      if (generation == _generation && !_disposed) {
        _sendingAttempt = null;
        generating = false;
        partial = '';
        sendingText = '';
        _changed();
      }
    }
  }

  Future<void> _speak(String text) async {
    final generation = _generation;
    var reacted = false;
    void onPlayback() {
      if (voice.playing &&
          !reacted &&
          !_disposed &&
          generation == _generation) {
        reacted = true;
        animation.react(text, speaking: true);
      }
    }

    voice.addListener(onPlayback);
    try {
      if (voice is AudioVoice) {
        (voice as AudioVoice)
          ..siteCookie = site.cookie
          ..siteAccountId = account?.id
          ..siteService = site;
      }
      await voice.speak(
        settings.copyWith(
          options: {
            ...settings.options,
            'replyEmotion': Live2DSemantics.infer(text)['expression'],
          },
        ),
        speechRoomText(
          text.replaceFirst(
            RegExp(
              r'\n\n(?:参考资料|参考資料|Reference material)：\[[^\n]+\]\(/[^\n]+\)$',
            ),
            '',
          ),
        ),
      );
      onPlayback();
    } catch (e) {
      if (!_disposed && generation == _generation) {
        error = e is ApiFailure ? e.message : '语音播放失败，对话已保存；请检查 TTS 设置';
        _changed();
      }
    } finally {
      voice.removeListener(onPlayback);
    }
  }

  Future<void> replay(String text) async {
    if (!settings.speak || settings.demo) {
      error = '请先连接 TTS 并开启语音';
      _changed();
      return;
    }
    await _speak(text);
  }

  void stop({bool fromComposer = false}) {
    if (_committing) return;
    if (fromComposer && generating) {
      interruptedReply = cleanRoomReply(partial);
      _retryAttempt = _sendingAttempt;
      error = '已停止生成';
    } else {
      interruptedReply = '';
      _retryAttempt = null;
      replyFailureStatus = null;
    }
    _sendingAttempt = null;
    _generation++;
    workspace.tools.cancel();
    chat.cancel();
    unawaited(voice.stop());
    generating = false;
    partial = '';
    sendingText = '';
    _changed();
  }

  Future<void> sync() async {
    if (account == null ||
        settings.demo ||
        sessionExpired ||
        verifyingSession ||
        _syncing ||
        generating) {
      return;
    }
    _syncing = true;
    syncStatus = '正在同步';
    _changed();
    final targetScope = scope;
    try {
      for (var turn in List<ChatTurn>.of(turns.where((t) => t.pending))) {
        // A cloud turn still queued when local mode is selected follows that
        // choice. Once local, retries remain local even after choosing cloud.
        if (turn.memorySource == 'local' || workspace.usesLocalMemory) {
          turn = ChatTurn.fromJson({
            ...turn.toJson(),
            'memorySource': 'local',
            'localMemoryKey': turn.localMemoryKey ?? workspace.localMemoryKey,
          });
          turns = turns.map((t) => t.id == turn.id ? turn : t).toList();
          await storage.saveHistory(targetScope, turns);
          if (targetScope != scope || _disposed) return;
          await workspace.captureGuestTurn(turn);
          if (targetScope != scope || _disposed) return;
        }
        if (turn.image?['dataUrl'] != null && turn.image?['id'] == null) {
          final image = jsonMap(
            (await workspace.request('POST', '/api/room/chat/images', {
              'turnId': turn.id,
              'name': turn.image!['name'],
              'dataUrl': turn.image!['dataUrl'],
            }))['data'],
          );
          turn = ChatTurn.fromJson({...turn.toJson(), 'image': image});
          turns = turns.map((t) => t.id == turn.id ? turn : t).toList();
          await storage.saveHistory(targetScope, turns);
        }
        await site.saveTurn(settings.siteUrl, turn);
        if (targetScope != scope || _disposed) return;
        turns = turns.map((t) => t.id == turn.id ? t.synced() : t).toList();
        await storage.saveHistory(targetScope, turns);
      }
      final remote = await site.history(settings.siteUrl);
      // The server owns the canonical list, including edits/deletions from other devices.
      if (targetScope != scope || _disposed) return;
      final remoteIds = remote.map((t) => t.id).toSet();
      // A new turn may finish while this request is in flight.
      turns = [
        ...remote,
        ...turns.where((t) => t.pending && !remoteIds.contains(t.id)),
      ];
      await storage.saveHistory(targetScope, turns);
      syncStatus = '已与月读空间同步';
    } catch (e) {
      syncStatus = pendingCount > 0 ? '$pendingCount 轮等待重试' : '离线，保留本地记录';
      if (e is ApiFailure) syncStatus += '：${e.message}';
      if (e is ApiFailure && (e.status == 401 || e.status == 403)) {
        expireSession();
        syncStatus = '登录已过期，请重新登录';
      }
    } finally {
      _syncing = false;
      _changed();
    }
  }

  ChatService? _diaryClient;
  bool _diaryCancelled = false;
  void cancelDiary() {
    _diaryCancelled = true;
    _diaryClient?.cancel();
  }

  Future<Map<String, dynamic>?> finishDiary({bool withoutDiary = false}) async {
    if (!canSend) return null;
    if (recording.isEmpty && !withoutDiary) {
      throw const ApiFailure('本次还没有可记录的对话');
    }
    busy = true;
    _diaryCancelled = false;
    diaryStatus = withoutDiary ? '正在结束会话' : '正在生成日记';
    diaryText = '';
    _changed();
    final target = scope;
    try {
      if (!withoutDiary) {
        await workspace.archive.sync();
        final persona = workspace.archive.personaData;
        if (pendingDiary == null) {
          final service = diaryClientFactory?.call() ?? LlmClient();
          _diaryClient = service;
          if (service is LlmClient) {
            service.siteCookie = site.cookie;
            service.siteAccountId = account?.id;
            service.systemOverride =
                '你是「${persona['name']}」，请以第一人称把刚结束的对话写成私人日记。角色设定：${persona['description']}。性格：${persona['personality']}。相处背景：${persona['scenario']}。补充设定：${persona['creator_notes']}。只输出日记正文，不要 JSON、标题或额外说明。仅依据对话，不编造重要事件。400–900 字，自然分段。';
          }
          final transcript = recording
              .map((t) => '对方：${t.user}\n我：${t.assistant}')
              .join('\n');
          final prompt =
              '现在是 ${DateTime.now()}。以下是刚刚结束的对话记录：\n<对话开始>\n$transcript\n<对话结束>\n请直接输出日记正文。';
          await for (final delta
              in service
                  .reply(settings, [], prompt)
                  .timeout(const Duration(seconds: 180))) {
            if (target != scope || _disposed) return null;
            if (_diaryCancelled) throw const ApiFailure('日记生成已停止，对话已保留');
            diaryText += delta;
            _changed();
          }
          if (_diaryCancelled) throw const ApiFailure('日记生成已停止，对话已保留');
          final content = cleanRoomReply(diaryText);
          if (content.length < 20) {
            throw const ApiFailure('日记内容过短，请重试；对话记录仍然保留');
          }
          final now = DateTime.now();
          pendingDiary = {
            'diaryId': newTurnId(),
            'content':
                '【日记】\n$content\n\n${now.year}年${now.month}月${now.day}日${now.hour}点${now.minute}分',
            'timestamp': now.millisecondsSinceEpoch,
            'date': '${now.year}/${now.month}/${now.day}',
            'time':
                '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}',
            'characterName': persona['name'],
            'conversationLength': recording.length * 2,
            'mode': settings.model,
          };
          await workspace.archive.append(pendingDiary!);
          await _saveRecording();
        }
        await workspace.archive.sync();
        if (!workspace.archive.entries.any(
          (entry) => entry['diaryId'] == pendingDiary?['diaryId'],
        )) {
          throw const ApiFailure('这篇日记已在其他设备删除，会话仍然保留；请确认后重试或跳过日记');
        }
        if (account != null &&
            !settings.demo &&
            (!workspace.online || workspace.archive.status != '已与网站同步')) {
          throw const ApiFailure('日记已保存在本机，云端同步尚未完成；重试不会重复生成');
        }
      }
      if (_diaryCancelled) throw const ApiFailure('日记已保留，会话未结束');
      if (account != null && !settings.demo) {
        if (sessionExpired) throw const ApiFailure('请重新登录后结束云端会话');
        await workspace.request('DELETE', '/api/room/chat');
      }
      final result = pendingDiary;
      turns = [];
      recording = [];
      pendingDiary = null;
      draft = '';
      attachment = null;
      files = [];
      _draftTurnId = null;
      await storage.saveHistory(scope, []);
      await _saveRecording();
      await storage.saveDraft(scope, '');
      await storage.saveDraft('$scope.image-draft', '');
      await storage.saveDraft('$scope.pending-id', '');
      diaryStatus = withoutDiary ? '会话已结束' : '日记已保存，会话已结束';
      return result;
    } catch (e) {
      diaryStatus = e is ApiFailure ? e.message : '日记生成失败，对话已保留';
      rethrow;
    } finally {
      _diaryClient?.cancel();
      _diaryClient = null;
      busy = false;
      _changed();
    }
  }

  void pause() {
    resetInput();
    _paused = true;
    _closeEvents();
    _retry?.cancel();
    stop();
  }

  void resume() {
    _paused = false;
    _startRetry();
    unawaited(sync());
    unawaited(workspace.archive.sync());
    unawaited(workspace.refreshWorld());
  }

  @override
  void dispose() {
    resetInput();
    _disposed = true;
    _streamRefresh?.cancel();
    streamRevision.dispose();
    _closeEvents();
    _diaryClient?.cancel();
    _retry?.cancel();
    _generation++;
    chat.cancel();
    site.dispose();
    workspace.removeListener(_changed);
    workspace.dispose();
    animation.dispose();
    voice.removeListener(_voiceChanged);
    voice.dispose();
    super.dispose();
  }
}

String cleanRoomReply(String raw) {
  var text = raw
      .replaceAll(
        RegExp(r'<think>[\s\S]*?(?:</think>|$)', caseSensitive: false),
        '',
      )
      .replaceAll(RegExp(r'<think>[\s\S]*$', caseSensitive: false), '')
      .replaceAll(RegExp(r'<\|ACT:[\s\S]*?(?:\|>|$)'), '')
      .replaceAll(RegExp(r'<\|DELAY:[^>]+>'), '')
      .trim();
  text = text
      .replaceFirst(RegExp(r'^```(?:json|markdown|text)?\s*'), '')
      .replaceFirst(RegExp(r'\s*```$'), '');
  if (text.startsWith('{')) {
    try {
      final value = jsonDecode(text);
      for (final key in ['reply', 'text', 'content', 'diary']) {
        if (value[key] is String) return value[key];
      }
    } catch (_) {}
  }
  return text
      .replaceAll(
        RegExp(
          r'^(?:动作|表情|姿态|语气|神态|reply|emotion|live2d)\s*[:：][^\n]{0,140}$',
          multiLine: true,
        ),
        '',
      )
      .trim();
}

String speechRoomText(String value) =>
    cleanRoomReply(value)
        .replaceAll(RegExp(r'\([^)]*\)|（[^）]*）|\[[^\]]*\]|【[^】]*】'), '')
        .replaceAll(RegExp(r'[*#`_]'), '')
        .trim();
