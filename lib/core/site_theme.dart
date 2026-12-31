import 'package:flutter/material.dart';

import 'season_theme.dart';

/// Shared with styles/jingyue/porcelain.css and new-year.css. Seasons select
/// the artwork. Only the New Year edition replaces the porcelain colour tokens.
class SitePalette {
  const SitePalette(
    this.dark, {
    this.season = SiteSeason.spring,
    this.newYear = false,
  }) : _blended = null;
  const SitePalette._(this.dark, this.season, this.newYear, this._blended);
  final List<Color>? _blended;
  final SiteSeason season;
  final bool dark, newYear;
  static SitePalette of(BuildContext context) =>
      Theme.of(context).extension<SiteSeasonColors>()?.palette ??
      SitePalette(Theme.of(context).brightness == Brightness.dark);
  static const cardRadius = 16.0;
  static const fieldRadius = 14.0;
  static const dialogRadius = 22.0;
  Color _token(int slot, int day, int night, int sunrise, int midnight) =>
      _blended?[slot] ??
      Color(newYear ? (dark ? midnight : sunrise) : (dark ? night : day));
  Color get background =>
      _token(0, 0xfffafafb, 0xff11151f, 0xfffcf8f2, 0xff111421);
  Color get surface =>
      _token(1, 0xffffffff, 0xff191f2c, 0xfffffdf9, 0xff1b1e30);
  Color get low => _token(2, 0xffffffff, 0xff191f2c, 0xfffffdf9, 0xff1b1e30);
  Color get soft => _token(3, 0xfff0f2f5, 0xff222a3a, 0xfff2eae2, 0xff292c3e);
  Color get ink => _token(4, 0xff20232b, 0xfff1f3fa, 0xff2c2429, 0xfffff6e9);
  Color get muted => _token(5, 0xff636874, 0xffa8b2c4, 0xff72605d, 0xffbdb3b3);
  Color get line => _token(6, 0xffe1e3e6, 0xff343b4a, 0xffe3d9d1, 0xff433e47);
  Color get accent => _token(7, 0xff006e74, 0xff72ddd8, 0xffa03233, 0xffffad95);
  Color get selected =>
      _token(8, 0xffe4f6f5, 0xff163739, 0xfffbe4dc, 0xff462831);
  Color get cyan => _token(9, 0xff006e74, 0xff72ddd8, 0xff12675e, 0xff8dded0);
  Color get primary =>
      _token(10, 0xff22242b, 0xffedf1f9, 0xff992c32, 0xffffd39a);
  Color get primaryHover =>
      _token(11, 0xff303543, 0xffdce6f8, 0xff7e202a, 0xffffe2ba);
  Color get onPrimary =>
      _token(12, 0xffffffff, 0xff151b29, 0xfffffdf8, 0xff32212b);
  Color get coral => _token(13, 0xffb73d39, 0xffff9d97, 0xffa43034, 0xffffac97);
  Color get success => dark ? const Color(0xff8fcaaf) : const Color(0xff326b53);
  Color get warning => dark ? const Color(0xffefd196) : const Color(0xff8a6112);
  Color get danger => dark ? const Color(0xffed8ca0) : const Color(0xffad344b);
  Color get strongLine => Color.alphaBlend(
    newYear
        ? (dark
              ? const Color.fromRGBO(252, 217, 182, .31)
              : const Color.fromRGBO(98, 53, 38, .26))
        : (dark
              ? const Color.fromRGBO(198, 216, 246, .29)
              : const Color.fromRGBO(26, 38, 57, .21)),
    surface,
  );

  /// Season tokens for illustrated controls. Editorial actions use primary.
  (Color, Color) get illustrationColors => newYear
      ? (accent, dark ? const Color(0xffffc095) : const Color(0xff82232c))
      : (dark
            ? const [
                (Color(0xffe5a4bc), Color(0xffedbdd0)),
                (Color(0xff8bc0d5), Color(0xffafd7e6)),
                (Color(0xffd89c72), Color(0xffe5b493)),
                (Color(0xffa3bce3), Color(0xffc0d1ec)),
              ]
            : const [
                (Color(0xffac4d6d), Color(0xff913d5b)),
                (Color(0xff28647d), Color(0xff1b4b61)),
                (Color(0xff84461f), Color(0xff78421e)),
                (Color(0xff3e5780), Color(0xff344b70)),
              ])[season.index];
  Color get hover => Color.alphaBlend(accent.withValues(alpha: .08), surface);
  Color get pressed => Color.alphaBlend(accent.withValues(alpha: .12), surface);
  LinearGradient get rainbow => LinearGradient(
    colors: newYear
        ? (dark
              ? const [
                  Color(0xffed5c61),
                  Color(0xfffe8965),
                  Color(0xffffca75),
                  Color(0xffffe8a8),
                ]
              : const [
                  Color(0xffae2330),
                  Color(0xffe44938),
                  Color(0xffec9c45),
                  Color(0xffdbb356),
                  Color(0xffc27729),
                ])
        : const [
            Color(0xffe6645e),
            Color(0xffff8477),
            Color(0xffffce9c),
            Color(0xffffe789),
            Color(0xffa2e677),
            Color(0xff5fcaaf),
            Color(0xff38c0c2),
          ],
  );
}

