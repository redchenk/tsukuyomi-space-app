import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/site_localization.dart';
import '../../core/site_theme.dart';

import '../../core/site_client.dart';
import '../../core/site_repository.dart';
import '../room/room_controller.dart';
import 'edition_widgets.dart';
import 'edition_content.dart';
import 'edition_session.dart';
import 'friend_link_copy.dart';
import 'friend_link_application.dart';
import 'login_dialog.dart';
import 'native_site_shell.dart';
import 'site_icon.dart';
import 'site_widgets.dart';

class FriendLinksPage extends StatefulWidget {
  const FriendLinksPage({
    super.key,
    required this.controller,
    this.path = '/friend-links',
    required this.onGo,
    this.onTheme,
  });
  final RoomController controller;
  final String path;
  final ValueChanged<String> onGo;
  final VoidCallback? onTheme;
  @override
  State<FriendLinksPage> createState() => _FriendLinksPageState();
}

class _FriendLinksPageState extends State<FriendLinksPage> {
  late final SiteRepository _repo;
  final _form = GlobalKey<FormState>();
  final _query = TextEditingController();
  String _historyError = '', _clipboard = '';
  DateTime? _carryUntil;
  String? _carrySite;
  SitePalette get p => SitePalette.of(context);
  String t(String key) {
    final terms = apply ? applicationCopy : directoryCopy;
    return (terms[SiteLocaleScope.maybeOf(context)?.language] ??
        terms['zh']!)[key]!;
  }

  bool get _canApply => _fields.entries.every(
    (e) => FriendLinkApplication.validate(e.key, e.value.text) == null,
  );

  Future<void> _signIn() async {
    _carrySite = c.settings.siteUrl;
    _carryUntil = DateTime.now().add(const Duration(minutes: 10));
    try {
      await showSiteLogin(context, c);
    } finally {
      _carryUntil = null;
    }
  }

  final _fields = {
    for (final key in FriendLinkApplication.limits.keys)
      key: TextEditingController(),
  };
  List<Map<String, dynamic>> _links = [], _mine = [];
  String _error = '', _notice = '', _success = '', _scope = '';
  bool _loading = true, _submitting = false, _discovering = false;
  int _generation = 0, _draftTicket = 0;
  Future<void> _draftWrites = Future<void>.value();
  RoomController get c => widget.controller;
  bool get apply => Uri.parse(widget.path).path.endsWith('/apply');
  bool get authed => c.account != null && !c.sessionExpired;
  String get draftKey => 'friend-link-application:${_repo.scope}';
  @override
  void initState() {
    super.initState();
    _repo = SiteRepository(
      api: c.site as SiteDataService,
      storage: c.storage,
      site: () => c.settings.siteUrl,
      accountId: () => c.sessionExpired ? null : c.account?.id,
    );
    _scope = _repo.scope;
    c.addListener(_accountChanged);
    if (apply && authed) _restore();
    _load();
  }

