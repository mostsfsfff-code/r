import 'package:flutter_test/flutter_test.dart';
import 'package:rafiq_app/core/audio_engine/muaalem/muaalem_engine.dart';
import 'package:rafiq_app/core/audio_engine/scoring/scoring_engine.dart' show Tier;
import 'package:rafiq_app/features/memorize_engine/issue_builder.dart';
import 'package:rafiq_app/features/memorize_engine/word_issue.dart';

const String _fatha = '\u064E';
const String _damma = '\u064F';

void main() {
  test('a vowel error names the letter, what was required and what was heard', () {
    final List<WordIssue> issues = buildWordIssues(const <EvidenceNote>[
      EvidenceNote(cls: 'vowel', sym: _damma, tier: Tier.error, alt: _fatha, carrier: 'ك'),
    ]);
    expect(issues.length, 1);
    final WordIssue i = issues.single;
    expect(i.text.contains('على حرف «ك»'), isTrue);
    expect(i.text.contains('الضمّة'), isTrue);
    expect(i.text.contains('الفتحة'), isTrue);
    expect(i.want, 'ك$_damma');
    expect(i.got, 'ك$_fatha');
    expect(i.hard, isTrue);
  });

  test('never says "heard X" when X is the expected vowel (the old contradiction)', () {
    // the free decode agreed with the reference and the peak competitor is the only hint: nothing was "heard instead"
    final List<WordIssue> issues = buildWordIssues(const <EvidenceNote>[
      EvidenceNote(cls: 'vowel', sym: _fatha, tier: Tier.doubt, decoded: _fatha, alt: '∅', carrier: 'س'),
    ]);
    final WordIssue i = issues.single;
    expect(i.text.contains('وسُمعت'), isFalse);
    expect(i.got, isNull);
    expect(i.want, 'س$_fatha');
  });

  test('a consonant substitution shows both letters with their names', () {
    final List<WordIssue> issues = buildWordIssues(const <EvidenceNote>[
      EvidenceNote(cls: 'consonant', sym: 'ظ', tier: Tier.error, decoded: 'ز', alt: 'ز'),
    ]);
    final WordIssue i = issues.single;
    expect(i.text.contains('«ز»'), isTrue);
    expect(i.text.contains('«ظ»'), isTrue);
    expect(i.text.contains('الزاي'), isTrue);
    expect(i.text.contains('الظاء'), isTrue);
    expect(i.want, 'ظ');
    expect(i.got, 'ز');
  });

  test('a raw model-only symbol is never shown as a letter', () {
    expect(displayLetter('ڇ'), isNull);
    expect(displayLetter('ں'), 'ن');
    expect(displayLetter('ظ'), 'ظ');
    final List<WordIssue> issues = buildWordIssues(const <EvidenceNote>[
      EvidenceNote(cls: 'consonant', sym: 'ڇ', tier: Tier.error),
    ]);
    expect(issues.single.text.contains('ڇ'), isFalse);
  });

  test('madd says how long it was heard and how long it must be', () {
    final List<WordIssue> longer = buildWordIssues(const <EvidenceNote>[
      EvidenceNote(cls: 'madd', sym: 'ا', tier: Tier.error, eventKind: 'madd', eventDetail: '4.0', maddLegal: <int>[2, 2]),
    ]);
    expect(longer.single.text.contains('طوّلتَ'), isTrue);
    expect(longer.single.text.contains('4 حركات'), isTrue);
    expect(longer.single.text.contains('حركتان'), isTrue);
    final List<WordIssue> gone = buildWordIssues(const <EvidenceNote>[
      EvidenceNote(cls: 'madd', sym: 'ا', tier: Tier.error, eventKind: 'madd', eventDetail: '0.0', maddLegal: <int>[2, 2]),
    ]);
    expect(gone.single.text.contains('لم يُسمع المدّ'), isTrue);
  });

  test('a certain error is never shown beside a guess, and identical findings are shown once', () {
    final List<WordIssue> issues = buildWordIssues(const <EvidenceNote>[
      EvidenceNote(cls: 'vowel', sym: _damma, tier: Tier.error, alt: _fatha, carrier: 'م'),
      EvidenceNote(cls: 'consonant', sym: 'ن', tier: Tier.doubt, eventKind: 'nasal_plain'),
      EvidenceNote(cls: 'vowel', sym: _damma, tier: Tier.error, alt: _fatha, carrier: 'م'),
    ]);
    expect(issues.length, 1);
    expect(issues.single.category, 'الحركة');
    expect(issues.single.text.contains('غير حاسم'), isFalse);
  });

  test('a word with no usable note still gets one plain sentence', () {
    expect(buildWordIssues(const <EvidenceNote>[]).length, 1);
  });
}
