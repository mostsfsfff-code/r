import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rafiq_app/core/audio_engine/scoring/qps_reference.dart';
import 'package:rafiq_app/core/audio_engine/scoring/scoring_engine.dart';

/// The wasl (continue into the next ayah) form of an ayah's last word and its final vowel must equal the Python reference.
void main() {
  test('continueForm and finalVowel match the Python reference', () {
    final QpsReference qps = QpsReference.fromGzipBytes(File('assets/qps_reference.bin').readAsBytesSync());
    final List<dynamic> cases = jsonDecode(File('test/fixtures/wasl_form_golden.json').readAsStringSync()) as List<dynamic>;
    expect(cases, isNotEmpty);
    for (final dynamic c in cases) {
      final Map<String, dynamic> m = c as Map<String, dynamic>;
      final QpsAyah ay = qps.ayah(m['s'] as int, m['a'] as int);
      final ExpectedWord w = continueForm(ay.words).last;
      expect(w.wasl, m['wasl'], reason: '${m['s']}:${m['a']} wasl');
      expect(<String>[for (final List<int> iv in w.intervals) iv.join(',')], <String>[for (final dynamic iv in m['intervals'] as List<dynamic>) (iv as List<dynamic>).join(',')], reason: '${m['s']}:${m['a']} intervals');
      expect(finalVowel(ay.words.last.uthmani), m['final_vowel'], reason: '${m['s']}:${m['a']} vowel');
    }
  });
}
