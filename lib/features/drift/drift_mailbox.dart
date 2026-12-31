part of 'drift_page.dart';

extension _Mailbox on _DriftPageState {
  bool get _locked => busy || loading;
  Widget get _feedback => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (loading) const LinearProgressIndicator(),
      if (notice.isNotEmpty)
        Padding(
          padding: const EdgeInsets.all(12),
          child: Semantics(liveRegion: true, child: Text(notice)),
        ),
      if (error.isNotEmpty)
        Padding(
          padding: const EdgeInsets.all(12),
          child: Semantics(
            liveRegion: true,
            child: Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ),
    ],
  );

  Widget _mailbox() {
    final p = SitePalette.of(context);
    final pick = _locked
        ? null
        : permitted
        ? () => _run(_pick)
        : () => _login();
    final write = _locked
        ? null
        : permitted
        ? () => _run(() => _write(false))
        : () => _login('/drift?tab=write');
    final options = Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        TextButton.icon(
          onPressed: _locked
              ? null
              : permitted
              ? () => _run(() => _write(true))
              : () => _login('/drift?daily=1'),
          icon: const SiteIcon('arrowUpRight', size: 15),
          iconAlignment: IconAlignment.end,
          label: const SiteText('今日话题'),
        ),
        if (permitted)
          PopupMenuButton<String>(
            tooltip: siteTranslate(context, '信箱选项'),
            enabled: !_locked,
            onSelected: (key) => _run(
              () => key == 'all' ? _load(next: 'all', number: 1) : _load(),
            ),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'all', child: SiteText('全部信件')),
              PopupMenuItem(value: 'reload', child: SiteText('刷新')),
            ],
            icon: const Icon(Icons.more_horiz),
          ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DriftPier(pick: pick, write: write),
        const SizedBox(height: 32),
        LayoutBuilder(
          builder: (context, box) {
            final tabs = EditionTabs<String>(
              value: filter,
              labels: const {'received': '收到的', 'sent': '寄出的', 'saved': '收藏'},
              onChanged: (v) {
                if (_locked || v == filter) return;
                if (!permitted) {
                  _change(() => filter = v);
                  return;
                }
                _run(() => _load(next: v, number: 1));
              },
            );
            final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
            if (box.maxWidth < scale * (lang == 'en' ? 443 : 346)) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  tabs,
                  Align(alignment: Alignment.centerRight, child: options),
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: tabs),
                options,
              ],
            );
          },
        ),
        if (filter == 'all')
          const Padding(
            padding: EdgeInsets.only(top: 20),
            child: SiteText(
              '全部信件',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        if (!writing && thread == null) _feedback,
        if (error.isNotEmpty && permitted && !loading)
          Center(
            child: OutlinedButton(
              onPressed: () => _run(_load),
              child: const SiteText('刷新'),
            ),
          ),
        if ((bottles.isEmpty || !permitted) && !loading && error.isEmpty)
          Container(
            alignment: Alignment.center,
            margin: const EdgeInsets.only(top: 46),
            constraints: const BoxConstraints(minHeight: 271),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SiteIcon(
                  filter == 'saved' ? 'star' : 'mails',
                  size: 32,
                  color: p.accent,
                ),
                const SizedBox(height: 14),
                SiteText(
                  switch (filter) {
                    'saved' => '还没收藏来信',
                    'sent' => '还没有寄出的信',
                    _ => '今晚的信还在湖上',
                  },
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    height: 1.6,
                    fontSize: 17,
                    color: p.ink,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                SiteText(
                  !permitted
                      ? '登录后可以拾信、回信，或把心事寄到湖的另一岸。'
                      : switch (filter) {
                          'saved' => '打开来信，点亮星标就能在这里找到它。',
                          'sent' => '写下此刻的心情，等一封远方的回信。',
                          _ => '从湖里拾起一封信，读完也可以给对方回信。',
                        },
                  textAlign: TextAlign.center,
                  style: TextStyle(color: p.muted, height: 1.8, fontSize: 14),
                ),
                const SizedBox(height: 16),
                TextButton.icon(
                  onPressed: filter == 'sent' ? write : pick,
                  icon: const SiteIcon('arrowRight', size: 16),
                  iconAlignment: IconAlignment.end,
                  label: SiteText(
                    !permitted
                        ? '登录'
                        : filter == 'sent'
                        ? '写一封信'
                        : '去拾信',
                  ),
                ),
              ],
            ),
          ),
        if (permitted && bottles.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 23),
            child: LayoutBuilder(
              builder: (_, box) {
                final count = math.max(1, ((box.maxWidth + 18) / 378).floor());
                return Wrap(
                  spacing: 18,
                  runSpacing: 18,
                  children: [
                    for (final b in bottles)
                      SizedBox(
                        width: (box.maxWidth - 18 * (count - 1)) / count,
                        child: _envelope(b),
                      ),
                  ],
                );
              },
            ),
          ),
        if (pages > 1)
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 6,
            children: [
              Text('$page / $pages  ·  $total'),
              IconButton(
                tooltip: siteTranslate(context, '上一页'),
                icon: const SiteIcon('arrowLeft'),
                onPressed: _locked || page <= 1
                    ? null
                    : () => _run(() => _load(number: page - 1)),
              ),
              IconButton(
                tooltip: siteTranslate(context, '下一页'),
                icon: const SiteIcon('arrowRight'),
                onPressed: _locked || page >= pages
                    ? null
                    : () => _run(() => _load(number: page + 1)),
              ),
              SizedBox(
                width: 110,
                child: TextField(
                  key: ValueKey('$filter/$page'),
                  enabled: !_locked,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.go,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    hintText: '1–$pages',
                    labelText: siteTr(context, 'drift.jumpPage'),
                  ),
                  onSubmitted: (v) {
                    final n = int.tryParse(v);
                    if (n != null && n > 0 && n <= pages && n != page) {
                      _run(() => _load(number: n));
                    }
                  },
                ),
              ),
            ],
          ),
      ],
    );
  }

  Widget _envelope(Map<String, dynamic> b) {
    final p = SitePalette.of(context);
    final id = '${b['id']}';
    return Material(
      color: p.surface,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: lastSent == id ? p.accent : p.line),
        borderRadius: BorderRadius.circular(14),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('drift-$id'),
        onTap: _locked ? null : () => _run(() => _open(id)),
        child: Padding(
          padding: EdgeInsets.all(
            MediaQuery.sizeOf(context).width <= 720 ? 16 : 22,
          ),
          child: Row(
            children: [
              SiteIcon(
                _starred(b) ? 'star' : 'mail',
                color: p.accent,
                size: 21,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 9,
                      children: [
                        Text(
                          '${b['user_id']}' == c.account?.id
                              ? siteTranslate(context, '寄出的')
                              : userDisplayName(b),
                          style: TextStyle(
                            color: p.ink,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        SiteText(
                          _status(b),
                          style: TextStyle(color: p.muted, fontSize: 12),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      textOf(b, 'content'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(height: 1.65, color: p.ink),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 10,
                      children: [
                        if (b['dailyPrompt'] != null)
                          Text(
                            siteTr(context, 'drift.dailyResponse'),
                            style: TextStyle(color: p.accent, fontSize: 12),
                          ),
                        Text(
                          dateText(b['created_at']),
                          style: TextStyle(fontSize: 12, color: p.muted),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              SiteIcon('chevronRight', color: p.muted, size: 17),
            ],
          ),
        ),
      ),
    );
  }

  String _promptText(dynamic item) {
    final t = mapOf(item)['text'];
    return t is Map ? '${t[lang] ?? t['zh'] ?? ''}' : '${t ?? ''}';
  }

  Widget _writer() {
    final pending = daily && pendingDaily != null;
    final p = SitePalette.of(context);
    return SiteCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  daily
                      ? siteTr(context, 'drift.dailyWrite')
                      : siteTranslate(context, '写一封信'),
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              IconButton(
                onPressed: busy ? null : _hide,
                icon: const Icon(Icons.close),
                tooltip: siteTranslate(context, '关闭'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (daily || inspiration >= 0)
            Container(
              padding: const EdgeInsets.all(16),
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: p.selected,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (daily)
                    Text(
                      "${siteTr(context, 'drift.dailyTitle')}  ${writingPrompt?['date'] ?? ''}",
                      style: TextStyle(fontSize: 12, color: p.accent),
                    ),
                  Text(
                    daily
                        ? _promptText(writingPrompt)
                        : editionText(context, driftPrompts[inspiration]),
                    style: const TextStyle(fontSize: 17, height: 1.65),
                  ),
                  if (daily && stale && !pending) ...[
                    Text(siteTr(context, 'drift.promptChanged')),
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => _change(() {
                              writingPrompt = prompt;
                              stale = false;
                            }),
                      child: Text(siteTr(context, 'drift.useTodayPrompt')),
                    ),
                  ],
                ],
              ),
            ),
          TextField(
            key: ValueKey('drift-draft-$daily'),
            controller: draft,
            minLines: 4,
            maxLines: 7,
            maxLength: 2000,
            readOnly: busy || pending,
            autofocus: !pending,
            decoration: InputDecoration(
              hintText: siteTr(
                context,
                daily ? 'drift.dailyWriteHint' : 'drift.writeHint',
              ),
              labelText: siteTr(context, 'drift.toSea'),
            ),
          ),
          if (pending) Text(siteTr(context, 'drift.submissionUnknown')),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 10,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: busy
                    ? null
                    : daily
                    ? () => _run(() => _write(false))
                    : () => _change(() {
                        final next = math.Random().nextInt(
                          driftPrompts.length - 1,
                        );
                        inspiration = inspiration < 0
                            ? math.Random().nextInt(driftPrompts.length)
                            : next >= inspiration
                            ? next + 1
                            : next;
                      }),
                child: Text(
                  siteTr(context, daily ? 'drift.cancel' : 'drift.inspire'),
                ),
              ),
              ValueListenableBuilder(
                valueListenable: draft,
                builder: (_, value, _) => FilledButton.icon(
                  onPressed:
                      busy ||
                          value.text.trim().isEmpty ||
                          daily && stale && !pending
                      ? null
                      : () => _run(_send),
                  icon: const SiteIcon('send', size: 16),
                  label: Text(
                    pending
                        ? siteTr(context, 'drift.confirmSubmission')
                        : siteTranslate(context, busy ? '正在发送' : '发送'),
                  ),
                ),
              ),
            ],
          ),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(
              siteTr(context, 'drift.rules'),
              style: TextStyle(color: p.muted, fontSize: 13),
            ),
            children: [Text(siteTr(context, 'drift.rule'))],
          ),
        ],
      ),
    );
  }
}
