import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/site_localization.dart';
import '../../core/room_files.dart';
import '../site/site_icon.dart';
import '../site/site_widgets.dart';
import 'room_style.dart';

/// Accept only public strings. This reader cannot reach the private message
/// store, private attachments, or account profile when exporting an excerpt.
class PublicRoomTranscript extends StatefulWidget {
  const PublicRoomTranscript({
    super.key,
    required this.user,
    required this.host,
    required this.title,
    required this.author,
    required this.onContinue,
    required this.onGo,
  });
  final String user, host, title, author;
  final VoidCallback onContinue;
  final ValueChanged<String> onGo;
  @override
  State<PublicRoomTranscript> createState() => _PublicRoomTranscriptState();
}

class _PublicRoomTranscriptState extends State<PublicRoomTranscript> {
  final query = TextEditingController();
  bool _anonymous = true;
  String _feedback = '';
  int _revision = 0;
  void _refresh() {
    if (!mounted) return;
    setState(() {
      _feedback = '';
      _revision++;
    });
  }

  @override
  void initState() {
    super.initState();
    query.addListener(_refresh);
  }

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  Future<void> _export(String excerpt, bool download) async {
    if (excerpt.isEmpty) return;
    final revision = ++_revision;
    String message;
    try {
      if (download) {
        final done = await exportRoomFile(
          context,
          utf8.encode(excerpt),
          '${siteTranslate(context, '月读对话')}.txt',
          'text/plain',
        );
        message = done ? '已导出' : '';
      } else {
        await Clipboard.setData(ClipboardData(text: excerpt));
        message = '已复制';
      }
    } catch (_) {
      message = download ? '无法导出，请重试。' : '无法自动复制，请手动选择正文或下载文本。';
    }
    if (mounted && revision == _revision) setState(() => _feedback = message);
  }

  @override
  Widget build(BuildContext context) {
    final p = RoomStyle(context), width = MediaQuery.sizeOf(context).width;
    final words = query.text.trim().toLowerCase().split(RegExp(r'\s+'));
    final rows = [
      (
        _anonymous || widget.author.trim().isEmpty
            ? siteTranslate(context, '访客')
            : widget.author,
        widget.user,
        'fushi',
      ),
      (siteTranslate(context, '八千代'), widget.host, 'still-yachiyo'),
    ].where((line) => words.every(line.$2.toLowerCase().contains)).toList();
    final excerpt = rows.map((line) => '${line.$1}\n${line.$2}').join('\n\n');
    final gap = SizedBox(height: width < 620 ? 16 : 22);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: [
            TextButton.icon(
              onPressed: () => widget.onGo('/room'),
              icon: const SiteIcon('arrowLeft', size: 16),
              label: const SiteText('返回房间'),
            ),
            TextButton.icon(
              onPressed: () => widget.onGo('/room/settings?section=diary'),
              icon: const SiteIcon('book', size: 16),
              label: const SiteText('日记与存档'),
            ),
          ],
        ),
        gap,
        SiteCard(
          padding: EdgeInsets.all((width * .03).clamp(18, 32)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.title.isEmpty
                    ? siteTranslate(context, '与八千代的公开对话')
                    : widget.title,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: (width * .026).clamp(24, 32),
                  height: 1.38,
                  color: p.ink,
                ),
              ),
              gap,
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      '${siteTranslate(context, '对话分享')} · ${rows.length} / 2 ${siteTranslate(context, '条消息')}',
                      style: TextStyle(color: p.muted, fontSize: 14),
                    ),
                  ),
                  InkWell(
                    onTap: () {
                      _anonymous = !_anonymous;
                      _refresh();
                    },
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Checkbox(
                          value: _anonymous,
                          onChanged: (v) {
                            _anonymous = v ?? true;
                            _refresh();
                          },
                        ),
                        const Flexible(child: SiteText('隐藏署名')),
                      ],
                    ),
                  ),
                ],
              ),
              gap,
              CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.escape): query.clear,
                },
                child: TextField(
                  key: const Key('transcript-filter'),
                  controller: query,
                  maxLength: 120,
                  enableSuggestions: false,
                  autocorrect: false,
                  decoration: InputDecoration(
                    counterText: '',
                    hintText: siteTranslate(context, '筛选消息'),
                    prefixIcon: const Icon(Icons.search, size: 18),
                    suffixIcon: query.text.isEmpty
                        ? null
                        : IconButton(
                            onPressed: query.clear,
                            tooltip: siteTranslate(context, '清空筛选'),
                            icon: const Icon(Icons.close, size: 16),
                          ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(30),
                    ),
                  ),
                ),
              ),
              gap,
              if (rows.isEmpty)
                SizedBox(
                  height: 160,
                  child: Center(
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const SiteText('没有匹配的消息'),
                        TextButton(
                          onPressed: query.clear,
                          child: const SiteText('清空筛选'),
                        ),
                      ],
                    ),
                  ),
                )
              else ...[
                for (final row in rows)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipOval(
                          child: Image.asset(
                            'assets/edition/portraits/${row.$3}.webp',
                            fit: BoxFit.cover,
                            width: 42,
                            height: 42,
                            excludeFromSemantics: true,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                row.$1,
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: p.ink,
                                  fontSize: 15,
                                ),
                              ),
                              const SizedBox(height: 8),
                              SelectableText(
                                row.$2,
                                style: TextStyle(
                                  fontSize: 16,
                                  height: 1.75,
                                  color: p.ink,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                gap,
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => _export(excerpt, false),
                      icon: const SiteIcon('copy', size: 16),
                      label: const SiteText('复制所选内容'),
                    ),
                    FilledButton.icon(
                      onPressed: () => _export(excerpt, true),
                      icon: const SiteIcon('download', size: 16),
                      label: const SiteText('下载文本'),
                    ),
                  ],
                ),
                if (_feedback.isNotEmpty)
                  Semantics(liveRegion: true, child: SiteText(_feedback)),
              ],
              gap,
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: p.low,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SiteIcon('shield', size: 16, color: p.muted),
                    const SizedBox(width: 10),
                    Expanded(
                      child: SiteText(
                        '隐藏署名只影响本页显示和导出的文字，不会修改原分享。复制或下载前请检查正文中的个人信息。',
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.65,
                          color: p.muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              gap,
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 10,
                runSpacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: () => widget.onGo('/hub'),
                    child: const SiteText('返回大厅'),
                  ),
                  FilledButton.icon(
                    onPressed: widget.onContinue,
                    iconAlignment: IconAlignment.end,
                    icon: const SiteIcon('arrowRight', size: 16),
                    label: const SiteText('在房间继续对话'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
