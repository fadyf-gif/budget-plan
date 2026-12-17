import 'package:flutter/material.dart';

enum AppPalette {
  ivory('Ivory', 'Warm ivory, midnight navy and forest green.'),
  meridian('Meridian', 'Deep navy, warm cream and champagne.'),
  sage('Sage', 'Calm, natural and light.'),
  midnight('Midnight', 'Deep ink with restrained green.'),
  sand('Sand', 'Warm, muted earth tones.');

  const AppPalette(this.label, this.description);
  final String label;
  final String description;

  static AppPalette parse(String? name) => AppPalette.values.firstWhere(
        (p) => p.name == name,
        orElse: () => AppPalette.ivory,
      );
}

ThemeMode parseThemeMode(String? name) => ThemeMode.values.firstWhere(
      (m) => m.name == name,
      orElse: () => ThemeMode.system,
    );

/// Colours with a meaning that Material's scheme does not cover.
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.positive,
    required this.negative,
    required this.series,
    required this.hairline,
    required this.muted,
    required this.feature,
    required this.onFeature,
    required this.metallic,
    required this.tint,
    required this.radius,
  });

  final Color positive;
  final Color negative;
  final List<Color> series;

  /// The thin rule between things. Quieter than Material's outline.
  final Color hairline;

  /// Eyebrow labels and other text that should recede.
  final Color muted;

  /// The one deep surface used for a single card that has to carry weight,
  /// such as the recommendation of the moment. Used sparingly on purpose.
  final Color feature;
  final Color onFeature;

  /// A restrained champagne, for a hairline or a small mark. Never for text
  /// that has to be read at length.
  final Color metallic;

  /// A wash laid under the introduction, barely visible.
  final Color tint;

  /// Corner radius for cards and other surfaces, so one palette can be
  /// barely rounded and another softer.
  final double radius;

  Color seriesAt(int i) => series[i % series.length];

  @override
  AppColors copyWith({
    Color? positive,
    Color? negative,
    List<Color>? series,
    Color? hairline,
    Color? muted,
    Color? feature,
    Color? onFeature,
    Color? metallic,
    Color? tint,
    double? radius,
  }) =>
      AppColors(
        positive: positive ?? this.positive,
        negative: negative ?? this.negative,
        series: series ?? this.series,
        hairline: hairline ?? this.hairline,
        muted: muted ?? this.muted,
        feature: feature ?? this.feature,
        onFeature: onFeature ?? this.onFeature,
        metallic: metallic ?? this.metallic,
        tint: tint ?? this.tint,
        radius: radius ?? this.radius,
      );

  @override
  AppColors lerp(AppColors? other, double t) =>
      t < 0.5 || other == null ? this : other;
}

class _Tones {
  const _Tones(
    this.background,
    this.surface,
    this.ink,
    this.primary,
    this.onPrimary,
    this.accent, {
    this.heading,
    this.hairline,
    this.muted,
    this.feature,
    this.onFeature,
    this.tint,
    this.positive,
    this.radius = 14,
    this.serifHeadings = false,
    this.series,
  });

  final Color background, surface, ink, primary, onPrimary, accent;

  /// Headings, when they are not the same colour as body text.
  final Color? heading;

  /// Set where the palette names its own, rather than letting the app work
  /// one out from the ink colour.
  final Color? hairline, muted, feature, onFeature, tint, positive;

  /// Corner radius for cards and other surfaces.
  final double radius;

  /// True where headings are set in a serif, the way a printed financial
  /// report sets them.
  final bool serifHeadings;

  /// Chart colours, where the palette names its own rather than borrowing
  /// the accent, which it may already be using for something else.
  final List<Color>? series;
}

