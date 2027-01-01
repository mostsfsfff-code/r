import 'package:flutter/material.dart';

import 'dark_mode.dart';

/// Colours of the printed-mushaf look of the recitation screen: parchment page, ink, emerald chrome, gold trim.
/// The tokens that belong to the PAPER (page, ink, word states, dark gold, rubric) are getters that follow [AppDarkMode]; the emerald,
/// the gold leaf and the white are the same by day and by night.
/// The word colours are chosen for contrast ON PARCHMENT (the dark-theme tokens are too pale there).
class MushafPalette {
  static Color get paperTop => AppDarkMode.pick(const Color(0xFFFAEFC9), const Color(0xFF000000));
  static Color get paperBottom => AppDarkMode.pick(const Color(0xFFF1DDA3), const Color(0xFF000000));
  /// The printed ayah mark of the page font: ink by day, gold on the night page.
  static Color get ayahMark => AppDarkMode.pick(const Color(0xFF1B1912), const Color(0xFFC6A552));
  /// Titles on the page: deep green by day, light gold on the night page.
  static Color get heading => AppDarkMode.pick(const Color(0xFF05342A), const Color(0xFFF3D98E));
  /// Headers, cards and the reader's bars: green by day, near black at night.
  static Color get windowTop => AppDarkMode.pick(const Color(0xFF05342A), const Color(0xFF0B0B0B));
  static Color get windowBottom => AppDarkMode.pick(const Color(0xFF0B5A40), const Color(0xFF1B1B1B));
  static Color get ink => AppDarkMode.pick(const Color(0xFF1B1912), const Color(0xFFEDEDED));
  static Color get correct => AppDarkMode.pick(const Color(0xFF0B9B50), const Color(0xFF3DDC84));
  static Color get wrong => AppDarkMode.pick(const Color(0xFFD42727), const Color(0xFFFF6F6F));
  /// Yellow shading behind a word whose tajweed rule failed (the letters were right).
  static Color get tajweedShade => AppDarkMode.pick(const Color(0xFFF7D84A), const Color(0xFF5A4A12));
  static Color get doubt => AppDarkMode.pick(const Color(0xFFD9730D), const Color(0xFFFFA94D));
  static Color get current => AppDarkMode.pick(const Color(0xFF0A5C73), const Color(0xFF5FD3EA));
  static const Color greenDeep = Color(0xFF05342A);
  static const Color greenMid = Color(0xFF0B5A40);
  static const Color gold = Color(0xFFD9A93F);
  static const Color goldLight = Color(0xFFF3D98E);
  static Color get goldDark => AppDarkMode.pick(const Color(0xFF9A6C14), const Color(0xFFD9A93F));
  static const Color white = Color(0xFFFFFFFF);
  static const Color shade = Color(0xFF000000);
  static const Color okGlow = Color(0xFF3DDC84);
  static Color get mutedInk => AppDarkMode.pick(const Color(0xFF5B5440), const Color(0xFFB9AF92));

  /// Illumination: the three tones of gold leaf (highlight, body, shadow) and the red of the rubricated headings.
  static const Color goldFoilHi = Color(0xFFF8E7AE);
  static const Color goldFoilLo = Color(0xFF7D530B);
  static Color get rubric => AppDarkMode.pick(const Color(0xFF8C2B1F), const Color(0xFFE0705F));

  /// A shade of the page for panels set into it.
  /// The "white card" laid over the paper (translucent): white by day, a warm dark tone by night.
  static Color get paperCard => AppDarkMode.pick(const Color(0xFFFFFFFF), const Color(0xFF3A331F));
  static Color get paperDeep => AppDarkMode.pick(const Color(0xFFE6CD86), const Color(0xFF2A2418));
}
