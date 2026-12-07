import '../../core/audio_engine/muaalem/muaalem_engine.dart';
import '../../core/audio_engine/scoring/scoring_engine.dart' show Tier;
import 'word_issue.dart';

// Reciter-facing wording of the engine's evidence. Every sentence is built from the SAME evidence that produced the verdict:
// the letter that carries the harakah, the sound the reference asks for, and the sound the model actually favoured. Nothing here
// invents a reason; when the evidence names no "heard" sound the text says so instead of pretending.

const String _fatha = '\u064E';
const String _damma = '\u064F';
const String _kasra = '\u0650';

const Map<String, String> _vowelNames = <String, String>{
  _fatha: 'الفتحة',
  _damma: 'الضمّة',
  _kasra: 'الكسرة',
};

/// Letters of the model's alphabet, with the name a reciter knows them by.
const Map<String, String> kLetterNames = <String, String>{
  'ء': 'الهمزة',
  'ب': 'الباء',
  'ت': 'التاء',
  'ث': 'الثاء',
  'ج': 'الجيم',
  'ح': 'الحاء',
  'خ': 'الخاء',
  'د': 'الدال',
  'ذ': 'الذال',
  'ر': 'الراء',
  'ز': 'الزاي',
  'س': 'السين',
  'ش': 'الشين',
  'ص': 'الصاد',
  'ض': 'الضاد',
  'ط': 'الطاء',
  'ظ': 'الظاء',
  'ع': 'العين',
  'غ': 'الغين',
  'ف': 'الفاء',
  'ق': 'القاف',
  'ك': 'الكاف',
  'ل': 'اللام',
  'م': 'الميم',
  'ن': 'النون',
  'ه': 'الهاء',
  'و': 'الواو',
  'ي': 'الياء',
  'ا': 'الألف',
};

/// Model-only symbols shown as the letter they belong to (ں = nasalised noon, ۾ = the labial mim of iqlab).
const Map<String, String> _qpsLetter = <String, String>{'ں': 'ن', '۾': 'م'};

/// The letter as the reciter knows it, or null when [sym] is not a plain letter (so no raw model symbol is ever shown).
String? displayLetter(String? sym) {
  if (sym == null) {
    return null;
  }
  if (kLetterNames.containsKey(sym)) {
    return sym;
  }
  return _qpsLetter[sym];
}

String _nameOfLetter(String letter) => kLetterNames[letter] ?? letter;

String _harakat(int n) => n == 1 ? 'حركة واحدة' : (n == 2 ? 'حركتان' : '$n حركات');

String _legalText(List<int> legal) => legal[0] == legal[1] ? _harakat(legal[0]) : 'من ${legal[0]} إلى ${legal[1]} حركات';

/// [letter] + [vowel] as one glyph group; a bare mark on a tatweel when the letter is unknown.
String _glyph(String? letter, String vowel) => '${letter ?? 'ـ'}$vowel';

/// The vowel the evidence says was heard INSTEAD of [want]: the 50 fps decode / peak competitor (`alt`) first, then the free decode.
String? heardVowel(EvidenceNote n) {
  final String want = n.sym;
  final String? alt = n.alt;
  final String? dec = n.decoded;
  if (alt != null && alt != want && _vowelNames.containsKey(alt)) {
    return alt;
  }
  if (dec != null && dec != want && _vowelNames.containsKey(dec)) {
    return dec;
  }
  return null;
}

/// The letter the evidence says was heard instead of the expected consonant (null = none named).
String? heardLetter(EvidenceNote n) {
  final String? alt = n.alt;
  final String? dec = n.decoded;
  if (alt != null && alt != n.sym && kLetterNames.containsKey(alt)) {
    return alt;
  }
  if (dec != null && dec != n.sym && kLetterNames.containsKey(dec)) {
    return dec;
  }
  return null;
}

/// All issues of one word. A word with a certain error shows ONLY certain findings (never a guess beside them), identical
/// findings are shown once.
List<WordIssue> buildWordIssues(List<EvidenceNote> allNotes) {
  final List<EvidenceNote> notes = <EvidenceNote>[for (final EvidenceNote n in allNotes) if (!isTafkheemAdvice(n)) n];
  final bool anySure = notes.any((EvidenceNote n) => n.tier == Tier.error);
  final List<WordIssue> out = <WordIssue>[];
  final Set<String> seen = <String>{};
  for (final EvidenceNote n in notes) {
    final bool sure = n.tier == Tier.error;
    if (anySure && !sure) {
      continue;
    }
    final String lead = sure ? '' : 'غير حاسم: ';
    final WordIssue issue = n.eventKind == 'tafkheem' ? _tafkheemError(n, lead, sure) : (_eventIssue(n, lead, sure) ?? _tokenIssue(n, lead, sure));
    if (seen.add('${issue.category}|${issue.text}')) {
      out.add(issue);
    }
  }
  if (out.isEmpty) {
    out.add(const WordIssue(
      category: 'ملاحظة',
      text: 'لاحظنا اختلافًا في نطق هذه الكلمة.',
      tip: 'أعد قراءتها ببطء ووضوح.',
    ));
  }
  if (!anySure) {
    out.addAll(buildTafkheemIssues(allNotes)); // advisory: never beside a certain error, which already says what to fix
  }
  return out;
}

