import 'package:flutter/painting.dart';

import 'dark_mode.dart';

/// Colour tokens of the "Manuscript" design contract: a printed mushaf, not a screen. Warm parchment pages, ink-green
/// for what is bound and printed (covers, plates, headings), antique gold for the hairlines and leaf, and a rubric red
/// kept for the few things a scribe would have written in red. Never hard-code colours in screens: use these tokens
/// (or the [ColorScheme] built from them in `app_theme.dart`).
///
/// The surfaces, text, gold-on-paper and word-state tokens are getters that follow [AppDarkMode] (night mode); the emerald inks and the
/// colours that sit ON them (`inkGreen`, `onInk`, `onGoldText`, the gold buttons) are the same by day and by night.
///
/// Note: the token NAMES come from the first (dark emerald) design and are kept so that every screen keeps compiling;
/// the VALUES are the manuscript palette (e.g. `bgDeepEmerald` is now the page, `goldHeadingSolid` the heading ink).
class RafiqColors {
  RafiqColors._();

  // Surfaces (parchment)
  static Color get bgDeepEmerald => AppDarkMode.pick(const Color(0xFFF4E7BF), const Color(0xFF14110B));
  static const Color bgAppIconDark = Color(0xFF0C3B2D);
  static Color get surfaceCard => AppDarkMode.pick(const Color(0xFFFBF1D3), const Color(0xFF1E1A12));
  static Color get surfaceCardElevated => AppDarkMode.pick(const Color(0xFFFFF8E2), const Color(0xFF262016));
  static Color get surfaceHero => AppDarkMode.pick(const Color(0xFFEFDDAA), const Color(0xFF2A2417));
  static Color get surfaceStage => AppDarkMode.pick(const Color(0xFFF7EBC8), const Color(0xFF1B1710));
  static Color get techBox => AppDarkMode.pick(const Color(0xFFEADDB4), const Color(0xFF2A2518));
  static Color get progressTrack => AppDarkMode.pick(const Color(0xFFE0CC94), const Color(0xFF3A3322));
  static Color get patternStroke => AppDarkMode.pick(const Color(0xFFC9B173), const Color(0xFF5E5030));
  static const double patternOpacity = 0.3;

  // Gradient of the paper (top centre -> edges)
  static Color get bgGradientTop => AppDarkMode.pick(const Color(0xFFFAEFC9), const Color(0xFF1D1A12));
  static Color get bgGradientEdge => AppDarkMode.pick(const Color(0xFFEBD79A), const Color(0xFF0F0D08));

  // Golds (antique, readable on paper)
  static Color get goldPrimary => AppDarkMode.pick(const Color(0xFFA97B1A), const Color(0xFFE3B64D));
  static const Color goldLight = Color(0xFFE3B64D);
  static const Color goldDeep = Color(0xFF80580F);
  static const Color goldButtonTop = Color(0xFFEDC56E);
  static const Color goldButtonBottom = Color(0xFFD1A245);
  static Color get goldHeadingEnd => AppDarkMode.pick(const Color(0xFF14543F), const Color(0xFFE3B64D));
  static Color get goldHeadingSolid => AppDarkMode.pick(const Color(0xFF0F4A38), const Color(0xFFF0D58A));
  static const Color onGoldText = Color(0xFF1F1707);

  // Ink (the bound, printed parts)
  static const Color inkGreen = Color(0xFF0C3B2D);
  static Color get inkGreenSoft => AppDarkMode.pick(const Color(0xFF14543F), const Color(0xFFF3D98E));
  static const Color onInk = Color(0xFFF3DC9A);
  static Color get rubric => AppDarkMode.pick(const Color(0xFF8C2B1F), const Color(0xFFE0705F));

  /// Card and input hairline: antique gold at 30 %.
  static Color get goldHairline => AppDarkMode.pick(const Color(0x4DA97B1A), const Color(0x4DE3B64D));

  /// Hero card border: antique gold at 50 %.
  static Color get goldHairlineStrong => AppDarkMode.pick(const Color(0x80A97B1A), const Color(0x80E3B64D));

  /// Logo card border: antique gold at 40 %.
  static Color get goldLogoBorder => AppDarkMode.pick(const Color(0x66A97B1A), const Color(0x66E3B64D));

  /// Inner frame of the verse stage: antique gold at 25 %.
  static Color get goldFrame => AppDarkMode.pick(const Color(0x40A97B1A), const Color(0x40E3B64D));

  // Text
  static Color get textPrimary => AppDarkMode.pick(const Color(0xFF20190D), const Color(0xFFF1E8CF));
  static Color get textSecondary => AppDarkMode.pick(const Color(0xFF4C4531), const Color(0xFFCFC5A6));
  static Color get textMuted => AppDarkMode.pick(const Color(0xFF7B7059), const Color(0xFF9C927A));

  // Recitation word states (text, then background at the contract's opacity)
  static Color get wordCorrectText => AppDarkMode.pick(const Color(0xFF0A8043), const Color(0xFF3DDC84));
  static Color get wordCorrectBg => AppDarkMode.pick(const Color(0x1F0A8043), const Color(0x2E3DDC84)); // 12 %
  static Color get wordUncertainText => AppDarkMode.pick(const Color(0xFFB35F00), const Color(0xFFFFA94D));
  static Color get wordUncertainBg => AppDarkMode.pick(const Color(0x24B35F00), const Color(0x2EFFA94D)); // 14 %
  static Color get wordErrorText => AppDarkMode.pick(const Color(0xFFC21F1F), const Color(0xFFFF7B7B));
  static Color get wordErrorBg => AppDarkMode.pick(const Color(0x1FC21F1F), const Color(0x2EFF7B7B)); // 12 %
  static Color get wordUnreadText => AppDarkMode.pick(const Color(0x8C20190D), const Color(0x8CF1E8CF)); // 55 %
}
