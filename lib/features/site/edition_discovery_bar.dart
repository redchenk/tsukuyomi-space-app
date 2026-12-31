import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/site_localization.dart';
import '../../core/site_theme.dart';
import 'site_icon.dart';

/// The public collections share one row. Search expands in place and keeps its
/// editable state while tapping a filter, clearing a query, or leaving focus.
/// Owners have a permanent search field alongside their management actions.
class EditionDiscoveryBar extends StatefulWidget {
  const EditionDiscoveryBar({
    super.key,
    required this.id,
    required this.tabs,
    required this.sort,
    required this.search,
    required this.hint,
    required this.onChanged,
    required this.onSubmit,
    this.maxLength = 120,
    this.manage = false,
    this.showSubmit = false,
    this.hasQuery = false,
  });
  final String id, hint;
  final Widget tabs, sort;
  final TextEditingController search;
  final ValueChanged<String> onChanged;
  final VoidCallback onSubmit;
  final int maxLength;
  final bool manage, showSubmit, hasQuery;

  @override
  State<EditionDiscoveryBar> createState() => _EditionDiscoveryBarState();
}

class _EditionDiscoveryBarState extends State<EditionDiscoveryBar> {
  final _focus = FocusNode(debugLabel: 'Collection search');
  @override
  void initState() {
    super.initState();
    _focus.addListener(_changedFocus);
  }

  void _changedFocus() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _submit() {
    _focus.unfocus();
    widget.onSubmit();
  }

  void _clear() {
    widget.search.clear();
    widget.onChanged('');
    widget.onSubmit();
  }

  void _escape() {
    if (widget.search.text.isNotEmpty) {
      _clear();
    } else {
      _focus.unfocus();
    }
  }

  Widget _field(bool expanded) {
    final p = SitePalette.of(context);
    final hint = siteTranslate(context, widget.hint);
    final narrow = MediaQuery.sizeOf(context).width < 768;
    return ValueListenableBuilder(
      valueListenable: widget.search,
      builder: (context, value, _) {
        final filled = value.text.isNotEmpty || widget.hasQuery;
        return CallbackShortcuts(
          bindings: {const SingleActivator(LogicalKeyboardKey.escape): _escape},
          child: Tooltip(
            message: expanded
                ? ''
                : filled
                ? '$hint · ${value.text}'
                : hint,
            child: Semantics(
              label: expanded ? null : hint,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (!expanded)
                    ExcludeSemantics(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: filled ? p.hover : Colors.transparent,
                        ),
                        child: SizedBox.square(
                          dimension: 40,
                          child: Center(
                            child: SiteIcon(
                              'search',
                              size: 16,
                              color: filled ? p.accent : p.muted,
                            ),
                          ),
                        ),
                      ),
                    ),
                  Opacity(
                    opacity: expanded ? 1 : 0,
                    alwaysIncludeSemantics: true,
                    child: TextField(
                      key: Key('${widget.id}-search'),
                      controller: widget.search,
                      focusNode: _focus,
                      autocorrect: false,
                      enableSuggestions: false,
                      maxLength: widget.maxLength,
                      textInputAction: TextInputAction.search,
                      onChanged: widget.onChanged,
                      onSubmitted: (_) => _submit(),
                      onTapOutside: (_) => _focus.unfocus(),
                      style: TextStyle(fontSize: narrow ? 16 : 14),
                      decoration: expanded
                          ? InputDecoration(
                              isDense: true,
                              counterText: '',
                              hintText: hint,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              prefixIcon: const Padding(
                                padding: EdgeInsets.symmetric(horizontal: 9),
                                child: SiteIcon('search', size: 16),
                              ),
                              prefixIconConstraints: const BoxConstraints(
                                minWidth: 34,
                              ),
                              suffixIconConstraints: const BoxConstraints(
                                maxHeight: 42,
                              ),
                              suffixIcon: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (filled)
                                    IconButton(
                                      key: Key('${widget.id}-search-clear'),
                                      visualDensity: VisualDensity.compact,
                                      onPressed: _clear,
                                      icon: const SiteIcon('x', size: 16),
                                      tooltip: siteTranslate(context, '清空搜索'),
                                    ),
                                  if (widget.showSubmit)
                                    IconButton(
                                      key: Key('${widget.id}-search-submit'),
                                      visualDensity: VisualDensity.compact,
                                      onPressed: _submit,
                                      icon: const SiteIcon(
                                        'arrowRight',
                                        size: 16,
                                      ),
                                      tooltip: siteTranslate(context, '搜索'),
                                    ),
                                ],
                              ),
                            )
                          : const InputDecoration(
                              counterText: '',
                              constraints: BoxConstraints.tightFor(height: 44),
                              isDense: true,
                              contentPadding: EdgeInsets.zero,
                              border: InputBorder.none,
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (ctx, box) {
      final scale = MediaQuery.textScalerOf(ctx).scale(14);
      if (widget.manage) {
        final narrow = box.maxWidth < 510 || scale > 19;
        final tools = Row(
          children: [
            Expanded(child: _field(true)),
            const SizedBox(width: 6),
            widget.sort,
          ],
        );
        if (narrow) {
          final active = _focus.hasFocus;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              widget.tabs,
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  SizedBox(
                    width: active ? box.maxWidth : 44,
                    child: _field(active),
                  ),
                  if (!active) widget.sort,
                ],
              ),
            ],
          );
        }
        if (box.maxWidth < 810) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [widget.tabs, const SizedBox(height: 12), tools],
          );
        }
        return Row(
          children: [
            Expanded(child: widget.tabs),
            SizedBox(width: 446, child: tools),
          ],
        );
      }
      final open = _focus.hasFocus;
      final width = open ? math.min(282.0, box.maxWidth) : 44.0;
      final hideTabs = open && box.maxWidth - width < 140;
      return Row(
        children: [
          Expanded(
            child: Offstage(offstage: hideTabs, child: widget.tabs),
          ),
          SizedBox(width: width, child: _field(open)),
          if (!open) ...[
            if (box.maxWidth >= 720) const SizedBox(width: 8),
            widget.sort,
          ],
        ],
      );
    },
  );
}
