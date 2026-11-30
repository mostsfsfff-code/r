import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

/// One ayah whose wording is the same as, or very close to, another ayah.
class SimilarAyah {
  const SimilarAyah({required this.ayahId, required this.percent, required this.exact});

  /// surah * 1000 + ayah number.
  final int ayahId;

  /// Share of the words the two ayat have in common, 0..100 (100 for an exact repeat).
  final int percent;

  /// The very same words, in the very same order.
  final bool exact;

  int get surahId => ayahId ~/ 1000;
  int get ayahNumber => ayahId % 1000;
}

/// The "mutashabihat" of the whole Quran, from `assets/mutashabihat.json` (built by tools/build_mutashabihat.py from the Quran
/// text itself: a word-by-word wording comparison, not a scholarly list).
class Mutashabihat {
  Mutashabihat._(this._byAyah);

  final Map<int, List<SimilarAyah>> _byAyah;

  static Future<Mutashabihat> load() async {
    final String raw = await rootBundle.loadString('assets/mutashabihat.json');
    final Map<String, Object?> root = json.decode(raw) as Map<String, Object?>;
    final Map<String, Object?> ayat = root['ayat']! as Map<String, Object?>;
    final Map<int, List<SimilarAyah>> map = <int, List<SimilarAyah>>{};
    ayat.forEach((String key, Object? value) {
      final List<SimilarAyah> list = <SimilarAyah>[];
      for (final Object? entry in value! as List<Object?>) {
        final List<Object?> e = entry! as List<Object?>;
        list.add(SimilarAyah(ayahId: (e[0]! as num).toInt(), percent: (e[1]! as num).toInt(), exact: e[2] == 1));
      }
      map[int.parse(key)] = list;
    });
    return Mutashabihat._(map);
  }

  /// The ayat similar to [ayahId]: exact repeats first, then by how much they share.
  List<SimilarAyah> of(int ayahId) => _byAyah[ayahId] ?? const <SimilarAyah>[];

  int countOf(int ayahId) => of(ayahId).length;
}

/// Key of a word for comparing wording: no marks, one form of alef / ya / ta marbuta / hamza seat
/// (the same unification as tools/build_mutashabihat.py).
String wordKey(String word) {
  final StringBuffer b = StringBuffer();
  for (final int c in word.runes) {
    if ((c >= 0x064B && c <= 0x065F) || c == 0x0670 || (c >= 0x06D6 && c <= 0x06ED) || (c >= 0x08F0 && c <= 0x08F2) || c == 0x0640) {
      continue;
    }
    switch (c) {
      case 0x0671: // alef wasla
      case 0x0623: // alef with hamza above
      case 0x0625: // alef with hamza below
      case 0x0622: // alef with madda
        b.writeCharCode(0x0627);
      case 0x0649: // alef maksura
      case 0x0626: // ya with hamza
        b.writeCharCode(0x064A);
      case 0x0629: // ta marbuta
        b.writeCharCode(0x0647);
      case 0x0624: // waw with hamza
        b.writeCharCode(0x0648);
      default:
        b.writeCharCode(c);
    }
  }
  return b.toString();
}

/// Which words of two ayat are NOT part of what they share (the longest common run of words, in order).
/// `onlyInA[i]` is true when word i of [a] has no counterpart in [b]; likewise `onlyInB`.
({List<bool> onlyInA, List<bool> onlyInB}) wordDifferences(List<String> a, List<String> b) {
  final List<String> ka = <String>[for (final String w in a) wordKey(w)];
  final List<String> kb = <String>[for (final String w in b) wordKey(w)];
  final int n = ka.length;
  final int m = kb.length;
  final List<List<int>> t = List<List<int>>.generate(n + 1, (int _) => List<int>.filled(m + 1, 0));
  for (int i = n - 1; i >= 0; i--) {
    for (int j = m - 1; j >= 0; j--) {
      t[i][j] = ka[i] == kb[j] ? t[i + 1][j + 1] + 1 : (t[i + 1][j] >= t[i][j + 1] ? t[i + 1][j] : t[i][j + 1]);
    }
  }
  final List<bool> onlyA = List<bool>.filled(n, true);
  final List<bool> onlyB = List<bool>.filled(m, true);
  int i = 0;
  int j = 0;
  while (i < n && j < m) {
    if (ka[i] == kb[j]) {
      onlyA[i] = false;
      onlyB[j] = false;
      i++;
      j++;
    } else if (t[i + 1][j] >= t[i][j + 1]) {
      i++;
    } else {
      j++;
    }
  }
  return (onlyInA: onlyA, onlyInB: onlyB);
}