/// The advisory tafkheem/tarqeeq notes travel as notes of kind 'tafkheem' (tier ok, detail = expected code + heard code, e.g. 'MR').
bool isTafkheemNote(EvidenceNote n) => n.eventKind == 'tafkheem';

/// The advisory kind (weak evidence, tier ok); a CLEAR case is the same kind with tier error and is an ordinary finding of the word.
bool isTafkheemAdvice(EvidenceNote n) => isTafkheemNote(n) && n.tier == Tier.ok;

String _tafkheemWhat(EvidenceNote n) {
  final String letter = kLetterNames[n.sym] ?? 'الحرف';
  final String d = n.eventDetail ?? '';
  final bool wantedHeavy = d.isNotEmpty && (d[0] == 'M' || d[0] == 'L');
  return wantedHeavy ? 'المطلوب في «$letter» التفخيم، وسُمع الترقيق.' : 'المطلوب في «$letter» الترقيق، وسُمع التفخيم.';
}

String _tafkheemTip(EvidenceNote n) {
  final String d = n.eventDetail ?? '';
  return d.isNotEmpty && (d[0] == 'M' || d[0] == 'L')
      ? 'فخّم الحرف: ارفع مؤخرة اللسان نحو الحنك الأعلى وانطقه بصوت ممتلئ.'
      : 'رقّق الحرف: اخفض مؤخرة اللسان وانطقه بصوت رقيق دون امتلاء.';
}

/// A clear tafkheem/tarqeeq mistake: an ordinary, certain finding.
WordIssue _tafkheemError(EvidenceNote n, String lead, bool sure) =>
    WordIssue(category: 'التفخيم والترقيق', text: '$lead${_tafkheemWhat(n)}', tip: _tafkheemTip(n), hard: sure);

/// Reciter-facing wording of the tafkheem notes of a word. They are advice from a model head that is right on ~99% of correct readings, so they are
/// worded as a hint («تنبيه»), never as a mistake; a word that has only such notes stays correct.
List<WordIssue> buildTafkheemIssues(List<EvidenceNote> notes) {
  final List<WordIssue> out = <WordIssue>[];
  final Set<String> seen = <String>{};
  for (final EvidenceNote n in notes) {
    if (!isTafkheemNote(n)) {
      continue;
    }
    if (!isTafkheemAdvice(n) || (n.eventDetail ?? '').length != 2) {
      continue;
    }
    final String letter = kLetterNames[n.sym] ?? 'الحرف';
    final bool wantedHeavy = n.eventDetail![0] == 'M' || n.eventDetail![0] == 'L';
    final WordIssue issue = WordIssue(
      category: 'التفخيم والترقيق',
      text: 'تنبيه: المطلوب في «$letter» ${wantedHeavy ? 'التفخيم، وسُمع أقرب إلى الترقيق' : 'الترقيق، وسُمع أقرب إلى التفخيم'}.',
      tip: _tafkheemTip(n),
    );
    if (seen.add(issue.text)) {
      out.add(issue);
    }
  }
  return out;
}

WordIssue _tokenIssue(EvidenceNote n, String lead, bool sure) {
  switch (n.cls) {
    case 'vowel':
      return _vowelIssue(n, lead, sure);
    case 'madd':
      return WordIssue(
        category: 'المدّ',
        text: '$leadطول المدّ خارج المدى المسموح.',
        tip: 'راجع مقدار المدّ في هذه الكلمة.',
        hard: sure,
      );
    case 'ghunna':
      return WordIssue(
        category: 'الغنّة',
        text: '$leadالغنّة لم تُسمع بالمقدار المطلوب.',
        tip: 'أعد الكلمة مع إظهار الغنّة.',
        hard: sure,
      );
    default:
      return _consonantIssue(n, lead, sure);
  }
}

