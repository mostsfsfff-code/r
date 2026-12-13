import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import 'madina_text.dart';

/// One surah of the whole Quran (114), loaded from `assets/quran_text.json`.
/// The ayah text is the Uthmani text of the QPS reference the recitation engine judges against, so the words
/// shown on screen and the words judged are always the same ones.
class SurahSeed {
  const SurahSeed({
    required this.id,
    required this.nameAr,
    required this.nameEn,
    required this.revelation,
    required this.ayahs,
  });

  final int id;
  final String nameAr;
  final String nameEn;
  final String revelation;
  final List<String> ayahs;
}

Future<List<SurahSeed>> loadSurahSeeds() async {
  final String raw = await rootBundle.loadString('assets/quran_text.json');
  final Map<String, Object?> root = json.decode(raw) as Map<String, Object?>;
  final List<SurahSeed> seeds = <SurahSeed>[
    for (final Object? s in root['surahs']! as List<Object?>)
      SurahSeed(
        id: ((s! as Map<String, Object?>)['id']! as num).toInt(),
        nameAr: (s as Map<String, Object?>)['ar']! as String,
        nameEn: s['en']! as String,
        revelation: s['rev']! as String,
        ayahs: <String>[for (final Object? a in s['ayahs']! as List<Object?>) a! as String],
      ),
  ];
  await MadinaText.load(<String>[for (final SurahSeed s in seeds) ...s.ayahs]); // the display text (Madinah script) of the same 6236 ayahs
  return seeds;
}
