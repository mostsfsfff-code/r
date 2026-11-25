import '../../core/database/models.dart';
import 'surah_search.dart';

class AyahHit {
  const AyahHit({required this.ayah, required this.exact});

  final Ayah ayah;

  /// The words appear next to each other, in this order (ranked first).
  final bool exact;
}

class AyahSearchResult {
  const AyahSearchResult({required this.hits, required this.total});

  /// At most [AyahSearchIndex.maxHits] hits.
  final List<AyahHit> hits;
  final int total;
}

/// Full-text search over the ayat: diacritics, hamza/alef/ya/ta-marbuta variants and tatweel are ignored. Every word the
/// user typed must occur in the ayah (as part of a word: «رحم» finds «الرحمن» and «رحيم»); an ayah that has the words
/// side by side in order ranks first, then reading order.
class AyahSearchIndex {
  AyahSearchIndex(List<Ayah> ayahs)
      : _ayahs = ayahs,
        _norm = <String>[for (final Ayah a in ayahs) normalizeSearch(a.text)];

  static const int maxHits = 120;

  final List<Ayah> _ayahs;
  final List<String> _norm;

  AyahSearchResult search(String query) {
    final String q = normalizeSearch(query);
    final List<String> words = q.split(RegExp(r'\s+')).where((String w) => w.isNotEmpty).toList();
    if (words.isEmpty || q.length < 2) {
      return const AyahSearchResult(hits: <AyahHit>[], total: 0);
    }
    final List<AyahHit> exact = <AyahHit>[];
    final List<AyahHit> loose = <AyahHit>[];
    for (int i = 0; i < _ayahs.length; i++) {
      final String t = _norm[i];
      if (t.contains(q)) {
        exact.add(AyahHit(ayah: _ayahs[i], exact: true));
      } else if (words.length > 1 && words.every(t.contains)) {
        loose.add(AyahHit(ayah: _ayahs[i], exact: false));
      }
    }
    final List<AyahHit> all = <AyahHit>[...exact, ...loose];
    return AyahSearchResult(hits: all.length > maxHits ? all.sublist(0, maxHits) : all, total: all.length);
  }
}
