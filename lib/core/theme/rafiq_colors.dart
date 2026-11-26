import 'package:flutter/painting.dart';

/// Colour tokens of the "Manuscript" design contract: a printed mushaf, not a screen. Warm parchment pages, ink-green
/// for what is bound and printed (covers, plates, headings), antique gold for the hairlines and leaf, and a rubric red
/// kept for the few things a scribe would have written in red. Never hard-code colours in screens: use these tokens
/// (or the [ColorScheme] built from them in `app_theme.dart`).
///
/// Note: the token NAMES come from the first (dark emerald) design and are kept so that every screen keeps compiling;
/// the VALUES are the manuscript palette (e.g. `bgDeepEmerald` is now the page, `goldHeadingSolid` the heading ink).
class RafiqColors {
  RafiqColors._();

  // Surfaces (parchment)
  static const Color bgDeepEmerald = Color(0xFFF4E7BF);
  static const Color bgAppIconDark = Color(0xFF0C3B2D);
  static const Color surfaceCard = Color(0xFFFBF1D3);
  static const Color surfaceCardElevated = Color(0xFFFFF8E2);
  static const Color surfaceHero = Color(0xFFEFDDAA);
  static const Color surfaceStage = Color(0xFFF7EBC8);
  static const Color techBox = Color(0xFFEADDB4);
  static const Color progressTrack = Color(0xFFE0CC94);
  static const Color patternStroke = Color(0xFFC9B173);
  static const double patternOpacity = 0.3;

  // Gradient of the paper (top centre -> edges)
  static const Color bgGradientTop = Color(0xFFFAEFC9);
  static const Color bgGradientEdge = Color(0xFFEBD79A);

  // Golds (antique, readable on paper)
  static const Color goldPrimary = Color(0xFFA97B1A);
  static const Color goldLight = Color(0xFFE3B64D);
  static const Color goldDeep = Color(0xFF80580F);
  static const Color goldButtonTop = Color(0xFFEDC56E);
  static const Color goldButtonBottom = Color(0xFFD1A245);
  static const Color goldHeadingEnd = Color(0xFF14543F);
  static const Color goldHeadingSolid = Color(0xFF0F4A38);
  static const Color onGoldText = Color(0xFF1F1707);

  // Ink (the bound, printed parts)
  static const Color inkGreen = Color(0xFF0C3B2D);
  static const Color inkGreenSoft = Color(0xFF14543F);
  static const Color onInk = Color(0xFFF3DC9A);
  static const Color rubric = Color(0xFF8C2B1F);

  /// Card and input hairline: antique gold at 30 %.
  static const Color goldHairline = Color(0x4DA97B1A);

  /// Hero card border: antique gold at 50 %.
  static const Color goldHairlineStrong = Color(0x80A97B1A);

  /// Logo card border: antique gold at 40 %.
  static const Color goldLogoBorder = Color(0x66A97B1A);

  /// Inner frame of the verse stage: antique gold at 25 %.
  static const Color goldFrame = Color(0x40A97B1A);

  // Text
  static const Color textPrimary = Color(0xFF20190D);
  static const Color textSecondary = Color(0xFF4C4531);
  static const Color textMuted = Color(0xFF7B7059);

  // Recitation word states (text, then background at the contract's opacity)
  static const Color wordCorrectText = Color(0xFF0A8043);
  static const Color wordCorrectBg = Color(0x1F0A8043); // 12 %
  static const Color wordUncertainText = Color(0xFFB35F00);
  static const Color wordUncertainBg = Color(0x24B35F00); // 14 %
  static const Color wordErrorText = Color(0xFFC21F1F);
  static const Color wordErrorBg = Color(0x1FC21F1F); // 12 %
  static const Color wordUnreadText = Color(0x8C20190D); // 55 %
}
