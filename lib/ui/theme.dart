import 'package:flutter/material.dart';

enum AppPalette {
  sage('Sage', 'Calm, natural and light.'),
  midnight('Midnight', 'Deep ink with restrained green.'),
  sand('Sand', 'Warm, muted earth tones.');

  const AppPalette(this.label, this.description);
  final String label;
  final String description;

  static AppPalette parse(String? name) => AppPalette.values.firstWhere(
        (p) => p.name == name,
        orElse: () => AppPalette.sage,
      );
}

ThemeMode parseThemeMode(String? name) => ThemeMode.values.firstWhere(
      (m) => m.name == name,
      orElse: () => ThemeMode.system,
    );

/// Colours with a meaning that Material's scheme does not cover.
class AppColors extends ThemeExtension<AppColors> {
  const AppColors(
      {required this.positive, required this.negative, required this.series});

  final Color positive;
  final Color negative;
  final List<Color> series;

  Color seriesAt(int i) => series[i % series.length];

  @override
  AppColors copyWith({Color? positive, Color? negative, List<Color>? series}) =>
      AppColors(
        positive: positive ?? this.positive,
        negative: negative ?? this.negative,
        series: series ?? this.series,
      );

  @override
  AppColors lerp(AppColors? other, double t) =>
      t < 0.5 || other == null ? this : other;
}

class _Tones {
  const _Tones(this.background, this.surface, this.ink, this.primary,
      this.onPrimary, this.accent);
  final Color background, surface, ink, primary, onPrimary, accent;
}

const _light = {
  AppPalette.sage: _Tones(Color(0xFFF4F1E8), Color(0xFFFFFEFA),
      Color(0xFF213329), Color(0xFF3F6B52), Colors.white, Color(0xFF8A6D3B)),
  AppPalette.midnight: _Tones(Color(0xFFEEF1F6), Color(0xFFFFFFFF),
      Color(0xFF172238), Color(0xFF2C4A6B), Colors.white, Color(0xFF2F7A68)),
  AppPalette.sand: _Tones(Color(0xFFF6EFE4), Color(0xFFFFFBF5),
      Color(0xFF453327), Color(0xFF8C5A40), Colors.white, Color(0xFF66704A)),
};

const _dark = {
  AppPalette.sage: _Tones(Color(0xFF111913), Color(0xFF1A251D),
      Color(0xFFE6EDE6), Color(0xFF9CC7A8), Color(0xFF0F2417), Color(0xFFD6BC85)),
  AppPalette.midnight: _Tones(Color(0xFF0C1220), Color(0xFF151D30),
      Color(0xFFE8ECF5), Color(0xFF7FCBB5), Color(0xFF062A20), Color(0xFF93AEDD)),
  AppPalette.sand: _Tones(Color(0xFF1C1612), Color(0xFF2A211B),
      Color(0xFFF2E7DA), Color(0xFFDDA588), Color(0xFF3A1D0E), Color(0xFFB7C091)),
};

ThemeData buildTheme(AppPalette palette, Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final t = (dark ? _dark : _light)[palette]!;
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
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: t.ink.withValues(alpha: 0.22)),
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: t.background,
    cardTheme: CardThemeData(
      color: t.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: t.ink.withValues(alpha: 0.08)),
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: t.background,
      foregroundColor: t.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: t.surface,
      indicatorColor: t.primary.withValues(alpha: 0.16),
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
        positive: dark ? const Color(0xFF8FD0A0) : const Color(0xFF2F7041),
        negative: dark ? const Color(0xFFFFAB9D) : const Color(0xFFA83A2C),
        series: [
          t.primary,
          t.accent,
          dark ? const Color(0xFF8DB9D6) : const Color(0xFF4A7A99),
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
