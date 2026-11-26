import 'package:flutter/material.dart';

/// Colours of the printed-mushaf look of the recitation screen: parchment page, ink, emerald chrome, gold trim.
/// The word colours are chosen for contrast ON PARCHMENT (the dark-theme tokens are too pale there).
class MushafPalette {
  static const Color paperTop = Color(0xFFFAEFC9);
  static const Color paperBottom = Color(0xFFF1DDA3);
  static const Color ink = Color(0xFF1B1912);
  static const Color correct = Color(0xFF0B9B50);
  static const Color wrong = Color(0xFFD42727);
  /// Yellow shading behind a word whose tajweed rule failed (the letters were right).
  static const Color tajweedShade = Color(0xFFF7D84A);
  static const Color doubt = Color(0xFFD9730D);
  static const Color current = Color(0xFF0A5C73);
  static const Color greenDeep = Color(0xFF05342A);
  static const Color greenMid = Color(0xFF0B5A40);
  static const Color gold = Color(0xFFD9A93F);
  static const Color goldLight = Color(0xFFF3D98E);
  static const Color goldDark = Color(0xFF9A6C14);
  static const Color white = Color(0xFFFFFFFF);
  static const Color shade = Color(0xFF000000);
  static const Color okGlow = Color(0xFF3DDC84);
  static const Color mutedInk = Color(0xFF5B5440);

  /// Illumination: the three tones of gold leaf (highlight, body, shadow) and the red of the rubricated headings.
  static const Color goldFoilHi = Color(0xFFF8E7AE);
  static const Color goldFoilLo = Color(0xFF7D530B);
  static const Color rubric = Color(0xFF8C2B1F);

  /// A shade of the page for panels set into it.
  static const Color paperDeep = Color(0xFFE6CD86);
}
