import 'package:flutter/painting.dart';

/// Locked colour tokens of the "Royal Emerald & Illuminated Gold" design contract. Never hard-code colours
/// in screens: use these tokens (or the [ColorScheme] built from them in `app_theme.dart`).
class RafiqColors {
  RafiqColors._();

  // Surfaces
  static const Color bgDeepEmerald = Color(0xFF0D2618);
  static const Color bgAppIconDark = Color(0xFF081C12);
  static const Color surfaceCard = Color(0xFF133322);
  static const Color surfaceCardElevated = Color(0xFF19402B);
  static const Color surfaceHero = Color(0xFF153825);
  static const Color surfaceStage = Color(0xFF112D1E);
  static const Color techBox = Color(0xFF091B11);
  static const Color progressTrack = Color(0xFF1A3B28);
  static const Color patternStroke = Color(0xFF1A3E2A); // used at 35 % opacity, 1 px
  static const double patternOpacity = 0.35;

  // Gradient of the background (top centre -> edges)
  static const Color bgGradientTop = Color(0xFF102E1E);
  static const Color bgGradientEdge = Color(0xFF0A1E13);

  // Golds
  static const Color goldPrimary = Color(0xFFDFB45A);
  static const Color goldLight = Color(0xFFF0CB77);
  static const Color goldDeep = Color(0xFFB88933);
  static const Color goldButtonTop = Color(0xFFECC36B);
  static const Color goldButtonBottom = Color(0xFFD4A449);
  static const Color goldHeadingEnd = Color(0xFFD9AC52);
  static const Color goldHeadingSolid = Color(0xFFE5BA63);
  static const Color onGoldText = Color(0xFF0B1F14);

  /// Card and input hairline: gold at 22 %.
  static const Color goldHairline = Color(0x38DFB45A);

  /// Hero card border: gold at 35 %.
  static const Color goldHairlineStrong = Color(0x59DFB45A);

  /// Logo card border: gold at 30 %.
  static const Color goldLogoBorder = Color(0x4DDFB45A);

  /// Inner frame of the verse stage: gold at 18 %.
  static const Color goldFrame = Color(0x2EDFB45A);

  // Text
  static const Color textPrimary = Color(0xFFF5F1E6);
  static const Color textSecondary = Color(0xFFB8C7BD);
  static const Color textMuted = Color(0xFF7E9687);

  // Recitation word states (text, then background at the contract's opacity)
  static const Color wordCorrectText = Color(0xFF2FE08A);
  static const Color wordCorrectBg = Color(0x246EE7A8); // 14 %
  static const Color wordUncertainText = Color(0xFFF3C969);
  static const Color wordUncertainBg = Color(0x29F3C969); // 16 %
  static const Color wordErrorText = Color(0xFFFF4B4B);
  static const Color wordErrorBg = Color(0x2EF27D72); // 18 %
  static const Color wordUnreadText = Color(0x8CF5F1E6); // 55 %
}