const _light = {
  // Warm ivory paper, midnight navy structure, forest green reserved for
  // things going well. Hairlines in soft stone, corners barely rounded, and
  // headings in a serif, as a printed financial report would set them.
  AppPalette.ivory: _Tones(
    Color(0xFFF6F3EC), // warm ivory canvas
    Color(0xFFFFFFFF), // cards
    Color(0xFF292D32), // charcoal text, never pure black
    Color(0xFF14263D), // midnight navy: structure and primary actions
    Color(0xFFF6F3EC),
    Color(0xFF426B59), // muted forest green
    heading: Color(0xFF14263D),
    hairline: Color(0xFFD9D8D1), // soft stone grey
    muted: Color(0xFF5A5D62),
    feature: Color(0xFF14263D),
    onFeature: Color(0xFFF6F3EC),
    tint: Color(0x4DD9CFA8), // warms a card towards #F0EDE4
    positive: Color(0xFF426B59),
    radius: 5,
    serifHeadings: true,
    // Navy, forest, bronze and slate: earthy and architectural, each plainly
    // different from the others by eye as well as by lightness.
    series: [
      Color(0xFF14263D),
      Color(0xFF426B59),
      Color(0xFF8C6D46),
      Color(0xFF6E8CA6),
      Color(0xFF7A5C72),
      Color(0xFF4F7E78),
      Color(0xFFA3824F),
      Color(0xFF6F7268),
    ],
  ),
  // Deep navy against warm cream, with forest green for anything that is
  // doing well and a champagne hairline for the few places that earn it.
  AppPalette.meridian: _Tones(Color(0xFFF6F3EE), Color(0xFFFFFFFF),
      Color(0xFF16222E), Color(0xFF2F6B55), Colors.white, Color(0xFFB08D57)),
  AppPalette.sage: _Tones(Color(0xFFF4F1E8), Color(0xFFFFFEFA),
      Color(0xFF213329), Color(0xFF3F6B52), Colors.white, Color(0xFF8A6D3B)),
  AppPalette.midnight: _Tones(Color(0xFFEEF1F6), Color(0xFFFFFFFF),
      Color(0xFF172238), Color(0xFF2C4A6B), Colors.white, Color(0xFF2F7A68)),
  AppPalette.sand: _Tones(Color(0xFFF6EFE4), Color(0xFFFFFBF5),
      Color(0xFF453327), Color(0xFF8C5A40), Colors.white, Color(0xFF66704A)),
};

const _dark = {
  // The same identity after dark: ivory text on navy paper, the green kept
  // for what is going well.
  AppPalette.ivory: _Tones(
    Color(0xFF101922),
    Color(0xFF17222E),
    Color(0xFFE9E5DB),
    Color(0xFF8FB7A2),
    Color(0xFF0C1A14),
    Color(0xFF6E9B85),
    heading: Color(0xFFF2EEE4),
    hairline: Color(0xFF2C3744),
    muted: Color(0xFF9AA2AB),
    feature: Color(0xFF0C1724),
    onFeature: Color(0xFFF6F3EC),
    tint: Color(0x2E426B59),
    positive: Color(0xFF7FC09C),
    radius: 5,
    serifHeadings: true,
    series: [
      Color(0xFF9FC2E0),
      Color(0xFF7FC09C),
      Color(0xFFD0A878),
      Color(0xFFC98FA8),
      Color(0xFFA9A6D8),
      Color(0xFF8FCFC4),
      Color(0xFFE0C07A),
      Color(0xFFB4B6AE),
    ],
  ),
  AppPalette.meridian: _Tones(Color(0xFF0D1821), Color(0xFF142230),
      Color(0xFFE8EDF2), Color(0xFF7FB39F), Color(0xFF07231A), Color(0xFFC9A574)),
  AppPalette.sage: _Tones(Color(0xFF111913), Color(0xFF1A251D),
      Color(0xFFE6EDE6), Color(0xFF9CC7A8), Color(0xFF0F2417), Color(0xFFD6BC85)),
  AppPalette.midnight: _Tones(Color(0xFF0C1220), Color(0xFF151D30),
      Color(0xFFE8ECF5), Color(0xFF7FCBB5), Color(0xFF062A20), Color(0xFF93AEDD)),
  AppPalette.sand: _Tones(Color(0xFF1C1612), Color(0xFF2A211B),
      Color(0xFFF2E7DA), Color(0xFFDDA588), Color(0xFF3A1D0E), Color(0xFFB7C091)),
};

/// The pill behind the selected destination in the navigation rail, with the
/// green accent bar down its leading edge that the identity calls for.
class _RailIndicator extends ShapeBorder {
  const _RailIndicator(this.accent, this.radius);

