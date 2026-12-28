import 'package:flutter/material.dart';

/// Splyzo supplier design tokens. Fresh Green skin (Kabir decision
/// 2026-12-28) migrated from the TechGetSolution UI repos into the shared
/// packages/splyzo_ui package. Token names are kept so existing screens
/// keep their layout and logic; only the skin values change.
abstract final class BuildToPalette {
  static const navy = Color(0xFF147A38); // Fresh Green primaryDark
  static const navyDeep = Color(0xFF1B3320); // Fresh Green textDark
  static const blue = Color(0xFF147A38); // Fresh Green dark, readable text
  static const sky = Color(0xFFE3F5E5); // Fresh Green mintSoft
  static const orange = Color(0xFFFF7A00); // Fresh Green orange
  static const canvas = Color(0xFFF6FBF3); // Fresh Green background
  static const white = Color(0xFFFFFFFF);
  static const ink = Color(0xFF1B3320);
  static const muted = Color(0xFF5F7263);
  static const outline = Color(0xFFDCEEDC);
  static const success = Color(0xFF147A38);
  static const successTint = Color(0xFFE3F5E5);
  static const warning = Color(0xFF9A5800);
  static const warningTint = Color(0xFFFFF3D9);
  static const danger = Color(0xFFB52633);
  static const dangerTint = Color(0xFFFFEDF0);
}

abstract final class BuildToSpace {
  static const xxs = 4.0;
  static const xs = 8.0;
  static const sm = 12.0;
  static const md = 16.0;
  static const lg = 20.0;
  static const xl = 24.0;
  static const xxl = 32.0;
  static const cardRadius = 18.0;
  static const fieldRadius = 14.0;
  static const maxContentWidth = 720.0;
  static const minTapTarget = 48.0;
}

abstract final class BuildToTheme {
  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: BuildToPalette.blue,
      brightness: Brightness.light,
      primary: BuildToPalette.blue,
      onPrimary: BuildToPalette.white,
      secondary: BuildToPalette.orange,
      onSecondary: BuildToPalette.navyDeep,
      surface: BuildToPalette.white,
      onSurface: BuildToPalette.ink,
      error: BuildToPalette.danger,
    );
    final base = ThemeData(
        useMaterial3: true, colorScheme: scheme, fontFamily: 'Roboto');
    return base.copyWith(
      scaffoldBackgroundColor: BuildToPalette.canvas,
      visualDensity: VisualDensity.standard,
      appBarTheme: const AppBarTheme(
        backgroundColor: BuildToPalette.canvas,
        foregroundColor: BuildToPalette.navy,
        elevation: 0,
        centerTitle: false,
      ),
      textTheme: base.textTheme
          .copyWith(
            headlineMedium: const TextStyle(
                fontFamily: 'Roboto',
                fontSize: 28,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.7,
                color: BuildToPalette.navyDeep),
            headlineSmall: const TextStyle(
                fontFamily: 'Roboto',
                fontSize: 22,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
                color: BuildToPalette.navyDeep),
            titleLarge: const TextStyle(
                fontFamily: 'Roboto',
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: BuildToPalette.navyDeep),
            titleMedium: const TextStyle(
                fontFamily: 'Roboto',
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: BuildToPalette.navyDeep),
            bodyMedium: const TextStyle(
                fontFamily: 'Roboto',
                fontSize: 14,
                height: 1.4,
                color: BuildToPalette.ink),
            bodySmall: const TextStyle(
                fontFamily: 'Roboto',
                fontSize: 12,
                height: 1.4,
                color: BuildToPalette.muted),
          )
          .apply(fontFamily: 'Roboto'),
      cardTheme: CardThemeData(
        color: BuildToPalette.white,
        elevation: 0,
        margin: const EdgeInsets.symmetric(vertical: 4),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(BuildToSpace.cardRadius),
          side: const BorderSide(color: BuildToPalette.outline),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize:
              const Size(BuildToSpace.minTapTarget, BuildToSpace.minTapTarget),
          backgroundColor: BuildToPalette.orange,
          foregroundColor: BuildToPalette.white,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(BuildToSpace.fieldRadius)),
          textStyle: const TextStyle(
              fontFamily: 'Roboto', fontSize: 14, fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize:
              const Size(BuildToSpace.minTapTarget, BuildToSpace.minTapTarget),
          foregroundColor: BuildToPalette.blue,
          side: const BorderSide(color: BuildToPalette.outline),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(BuildToSpace.fieldRadius)),
          textStyle: const TextStyle(
              fontFamily: 'Roboto', fontSize: 14, fontWeight: FontWeight.w700),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: BuildToPalette.white,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(BuildToSpace.fieldRadius),
          borderSide: const BorderSide(color: BuildToPalette.outline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(BuildToSpace.fieldRadius),
          borderSide: const BorderSide(color: BuildToPalette.blue, width: 2),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: BuildToPalette.white,
        indicatorColor: BuildToPalette.sky,
        labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
              fontFamily: 'Roboto',
              color: states.contains(WidgetState.selected)
                  ? BuildToPalette.navy
                  : BuildToPalette.muted,
              fontSize: 12,
              fontWeight: states.contains(WidgetState.selected)
                  ? FontWeight.w800
                  : FontWeight.w600,
            )),
        iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
              color: states.contains(WidgetState.selected)
                  ? BuildToPalette.orange
                  : BuildToPalette.navy,
              size: 22,
            )),
      ),
      dividerTheme:
          const DividerThemeData(color: BuildToPalette.outline, space: 1),
    );
  }
}
