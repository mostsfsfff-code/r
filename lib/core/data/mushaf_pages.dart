import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

/// The Madinah Mushaf layout: which surah:ayah each of the 604 pages starts at, and where each of the 30 juz starts.
/// Pages: the 1441H print of mushaf_lines.json; juz and quarters: Tanzil `quran-data.xml` (tools/gen_mushaf_pages.py).
class MushafPages {
  MushafPages._(this._pageStarts, this._juzStarts, List<int> quarterStarts)
      : _quarterOfId = <int, int>{for (int i = 0; i < quarterStarts.length; i++) quarterStarts[i]: i + 1};

  static const int pageCount = 604;

  /// Page i (1-based) starts at ayah id `surah * 1000 + ayah` = `_pageStarts[i - 1]`.
  final List<int> _pageStarts;
  final List<int> _juzStarts;

  /// Ayah id -> quarter number (1..240) for the 240 ayat where a quarter of the hizb (rub' al-hizb) begins.
  final Map<int, int> _quarterOfId;

  static int ayahId(int surah, int ayah) => surah * 1000 + ayah;

  static Future<MushafPages> load() async {
    final Map<String, Object?> root = json.decode(await rootBundle.loadString('assets/mushaf_pages.json')) as Map<String, Object?>;
    List<int> ids(Object? rows) => <int>[
          for (final Object? r in rows! as List<Object?>) ayahId((r! as List<Object?>)[0]! as int, (r as List<Object?>)[1]! as int),
        ];
    final List<int> pages = ids(root['pages']);
    assert(pages.length == pageCount);
    return MushafPages._(pages, ids(root['juz']), ids(root['quarters']));
  }

  /// The quarter (1..240) that BEGINS at this ayah, or null. Quarter 1, 5, 9, ... begin a hizb; 1, 9, 17, ... begin a juz.
  /// The mushaf prints the rub' al-hizb mark before the first word of that ayah (it ends the previous quarter).
  int? quarterStartingAt(int ayahId) => _quarterOfId[ayahId];

  /// Hizb (1..60) that a quarter (1..240) belongs to.
  static int hizbOfQuarter(int quarter) => (quarter - 1) ~/ 4 + 1;

  /// 0 = the quarter opens a hizb, 1 = a quarter of the hizb has passed, 2 = half, 3 = three quarters.
  static int partOfQuarter(int quarter) => (quarter - 1) % 4;

  /// True when the quarter also opens a juz.
  static bool opensJuz(int quarter) => (quarter - 1) % 8 == 0;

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