  final Color accent;
  final double radius;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRect(rect);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => Path()
    ..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    final leading = textDirection == TextDirection.rtl ? rect.right - 3 : rect.left;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
          Rect.fromLTWH(leading, rect.top + 5, 3, rect.height - 10),
          const Radius.circular(2)),
      Paint()..color = accent,
    );
  }

  @override
  ShapeBorder scale(double t) => this;

  @override
  bool operator ==(Object other) =>
      other is _RailIndicator &&
      other.accent == accent &&
      other.radius == radius;

  @override
  int get hashCode => Object.hash(accent, radius);
}

/// Figures line up in columns when the digits are all the same width. It is
/// the difference between a statement and a spreadsheet.
const tabularFigures = [FontFeature.tabularFigures()];

/// One scale for the whole app. Roboto is the only family available on both
/// Android and Windows without shipping a font, so the character comes from
/// weight, size and letter spacing rather than from a typeface.
/// The serif used for headings where a palette asks for one.
///
/// No font file is shipped, so this names faces the platforms already have:
/// Georgia on Windows, Noto Serif on Android, with further fallbacks. The
/// exact face therefore differs by platform; what carries across is that
/// headings are set in a serif and figures are not.
const _serif = 'Georgia';
const _serifFallback = [
  'Noto Serif',
  'Liberation Serif',
  'Times New Roman',
  'serif',
];

TextTheme _typography(Color ink, Color muted, Color heading, bool serif) {
  TextStyle s(double size, FontWeight weight,
          {double spacing = 0, Color? color, double? height}) =>
      TextStyle(
          fontSize: size,
          fontWeight: weight,
          letterSpacing: spacing,
          height: height,
          color: color ?? ink);
  // Headings carry the palette's heading colour, and its serif where it has
  // one. Figures and labels stay in the sans, so columns of money line up.
  TextStyle h(double size, FontWeight weight,
      {double spacing = 0, double? height}) {
    final base = s(size, serif ? FontWeight.w500 : weight,
        spacing: serif ? spacing / 2 : spacing, height: height, color: heading);
    return serif
        ? base.copyWith(
            fontFamily: _serif, fontFamilyFallback: _serifFallback)
        : base;
  }

  return TextTheme(
    // Reserved for the one figure that matters most on a screen.
    // The one figure that matters most stays in the sans: it is a number.
    displaySmall: s(40, FontWeight.w600, spacing: -1.1, height: 1.08),
    headlineMedium: h(28, FontWeight.w600, spacing: -0.6, height: 1.15),
    headlineSmall: h(23, FontWeight.w600, spacing: -0.4, height: 1.2),
    titleLarge: h(19, FontWeight.w600, spacing: -0.2),
    titleMedium: s(16, FontWeight.w600, spacing: -0.1),
    titleSmall: s(14, FontWeight.w600),
    bodyLarge: s(15.5, FontWeight.w400, height: 1.45),
    bodyMedium: s(14, FontWeight.w400, height: 1.45),
    bodySmall: s(12.5, FontWeight.w400, height: 1.4, color: muted),
    // Eyebrows: small, wide and quiet, the way a statement heads a column.
    labelLarge: s(13.5, FontWeight.w600, spacing: 0.1),
    labelMedium: s(11, FontWeight.w600, spacing: 1.1, color: muted),
    labelSmall: s(10.5, FontWeight.w600, spacing: 1.0, color: muted),
  );
}