class SiteSeasonColors extends ThemeExtension<SiteSeasonColors> {
  const SiteSeasonColors(this.palette);
  final SitePalette palette;
  @override
  SiteSeasonColors copyWith({SitePalette? palette}) =>
      SiteSeasonColors(palette ?? this.palette);
  @override
  SiteSeasonColors lerp(covariant SiteSeasonColors? other, double t) =>
      other == null
      ? this
      : SiteSeasonColors(
          SitePalette._(
            t < .5 ? palette.dark : other.palette.dark,
            other.palette.season,
            other.palette.newYear,
            [
              for (var i = 0; i < 14; i++)
                Color.lerp(_values(palette)[i], _values(other.palette)[i], t)!,
            ],
          ),
        );
  static List<Color> _values(SitePalette p) => [
    p.background,
    p.surface,
    p.low,
    p.soft,
    p.ink,
    p.muted,
    p.line,
    p.accent,
    p.selected,
    p.cyan,
    p.primary,
    p.primaryHover,
    p.onPrimary,
    p.coral,
  ];
}

ThemeData siteTheme(
  bool dark, {
  SiteSeason season = SiteSeason.spring,
  bool newYear = false,
}) {
  final p = SitePalette(dark, season: season, newYear: newYear);
  final scheme =
      ColorScheme.fromSeed(
        seedColor: p.primary,
        brightness: dark ? Brightness.dark : Brightness.light,
      ).copyWith(
        primary: p.accent,
        onPrimary: dark ? const Color(0xff30202a) : Colors.white,
        primaryContainer: p.selected,
        onPrimaryContainer: p.ink,
        secondary: p.cyan,
        secondaryContainer: p.soft,
        onSecondaryContainer: p.ink,
        surface: p.surface,
        surfaceContainerLowest: p.background,
        surfaceContainerLow: p.low,
        surfaceContainer: p.surface,
        surfaceContainerHigh: p.soft,
        surfaceContainerHighest: p.soft,
        onSurface: p.ink,
        onSurfaceVariant: p.muted,
        outline: p.line,
        outlineVariant: p.line,
        error: p.danger,
        errorContainer: Color.alphaBlend(
          p.danger.withValues(alpha: .12),
          p.surface,
        ),
        onErrorContainer: p.danger,
      );
  OutlineInputBorder field(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(SitePalette.fieldRadius),
        borderSide: BorderSide(color: color, width: width),
      );
  final overlay = WidgetStateProperty.resolveWith<Color?>((states) {
    if (states.contains(WidgetState.disabled)) return null;
    if (states.contains(WidgetState.pressed)) {
      return p.accent.withValues(alpha: .12);
    }
    if (states.contains(WidgetState.hovered) ||
        states.contains(WidgetState.focused)) {
      return p.accent.withValues(alpha: .08);
    }
    return null;
  });
  return ThemeData(
    useMaterial3: true,
    extensions: [SiteSeasonColors(p)],
    colorScheme: scheme,
    scaffoldBackgroundColor: p.background,
    dividerColor: p.line,
    dividerTheme: DividerThemeData(color: p.line, thickness: 1, space: 1),
    disabledColor: p.muted.withValues(alpha: .48),
    fontFamily: 'Outfit',
    fontFamilyFallback: const [
      'TsukiSC1',
      'TsukiSC2',
      'TsukiSC3',
      'MiSans',
      'HarmonyOS Sans SC',
      'PingFang SC',
      'Microsoft YaHei',
      'Noto Sans CJK SC',
    ],
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.low,
      hintStyle: TextStyle(color: p.muted),
      border: field(p.line),
      enabledBorder: field(p.line),
      disabledBorder: field(p.line.withValues(alpha: .48)),
      focusedBorder: field(p.accent, 2),
      errorBorder: field(p.danger),
      focusedErrorBorder: field(p.danger, 2),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style:
          FilledButton.styleFrom(
            foregroundColor: p.onPrimary,
            minimumSize: const Size(44, 44),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            elevation: 0,
            shape: const StadiumBorder(),
          ).copyWith(
            backgroundColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.disabled)) {
                return p.ink.withValues(alpha: .12);
              }
              return states.contains(WidgetState.hovered)
                  ? p.primaryHover
                  : p.primary;
            }),
            foregroundColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.disabled)
                  ? p.muted.withValues(alpha: .48)
                  : p.onPrimary,
            ),
          ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: p.ink,
        side: BorderSide(color: p.line),
        minimumSize: const Size(44, 44),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        shape: const StadiumBorder(),
      ).copyWith(overlayColor: overlay),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: p.accent,
        shape: const StadiumBorder(),
      ).copyWith(overlayColor: overlay),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: p.ink,
        minimumSize: const Size(44, 44),
      ).copyWith(overlayColor: overlay),
    ),
    cardTheme: CardThemeData(
      color: p.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(SitePalette.cardRadius),
        side: BorderSide(color: p.line),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(SitePalette.dialogRadius),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.surface,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(SitePalette.dialogRadius),
        ),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: p.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(SitePalette.fieldRadius),
      ),
    ),
    appBarTheme: AppBarThemeData(
      backgroundColor: p.surface,
      foregroundColor: p.ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
    ),
    chipTheme: ChipThemeData(
      backgroundColor: p.soft,
      selectedColor: p.selected,
      side: BorderSide(color: p.line),
      shape: const StadiumBorder(),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}
