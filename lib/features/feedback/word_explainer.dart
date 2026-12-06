import 'dart:math' as math;

import '../../core/audio_engine/muaalem/muaalem_engine.dart' show TokenDiag;
import '../../core/audio_engine/scoring/scoring_engine.dart' show Tier;
import '../memorize_engine/recitation_session_controller.dart' show WordStatus;
import '../memorize_engine/word_issue.dart';
import 'feedback_models.dart';

/// One sound of the word as the "why?" sheet shows it.
class TokenRow {
  const TokenRow({required this.sym, required this.kind, required this.tier, required this.detail});

  final String sym;
  final String kind;
  final Tier tier;
  final String detail;
}

/// The answer to "why did the app say this about this word?", in plain Arabic, built only from the evidence the judge produced.
class WordExplanation {
  const WordExplanation({required this.headline, required this.reasons, required this.rows, required this.limits});

  final String headline;

  /// The reasons, most important first.
  final List<String> reasons;
  final List<TokenRow> rows;

  /// What the app cannot judge well (so a mistake of that kind can pass).
  final List<String> limits;
}

const Map<String, String> _classLabels = <String, String>{
  'vowel': 'حركة',
  'consonant': 'حرف',
  'madd': 'مدّ',
  'nasal': 'نون/ميم',
  'sign': 'علامة',
};

const Map<String, String> _eventLabels = <String, String>{
  'madd': 'طول المدّ',
  'ghunna_ikhfa': 'الغنّة والإخفاء',
  'qalqala': 'القلقلة',
  'iqlab_shafawi': 'الإقلاب / الإخفاء الشفوي',
  'ghunna_shadda': 'غنّة المشدّد',
  'shadda_idgham': 'الشدّة / الإدغام',
  'nasal_plain': 'النون والميم الساكنتان',
  'sukun': 'السكون',
  'waqf_vowel': 'حركة آخر الآية عند الوقف',
  'wasl_vowel': 'حركة آخر الآية عند الوصل',
};

/// Names of the model's special sounds (the QPS alphabet has signs for them).
const Map<String, String> _signNames = <String, String>{
  'ڇ': 'قلقلة',
  'ں': 'غنّة',
  '۾': 'إقلاب',
  '۪': 'إشمام',
  'ـ': 'تطويل',
};

String _n(double? v) => v == null ? '-' : v.toStringAsFixed(1);

String _label(String sym) => _signNames.containsKey(sym) ? '$sym ${_signNames[sym]}' : sym;

/// The explanation of a verdict. [s] is what the app knew about the word.
WordExplanation explainWord(WordSnapshot s) {
  final List<TokenRow> rows = <TokenRow>[for (final TokenDiag t in s.tokens) _row(t)];
  final List<String> reasons = <String>[];
  String headline;
  switch (s.status) {
    case WordStatus.correct:
      headline = 'حكم التطبيق: صحيحة';
      reasons.add('سمع النموذج ${s.tokens.length} صوتًا في هذه الكلمة، ولم يجد فيها خطأً مؤكَّدًا: كل صوت طابق المتوقع أو لم يبلغ مخالفته حدّ الخطأ.');
      // advisory tafkheem/tarqeeq hints: they never change the verdict, but the reader should see them here
      for (final WordIssue i in s.issues) {
        reasons.add('${i.category}: ${i.text} (تنبيه استرشادي لا يغيّر حكم الكلمة).');
      }
      final List<TokenDiag> scored = s.tokens.where((TokenDiag t) => t.gop != null && t.hard != null).toList();
      if (scored.isNotEmpty) {
        scored.sort((TokenDiag a, TokenDiag b) => (a.gop! - a.hard!).compareTo(b.gop! - b.hard!));
        final TokenDiag w = scored.first;
        reasons.add('أضعف صوت فيها «${_label(w.sym)}» (${_classLabels[w.cls] ?? w.cls}): درجة الثقة ${_n(w.gop)}، ولا يُحكم بالخطأ إلا إذا نزلت عن ${_n(w.hard)} مع مخالفة صريحة في السماع.');
      }
      final List<TokenDiag> doubts = s.tokens.where((TokenDiag t) => t.tier != Tier.ok).toList();
      if (doubts.isNotEmpty) {
        reasons.add('وُجد شكّ في ${doubts.map((TokenDiag t) => '«${_label(t.sym)}»').join('، ')}، لكن التطبيق لا يحكم بالخطأ إلا عند اليقين فحُسم الشكّ لصالح القارئ. هذه سياسة مقصودة، وقد تُمرِّر خطأً خفيفًا ضعيف الدليل.');
      }
    case WordStatus.incorrect:
    case WordStatus.tajweed:
      headline = s.status == WordStatus.tajweed ? 'حكم التطبيق: الحروف سليمة، وفيها خطأ في حكم تجويد' : 'حكم التطبيق: خطأ';
      for (final WordIssue i in s.issues) {
        final StringBuffer b = StringBuffer('${i.category}: ${i.text}');
        if (i.want != null || i.got != null) {
          b.write(' (المتوقع «${i.want ?? '-'}»، المسموع «${i.got ?? '-'}»)');
        }
        reasons.add(b.toString());
      }
      if (reasons.isEmpty) {
        reasons.add('حكم عليها النموذج بالخطأ، ولا يوجد نصّ مفصّل لسببه. انظر الأصوات الحمراء أدناه.');
      }
      final List<TokenDiag> bad = s.tokens.where((TokenDiag t) => t.tier == Tier.error).toList();
      if (bad.isNotEmpty) {
        reasons.add('الدليل: ${bad.map((TokenDiag t) => '«${_label(t.sym)}»').join('، ')} ${bad.length == 1 ? 'جاوز' : 'جاوزت'} حدّ الخطأ.');
      }
    case WordStatus.uncertain:
    case WordStatus.warning:
      headline = 'حكم التطبيق: غير حاسم';
      reasons.add('ظهر شكّ في بعض أصواتها، ولم يبلغ حدّ الخطأ المؤكَّد.');
      for (final WordIssue i in s.issues) {
        reasons.add('${i.category}: ${i.text}');
      }
    case WordStatus.pending:
      headline = 'لم تُحكم هذه الكلمة بعد';
      reasons.add('لم يصل لها حكم: إمّا لم تُقرأ بعد، أو لم يُسمع صوتها بوضوح، أو قُرئت قبل الموضع الذي بدأتَ منه.');
  }
  if (s.status != WordStatus.pending && !s.verified) {
    reasons.add('حُكم عليها بالنافذة السريعة ولم يُؤكَّد بعد بتمريرة السياق الكامل.');
  }
  if (!s.tajweedOn && s.status != WordStatus.pending) {
    reasons.add('خيار التجويد متوقف: لم تُفحص أحكام المدّ والغنّة والإخفاء والإدغام والقلقلة، وفُحصت الحروف والحركات والشدّة.');
  }
  return WordExplanation(
    headline: headline,
    reasons: reasons,
    rows: rows,
    limits: const <String>[
      'التفخيم والترقيق تنبيهٌ استرشادي فقط: يُقارن بتسمية متوقعة، ولا يغيّر حكم الكلمة، وقد يفوته خطأ أو ينبّه على صحيح.',
      'طول المدّ والغنّة يُقدَّران من الصوت، فتختلف دقتهما بحسب السرعة والضجيج.',
      'خطأ خفيف جدًا أو سريع قد لا يظهر في السماع.',
    ],
  );
}

