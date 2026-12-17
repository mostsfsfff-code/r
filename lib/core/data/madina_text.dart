import 'dart:convert';

import 'package:flutter/painting.dart' show FontWeight;
import 'package:flutter/services.dart' show rootBundle;

/// The Quran text as the Madinah mushaf PRINTS it (King Fahd Complex, UthmanicHafs v3.0), for DISPLAY only - drawn with the bundled font
/// [fontFamily], which is made for exactly this encoding (sukun U+06E1, the open tanween, the waqf signs ...). The Tanzil text of `assets/quran_text.json`
/// stays the text the engine judges, searches and analyses: word i of an ayah here is word i there, so highlighting and judging line up (tools/build_madina_text.py).
class MadinaText {
  MadinaText._();

  /// The font that draws the display text. It is the Madinah font ONLY while the display text is loaded: that font draws the Tanzil text wrongly (dotted circles for the
  /// silent-letter sign, a bare sukun ...), so a failed load falls back to the font that does.
  static const String madinaFamily = 'UthmanicHafs';
  static String get fontFamily => isLoaded ? madinaFamily : 'AmiriQuran';

  /// The font's strokes are hairlines: a semi-bold request makes the engine thicken them (the font has one weight, so this is a rendering weight, the file is untouched).
  static FontWeight get weight => isLoaded ? FontWeight.w600 : FontWeight.w400;

  /// The Tanzil basmala, as `mushafBasmala` writes it: the ayah that the display text is looked up by.
  static const String _basmalaTanzil = 'بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ';

  static Map<String, List<String>> _byAyah = <String, List<String>>{};
  static Map<String, String> _words = <String, String>{};

  static bool get isLoaded => _byAyah.isNotEmpty;

  /// Display words of the ayah whose Tanzil text is [tanzilAyahText] (waqf signs attached), or null when it is not a whole ayah.
  static List<String>? ayahWords(String tanzilAyahText) {
    final List<String>? hit = _byAyah[tanzilAyahText];
    return hit == null ? null : List<String>.of(hit);
  }

  /// The display form of one Tanzil word (without waqf signs); the word itself when it is not known.
  static String word(String tanzilWord) => _words[tanzilWord] ?? tanzilWord;

  /// The display form of a text of Tanzil words, or null if ANY word is unknown (the caller then keeps the font that draws the Tanzil text).
  static String? text(String tanzilText) {
    final List<String> out = <String>[];
    for (final String w in tanzilText.split(RegExp(r'\s+'))) {
      if (w.isEmpty) {
        continue;
      }
      final String? d = _words[w];
      if (d == null) {
        return null;
      }
      out.add(d);
    }
    return out.join(' ');
  }

  static String get basmala {
    final List<String>? w = _byAyah[_basmalaTanzil];
    return w == null ? _basmalaTanzil : w.join(' ');
  }

  /// Loads everything it needs by itself (called by `main()` before the first screen: the seeds are loaded only when the database is created, which an installed app never does again).
  static Future<void> ensureLoaded() async {
    if (isLoaded) {
      return;
    }
    try {
      final Map<String, Object?> root = json.decode(await rootBundle.loadString('assets/quran_text.json')) as Map<String, Object?>;
      final List<String> ayahs = <String>[
        for (final Object? s in root['surahs']! as List<Object?>) for (final Object? a in (s! as Map<String, Object?>)['ayahs']! as List<Object?>) a! as String,
      ];
      await load(ayahs);
    } on Object {
      // without the display text the Tanzil text is shown in the font that draws it
    }
  }

  /// Loads `assets/madina_text.json`; [tanzilAyahsInOrder] are the 6236 ayahs of `quran_text.json` in order. A file that does not fit them is ignored (the Tanzil text is then displayed).
  static Future<void> load(List<String> tanzilAyahsInOrder) async {
    if (isLoaded) {
      return;
    }
    try {
      final String raw = await rootBundle.loadString('assets/madina_text.json');
      final Map<String, Object?> root = json.decode(raw) as Map<String, Object?>;
      final List<Object?> ayahs = root['ayahs']! as List<Object?>;
      if (ayahs.length != tanzilAyahsInOrder.length) {
        return;
      }
      final Map<String, List<String>> byAyah = <String, List<String>>{};
      for (int i = 0; i < ayahs.length; i++) {
        final List<String> words = <String>[for (final Object? w in ayahs[i]! as List<Object?>) w! as String];
        if (words.length != _appWordCount(tanzilAyahsInOrder[i])) {
          return; // the display words must be the app's words one for one
        }
        byAyah[tanzilAyahsInOrder[i]] = words;
      }
      _words = <String, String>{
        for (final MapEntry<String, Object?> e in (root['words']! as Map<String, Object?>).entries) e.key: e.value! as String,
      };
      _byAyah = byAyah;
    } on Object {
      // the display text is optional: without it the Tanzil text is shown
    }
  }

  /// Word count the way `splitAyahWords` counts (a token without a base letter joins the previous word).
  static int _appWordCount(String text) {
    int n = 0;
    for (final String token in text.split(RegExp(r'\s+'))) {
      if (token.isEmpty) {
        continue;
      }
      final bool hasBase = token.runes.any((int c) => (c >= 0x0621 && c <= 0x063A) || (c >= 0x0641 && c <= 0x064A) || c == 0x0671);
      if (hasBase || n == 0) {
        n++;
      }
    }
    return n;
  }
}