WordIssue _vowelIssue(EvidenceNote n, String lead, bool sure) {
  final String want = n.sym;
  final String wantName = _vowelNames[want] ?? 'الحركة';
  final String? letter = displayLetter(n.carrier);
  final String? heard = heardVowel(n);
  final String on = letter == null ? '' : 'على حرف «$letter»: ';
  final String text;
  if (heard != null) {
    text = '$lead$onالمطلوب $wantName وسُمعت ${_vowelNames[heard]}.';
  } else {
    text = '$lead$onلم تُسمع $wantName المطلوبة.';
  }
  return WordIssue(
    category: 'الحركة',
    text: text,
    tip: letter == null ? 'أعد الكلمة وانتبه لحركة الحرف.' : 'أعد الكلمة وانطق «$letter» بحركة $wantName واضحة.',
    hard: sure,
    want: _glyph(letter, want),
    got: heard == null ? null : _glyph(letter, heard),
  );
}

WordIssue _consonantIssue(EvidenceNote n, String lead, bool sure) {
  final String? want = displayLetter(n.sym);
  if (want == null) {
    return WordIssue(
      category: 'الحرف',
      text: '$leadأحد حروف الكلمة لم يُنطق كما ينبغي.',
      tip: 'أعد الكلمة ببطء ووضوح.',
      hard: sure,
    );
  }
  final String? heard = heardLetter(n);
  final String text;
  if (heard != null) {
    text = '$leadسُمع «$heard» (${_nameOfLetter(heard)}) بدل «$want» (${_nameOfLetter(want)}).';
  } else if (n.decoded == null) {
    text = '$leadلم يُسمع حرف «$want» (${_nameOfLetter(want)}): سقط أو لم يتّضح.';
  } else {
    text = '$leadلم يُسمع «$want» (${_nameOfLetter(want)}) بوضوح.';
  }
  return WordIssue(
    category: 'الحرف',
    text: text,
    tip: 'أخرج ${_nameOfLetter(want)} من مخرجها الصحيح وأعد الكلمة ببطء.',
    hard: sure,
    want: want,
    got: heard,
  );
}

