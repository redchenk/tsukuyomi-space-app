part of 'room_controller.dart';

extension _RoomDiary on RoomController {
  RoomDiaryReader? _reader(void Function() guard) =>
      account == null || settings.demo
      ? null
      : RoomDiaryReader(account!.id, workspace.request, guard);
  void Function() _sessionGuard() {
    final target = scope, origin = settings.siteUrl;
    final current = site;
    final revision = current is SiteClient ? current.sessionRevision : null;
    return () {
      if (_disposed ||
          target != scope ||
          settings.siteUrl != origin ||
          (current is SiteClient && revision != current.sessionRevision)) {
        throw const ApiFailure('账号已切换，请重新读取会话', status: 409);
      }
      if (account != null &&
          !settings.demo &&
          (sessionExpired || verifyingSession)) {
        throw const ApiFailure('请先验证登录状态，再结束会话');
      }
      if (_diaryCancelled) throw const ApiFailure('日记生成已停止，对话已保留');
    };
  }

  Future<DiaryConversation> _loadDiary(
    RoomDiaryReader reader,
    void Function() guard,
  ) async {
    guard();
    await _syncDone?.future;
    guard();
    if (pendingCount > 0) await _syncRoom();
    guard();
    if (pendingCount > 0) throw const ApiFailure('还有对话等待同步，请联网后重试');
    return reader.read();
  }

  Future<int> _readDiaryCount() async {
    if (!canSend || _diaryActive) throw const ApiFailure('正在处理对话，请稍后重试');
    _diaryCancelled = false;
    final guard = _sessionGuard(), reader = _reader(guard);
    if (reader == null) return recording.length * 2;
    _diaryActive = busy = true;
    _changed();
    try {
      return (await _loadDiary(reader, guard)).messages.length;
    } finally {
      _diaryActive = busy = false;
      _changed();
    }
  }

