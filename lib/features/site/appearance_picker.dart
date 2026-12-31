import 'package:flutter/material.dart';

import '../../core/app_theme_controller.dart';
import '../../core/site_localization.dart';
import '../../core/site_theme.dart';
import 'site_icon.dart';

class AppearancePicker extends StatelessWidget {
  const AppearancePicker({super.key, this.compact = false});
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final controller = AppThemeScope.maybeOf(context);
    if (controller == null) return const SizedBox.shrink();
    final p = SitePalette.of(context);
    final label = siteTr(context, 'appearanceMode');
    return Semantics(
      label: label,
      container: true,
      child: SizedBox(
        width: compact ? 144 : null,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LayoutBuilder(
              builder: (ctx, box) {
                final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
                final vertical = !compact && box.maxWidth < 240 * scale;
                final radius = vertical ? 14.0 : 40.0;
                final options = <Widget>[];
                for (final (id, text, icon) in [
                  ('system', 'systemTheme', 'monitor'),
                  ('light', 'lightTheme', 'sun'),
                  ('dark', 'darkTheme', 'moon'),
                ]) {
                  final selected = controller.mode == id;
                  final wording = siteTr(ctx, text);
                  final hint = id == 'system'
                      ? wording
                      : siteTr(
                          ctx,
                          id == 'dark' ? 'switchDarkTheme' : 'switchLightTheme',
                        );
                  final color = selected ? p.accent : p.muted;
                  final option = Semantics(
                    button: true,
                    selected: selected,
                    label: hint,
                    child: Tooltip(
                      message: wording,
                      excludeFromSemantics: true,
                      child: ExcludeSemantics(
                        child: TextButton(
                          key: Key('appearance-$id'),
                          onPressed: () {
                            if (!selected || !controller.saved) {
                              controller.select(id);
                            }
                          },
                          style: TextButton.styleFrom(
                            backgroundColor: selected
                                ? p.surface
                                : Colors.transparent,
                            foregroundColor: color,
                            minimumSize: const Size(44, 44),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            padding: EdgeInsets.zero,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(radius),
                            ),
                          ),
                          child: compact
                              ? (id == 'system'
                                    ? Icon(
                                        Icons.desktop_windows_outlined,
                                        size: 17,
                                        color: color,
                                      )
                                    : SiteIcon(icon, size: 17, color: color))
                              : Text(
                                  wording,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: color,
                                  ),
                                ),
                        ),
                      ),
                    ),
                  );
                  options.add(vertical ? option : Expanded(child: option));
                }
                return Material(
                  color: p.soft,
                  borderRadius: BorderRadius.circular(radius),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: vertical
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: options,
                          )
                        : Row(children: options),
                  ),
                );
              },
            ),
            if (!controller.saved && !compact)
              Semantics(
                liveRegion: true,
                child: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: SiteText(
                    '仅本次有效',
                    style: TextStyle(color: p.warning, fontSize: 12),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