ThemeData buildTheme(AppPalette palette, Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final t = (dark ? _dark : _light)[palette]!;
  final muted =
      t.muted ?? Color.alphaBlend(t.ink.withValues(alpha: 0.62), t.surface);
  final hairline =
      t.hairline ?? t.ink.withValues(alpha: dark ? 0.14 : 0.09);
  // The deep tone a palette uses for its navigation rail and for the one
  // feature card. Where a palette does not name its own, its ink colour is
  // already a deep version of its character, so that is used: a sage theme
  // gets a deep green rail, not somebody else's navy.
  final feature = t.feature ??
      (dark
          ? Color.alphaBlend(t.primary.withValues(alpha: 0.10), t.surface)
          : t.ink);
  final onFeature = t.onFeature ?? (dark ? t.ink : const Color(0xFFF2EFE9));
  final positive =
      t.positive ?? (dark ? const Color(0xFF8FD0A0) : const Color(0xFF2F6B55));
  final radius = t.radius;
  final scheme = ColorScheme.fromSeed(
    seedColor: t.primary,
    brightness: brightness,
  ).copyWith(
    primary: t.primary,
    onPrimary: t.onPrimary,
    secondary: t.accent,
    surface: t.surface,
    onSurface: t.ink,
    onSurfaceVariant: t.ink.withValues(alpha: 0.72),
    outlineVariant: t.ink.withValues(alpha: 0.12),
  );
  final border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(radius),
    borderSide: BorderSide(color: t.ink.withValues(alpha: 0.22)),
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: t.background,
    textTheme:
        _typography(t.ink, muted, t.heading ?? t.ink, t.serifHeadings),
    splashFactory: InkSparkle.splashFactory,
    cardTheme: CardThemeData(
      color: t.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      // 14 reads as considered; more starts to look like a toy.
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: hairline),
      ),
    ),
    dividerTheme: DividerThemeData(color: hairline, space: 1, thickness: 1),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
      TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
      TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
      TargetPlatform.macOS: FadeForwardsPageTransitionsBuilder(),
    }),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius)),
        textStyle: const TextStyle(
            fontSize: 14, fontWeight: FontWeight.w600, letterSpacing: 0.1),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        side: BorderSide(color: t.ink.withValues(alpha: 0.22)),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius)),
      ),
    ),
    chipTheme: ChipThemeData(
      side: BorderSide(color: hairline),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius)),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: muted,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius)),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      linearTrackColor: hairline,
      linearMinHeight: 6,
      // Progress is an achievement, so it is green rather than structural.
      color: positive,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: t.background,
      foregroundColor: t.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    navigationRailTheme: NavigationRailThemeData(
      // The rail carries the palette's deep tone, the way a private bank's
      // sidebar anchors the page it sits beside.
      backgroundColor: feature,
      indicatorColor: onFeature.withValues(alpha: 0.10),
      indicatorShape: _RailIndicator(
          Color.lerp(positive, onFeature, 0.28)!, radius + 3),
      selectedIconTheme: IconThemeData(color: onFeature),
      unselectedIconTheme:
          IconThemeData(color: onFeature.withValues(alpha: 0.62)),
      selectedLabelTextStyle: TextStyle(
          color: onFeature, fontWeight: FontWeight.w600, fontSize: 13.5),
      unselectedLabelTextStyle: TextStyle(
          color: onFeature.withValues(alpha: 0.62), fontSize: 13.5),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: t.surface,
      indicatorColor: t.primary.withValues(alpha: 0.16),
    ),
    dialogTheme: DialogThemeData(backgroundColor: t.surface),
    inputDecorationTheme: InputDecorationTheme(
      border: border,
      enabledBorder: border,
      helperMaxLines: 4,
      errorMaxLines: 3,
    ),
    extensions: [
      AppColors(
        positive: positive,
        negative: dark ? const Color(0xFFE8A197) : const Color(0xFFA4443A),
        hairline: hairline,
        muted: muted,
        feature: feature,
        onFeature: onFeature,
        metallic: t.accent,
        radius: radius,
        tint: t.tint ?? t.primary.withValues(alpha: dark ? 0.10 : 0.06),
        series: t.series ??
            [
              // Navy first, then forest, then quieter companions. No two sit
              // close enough in hue to be mistaken for one another.
              dark ? const Color(0xFF9FC2E0) : const Color(0xFF1E3A56),
              positive,
              t.accent,
              dark ? const Color(0xFFD59BB0) : const Color(0xFF955D73),
              dark ? const Color(0xFFB4A9DD) : const Color(0xFF6A5F96),
              dark ? const Color(0xFFE0C07A) : const Color(0xFFA4762A),
              dark ? const Color(0xFF9FCFC4) : const Color(0xFF3E7C70),
              dark ? const Color(0xFFBFBFB0) : const Color(0xFF77776A),
            ],
      ),
    ],
  );
}