  @override
  void didUpdateWidget(covariant FriendLinksPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _success = _historyError = '';
      if (apply && authed) _restore();
      _load();
    }
  }

  void _accountChanged() {
    if (_scope != _repo.scope) {
      final carry =
          apply &&
          authed &&
          _carrySite == c.settings.siteUrl &&
          (_carryUntil?.isAfter(DateTime.now()) ?? false) &&
          _fields.values.any((f) => f.text.trim().isNotEmpty);
      _carryUntil = null;
      _draftTicket++;
      _scope = _repo.scope;
      _generation++;
      _mine = [];
      _success = '';
      _error = '';
      _submitting = false;
      _discovering = false;
      _historyError = _notice = _clipboard = '';
      if (carry) {
        _fields['note']!.clear();
      } else {
        for (final field in _fields.values) {
          field.clear();
        }
        if (apply && authed) _restore();
      }
      _load();
    }
    if (mounted) setState(() {});
  }

  Future<void> _restore() async {
    final owner = _repo.scope, ticket = ++_draftTicket;
    try {
      final raw = await c.storage.draft(draftKey);
      if (!mounted ||
          owner != _repo.scope ||
          ticket != _draftTicket ||
          raw.isEmpty) {
        return;
      }
      final fields = mapOf(jsonDecode(raw));
      for (final key in _fields.keys) {
        _fields[key]!.text = textOf(fields, key);
      }
      setState(() {});
    } catch (_) {
      /* Missing drafts do not affect the live application form. */
    }
  }

  void _saveDraft() {
    if (!authed) return;
    _draftTicket++;
    final key = draftKey;
    final value = jsonEncode({
      for (final entry in _fields.entries) entry.key: entry.value.text,
    });
    _draftWrites = _draftWrites
        .then((_) => c.storage.saveDraft(key, value))
        .catchError((_) {});
    unawaited(_draftWrites);
  }

  Future<void> _load() async {
    final ticket = ++_generation;
    setState(() {
      _loading = true;
      if (apply) {
        _historyError = '';
      } else {
        _error = '';
        _notice = '';
      }
    });
    try {
      if (apply) {
        final data = !authed
            ? const []
            : await EditionSession(c).get('/api/friend-links/mine');
        if (mounted && ticket == _generation) {
          setState(() => _mine = rowsOf(data));
        }
        return;
      }
      final result = await _repo.read('/api/friend-links');
      if (!mounted || ticket != _generation) return;
      setState(() {
        _links = rowsOf(result.data);
        _notice = result.notice;
      });
    } catch (e) {
      if (mounted && ticket == _generation) {
        setState(() {
          if (apply) {
            _historyError = '$e';
          } else {
            _error = '$e';
            _links = [];
          }
        });
      }
    } finally {
      if (mounted && ticket == _generation) setState(() => _loading = false);
    }
  }

  Future<void> _discover() async {
    if (_discovering || _submitting) return;
    if (!authed) {
      await _signIn();
      return;
    }
    final error = FriendLinkApplication.validate('url', _fields['url']!.text);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    final owner = _repo.scope,
        url = _fields['url']!.text.trim(),
        oldAvatar = _fields['avatar_url']!.text;
    setState(() {
      _discovering = true;
      _error = '';
    });
    try {
      final result = await _repo.write(
        'POST',
        '/api/friend-links/discover-avatar',
        {'url': url},
      );
      if (!mounted ||
          owner != _repo.scope ||
          url != _fields['url']!.text.trim() ||
          oldAvatar != _fields['avatar_url']!.text) {
        return;
      }
      final avatar = textOf(mapOf(result['data']), 'avatar_url');
      if (avatar.isEmpty) throw StateError('未能自动获取站点头像');
      setState(() => _fields['avatar_url']!.text = avatar);
      _saveDraft();
    } catch (e) {
      if (mounted &&
          owner == _repo.scope &&
          url == _fields['url']!.text.trim() &&
          oldAvatar == _fields['avatar_url']!.text) {
        setState(() => _error = '$e');
      }
    } finally {
      if (mounted && owner == _repo.scope) setState(() => _discovering = false);
    }
  }

  Future<void> _submit() async {
    if (_submitting || _discovering) return;
    if (!authed) {
      await _signIn();
      return;
    }
    if (!_canApply || !_form.currentState!.validate()) return;
    final owner = _repo.scope;
    setState(() {
      _submitting = true;
      _error = '';
      _success = '';
    });
    try {
      final result = await _repo.write(
        'POST',
        '/api/friend-links',
        FriendLinkApplication.body({
          for (final entry in _fields.entries) entry.key: entry.value.text,
        }),
      );
      if (!mounted || owner != _repo.scope) return;
      setState(() => _success = textOf(result, 'message', '申请已提交，审核结果可在本页查看'));
      await _load();
    } catch (e) {
      if (mounted && owner == _repo.scope) setState(() => _error = '$e');
    } finally {
      if (mounted && owner == _repo.scope) setState(() => _submitting = false);
    }
  }

  @override
  void dispose() {
    _generation++;
    _draftTicket++;
    c.removeListener(_accountChanged);
    _query.dispose();
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  TextStyle get titleStyle => TextStyle(
    fontSize: 21,
    height: 1.5,
    fontWeight: FontWeight.w700,
    color: p.ink,
  );
  TextStyle get meta => TextStyle(fontSize: 14, height: 1.55, color: p.muted);
  void _clear() {
    setState(_query.clear);
  }

  @override
  Widget build(BuildContext context) => NativeSiteShell(
    controller: c,
    title: t('title'),
    onGo: widget.onGo,
    onTheme: widget.onTheme,
    onRefresh: _load,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => widget.onGo(apply ? '/friend-links' : '/plaza'),
            style: TextButton.styleFrom(
              foregroundColor: p.muted,
              padding: EdgeInsets.zero,
            ),
            icon: const Icon(Icons.arrow_back, size: 16),
            label: Text(t('back')),
          ),
        ),
        const SizedBox(height: 8),
        EditionHeading(
          t('title'),
          apply ? 'Moon Apply' : 'Moon Friends',
          translate: false,
          stackBelow: t('title') == '友情链接' ? 307 : 545,
          actions: apply
              ? null
              : FilledButton.icon(
                  onPressed: () => widget.onGo('/friend-links/apply'),
                  icon: const Icon(Icons.link, size: 18),
                  label: Text(t('apply')),
                ),
        ),
        if (apply) _application() else _directory(),
      ],
    ),
  );

  Widget _directory() {
    final words = _query.text.toLowerCase().trim().split(RegExp(r'\s+'));
    final matches = _links.where((link) {
      final text = [
        'name',
        'url',
        'description',
      ].map((key) => textOf(link, key)).join(' ').toLowerCase();
      return words.every(text.contains);
    }).toList();
    final search = CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): _clear},
      child: TextField(
        key: const Key('friend-search'),
        controller: _query,
        onChanged: (_) => setState(() {}),
        inputFormatters: [LengthLimitingTextInputFormatter(120)],
        decoration: InputDecoration(
          hintText: siteTranslate(context, '查找站点'),
          prefixIcon: const Icon(Icons.search, size: 18),
          filled: true,
          fillColor: p.surface,
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(24),
            borderSide: BorderSide(color: p.line),
          ),
          suffixIcon: _query.text.isEmpty
              ? null
              : IconButton(
                  tooltip: siteTranslate(context, '清除搜索'),
                  onPressed: _clear,
                  icon: const Icon(Icons.close, size: 18),
                ),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, box) => Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 14,
            children: [
              Wrap(
                spacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(t('directory'), style: titleStyle),
                  Semantics(
                    liveRegion: true,
                    child: Text('${matches.length} ${t('count')}', style: meta),
                  ),
                ],
              ),
              SizedBox(
                width: box.maxWidth < 600 ? box.maxWidth : 305,
                child: search,
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        if (_notice.isNotEmpty)
          nativeSiteFeedback(context, _notice, retry: _load),
        if (_loading)
          const Center(child: CircularProgressIndicator())
        else if (_error.isNotEmpty)
          nativeSiteFeedback(context, _error, error: true, retry: _load)
        else if (matches.isEmpty)
          CustomPaint(
            foregroundPainter: EditionDashedOutline(p.line),
            child: Container(
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(13),
              ),
              padding: const EdgeInsets.symmetric(vertical: 64, horizontal: 18),
              child: Column(
                children: [
                  SiteIcon(
                    _links.isEmpty ? 'link' : 'search',
                    size: 28,
                    color: p.muted,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _links.isEmpty
                        ? t('empty')
                        : siteTranslate(context, '找不到这个站点'),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 14),
                  if (_links.isEmpty)
                    FilledButton(
                      onPressed: () => widget.onGo('/friend-links/apply'),
                      child: Text(t('emptyAction')),
                    )
                  else
                    OutlinedButton(
                      onPressed: _clear,
                      child: const SiteText('清除搜索'),
                    ),
                ],
              ),
            ),
          )
        else ...[
          LayoutBuilder(
            builder: (context, bounds) => EditionGrid(
              columns: bounds.maxWidth <= 586
                  ? 1
                  : bounds.maxWidth <= 934
                  ? 2
                  : 3,
              children: [for (final row in matches) _card(row)],
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SiteText('收录自月读空间公开友链', style: meta),
              TextButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh, size: 16),
                label: const SiteText('刷新目录'),
              ),
            ],
          ),
        ],
      ],
    );
  }

  final _expanded = <String>{};
  Widget _card(Map<String, dynamic> row, {bool draft = false}) {
    final name = textOf(row, 'name').trim(),
        url = textOf(row, 'url'),
        intro = textOf(row, 'description');
    final hostname =
        Uri.tryParse(url)?.host.replaceFirst(RegExp('^www\\.'), '') ?? '';
    final avatar = draft ? '' : textOf(row, 'avatar_url');
    final shot = draft ? '' : textOf(row, 'screenshot_url');
    final asset = draft
        ? 'walk/canal'
        : const {
            'tblog.mmzhiku.xyz': 'commons/train',
            '2x.nz': 'commons/light',
            'redchenk.com': 'walk/town',
          }[hostname];
    final status = textOf(row, 'monitor_status');
    final age = textOf(row, 'last_checked_at');
    final open = _expanded.contains(url);
    final canVisit =
        !draft && FriendLinkApplication.validate('url', url) == null;
    final color = switch (status) {
      'online' => p.success,
      'slow' || 'restricted' => p.warning,
      'offline' => p.coral,
      _ => p.muted,
    };
    Widget poster(String key) => Image.asset(
      'assets/edition/$key.webp',
      fit: BoxFit.cover,
      excludeFromSemantics: true,
    );
    return Material(
      key: ValueKey(draft ? 'friend-preview' : 'friend-card-$url'),
      color: p.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: p.line),
      ),
      child: InkWell(
        onTap: canVisit ? () => widget.onGo(url) : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Stack(
              alignment: Alignment.bottomLeft,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 30),
                  child: AspectRatio(
                    aspectRatio: 2.6,
                    child: asset != null || shot.isEmpty
                        ? poster(asset ?? 'commons/train')
                        : nativeSiteImage(
                            c.settings.siteUrl,
                            shot,
                            fallback: poster('commons/train'),
                          ),
                  ),
                ),
                Positioned(
                  left: 21,
                  bottom: 0,
                  child: Container(
                    width: 60,
                    height: 60,
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: p.surface,
                    ),
                    child: avatar.isEmpty
                        ? CircleAvatar(
                            backgroundColor: p.selected,
                            child: Text(
                              name.isEmpty
                                  ? '?'
                                  : name.characters.first.toUpperCase(),
                              style: TextStyle(
                                fontSize: 25,
                                color: p.accent,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          )
                        : SiteAvatar(
                            value: avatar,
                            name: name,
                            site: c.settings.siteUrl,
                            size: 52,
                          ),
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 14, 24, 23),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(name, style: titleStyle)),
                      const SizedBox(width: 12),
                      Icon(
                        draft ? Icons.link : Icons.north_east,
                        size: 18,
                        color: p.muted,
                      ),
                    ],
                  ),
                  if (draft)
                    Text(
                      hostname.isEmpty ? 'example.com' : hostname,
                      style: meta,
                    )
                  else ...[
                    Semantics(
                      button: true,
                      expanded: open,
                      child: InkWell(
                        onTap: () => setState(() {
                          if (!_expanded.remove(url)) _expanded.add(url);
                        }),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.circle, size: 7, color: color),
                              const SizedBox(width: 7),
                              Flexible(child: Text(hostname, style: meta)),
                              const SizedBox(width: 5),
                              Icon(
                                open
                                    ? Icons.keyboard_arrow_up
                                    : Icons.keyboard_arrow_down,
                                size: 16,
                                color: p.muted,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (open)
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.symmetric(vertical: 6),
                        padding: const EdgeInsets.all(13),
                        decoration: BoxDecoration(
                          color: p.soft,
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _monitor(row),
                              style: meta.copyWith(
                                color: color,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            if (age.isNotEmpty) ...[
                              Text(
                                t(
                                  row['has_backlink'] == true ||
                                          row['has_backlink'] == 1
                                      ? 'backlink'
                                      : 'noBacklink',
                                ),
                                style: meta,
                              ),
                              Text(
                                '${t('checked')} ${dateText(age)}',
                                style: meta,
                              ),
                            ],
                            if (asset != null && shot.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 10),
                                child: nativeSiteImage(
                                  c.settings.siteUrl,
                                  shot,
                                  width: double.infinity,
                                  fit: BoxFit.fitWidth,
                                  fallback: const SizedBox.shrink(),
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                  if (intro.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 9),
                      child: Text(intro, style: meta),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _monitor(Map row) {
    final state = textOf(row, 'monitor_status'),
        ms = num.tryParse('${row['response_time_ms']}') ?? 0;
    final name = t(
      const {'online', 'slow', 'offline', 'restricted'}.contains(state)
          ? state
          : 'unchecked',
    );
    return ms > 0 && state != 'offline' ? '$name · ${ms.round()}ms' : name;
  }

  Widget _application() {
    return Padding(
      padding: EdgeInsets.zero,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1030),
          child: LayoutBuilder(
            builder: (context, b) {
              final form = SiteCard(
                padding: EdgeInsets.all((b.maxWidth * .027).clamp(20, 36)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(t('formTitle'), style: titleStyle),
                    const SizedBox(height: 20),
                    if (_success.isNotEmpty)
                      Semantics(
                        liveRegion: true,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 42),
                          child: Column(
                            children: [
                              Icon(
                                Icons.how_to_reg_outlined,
                                color: p.accent,
                                size: 36,
                              ),
                              const SizedBox(height: 12),
                              Text(t('successTitle'), style: titleStyle),
                              const SizedBox(height: 12),
                              Text(_success, textAlign: TextAlign.center),
                              const SizedBox(height: 12),
                              FilledButton(
                                onPressed: () => widget.onGo('/friend-links'),
                                child: Text(t('back')),
                              ),
                            ],
                          ),
                        ),
                      )
                    else
                      _applicationFields(),
                  ],
                ),
              );
              if (b.maxWidth < 710) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [form, const SizedBox(height: 24), _side()],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 3, child: form),
                  SizedBox(width: b.maxWidth * .047),
                  Expanded(flex: 2, child: _side()),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _input(String key) {
    final name = switch (key) {
      'avatar_url' => 'avatar',
      'backlink_url' => 'backlink',
      _ => key,
    };
    final address = key == 'url' || key.endsWith('_url');
    final long = key == 'description' || key == 'note';
    final data = _fields[key]!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          t(name),
          style: TextStyle(
            fontSize: 14,
            color: p.ink,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        TextFormField(
          key: Key('friend-$key'),
          controller: data,
          maxLength: FriendLinkApplication.limits[key],
          enabled: !_submitting,
          autocorrect: !address,
          enableSuggestions: !address,
          textInputAction: long
              ? TextInputAction.newline
              : TextInputAction.next,
          keyboardType: address
              ? TextInputType.url
              : long
              ? TextInputType.multiline
              : TextInputType.text,
          minLines: long ? 3 : 1,
          maxLines: long ? 5 : 1,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          decoration: InputDecoration(
            hintText: t('${name}Placeholder'),
            errorMaxLines: 3,
            counterText: long ? null : '',
            filled: true,
            fillColor: p.background,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 12,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: p.line),
            ),
          ),
          validator: (value) {
            final error = FriendLinkApplication.validate(key, value ?? '');
            if (error == null) return null;
            return siteTranslate(
              context,
              address && name != 'avatar' ? '请填写完整的 http 或 https 网址。' : error,
            );
          },
          onChanged: (_) {
            _saveDraft();
            setState(() {
              _error = '';
            });
          },
        ),
        if (name == 'backlink' && data.text.isNotEmpty)
          Text(t('backlinkHint'), style: meta),
      ],
    );
  }

  Widget _applicationFields() {
    final avatar = _input('avatar_url');
    final discover = OutlinedButton.icon(
      onPressed:
          _discovering ||
              _submitting ||
              FriendLinkApplication.validate('url', _fields['url']!.text) !=
                  null
          ? null
          : _discover,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 15),
      ),
      icon: const SiteIcon('refresh', size: 16),
      label: Text(t(_discovering ? 'detectingAvatar' : 'autoAvatar')),
    );
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _input('name'),
          const SizedBox(height: 16),
          _input('url'),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (ctx, b) {
              if (!authed) return avatar;
              if (b.maxWidth < 260 ||
                  MediaQuery.textScalerOf(ctx).scale(14) > 18 ||
                  b.maxWidth < 330 && t('autoAvatar').length > 7) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [avatar, const SizedBox(height: 8), discover],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(child: avatar),
                  const SizedBox(width: 10),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: b.maxWidth * .45),
                    child: discover,
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          _input('backlink_url'),
          const SizedBox(height: 16),
          _input('description'),
          if (authed)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              shape: const Border(),
              collapsedShape: const Border(),
              title: Text(t('advanced'), style: meta),
              children: [_input('note')],
            ),
          if (_error.isNotEmpty)
            Semantics(
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text(_error, style: TextStyle(color: p.coral)),
              ),
            ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.shield_outlined, size: 17, color: p.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(t(authed ? 'subtitle' : 'loginDesc'), style: meta),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              key: const Key('friend-submit'),
              onPressed: !authed
                  ? _signIn
                  : _submitting || _discovering || !_canApply
                  ? null
                  : _submit,
              icon: Icon(
                authed ? Icons.send_outlined : Icons.arrow_forward,
                size: 18,
              ),
              label: Text(
                t(
                  authed
                      ? _submitting
                            ? 'submitting'
                            : 'submit'
                      : 'loginTitle',
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _copy() async {
    final url = Uri.tryParse(c.settings.siteUrl)?.host == 'tsukuyomi-space.com'
        ? 'https://tsukuyomi-space.com/'
        : 'https://yachiyo.hk/';
    var message = url;
    try {
      await Clipboard.setData(ClipboardData(text: url));
      if (mounted) message = siteTranslate(context, '已复制');
    } catch (_) {}
    if (mounted) setState(() => _clipboard = message);
  }

  Widget _side() {
    final name = _fields['name']!.text.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SiteText('展示效果', style: titleStyle),
        const SizedBox(height: 16),
        _card({
          'name': name.isEmpty ? t('namePlaceholder') : name,
          'url': _fields['url']!.text.trim(),
          'description': _fields['description']!.text.trim(),
        }, draft: true),
        const SizedBox(height: 16),
        SiteText('在你的友链页加上月读空间，方便读者来访。', style: meta),
        const SizedBox(height: 10),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 10,
          children: [
            OutlinedButton.icon(
              onPressed: _copy,
              icon: const Icon(Icons.copy, size: 16),
              label: const SiteText('复制月读空间网址'),
            ),
            if (_clipboard.isNotEmpty)
              Semantics(
                liveRegion: true,
                child: SelectableText(_clipboard, style: meta),
              ),
          ],
        ),
        const SizedBox(height: 24),
        _subhead('requirements', Icons.shield_outlined),
        for (final row in const [
          ('reachable', Icons.how_to_reg_outlined),
          ('safe', Icons.shield_outlined),
          ('reciprocal', Icons.open_in_new),
        ])
          Padding(
            padding: const EdgeInsets.only(top: 11),
            child: Row(
              children: [
                Icon(row.$2, size: 17, color: p.accent),
                const SizedBox(width: 10),
                Expanded(child: Text(t(row.$1), style: meta)),
              ],
            ),
          ),
        if (authed) ...[
          const SizedBox(height: 30),
          _subhead('history', Icons.list_alt),
          const SizedBox(height: 14),
          if (_loading)
            const LinearProgressIndicator()
          else if (_historyError.isNotEmpty)
            nativeSiteFeedback(
              context,
              _historyError,
              error: true,
              retry: _load,
            )
          else if (_mine.isEmpty)
            Text(t('empty'), style: meta)
          else
            for (final item in _mine.take(3)) _historyItem(item),
        ],
      ],
    );
  }

  Widget _subhead(String title, IconData icon) => Row(
    children: [
      Icon(icon, size: 20, color: p.accent),
      const SizedBox(width: 12),
      Expanded(child: Text(t(title), style: titleStyle)),
    ],
  );
  Widget _historyItem(Map<String, dynamic> item) {
    final status = textOf(item, 'status');
    final state = const {'active', 'rejected'}.contains(status)
        ? status
        : 'pending';
    final checked = item['updated_at'] ?? item['created_at'];
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  textOf(item, 'name'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                if (checked != null) Text(dateText(checked), style: meta),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            t(state),
            style: TextStyle(
              color: state == 'active'
                  ? p.success
                  : state == 'rejected'
                  ? p.coral
                  : p.muted,
            ),
          ),
        ],
      ),
    );
  }
}
