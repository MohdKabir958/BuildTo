import 'package:flutter/material.dart';

/// Splyzo Fresh Green design tokens (Kabir decision 2026-12-28).
/// Migrated from the TechGetSolution customer/supplier UI repos, deduplicated
/// into one shared theme. Presentation only: no data, auth, or API logic.
abstract final class SplyzoColors {
  static const primary = Color(0xFF1E9E4A);
  static const primaryLight = Color(0xFF4CC96F);
  static const primaryDark = Color(0xFF147A38);
  static const logoNavy = Color(0xFF062158);
  static const orange = Color(0xFFFF7A00); // decoration only, never text
  static const orangeDark = Color(0xFFA84A00); // text/button, AA on white
  static const primaryText = primaryDark; // AA text variant of primary
  static const accentSoft = Color(0xFFFFEEDD);
  static const background = Color(0xFFF6FBF3);
  static const mintSoft = Color(0xFFE3F5E5);
  static const textDark = Color(0xFF1B3320);
  static const textGrey = Color(0xFF5F7263);
  static const border = Color(0xFF5F8F6E); // >=3:1 UI boundary on white/bg/mint
  static const shadow = Color(0x141E9E4A);
  static const danger = Color(0xFFB52633);
  static const dangerTint = Color(0xFFFFEDF0);
  static const warning = Color(0xFF9A5800);
  static const warningTint = Color(0xFFFFF3D9);
  static const pending = Color(0xFF2456A6); // blue, distinct from amber warning
  static const pendingTint = Color(0xFFE3ECFA);
  static const onFresh = Color(0xFFFFFFFF); // text on freshGradient, AA
  static const accentOnFresh =
      accentSoft; // highlight text on freshGradient, AA (not primaryText: green-on-green)

  static const freshGradient = LinearGradient(
    colors: <Color>[
      primaryDark,
      Color(0xFF1B7A3D),
    ], // white text AA at both ends
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}

abstract final class SplyzoSpace {
  static const xs = 8.0;
  static const sm = 12.0;
  static const md = 16.0;
  static const lg = 20.0;
  static const xl = 24.0;
  static const cardRadius = 18.0;
  static const fieldRadius = 14.0;
  static const maxContentWidth = 720.0;
  static const minTapTarget = 48.0;
}

abstract final class SplyzoTheme {
  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: SplyzoColors.primary,
      brightness: Brightness.light,
      primary: SplyzoColors.primaryText,
      onPrimary: Colors.white,
      secondary: SplyzoColors.orangeDark,
      onSecondary: Colors.white,
      surface: Colors.white,
      onSurface: SplyzoColors.textDark,
      error: SplyzoColors.danger,
    );
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: 'Roboto',
    );
    return base.copyWith(
      scaffoldBackgroundColor: SplyzoColors.background,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.white,
        foregroundColor: SplyzoColors.primaryText,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: SplyzoColors.primaryText,
          fontSize: 19,
          fontWeight: FontWeight.w800,
        ),
      ),
      textTheme: base.textTheme
          .copyWith(
            headlineMedium: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.7,
              color: SplyzoColors.textDark,
            ),
            headlineSmall: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
              color: SplyzoColors.textDark,
            ),
            titleLarge: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: SplyzoColors.textDark,
            ),
            titleMedium: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: SplyzoColors.textDark,
            ),
            bodyMedium: const TextStyle(
              fontSize: 14,
              height: 1.4,
              color: SplyzoColors.textDark,
            ),
            bodySmall: const TextStyle(
              fontSize: 12,
              height: 1.4,
              color: SplyzoColors.textGrey,
            ),
          )
          .apply(fontFamily: 'Roboto'),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: SplyzoColors.mintSoft.withValues(alpha: 0.65),
        hintStyle: const TextStyle(color: SplyzoColors.textGrey, fontSize: 14),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(SplyzoSpace.fieldRadius),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(SplyzoSpace.fieldRadius),
          borderSide: const BorderSide(color: SplyzoColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(SplyzoSpace.fieldRadius),
          borderSide: const BorderSide(
            color: SplyzoColors.orangeDark,
            width: 1.6,
          ),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(SplyzoSpace.fieldRadius),
          borderSide: const BorderSide(color: SplyzoColors.danger),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: SplyzoColors.orangeDark,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(54),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: SplyzoColors.primaryText,
          minimumSize: const Size.fromHeight(54),
          side: const BorderSide(color: SplyzoColors.border),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 0,
        margin: const EdgeInsets.symmetric(vertical: 4),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SplyzoSpace.cardRadius),
          side: const BorderSide(color: SplyzoColors.border),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: Colors.white,
        selectedColor: SplyzoColors.primaryText,
        labelStyle: const TextStyle(
          color: SplyzoColors.primaryText,
          fontSize: 13,
        ),
        secondaryLabelStyle: const TextStyle(color: Colors.white, fontSize: 13),
        checkmarkColor: Colors.white,
        side: const BorderSide(color: SplyzoColors.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: SplyzoColors.mintSoft,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            color: states.contains(WidgetState.selected)
                ? SplyzoColors.primaryDark
                : SplyzoColors.textGrey,
            fontSize: 12,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w800
                : FontWeight.w600,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? SplyzoColors.orangeDark
                : SplyzoColors.primaryText,
            size: 22,
          ),
        ),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: SplyzoColors.orangeDark,
        foregroundColor: Colors.white,
      ),
      dividerTheme: const DividerThemeData(
        color: SplyzoColors.border,
        space: 1,
      ),
    );
  }
}
