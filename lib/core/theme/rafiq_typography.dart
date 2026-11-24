import 'package:flutter/painting.dart';

import 'rafiq_colors.dart';

/// Three-font hierarchy (all bundled, no network): Quran = AmiriQuran, ceremonial headings = Amiri,
/// UI/body = Tajawal.
class RafiqText {
  RafiqText._();

  static const String quranFamily = 'AmiriQuran';
  static const String headingFamily = 'Amiri';
  static const String uiFamily = 'Tajawal';

  static const TextStyle quran = TextStyle(
    fontFamily: quranFamily,
    fontSize: 30,
    height: 1.95,
    color: RafiqColors.textPrimary,
  );

  static const TextStyle display = TextStyle(
    fontFamily: headingFamily,
    fontWeight: FontWeight.w700,
    fontSize: 30,
    height: 1.35,
    color: RafiqColors.goldHeadingSolid,
  );

  static const TextStyle surahTitle = TextStyle(
    fontFamily: headingFamily,
    fontWeight: FontWeight.w700,
    fontSize: 20,
    height: 1.35,
    color: RafiqColors.textPrimary,
  );

  static const TextStyle body = TextStyle(
    fontFamily: uiFamily,
    fontWeight: FontWeight.w500,
    fontSize: 15.5,
    height: 1.5,
    color: RafiqColors.textPrimary,
  );

  static const TextStyle secondary = TextStyle(
    fontFamily: uiFamily,
    fontWeight: FontWeight.w500,
    fontSize: 15,
    height: 1.5,
    color: RafiqColors.textSecondary,
  );

  static const TextStyle caption = TextStyle(
    fontFamily: uiFamily,
    fontWeight: FontWeight.w500,
    fontSize: 13,
    height: 1.5,
    color: RafiqColors.textMuted,
  );

  static const TextStyle button = TextStyle(
    fontFamily: uiFamily,
    fontWeight: FontWeight.w700,
    fontSize: 16,
    height: 1.5,
    color: RafiqColors.onGoldText,
  );

  static const TextStyle mono = TextStyle(
    fontFamily: 'monospace',
    fontSize: 12,
    height: 1.5,
    color: RafiqColors.textSecondary,
  );
}

/// Joins the last two words with a no-break space so a line never ends with an orphan word.
String noOrphan(String text) {
  final int i = text.lastIndexOf(' ');
  if (i < 0) {
    return text;
  }
  return '${text.substring(0, i)} ${text.substring(i + 1)}';
}