/// Arabic explanation of a v2 tajweed event (null = fall back to the generic vowel/letter wording).
WordIssue? _eventIssue(EvidenceNote n, String lead, bool sure) {
  final String d = n.eventDetail ?? '';
  switch (n.eventKind) {
    case 'madd':
      return _maddIssue(n, lead, sure);
    case 'ghunna_ikhfa':
      final String tGi = switch (d) {
        'izhar_n' => 'أظهرتَ النون دون إخفائها بغنّة.',
        'delete' || 'absent' => 'لم تُسمع النون المخفاة بغنّتها.',
        'short' => 'قصّرتَ غنّة الإخفاء.',
        'long' => 'طوّلتَ غنّة الإخفاء.',
        _ => 'الإخفاء أو الغنّة لم تُسمع كما ينبغي.',
      };
      return WordIssue(category: 'الإخفاء والغنّة', text: '$lead$tGi', tip: 'أخفِ النون الساكنة/التنوين بغنّة مقدارها حركتان.', hard: sure);
    case 'nasal_plain':
      final String tNp = switch (d) {
        'doubled' => 'نُطق الحرف مضاعفًا (كأنه مشدّد) في موضع إظهار.',
        'absent' => 'لم تُظهر النون الساكنة: أُخفيت أو لم تُسمع، والمطلوب إظهارها واضحة عند حروف الحلق.',
        _ => 'حرف النون/الميم نُطق بغنّة زائدة أو إخفاء في موضع إظهار.',
      };
      return WordIssue(category: 'الإظهار', text: '$lead$tNp', tip: d == 'absent' ? 'انطق النون الساكنة واضحة، دون إخفاء، قبل حروف الحلق (ء هـ ع ح غ خ).' : 'أظهر الحرف دون غنّة زائدة.', hard: sure);
    case 'iqlab_shafawi':
      final String tIq = switch (d) {
        'izhar_n' => 'نطقتَ النون ولم تقلبها ميمًا.',
        'ikhfa_n' => 'أخفيتَ النون ولم تقلبها ميمًا.',
        'izhar_m' => 'أظهرتَ الميم دون إخفائها بغنّة.',
        'delete' || 'absent' => 'لم يُسمع القلب أو إخفاء الميم عند الباء.',
        _ => 'الإقلاب أو الإخفاء الشفوي لم يُسمع كما ينبغي.',
      };
      return WordIssue(category: 'الإقلاب/الإخفاء الشفوي', text: '$lead$tIq', tip: 'اقلب النون ميمًا مخفاة بغنّة، وأطبق الشفتين برفق.', hard: sure);
    case 'ghunna_shadda':
      final String tGs = switch (d) {
        'short1' || 'short2' => 'قصّرتَ غنّة النون/الميم المشدّدة.',
        'long' => 'بالغتَ في طول غنّة النون/الميم المشدّدة.',
        _ => 'غنّة النون/الميم المشدّدة ناقصة.',
      };
      return WordIssue(category: 'الغنّة', text: '$lead$tGs', tip: 'أتمّ الغنّة بمقدار حركتين.', hard: sure);
    case 'shadda_idgham':
      final String tSi = switch (d) {
        'single' => 'لم يُشدَّد الحرف: نُطق مرة واحدة.',
        'long' => 'بالغتَ في التشديد.',
        _ => 'التشديد أو الإدغام لم يُسمع بوضوح.',
      };
      return WordIssue(category: 'التشديد/الإدغام', text: '$lead$tSi', tip: 'شدّد الحرف وأدغمه كما في التلاوة.', hard: sure);
    case 'qalqala':
      return WordIssue(category: 'القلقلة', text: '$leadلم تُسمع القلقلة على الحرف الساكن.', tip: 'اقلقل الحرف الساكن (ق ط ب ج د) بنبرة خفيفة.', hard: sure);
    case 'wasl_vowel':
      final List<int> r = d.runes.toList(); // heard + expected
      final String wHeard = r.isNotEmpty ? String.fromCharCode(r[0]) : '';
      final String wWant = r.length > 1 ? String.fromCharCode(r[1]) : '';
      final bool known = _vowelNames.containsKey(wHeard) && _vowelNames.containsKey(wWant);
      return WordIssue(
        category: 'الوصل',
        text: known
            ? '$leadعند الوصل: المطلوب على آخر حرف ${_vowelNames[wWant]} وسُمعت ${_vowelNames[wHeard]}.'
            : '$leadنطقتَ حركة آخر الكلمة عند الوصل على غير ما في المصحف.',
        tip: 'عند وصل الآية بما بعدها يُنطق آخر حرف بحركته كما في المصحف.',
        hard: sure,
        want: known ? _glyph(null, wWant) : null,
        got: known ? _glyph(null, wHeard) : null,
      );
    case 'waqf_vowel':
      final String wName = _vowelNames[d] ?? 'حركة';
      return WordIssue(
        category: 'الوقف',
        text: '$leadوقفتَ على آخر الكلمة بـ$wName، والصواب الوقف بالسكون.',
        tip: 'عند الوقف على آخر الآية أسكن الحرف الأخير ولا تنطق حركته.',
        hard: sure,
        got: _vowelNames.containsKey(d) ? _glyph(null, d) : null,
      );
    case 'word_missing':
      return WordIssue(category: 'الحذف', text: '$leadلم نسمع هذه الكلمة.', tip: 'أعد قراءتها.', hard: sure);
    case 'repeat':
      return WordIssue(category: 'التكرار', text: '$leadكرّرتَ الكلمة.', tip: 'اقرأ الكلمة مرة واحدة ثم تابع.', hard: sure);
    case 'sukun':
      final String? sLetter = displayLetter(n.sym);
      final String sHeard = d.length > 1 ? d.substring(1) : '';
      final String sHow = _vowelNames.containsKey(sHeard) ? ' بحركة ${_vowelNames[sHeard]}' : ' متحرّكًا';
      return WordIssue(
        category: 'السكون',
        text: sLetter == null ? '$leadحرف ساكن نُطق$sHow.' : '$leadالحرف «$sLetter» ساكن لكنه نُطق$sHow.',
        tip: 'أسكن الحرف دون حركة.',
        hard: sure,
        want: sLetter,
        got: sLetter != null && _vowelNames.containsKey(sHeard) ? _glyph(sLetter, sHeard) : null,
      );
  }
  return null;
}

WordIssue _maddIssue(EvidenceNote n, String lead, bool sure) {
  const String tip = 'راجع مقدار المدّ: الطبيعي حركتان، واللازم ست حركات.';
  final double? gotRaw = double.tryParse(n.eventDetail ?? '');
  final List<int>? legal = n.maddLegal;
  if (gotRaw == null || legal == null || legal.length < 2) {
    return WordIssue(category: 'المدّ', text: '$leadمقدار المدّ لا يوافق المطلوب.', tip: tip, hard: sure);
  }
  final int got = gotRaw.round();
  final String need = _legalText(legal);
  final String text;
  if (got <= 0) {
    text = '$leadلم يُسمع المدّ؛ المطلوب $need.';
  } else if (got < legal[0]) {
    text = '$leadقصّرتَ المدّ: سُمع نحو ${_harakat(got)} والمطلوب $need.';
  } else if (got > legal[1]) {
    text = '$leadطوّلتَ المدّ: سُمع نحو ${_harakat(got)} والمطلوب $need.';
  } else {
    text = '$leadمقدار المدّ لا يوافق المطلوب ($need).';
  }
  return WordIssue(category: 'المدّ', text: text, tip: tip, hard: sure);
}
