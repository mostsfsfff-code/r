import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'scoring_engine.dart';

/// One ayah of `assets/qps_reference.bin` (built offline by `scripts/build_qps_reference.py`).
class QpsAyah {
  const QpsAyah({required this.surah, required this.ayah, required this.text, required this.words});

  final int surah;
  final int ayah;
  final String text;
  final List<ExpectedWord> words;
}

class QpsReference {
  QpsReference._(this._byKey);

  /// Parses the gzip-compressed JSON bytes. Heavy: call it in a background isolate (`Isolate.run`).
  factory QpsReference.fromGzipBytes(Uint8List gz) {
    final Object? root = json.decode(utf8.decode(gzip.decode(gz)));
    final List<Object?> ayat = (root! as Map<String, Object?>)['ayat']! as List<Object?>;
    final Map<int, QpsAyah> map = <int, QpsAyah>{};
    for (final Object? raw in ayat) {
      final Map<String, Object?> a = raw! as Map<String, Object?>;
      final int s = (a['s']! as num).toInt();
      final int n = (a['a']! as num).toInt();
      final List<ExpectedWord> words = <ExpectedWord>[];
      for (final Object? raw2 in a['words']! as List<Object?>) {
        final Map<String, Object?> w = raw2! as Map<String, Object?>;
        final List<List<int>> intervals = <List<int>>[];
        for (final Object? iv in (w['intervals'] as List<Object?>?) ?? const <Object?>[]) {
          intervals.add(<int>[for (final Object? x in iv! as List<Object?>) (x! as num).toInt()]);
        }
        TafkheemLabels? labels;
        final Object? rawTk = w['tk'];
        if (rawTk is Map<String, Object?>) {
          final List<Object?> pairs = (rawTk['t'] as List<Object?>?) ?? const <Object?>[];
          final Map<int, String> codes = pairs.isEmpty ? const <int, String>{} : <int, String>{};
          for (final Object? pair in pairs) {
            final List<Object?> pr = pair! as List<Object?>;
            codes[(pr[0]! as num).toInt()] = pr[1]! as String;
          }
          labels = TafkheemLabels(crc: (rawTk['h'] as num?)?.toInt() ?? -1, length: (rawTk['n']! as num).toInt(), codes: codes);
        }
        words.add(ExpectedWord(
          uthmani: w['uthmani']! as String,
          wasl: w['wasl']! as String,
          intervals: intervals,
          tafkheem: labels,
          stop: w['stop'] as String?,
        ));
      }
      map[s * 1000 + n] = QpsAyah(surah: s, ayah: n, text: a['text']! as String, words: words);
    }
    return QpsReference._(map);
  }

  final Map<int, QpsAyah> _byKey;

  int get ayahCount => _byKey.length;

  /// The ayah or null (the end of a surah): used to look ahead into the next ayah.
  QpsAyah? tryAyah(int surah, int ayah) => _byKey[surah * 1000 + ayah];

  /// Throws a [StateError] with an Arabic message when the ayah is missing (no silent fallback).
  QpsAyah ayah(int surah, int ayah) {
    final QpsAyah? a = _byKey[surah * 1000 + ayah];
    if (a == null) {
      throw StateError('مرجع النطق (QPS) لا يحتوي الآية $surah:$ayah');
    }
    return a;
  }
}
