import 'package:flutter/material.dart';

enum BudgetPalette { sage, midnight, sand }

extension BudgetPaletteLabel on BudgetPalette {
  String get label {
    switch (this) {
      case BudgetPalette.sage:
        return 'Sage & Champagne';
      case BudgetPalette.midnight:
        return 'Midnight Blue & Mint';
      case BudgetPalette.sand:
        return 'Warm Sand & Terracotta';
    }
  }

  String get description {
    switch (this) {
      case BudgetPalette.sage:
        return 'Calm, natural and quietly premium.';
      case BudgetPalette.midnight:
        return 'Modern, focused and refined.';
      case BudgetPalette.sand:
        return 'Warm, welcoming and organic.';
    }
  }
}

class BudgetTheme {
  const BudgetTheme._();

  static ThemeData light(BudgetPalette palette) =>
      _build(palette, Brightness.light);

  static ThemeData dark(BudgetPalette palette) =>
      _build(palette, Brightness.dark);

  static ThemeData _build(BudgetPalette palette, Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    late final Color seed;
    late final Color background;
    late final Color surface;
    late final Color accent;
    late final Color text;

    switch (palette) {
      case BudgetPalette.sage:
        seed = const Color(0xFF527D61);
        background = isDark ? const Color(0xFF101A16) : const Color(0xFFF2F0E7);
        surface = isDark ? const Color(0xFF1A2922) : const Color(0xFFFFFFFF);
        accent = const Color(0xFFC6A76B);
        text = isDark ? const Color(0xFFE8EEE8) : const Color(0xFF244A3B);
        break;
      case BudgetPalette.midnight:
        seed = const Color(0xFF62C5AE);
        background = isDark ? const Color(0xFF101C30) : const Color(0xFFEAF0F5);
        surface = isDark ? const Color(0xFF1B2B43) : const Color(0xFFFFFFFF);
        accent = const Color(0xFF62C5AE);
        text = isDark ? const Color(0xFFF2F8F5) : const Color(0xFF1B2B43);
        break;
      case BudgetPalette.sand:
        seed = const Color(0xFFB96F52);
        background = isDark ? const Color(0xFF241D19) : const Color(0xFFF5EDE1);
        surface = isDark ? const Color(0xFF352A23) : const Color(0xFFFFFBF5);
        accent = const Color(0xFFB96F52);
        text = isDark ? const Color(0xFFF4E8DA) : const Color(0xFF714B39);
        break;
    }

    final scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: brightness,
      surface: surface,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme.copyWith(
        primary: seed,
        secondary: accent,
        surface: surface,
      ),
      scaffoldBackgroundColor: background,
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: text,
        elevation: 0,
        centerTitle: false,
      ),
      cardColor: surface,
      dividerColor: text.withValues(alpha: 0.10),
      textTheme: ThemeData(brightness: brightness).textTheme.apply(
            bodyColor: text,
            displayColor: text,
          ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: text.withValues(alpha: 0.12)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: text.withValues(alpha: 0.12)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: seed, width: 1.6),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: seed,
          foregroundColor: isDark ? const Color(0xFF102018) : Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: surface,
        indicatorColor: seed.withValues(alpha: 0.15),
        labelTextStyle: WidgetStateProperty.all(
          const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: surface,
        indicatorColor: seed.withValues(alpha: 0.15),
        selectedIconTheme: IconThemeData(color: seed),
        unselectedIconTheme: IconThemeData(color: text.withValues(alpha: 0.55)),
      ),
    );
  }
}