  Future<Map<String, dynamic>?> _finishDiary(bool withoutDiary) async {
    if (!canSend || _diaryActive) throw const ApiFailure('正在处理对话，请稍后重试');
    _diaryActive = busy = true;
    _diaryCancelled = false;
    final guard = _sessionGuard(), reader = _reader(guard);
    diaryStatus = reader != null
        ? '正在读取本次完整对话…'
        : withoutDiary
        ? '正在结束会话'
        : '正在生成日记';
    diaryText = '';
    _changed();
    try {
      final conversation = reader == null
          ? null
          : await _loadDiary(reader, guard);
      guard();
      final rows = conversation?.messages;
      final messageCount = rows?.length ?? recording.length * 2;
      final retry = pendingDiary != null;
      final boundary = retry && _pendingDiarySnapshot != null
          ? _pendingDiarySnapshot
          : conversation?.snapshot;
      // The previous POST may have committed but its response was lost. Never
      // apply that old result to the next conversation, even after a restart.
      final alreadyEnded =
          retry &&
          rows != null &&
          _pendingDiarySnapshot != null &&
          !rows.any((row) => row.id == _pendingDiarySnapshot!.lastId);
      if (!withoutDiary) {
        if (!retry && messageCount == 0) throw const ApiFailure('本次还没有可记录的对话');
        if (retry && reader != null && _pendingDiarySnapshot == null) {
          throw const ApiFailure('旧版待同步日记已保留，请先检查存档，再选择不生成日记结束会话');
        }
        if (!retry) {
          diaryStatus = '正在阅读本次完整的 $messageCount 条对话';
          _changed();
          await workspace.archive.sync();
          guard();
          final persona = workspace.archive.personaData;
          final messages = normalizeDiaryMessages(
            rows ??
                [
                  for (final t in recording) ...[
                    (id: t.id, role: 'user', content: t.user),
                    (id: t.id, role: 'assistant', content: t.assistant),
                  ],
                ],
          );
          if (messages.isEmpty) throw const ApiFailure('本次没有可记录的对话内容');
          final now = DateTime.now();
          diaryStatus = '正在生成日记，原对话将保留到保存成功。';
          _changed();
          final service = diaryClientFactory?.call() ?? LlmClient();
          _diaryClient = service;
          if (service is LlmClient) {
            service.siteCookie = site.cookie;
            service.siteAccountId = account?.id;
            final output = ModelRuntime(settings)
                .resolveParameters()['maxOutputTokens']['value'];
            service.systemOverride = diaryInstructions(
              persona,
              output is num ? output : null,
            );
          }
          final prompt = diaryPrompt(
            messages,
            persona['name']?.toString() ?? '角色',
            now,
          );
          await for (final delta
              in service
                  .reply(settings, [], prompt)
                  .timeout(const Duration(seconds: 180))) {
            guard();
            diaryText += delta;
            _changed();
          }
          guard();
          final content = cleanDiaryContent(diaryText);
          if (content.length < 20) {
            throw const ApiFailure('日记内容过短，请重试；对话记录仍然保留');
          }
          num? affection;
          if (reader != null) {
            try {
              final rel = jsonMap(
                (await workspace.request(
                  'GET',
                  '/api/room/relationship',
                ))['data'],
              );
              if (rel['enabled'] == true && rel['score'] is num) {
                affection = rel['score'] as num;
              }
            } catch (_) {
              /* Relationship data is optional for a diary. */
            }
            guard();
            await reader.validate(boundary!);
          }
          guard();
          final entry = <String, dynamic>{
            'diaryId': newTurnId(),
            'content':
                '【日记】\n\n$content\n\n\n\n【日记书写时间为${diaryTimestamp(now)}】',
            'timestamp': now.millisecondsSinceEpoch,
            'date': '${now.year}/${now.month}/${now.day}',
            'time':
                '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}',
            'characterName': persona['name'],
            'conversationLength': messages.length,
            'affection': ?affection,
            'mode': settings.model,
          };

          await workspace.archive.append(entry);
          pendingDiary = entry;
          _pendingDiarySnapshot = boundary;
          await _saveRecording();
          guard();
        } else if (reader != null && !alreadyEnded) {
          await reader.validate(boundary!);
        }
        diaryStatus = '正在同步已保存的日记，重试不会再次生成。';
        _changed();
        await workspace.archive.sync();
        guard();
        if (!workspace.archive.entries.any(
          (entry) => entry['diaryId'] == pendingDiary?['diaryId'],
        )) {
          throw const ApiFailure('这篇日记已在其他设备删除，会话仍然保留。请确认后重试或跳过日记');
        }
        if (reader != null &&
            (!workspace.online || workspace.archive.status != '已与网站同步')) {
          throw const ApiFailure('日记已保存在本机，云端同步尚未完成。重试不会重复生成');
        }
      }
      guard();
      _diaryCommitting = true;
      diaryStatus = '正在确认会话结束状态';
      _changed();
      var remaining = alreadyEnded ? messageCount : 0;
      if (reader != null && boundary != null && !alreadyEnded) {
        remaining = await reader.finish(boundary);
      }
      guard();
      final result = pendingDiary;
      leaveSharedConversation(notify: false);
      _conversationStart = null;
      _previousConversationIds = {};
      turns = [];
      recording = [];
      pendingDiary = null;
      _pendingDiarySnapshot = null;
      draft = '';
      attachment = null;
      files = [];
      _draftTurnId = null;
      await storage.saveHistory(scope, []);
      await _saveRecording();
      await storage.saveDraft(scope, '');
      await storage.saveDraft('$scope.image-draft', '');
      await storage.saveDraft('$scope.pending-id', '');
      diaryStatus = remaining > 0
          ? '会话已结束，随后发来的 $remaining 条消息已留在新会话中。'
          : withoutDiary
          ? '会话已结束'
          : alreadyEnded
          ? '上次日记已确认保存，原会话已结束。'
          : '日记已保存，会话已结束';
      if (reader != null && (remaining > 0 || alreadyEnded)) {
        await _syncRoom();
      }
      return result;
    } catch (e) {
      diaryStatus = e is ApiFailure ? e.message : '日记同步未完成，请检查原对话并重试';
      rethrow;
    } finally {
      _diaryClient?.cancel();
      _diaryClient = null;
      _diaryCommitting = _diaryActive = busy = false;
      _changed();
    }
  }
}
