import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/site_client.dart';
import '../../core/site_localization.dart';
import '../room/room_controller.dart';
import '../site/edition_actions.dart' show editionInt;
import '../site/edition_session.dart';
import '../site/site_widgets.dart';

/// Keep private processing and interaction data within the active cloud session.
class RoomMemoryStatus extends StatelessWidget {
  const RoomMemoryStatus({super.key, required this.controller});
  final RoomController controller;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, child) {
      final workspace = controller.workspace;
      if (!workspace.cloudMemoryAvailable ||
          controller.site is! SiteDataService) {
        return const SizedBox.shrink();
      }
      final session = EditionSession(controller);
      return _CloudStatus(
        key: ValueKey((
          controller,
          session.site,
          session.owner,
          session.revision,
          workspace.memoryIdentity,
        )),
        session: session,
        revision: controller.memoryRevision,
      );
    },
  );
}

class _CloudStatus extends StatefulWidget {
  const _CloudStatus({
    super.key,
    required this.session,
    required this.revision,
  });
  final EditionSession session;
  final int revision;
  @override
  State<_CloudStatus> createState() => _CloudStatusState();
}

enum _Action { refresh, older, sync, retry }

class _CloudStatusState extends State<_CloudStatus> {
  Map<String, dynamic> snapshot = {}, ledger = {};
  String message = '', error = '';
  bool busy = false, refreshRequested = false;
  bool get current =>
      mounted &&
      widget.session.current &&
      widget.session.controller.workspace.cloudMemoryAvailable;

  @override
  void initState() {
    super.initState();
    unawaited(run(_Action.refresh));
  }