TokenRow _row(TokenDiag t) {
  final List<String> d = <String>[];
  if (t.free == 'match') {
    d.add('سمعه النموذج مطابقًا للمتوقع');
  } else if (t.free == 'sub') {
    d.add('سمعه النموذج «${t.decoded ?? '?'}» بدل المتوقع');
  } else if (t.free == 'del') {
    d.add('لم يسمعه النموذج');
  }
  if (t.gop != null) {
    d.add('الثقة ${_n(t.gop)} (خطأ دون ${_n(t.hard)}، شكّ دون ${_n(t.soft)})');
  }
  if (t.eventKind != null && t.eventMargin != null) {
    d.add('${_eventLabels[t.eventKind] ?? t.eventKind}: الهامش ${_n(t.eventMargin)} (خطأ دون ${_n(t.eventHard)}، شكّ دون ${_n(t.eventSoft)})${t.eventAlt != null ? ' • الأقرب سماعًا «${t.eventAlt}»' : ''}');
  }
  if (t.maddGot != null) {
    d.add('المدّ المسموع ${t.maddGot} حركات (الجائز ${t.maddLegal?.join(' أو ') ?? '-'})');
  }
  if (t.carrier != null) {
    d.add('الحركة على «${t.carrier}»');
  }
  return TokenRow(sym: _label(t.sym), kind: _classLabels[t.cls] ?? t.cls, tier: t.tier, detail: d.join(' • '));
}

/// Everything a developer wants beside the explanation: settings, engine state and the raw evidence, as plain text.
String developerText(WordSnapshot s) {
  final StringBuffer b = StringBuffer()
    ..writeln('${s.key} • ${s.wordText} • حكم: ${s.statusLabel} • ${s.verified ? 'مؤكَّد بالسياق الكامل' : 'نافذة سريعة'}')
    ..writeln('الإعدادات: أحكام التجويد ${s.tajweedOn ? 'مفحوصة' : 'متوقفة'} • الحساسية ${s.level}')
    ..writeln('الأصوات المتوقعة للكلمة: ${s.phonemes}')
    ..writeln('تسجيل الآية: ${s.audioSeconds == null ? 'غير موجود' : '${s.audioSeconds!.toStringAsFixed(1)} ث'} • الكلمة عند ${s.startSec == null ? '-' : '${s.startSec!.toStringAsFixed(2)}–${s.endSec!.toStringAsFixed(2)} ث'}');
  final Map<String, Object?> perf = s.perf;
  b.writeln('المحرك: SNR ${perf['snrDb'] ?? '-'} dB • سرعة ${perf['realRate'] ?? '-'} صوت/ث • نافذة ${perf['liveWindowS'] ?? '-'} ث • معايرة ${perf['calibration'] ?? '-'} • ${perf['noisy'] == true ? 'ضوضاء عالية' : 'ضوضاء عادية'}');
  b.writeln('الآية (سماع حرّ): ${_cut(s.ayahDecoded)}');
  b.writeln('الآية (المتوقع):  ${_cut(s.ayahExpected)}');
  b.writeln('--- الأصوات ---');
  for (final TokenDiag t in s.tokens) {
    b.writeln('${t.p.toString().padLeft(3)} ${t.sym.padRight(2)} ${t.cls.padRight(9)} ${t.tier.name.padRight(5)} free=${t.free}${t.decoded != null ? '→${t.decoded}' : ''} gop=${_n(t.gop)} [${_n(t.hard)}/${_n(t.soft)}]'
        '${t.eventKind != null ? ' ev=${t.eventKind} m=${_n(t.eventMargin)} [${_n(t.eventHard)}/${_n(t.eventSoft)}]' : ''}'
        '${t.maddGot != null ? ' madd=${t.maddGot}/${t.maddLegal}' : ''} fr=${t.start}-${t.end}');
  }
  return b.toString();
}

String _cut(String v) => v.length <= 160 ? v : '${v.substring(0, math.min(160, v.length))}…';
