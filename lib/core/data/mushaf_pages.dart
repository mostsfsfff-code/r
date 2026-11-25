import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

/// The Madinah Mushaf layout: which surah:ayah each of the 604 pages starts at, and where each of the 30 juz starts.
/// Source: Tanzil `quran-data.xml` (assets/mushaf_pages.json, copied unchanged; nothing estimated).
class MushafPages {
  MushafPages._(this._pageStarts, this._juzStarts);

  static const int pageCount = 604;

  /// Page i (1-based) starts at ayah id `surah * 1000 + ayah` = `_pageStarts[i - 1]`.
  final List<int> _pageStarts;
  final List<int> _juzStarts;

  static int ayahId(int surah, int ayah) => surah * 1000 + ayah;

  static Future<MushafPages> load() async {
    final Map<String, Object?> root = json.decode(await rootBundle.loadString('assets/mushaf_pages.json')) as Map<String, Object?>;
    List<int> ids(Object? rows) => <int>[
          for (final Object? r in rows! as List<Object?>) ayahId((r! as List<Object?>)[0]! as int, (r as List<Object?>)[1]! as int),
        ];
    final List<int> pages = ids(root['pages']);
    assert(pages.length == pageCount);
    return MushafPages._(pages, ids(root['juz']));
  }

  /// Page (1..604) that holds this ayah.
  int pageOf(int surah, int ayah) {
    final int id = ayahId(surah, ayah);
    int lo = 0;
    int hi = _pageStarts.length - 1;
    while (lo < hi) {
      final int mid = (lo + hi + 1) >> 1;
      if (_pageStarts[mid] <= id) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo + 1;
  }

  /// First ayah id of a page.
  int startId(int page) => _pageStarts[page - 1];

  /// First ayah id of the NEXT page (exclusive end of this page); past the Quran for page 604.
  int endIdExclusive(int page) => page >= pageCount ? 115000 : _pageStarts[page];

  int startSurah(int page) => startId(page) ~/ 1000;
  int startAyah(int page) => startId(page) % 1000;

  /// Juz (1..30) of an ayah id.
  int juzOfId(int id) {
    int j = 1;
    for (int i = 0; i < _juzStarts.length; i++) {
      if (_juzStarts[i] <= id) {
        j = i + 1;
      }
    }
    return j;
  }

  int juzOfPage(int page) => juzOfId(startId(page));
}
