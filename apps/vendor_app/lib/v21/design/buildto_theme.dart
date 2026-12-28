import 'package:flutter/material.dart';
import 'package:splyzo_ui/splyzo_ui.dart';

/// Adapter only. One source of truth: packages/splyzo_ui Fresh Green tokens.
/// Old names kept so existing supplier screens keep layout/logic; values must
/// never be hard-coded here again (Neo blocker 2026-12-28).
abstract final class BuildToPalette {
  static const navy = SplyzoColors.primaryDark;
  static const navyDeep = SplyzoColors.textDark;
  static const blue = SplyzoColors.primaryText;
  static const sky = SplyzoColors.mintSoft;
  static const orange = SplyzoColors.orangeDark;
  static const canvas = SplyzoColors.background;
  static const white = Colors.white;
  static const ink = SplyzoColors.textDark;
  static const muted = SplyzoColors.textGrey;
  static const outline = SplyzoColors.border;
  static const success = SplyzoColors.primaryText;
  static const successTint = SplyzoColors.mintSoft;
  // Neo B5: pending (waiting, no problem) is blue, distinct from the amber
  // warning token; AA text on pendingTint. Package token still aliases
  // warning, so vendor screens must use these, not SplyzoColors.pending.
  static const pending = Color(0xFF2456A6);
  static const pendingTint = Color(0xFFE3ECFA);
  static const warning = SplyzoColors.warning;
  static const warningTint = SplyzoColors.warningTint;
  static const danger = SplyzoColors.danger;
  static const dangerTint = SplyzoColors.dangerTint;
}

abstract final class BuildToSpace {
  static const xxs = 4.0;
  static const xs = SplyzoSpace.xs;
  static const sm = SplyzoSpace.sm;
  static const md = SplyzoSpace.md;
  static const lg = SplyzoSpace.lg;
  static const xl = SplyzoSpace.xl;
  static const xxl = 32.0;
  static const cardRadius = SplyzoSpace.cardRadius;
  static const fieldRadius = SplyzoSpace.fieldRadius;
  static const maxContentWidth = SplyzoSpace.maxContentWidth;
  static const minTapTarget = SplyzoSpace.minTapTarget;
}

abstract final class BuildToTheme {
  static ThemeData light() => SplyzoTheme.light();
}