  @override
  void didUpdateWidget(_CloudStatus oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.revision != oldWidget.revision) {
      if (busy) {
        refreshRequested = true;
      } else {
        unawaited(run(_Action.refresh));
      }
    }
  }

  Future<void> readStatus() async {
    final result = mapOf(await widget.session.get('/api/room/memory/status'));
    if (!current) return;
    snapshot = result;
    ledger = mapOf(mapOf(result['localIntelligence'])['relationship']);
  }

  Future<void> older() async {
    final cursor = textOf(ledger, 'nextCursor');
    if (cursor.isEmpty) return;
    final uri = Uri(
      path: '/api/room/relationship',
      queryParameters: {'before': cursor},
    );
    final page = mapOf(await widget.session.get(uri.toString()));
    if (!current) return;
    // Do not append older entries to a score that was recomputed mid-request.
    if ([
      'ledgerRevision',
      'totalDelta',
      'totalRecords',
    ].any((key) => page[key] != ledger[key])) {
      ledger = {};
      await readStatus();
      if (current) message = 'changed';
      return;
    }
    final records = rowsOf(ledger['records']);
    final seen = records.map((item) => item['turnId']).toSet();
    ledger = {
      ...ledger,
      'records': [
        ...records,
        ...rowsOf(page['records']).where((item) => seen.add(item['turnId'])),
      ],
      'nextCursor': page['nextCursor'] ?? '',
    };
  }

  Future<void> run(_Action action) async {
    if (!current || busy) return;
    setState(() {
      busy = true;
      error = message = '';
    });
    try {
      if (action == _Action.older) {
        await older();
        return;
      }
      if (action == _Action.retry || action == _Action.sync) {
        final retry = action == _Action.retry;
        final data = await widget.session.request(
          'POST',
          retry
              ? '/api/room/memory/local/retry'
              : '/api/room/memory/vector-sync',
          retry ? null : {'limit': 500},
        );
        if (!current) return;
        final sync = mapOf(mapOf(data['data'])['sync']);
        message = retry
            ? 'queued'
            : editionInt(sync['failed']) > 0
            ? 'partial'
            : 'completed';
        // A refresh failure after a confirmed retry must not offer to resubmit the same jobs.
        if (retry) {
          snapshot = {};
          ledger = {};
        }
      }
      if (current) {
        refreshRequested = false;
        await readStatus();
      }
    } catch (_) {
      if (current) {
        error = message.isNotEmpty
            ? 'error'
            : switch (action) {
                _Action.retry => 'retryError',
                _Action.sync => 'syncError',
                _ => 'error',
              };
      }
    } finally {
      if (current) {
        setState(() => busy = false);
        if (refreshRequested) {
          refreshRequested = false;
          unawaited(run(_Action.refresh));
        }
      }
    }
  }

  String label(String key, [Map<String, Object> params = const {}]) =>
      siteTr(context, 'memoryStatus.$key', params: params);

  String status(Map<String, dynamic> local, int failed) {
    final mem0 = mapOf(snapshot['mem0']);
    final sync = mapOf(snapshot['vectorSync']);
    final pending = editionInt(sync['pending'] ?? local['pending']);
    final embedding = textOf(mapOf(snapshot['embedding']), 'activeModel');
    return [
      if (local.isNotEmpty) ...[
        label(local['ready'] == true ? 'local' : 'degraded'),
        label('indexed', {'count': editionInt(local['indexed'])}),
      ] else if (mem0['enabled'] == true)
        label(textOf(mem0, 'lastError').isEmpty ? 'mem0' : 'fallback')
      else if (mapOf(snapshot['vectorStore'])['enabled'] == true)
        failed > 0 || pending > 0 ? 'Milvus' : label('synced')
      else
        label('sqlite'),
      if (pending > 0) label('pending', {'count': pending}),
      if (failed > 0) label('failed', {'count': failed}),
      if (embedding.isNotEmpty) embedding,
    ].join(' · ');
  }

  String displayDate(String raw) {
    if (raw.isEmpty) return '';
    final date = DateTime.tryParse(
      RegExp(r'(Z|[+-]\d\d:?\d\d)$').hasMatch(raw) ? raw : '${raw}Z',
    );
    if (date == null) return '';
    final local = date.toLocal();
    final locale = MaterialLocalizations.of(context);
    return '${locale.formatShortDate(local)} ${locale.formatTimeOfDay(TimeOfDay.fromDateTime(local), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context))}';
  }

  Widget interaction(Map<String, dynamic> record) {
    final when = displayDate(textOf(record, 'createdAt'));
    final delta = editionInt(record['delta']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            [
              siteTranslate(context, textOf(record, 'reason')),
              delta >= 0 ? '+$delta' : '$delta',
              if (record['scoreBefore'] != null && record['scoreAfter'] != null)
                '${record['scoreBefore']} → ${record['scoreAfter']}',
            ].join(' · '),
          ),
          if (when.isNotEmpty)
            Text(when, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }

  Widget action(_Action action, String key) => OutlinedButton(
    key: Key('memory-status-${action.name}'),
    onPressed: busy ? null : () => run(action),
    child: Text(label(key)),
  );

  @override
  Widget build(BuildContext context) {
    if (!current) return const SizedBox.shrink();
    final local = mapOf(snapshot['localIntelligence']);
    final failed = editionInt(
      mapOf(snapshot['vectorSync'])['failed'] ?? local['failed'],
    );
    final analysisFailed = editionInt(local['analysisFailed']);
    final pending = editionInt(ledger['pending']);
    final records = rowsOf(ledger['records']);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Material(
        color: theme.colorScheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: theme.colorScheme.outlineVariant),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              Text(label('title'), style: theme.textTheme.titleMedium),
              if (snapshot.isNotEmpty)
                Text(
                  status(local, failed),
                  style: TextStyle(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              if (local.isNotEmpty) ...[
                Text(label('note'), style: theme.textTheme.bodySmall),
                if (ledger.isNotEmpty) ...[
                  Text(
                    [
                      if (textOf(ledger, 'stage').isNotEmpty)
                        siteTranslate(context, textOf(ledger, 'stage')),
                      label('score', {
                        'value': editionInt(ledger['score']),
                        'max': editionInt(ledger['max'], 1000),
                      }),
                      if (pending > 0) label('analysis', {'count': pending}),
                    ].join(' · '),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(label('rules'), style: theme.textTheme.bodySmall),
                  if (ledger['totalRecords'] != null)
                    Text(
                      label('totals', {
                        'count': editionInt(ledger['totalRecords']),
                        'total': editionInt(ledger['totalDelta']),
                        'recent': editionInt(ledger['recentDelta']),
                        'earlier': editionInt(ledger['earlierDelta']),
                        'today': editionInt(ledger['todayDelta']),
                      }),
                    ),
                ],
                if (analysisFailed > 0)
                  Text(label('analysisFailed', {'count': analysisFailed})),
                if (records.isNotEmpty)
                  ExpansionTile(
                    key: const Key('memory-interactions'),
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: EdgeInsets.zero,
                    title: Text(label('recent')),
                    expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final record in records) interaction(record),
                      Text(label('ledger'), style: theme.textTheme.bodySmall),
                      if (textOf(ledger, 'nextCursor').isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: action(_Action.older, 'older'),
                        ),
                    ],
                  ),
              ],
              if (busy) const LinearProgressIndicator(),
              if (message.isNotEmpty)
                Semantics(liveRegion: true, child: Text(label(message))),
              if (error.isNotEmpty)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    label(error),
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  action(_Action.refresh, 'refresh'),
                  if (local.isNotEmpty && (failed > 0 || analysisFailed > 0))
                    action(_Action.retry, 'retry'),
                  action(_Action.sync, 'sync'),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
