import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'ctc_math.dart';
import 'qps_vocab.dart';

/// Literal mirror of `tools/scoring_ref/scoring.py` (`judge_ayah`). Change both together and re-run
/// `python3 tools/scoring_ref/gen_scoring_golden.py`; `test/scoring_golden_test.dart` replays the goldens.
///
/// No language model, no heuristic escalation, and the last token of a word is judged like any other.

enum Tier { ok, doubt, error }

enum SensitivityLevel { strict, balanced, maximum }

class _LevelShift {
  const _LevelShift(this.soft, this.hard, this.beatDoubt);

  final double soft;
  final double hard;
  final bool beatDoubt;
}

const Map<SensitivityLevel, _LevelShift> _levels = <SensitivityLevel, _LevelShift>{
  SensitivityLevel.strict: _LevelShift(-1.0, -1.0, false),
  SensitivityLevel.balanced: _LevelShift(0.0, 0.0, false),
  SensitivityLevel.maximum: _LevelShift(2.0, 1.0, true),
};

/// Per-class thresholds `[tauHard, tauSoft]` and temperatures (shipped defaults are PROVISIONAL, tuned by hand on
/// two recordings; `calibration_status` says so until `calibrate.py` has run on self-test data).
class ScoringCalibration {
  const ScoringCalibration({
    this.status = 'GOLD5_V2',
    this.temperatureVowel = 1.0,
    this.temperatureConsonant = 1.0,
    this.windowFrames = 10,
    this.contextTokens = 2,
    this.vowelSub = const <double>[-14.5, -13.0],
    this.vowelDel = const <double>[-28.0, -17.9],
    this.consonantSub = const <double>[-11.0, -4.7],
    this.noGopSentinel = 99.0,
    this.maddBeatsError = 2,
    this.maddBeatsDoubt = 1,
  });

  factory ScoringCalibration.fromJson(Map<String, Object?> j) {
    final Map<String, Object?> tau = (j['tau'] as Map<String, Object?>?) ?? const <String, Object?>{};
    final Map<String, Object?> temp = (j['temperature'] as Map<String, Object?>?) ?? const <String, Object?>{};
    List<double> pair(String k, List<double> d) {
      final Object? v = tau[k];
      return v is List ? <double>[(v[0] as num).toDouble(), (v[1] as num).toDouble()] : d;
    }

    const ScoringCalibration d = ScoringCalibration();
    return ScoringCalibration(
      status: (j['calibration_status'] as String?) ?? d.status,
      temperatureVowel: (temp['vowel'] as num?)?.toDouble() ?? d.temperatureVowel,
      temperatureConsonant: (temp['consonant'] as num?)?.toDouble() ?? d.temperatureConsonant,
      windowFrames: (j['window_frames'] as num?)?.toInt() ?? d.windowFrames,
      contextTokens: (j['context_tokens'] as num?)?.toInt() ?? d.contextTokens,
      vowelSub: pair('vowel_sub', d.vowelSub),
      vowelDel: pair('vowel_del', d.vowelDel),
      consonantSub: pair('consonant_sub', d.consonantSub),
    );
  }

  final String status;
  final double temperatureVowel;
  final double temperatureConsonant;
  final int windowFrames;
  final int contextTokens;
  final List<double> vowelSub;
  final List<double> vowelDel;
  final List<double> consonantSub;

  final double noGopSentinel;
  final int maddBeatsError;
  final int maddBeatsDoubt;
}

/// One expected word as stored in `assets/qps_reference.bin`.
/// Expected tafkheem/tarqeeq label of the phonemes of a word (from the phonetizer, merged into qps_reference.bin by scripts/merge_tafkheem.py):
/// [codes] maps an offset inside the word's phoneme string to 'M' (mofakham) or 'L' (low mofakham); every other phoneme is moraqaq ('R').
/// [crc] / [length] identify the exact phoneme string the labels were made for.
class TafkheemLabels {
  const TafkheemLabels({required this.crc, required this.length, required this.codes});

  final int crc;
  final int length;
  final Map<int, String> codes;
}

int crc32(String text) {
  int c = 0xFFFFFFFF;
  for (final int b in utf8.encode(text)) {
    c ^= b;
    for (int k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? (c >> 1) ^ 0xEDB88320 : c >> 1;
    }
  }
  return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

class ExpectedWord {
  const ExpectedWord({required this.uthmani, required this.wasl, required this.intervals, this.tafkheem, this.stop});

  /// The word's STOP form (the connected form with only its tail replaced by the stop treatment; null = same as [wasl]); used when the reciter pauses on the word.
  final String? stop;

  /// Null when the labels are missing; they are used only if [wasl] is exactly the string they were made for (see [tafkheemUsable]).
  final TafkheemLabels? tafkheem;

  bool get tafkheemUsable {
    final TafkheemLabels? t = tafkheem;
    return t != null && t.length == wasl.runes.length && t.crc == crc32(wasl);
  }

  final String uthmani;

  /// QPS of the word in continuous recitation (waqf form for the last word of an ayah).
  final String wasl;

  /// `[position inside wasl, minRun, maxRun]` for runs whose legal length varies.
  final List<List<int>> intervals;
}

class TokenEvidence {
  TokenEvidence({
    required this.p,
    required this.word,
    required this.sym,
    required this.cls,
    required this.start,
    required this.end,
    required this.free,
    required this.decoded,
  });

  final int p;
  final int word;
  final String sym;
  final String cls;
  final int start;
  final int end;
  final String free;
  final String? decoded;
  Tier tier = Tier.ok;
  double? gop;
  String? alt;
  double? lCanon;
  double? lAlt;
  Map<String, double> mass = <String, double>{};
  int? maddGot;
  List<int>? maddLegal;
  int? maddDev;
  /// Peaks (50 fps) of fatha / damma / kasra around a vowel token, for the diagnostics line of the accuracy sheet.
  List<double>? vowelPeaks;

  /// For a vowel token: the letter (QPS symbol) that carries it, so the message can say WHICH letter's harakah is wrong.
  String? carrier;

  /// Advisory tafkheem/tarqeeq note (never changes [tier]): the label the phonetizer expects ('M' heavy, 'L' low heavy, 'R' light), the class the head
  /// heard ('M' | 'R' | 'L'), its confidence in that wrong class and the strength of the expected class in the same window.
  String? tkExp;
  String? tkHeard;
  double? tkConf;
  double? tkOther;

  /// v2 tajweed event verdict ('madd', 'ghunna_ikhfa', 'qalqala', 'sukun', ...) with the evidence behind it.
  String? eventKind;
  String? eventAlt;
  double? eventMargin;
  double? eventRatio;

  /// For the developer / the "why this verdict?" sheet (they never change a verdict): the thresholds the GOP was compared with
  /// ([hard] = a certain error below it, [soft] = a doubt below it), and the tajweed event that was TESTED on this token even when it
  /// passed ([diagKind], its margin and thresholds).
  double? hard;
  double? soft;
  String? diagKind;
  double? diagMargin;
  double? diagHard;
  double? diagSoft;
}

class WordJudgement {
  WordJudgement(this.word, this.uthmani, this.tier, this.weakest, this.tokens);

  final int word;
  final String uthmani;
  final Tier tier;
  final TokenEvidence? weakest;
  final List<TokenEvidence> tokens;
}

class AyahJudgement {
  AyahJudgement({
    required this.decoded,
    required this.expected,
    required this.calibrationStatus,
    required this.level,
    required this.words,
    this.error,
  });

  final String decoded;
  final String expected;
  final String calibrationStatus;
  final SensitivityLevel level;
  final List<WordJudgement> words;
  final String? error;
}

String _tokenClass(int id) {
  if (kHarakatIds.contains(id)) {
    return 'vowel';
  }
  if (kMaddIds.contains(id)) {
    return 'madd';
  }
  if (kGhunnaIds.contains(id)) {
    return 'ghunna';
  }
  return 'consonant';
}

/// Replacement ids for GOP; `-1` = deletion. Same order as the Python reference.
List<int> alternativesFor(int tokenId) {
  if (kHarakatIds.contains(tokenId)) {
    return <int>[
      for (final int h in kHarakatIds)
        if (h != tokenId) h,
      -1,
    ];
  }
  final Set<int> out = <int>{};
  for (final List<int> g in kConfusableIds) {
    if (g.contains(tokenId)) {
      for (final int c in g) {
        if (c != tokenId) {
          out.add(c);
        }
      }
    }
  }
  return out.toList()..sort();
}

class _Gop {
  const _Gop(this.gop, this.alt, this.lCanon, this.lAlt);

  final double gop;
  final int? alt; // -1 = deletion, null = no alternative
  final double lCanon;
  final double? lAlt;
}

/// Waqf: the last word of the ayah is read with a stop (sukun), so a harakah pronounced after its last letter is an error.
/// Mirrors `_waqf_vowel` in tools/scoring_ref/scoring.py (greedy-decoded trailing vowel OR NLL(ref) - NLL(ref+vowel) > 0). No doubt tier: a weak hint must not create limbo.
const double _waqfVowelHard = 0.0;

void _waqfVowel(Float64List lpV, int frames, List<int> exp, List<int> decTokens, Map<int, List<int>> ins, List<TokenEvidence> toks) {
  final int last = exp.length - 1;
  if (last < 0 || kHarakatIds.contains(exp[last])) {
    return;
  }
  int? heard;
  for (final int j in ins[last] ?? const <int>[]) {
    if (kHarakatIds.contains(decTokens[j])) {
      heard = decTokens[j];
      break;
    }
  }
  final double base = ctcNll(lpV, kQpsClasses, 0, frames, exp);
  double margin = -double.maxFinite;
  int alt = kHarakatIds.first;
  for (final int h in kHarakatIds) {
    final double m = base - ctcNll(lpV, kQpsClasses, 0, frames, <int>[...exp, h]);
    if (m > margin) {
      margin = m;
      alt = h;
    }
  }
  if (heard == null && margin <= _waqfVowelHard) {
    return;
  }
  final TokenEvidence rec = toks[last];
  if (Tier.error.index >= rec.tier.index) {
    rec
      ..eventKind = 'waqf_vowel'
      ..eventMargin = margin
      ..eventAlt = kQpsVocab[heard ?? alt];
  }
  _raise(rec, Tier.error);
}

/// Wasl (the reciter goes on into the next ayah): the ayah-final word keeps its harakah, so only a DIFFERENT vowel than the Quranic
/// text is an error. Mirrors `_wasl_vowel` / `final_vowel` / `continue_form` in tools/scoring_ref/scoring.py (see the calibration note there).
const double _waslVowelHard = 0.0;

int _fv(int cp) {
  switch (cp) {
    case 0x064B:
    case 0x064E:
    case 0x065E:
      return 0x064E; // fatha (fathatan -> fatha)
    case 0x064C:
    case 0x064F:
    case 0x0657:
      return 0x064F; // damma
    case 0x064D:
    case 0x0650:
    case 0x0656:
      return 0x0650; // kasra
  }
  return 0;
}

/// The harakah the LAST letter of an Uthmani word carries when the reader goes on (tanween -> short vowel); null if none.
String? finalVowel(String uthmani) {
  int cur = 0;
  bool seat = false; // a fathatan was just written: the alif after it is only a seat
  for (final int ch in uthmani.runes) {
    if (_fv(ch) != 0) {
      cur = _fv(ch);
      seat = ch == 0x064B || ch == 0x065E;
    } else if (ch == 0x0627 && seat) {
      seat = false;
    } else if ((ch >= 0x0621 && ch <= 0x064A) || ch == 0x0671 || ch == 0x06E5 || ch == 0x06E6) {
      cur = 0;
      seat = false;
    } else if (ch == 0x0652 || ch == 0x06E1 || ch == 0x06DF) {
      cur = 0;
      seat = false;
    }
  }
  return cur == 0 ? null : String.fromCharCode(cur);
}

int _lastLetter(String uthmani) {
  int last = 0;
  for (final int ch in uthmani.runes) {
    if ((ch >= 0x0621 && ch <= 0x064A) || ch == 0x0671) {
      last = ch;
    }
  }
  return last;
}

/// Expected words when the reciter goes on into the next ayah: drops the stop-form tanween-fathatan alif (with its madd interval) and
/// reads a final ta marbuta as ta. Other stop/wasl differences stay (extra sounds are insertions and are not judged).
List<ExpectedWord> continueForm(List<ExpectedWord> words) {
  final ExpectedWord last = words.last;
  final String u = last.uthmani;
  final String wasl = last.wasl;
  if ((u.contains('\u064B') || u.contains('\u065E')) && wasl.endsWith('\u0627\u0627')) {
    final String nw = wasl.substring(0, wasl.length - 2);
    final int keep = nw.runes.length;
    return <ExpectedWord>[
      ...words.sublist(0, words.length - 1),
      ExpectedWord(uthmani: u, wasl: nw, intervals: <List<int>>[for (final List<int> iv in last.intervals) if (iv[0] < keep) iv]),
    ];
  }
  if (_lastLetter(u) == 0x0629 && wasl.endsWith('\u0647')) {
    return <ExpectedWord>[
      ...words.sublist(0, words.length - 1),
      ExpectedWord(uthmani: u, wasl: '${wasl.substring(0, wasl.length - 1)}\u062A', intervals: last.intervals),
    ];
  }
  return words;
}

// ---- tafkheem / tarqeeq (mirror of the 0.9.7 block in scoring.py) ---------------------------------------------------------------
// The seven istila letters are heavy in every context: a unit of one of them (and the alif right after it) is expected heavy, with or without the
// labels; every other plain consonant except ra and lam (context dependent: labels only) is expected light.
const Set<String> _tkHeavyLetters = <String>{'ص', 'ض', 'ط', 'ظ', 'خ', 'غ', 'ق'};
const Set<String> _tkContextLetters = <String>{'ر', 'ل'};
const Set<String> _tkPlainLetters = <String>{'ء', 'ب', 'ت', 'ث', 'ج', 'ح', 'خ', 'د', 'ذ', 'ر', 'ز', 'س', 'ش', 'ص', 'ض', 'ط', 'ظ', 'ع', 'غ', 'ف', 'ق', 'ك', 'ل', 'م', 'ن', 'ه', 'و', 'ي', 'ا'};
// A unit is judged only if the phoneme head heard, inside the unit's window, the unit's own letter or a letter it is CONFUSED with.
const Map<String, String> _tkFamily = <String, String>{
  'ص': 'سزش', 'س': 'صشز', 'ض': 'دظذ', 'د': 'ضتذ', 'ط': 'تد', 'ت': 'طدث', 'ظ': 'ذزض', 'ذ': 'ظزد',
  'خ': 'حك', 'ح': 'خه', 'غ': 'عق', 'ع': 'غء', 'ق': 'كءغ', 'ك': 'قخ', 'ر': 'ل', 'ل': 'ر',
};
const Set<String> _tkLightChecked = <String>{'ب', 'ت', 'ث', 'ج', 'ح', 'د', 'ذ', 'ز', 'س', 'ش', 'ع', 'ف', 'ك', 'م', 'ن', 'ه', 'ر', 'ل', 'ا'};
// the letters judged for thickening before 0.9.8; the others need a stronger proof (114:1 «الناس»: ن M 0.78 / R 0.66 on a correct reading)
const Set<String> _tkLightCore = <String>{'س', 'د', 'ت', 'ذ', 'ك', 'ح', 'ر', 'ل', 'ا'};
const double _tkStrongExt = 0.70; // 0.9.15: was 0.90 (2:17 «نارًا»: thick noon, M 0.75, nothing against it, was missed)
const double _tkExtRightOk = 0.30; // ... a spike of the REQUIRED class >= this in the same unit blocks it (114:1 «الناس»: M 0.78 with R 0.66 on a correct reading)
const double _tkCarrierOk = 0.80; // an alif after a heavy letter whose own spike is M >= this: the alif's lone light spike is a contradiction, not a verdict (2:17 «أضاءت»)
// The emphatic pairs: a heavy letter read light is heard by the phoneme head as its light partner (ط->ت ...), and the other way round.
const Map<String, String> _tkPartner = <String, String>{
  'ص': 'س', 'ض': 'د', 'ط': 'ت', 'ظ': 'ذ', 'ق': 'ك', 'س': 'ص', 'د': 'ض', 'ت': 'ط', 'ذ': 'ظ', 'ك': 'ق',
};
const double _tkStrong = 0.80; // a HEAVY letter read light: the head is least sure of the ghain / kha / qaf, so the bar is high
const double _tkStrongLight = 0.60; // a LIGHT letter read heavy: the judged units are bimodal (525 below .35, 75 above .9 of 700), the few between were thickened letters
const double _tkRightOk = 0.80; // a sure spike of the REQUIRED class inside the same unit outweighs a wrong one beside it
const int _tkErrGap = 0; // only a spike INSIDE the unit's padded span can convict it
const double _tkSureOwn = 0.90; // a heavy letter whose own spike says light with this much is an error even if the phoneme head heard another letter there
const double _tkCClass = 0.25; // DP tie-breaker: a spike of a class the unit does not expect
const double _tkCorr = 0.50; // ... or this sure AND the phoneme head heard the partner letter: error
const double _tkHold = 0.35; // weaker: a doubt (held for the full-context pass, which resolves it)
const int _tkPad = 4;
const int _tkMaxGap = 20; // frames (50 fps) a spike may lie from a unit's padded span
const double _tkCMiss = 0.5;
const double _tkCExtra = 0.5;
const int _tkSkipFrames = 12; // no unit starting within 0.24 s of the start can be an error (the first frame of a recording is confidently wrong)
const int _tkActivePad = 2;
const double _tkSpikeMin = 0.30;
const int kTafkheemClasses = 5; // columns of the model output: 4 classes + the thickening score
const int kTafkheemProbs = 4; // blank, mofakham, moraqaq, low mofakham

class _TkSpike {
  _TkSpike(this.frame, this.cls, this.prob);
  final int frame;
  final int cls;
  final double prob;
}

class _TkUnit {
  _TkUnit(this.p, this.e, this.w, this.sym, this.cls, this.code, this.lo, this.hi);
  final int p;
  final int e;
  final int w;
  final String sym;
  final String cls;
  final String? code;
  final int lo;
  final int hi;
}

int _tkGap(_TkUnit u, int f) {
  final int lo = u.lo - _tkPad;
  final int hi = u.hi + _tkPad;
  if (f >= lo && f <= hi) {
    return 0;
  }
  return f < lo ? lo - f : f - hi;
}

/// Order-preserving assignment of spikes to units (edit-distance DP). Index of the spike each unit owns, or -1.
List<int> _tkAssign(List<_TkUnit> units, List<_TkSpike> spikes) {
  final int n = units.length;
  final int m = spikes.length;
  const double inf = 1e18;
  final List<List<double>> dp = List<List<double>>.generate(n + 1, (_) => List<double>.filled(m + 1, inf));
  final List<List<int>> bt = List<List<int>>.generate(n + 1, (_) => List<int>.filled(m + 1, 0));
  dp[0][0] = 0.0;
  for (int i = 0; i <= n; i++) {
    for (int j = 0; j <= m; j++) {
      if (i == 0 && j == 0) {
        continue;
      }
      double best = inf;
      int b = 0;
      if (i > 0 && dp[i - 1][j] + _tkCMiss < best) {
        best = dp[i - 1][j] + _tkCMiss;
        b = 1;
      }
      if (j > 0 && dp[i][j - 1] + _tkCExtra < best) {
        best = dp[i][j - 1] + _tkCExtra;
        b = 2;
      }
      if (i > 0 && j > 0) {
        final int g = _tkGap(units[i - 1], spikes[j - 1].frame);
        if (g <= _tkMaxGap) {
          final String? uc = units[i - 1].code;
          final bool miss = uc != null && (spikes[j - 1].cls == 2) == (uc == 'M' || uc == 'L');
          final double c = dp[i - 1][j - 1] + 0.9 * g / _tkMaxGap + (miss ? _tkCClass : 0.0);
          if (c < best) {
            best = c;
            b = 3;
          }
        }
      }
      dp[i][j] = best;
      bt[i][j] = b;
    }
  }
  final List<int> own = List<int>.filled(n, -1);
  int i = n;
  int j = m;
  while (i > 0 || j > 0) {
    final int b = bt[i][j];
    if (b == 3) {
      own[i - 1] = j - 1;
      i--;
      j--;
    } else if (b == 1) {
      i--;
    } else {
      j--;
    }
  }
  return own;
}

/// Every UNIT of the expected phonemes (what the head emits one spike for): a letter with its vowel, a doubled letter run, a madd run.
List<_TkUnit> _tkUnits(List<int> exp, List<List<int>> spans, List<int> wmap, List<ExpectedWord> words, List<TokenEvidence> toks) {
  final Map<int, List<int>> byWord = <int, List<int>>{};
  for (int p = 0; p < wmap.length; p++) {
    byWord.putIfAbsent(wmap[p], () => <int>[]).add(p);
  }
  final List<int> order = byWord.keys.toList()..sort();
  final List<_TkUnit> units = <_TkUnit>[];
  for (final int i in order) {
    final List<int> idx = byWord[i]!;
    if (i >= words.length) {
      continue;
    }
    final List<int> runes = words[i].wasl.runes.toList();
    final List<int> pos = <int>[
      for (int q = 0; q < runes.length; q++)
        if (runes[q] != 0x20) q,
    ];
    final bool aligned = pos.length == idx.length;
    final bool labelled = aligned && words[i].tafkheemUsable;
    final Map<int, String> codes = labelled ? words[i].tafkheem!.codes : const <int, String>{};
    String? prevConsonant;
    int j = 0;
    while (j < idx.length) {
      final int p = idx[j];
      final String cls = toks[p].cls;
      final String sym = kQpsVocab[exp[p]];
      if (cls == 'vowel') {
        j++;
        continue;
      }
      int k = j;
      int e;
      if (cls == 'madd') {
        while (k + 1 < idx.length && toks[idx[k + 1]].cls == 'madd') {
          k++;
        }
        e = idx[k];
      } else {
        while (k + 1 < idx.length && (toks[idx[k + 1]].cls == 'consonant' || toks[idx[k + 1]].cls == 'ghunna') && exp[idx[k + 1]] == exp[p]) {
          k++; // a doubled letter (shadda) is ONE unit
        }
        if (k + 1 < idx.length && toks[idx[k + 1]].cls == 'vowel') {
          k++;
        }
        e = idx[k];
      }
      String? code;
      if (aligned) {
        if (labelled) {
          code = codes[pos[j]] ?? 'R';
          if (cls == 'madd' && sym != 'ا') {
            code = null;
          }
        } else if (cls == 'madd') {
          code = (sym == 'ا' && prevConsonant != null && _tkHeavyLetters.contains(prevConsonant)) ? 'M' : null;
        } else if (_tkHeavyLetters.contains(sym)) {
          code = 'M';
        } else if (_tkContextLetters.contains(sym)) {
          code = null; // heavy or light by the context: needs the labels
        } else {
          code = 'R';
        }
      }
      if (cls != 'madd') {
        prevConsonant = sym;
      }
      units.add(_TkUnit(p, e, i, sym, cls, code, 2 * spans[p][0], 2 * spans[e][1]));
      j = k + 1;
    }
  }
  return units;
}

// 0.9.10 — the PARTNER rule (mirror of _partner_confusion in scoring.py). The phoneme head's own likelihood-ratio test of a letter against its emphatic / plain partner
// (س/ص ت/ط د/ض ذ/ظ): a gop <= _tkPartnerGop against the PARTNER is a tafkheem / tarqeeq error, with no tafkheem head needed (it works in the quick window too). Measured on the owner's
// records: catches 20 of 26 error units, flags 8 of 168 partner units on 20 correct Husary / Shuraym clips x 2 chunk settings. ك/ق are left out (no error unit of the owner, 3 false flags).
const double _tkPartnerGop = 7.5;
const Map<String, String> _tkPartnerRule = <String, String>{'ص': 'س', 'ض': 'د', 'ط': 'ت', 'ظ': 'ذ', 'س': 'ص', 'د': 'ض', 'ت': 'ط', 'ذ': 'ظ'};

void _partnerConfusion(List<int> exp, List<List<int>> spans, List<int> wmap, List<TokenEvidence> toks) {
  for (int p = 0; p < toks.length; p++) {
    final TokenEvidence t = toks[p];
    final double? gop = t.gop;
    if (t.cls != 'consonant' || gop == null || (t.tier != Tier.ok && t.tier != Tier.doubt)) {
      continue;
    }
    final String sym = kQpsVocab[exp[p]];
    final String? partner = _tkPartnerRule[sym];
    if (partner == null || t.alt != partner || gop > _tkPartnerGop) {
      continue;
    }
    if (p > 0 && wmap[p - 1] == wmap[p] && exp[p - 1] == exp[p] && toks[p - 1].cls == 'consonant') {
      continue; // the second letter of a doubled one: the first one carries the verdict
    }
    if (2 * spans[p][0] < _tkSkipFrames) {
      continue;
    }
    final bool heavy = _tkHeavyLetters.contains(sym);
    final String code = heavy ? 'M' : 'R';
    final String heard = heavy ? 'R' : 'M';
    t
      ..tkExp = code
      ..tkHeard = heard
      ..tkConf = math.min(1.0, 0.5 + (_tkPartnerGop - gop) / (2 * _tkPartnerGop))
      ..tkOther = 0.0
      ..eventKind = 'tafkheem'
      ..eventMargin = gop
      ..eventAlt = '$code$heard';
    _raise(t, Tier.error);
  }
}

// 0.9.12 — a letter the phoneme head HEARS AS its voicing / emphasis neighbour (mirror of _letter_confusion in scoring.py): ذ heard as ث, ث / ز heard as ذ.
const Map<String, String> _tkLetterConfusion = <String, String>{'ذ': 'ثز', 'ث': 'ذ', 'ز': 'ذ'};
const double _tkLetterConfusionGop = 10.0;

void _letterConfusion(List<int> exp, List<TokenEvidence> toks) {
  for (int p = 0; p < toks.length; p++) {
    final TokenEvidence t = toks[p];
    if (t.cls != 'consonant' || t.free != 'sub' || (t.tier != Tier.ok && t.tier != Tier.doubt)) {
      continue;
    }
    final String? heard = t.decoded;
    if (heard == null || !(_tkLetterConfusion[kQpsVocab[exp[p]]] ?? '').contains(heard)) {
      continue;
    }
    final double? gop = t.gop;
    if (gop != null && gop > _tkLetterConfusionGop) {
      continue;
    }
    _raise(t, Tier.error);
  }
}

// 0.9.16 - THICKENING head (mirror of _emph_notes in scoring.py; scripts/train_emph_head.py): the fifth column of the tafkheem output, for the light letters the tafkheem head is deaf to.
const String _emphLetters = 'لمنف';
const double _emphError = 4.097;
const double _emphDoubt = 3.132;
const Map<String, double> _emphMedian = <String, double>{'ل': -4.917, 'م': -4.893, 'ن': -4.726, 'ف': -4.764};

void _emphNotes(List<int> exp, List<List<int>> spans, List<int> wmap, List<ExpectedWord> words, Float64List tk, int tkFrames, List<TokenEvidence> toks) {
  final List<int> at = <int>[];
  final List<String> lets = <String>[];
  final List<double> scores = <double>[];
  for (int p = 0; p < exp.length; p++) {
    final String sym = kQpsVocab[exp[p]];
    if (!_emphLetters.contains(sym) || (p > 0 && exp[p - 1] == exp[p] && wmap[p - 1] == wmap[p])) {
      continue;
    }
    if (sym == 'ل') {
      final String u = String.fromCharCodes(words[wmap[p]].uthmani.runes.where((int r) => (r >= 0x0621 && r <= 0x064A) || r == 0x0671)).replaceAll('\u0671', 'ا');
      if (u.contains('لله')) {
        continue; // the lam of Allah is legitimately heavy
      }
    }
    int q = p;
    while (q + 1 < exp.length && exp[q + 1] == exp[p] && wmap[q + 1] == wmap[p]) {
      q++;
    }
    final int v = (q + 1 < exp.length && toks[q + 1].cls == 'vowel') ? q + 1 : p;
    double sum = 0;
    int n = 0;
    for (int f = math.max(0, 2 * spans[v][0] - 1); f < math.min(tkFrames, 2 * spans[v][1] + 2); f++) {
      final double z = tk[f * kTafkheemClasses + kTafkheemProbs];
      if (z > -100) {
        sum += z;
        n++;
      }
    }
    if (n > 0) {
      at.add(p);
      lets.add(sym);
      scores.add(sum / n);
    }
  }
  for (int i = 0; i < at.length; i++) {
    final List<double> others = <double>[
      for (int j = 0; j < at.length; j++)
        if (j != i && lets[j] == lets[i]) scores[j],
    ]..sort();
    final int h = others.length ~/ 2;
    final double m = others.length >= 2 ? (others.length.isOdd ? others[h] : (others[h - 1] + others[h]) / 2) : _emphMedian[lets[i]]!;
    final double r = scores[i] - m;
    final TokenEvidence t = toks[at[i]];
    if (r <= _emphDoubt || (t.tier != Tier.ok && t.tier != Tier.doubt) || 2 * spans[at[i]][0] < _tkSkipFrames) {
      continue;
    }
    t
      ..tkExp = 'R'
      ..tkHeard = 'M'
      ..tkConf = math.min(1.0, 0.7 + math.max(0.0, r - _emphDoubt) / 10)
      ..tkOther = 0.0;
    if (r > _emphError) {
      t
        ..eventKind = 'tafkheem'
        ..eventMargin = r
        ..eventAlt = 'RM';
      _raise(t, Tier.error);
    } else {
      _raise(t, Tier.doubt);
    }
  }
}

/// [tk] = log-probs [tkFrames, 4] of the tafkheem head at 50 fps (lead dropped: the time axis of lp50).
void _tafkheemNotes(List<int> exp, List<List<int>> spans, List<int> wmap, List<ExpectedWord> words, Float64List tk, int tkFrames, List<TokenEvidence> toks,
    Float64List? lp50, int frames50) {
  const int k = kTafkheemClasses;
  final Float64List? lp = (lp50 != null && frames50 >= tkFrames) ? lp50 : null; // a local that Dart can promote to non-null
  List<int>? am50; // the phoneme head's argmax per frame
  final List<bool> active = List<bool>.filled(tkFrames, true);
  if (lp != null) {
    am50 = List<int>.filled(tkFrames, 0);
    int first = -1;
    int last = -1;
    for (int f = 0; f < tkFrames; f++) {
      int best = 0;
      for (int c = 1; c < kQpsClasses; c++) {
        if (lp[f * kQpsClasses + c] > lp[f * kQpsClasses + best]) {
          best = c;
        }
      }
      am50[f] = best;
      if (best != 0) {
        first = first < 0 ? f : first;
        last = f;
      }
    }
    if (first < 0) {
      return; // nothing was said: no evidence
    }
    final int lo = math.max(0, first - _tkActivePad);
    final int hi = math.min(tkFrames - 1, last + _tkActivePad);
    for (int f = 0; f < tkFrames; f++) {
      active[f] = f >= lo && f <= hi;
    }
  }
  // probabilities; outside the speaking span the head only echoes the silence: blank, no evidence
  final Float64List pr = Float64List(tkFrames * k);
  final List<int> am = List<int>.filled(tkFrames, 0);
  for (int f = 0; f < tkFrames; f++) {
    if (!active[f]) {
      pr[f * k] = 1.0;
      continue;
    }
    int best = 0;
    for (int c = 0; c < kTafkheemProbs; c++) {
      pr[f * k + c] = math.exp(tk[f * k + c]);
      if (pr[f * k + c] > pr[f * k + best]) {
        best = c;
      }
    }
    am[f] = best;
  }
  final List<_TkSpike> spikes = <_TkSpike>[];
  int f0 = 0;
  while (f0 < tkFrames) {
    final int c = am[f0];
    if (c == 0) {
      f0++;
      continue;
    }
    int g = f0;
    int best = f0;
    while (g < tkFrames && am[g] == c) {
      if (pr[g * k + c] > pr[best * k + c]) {
        best = g;
      }
      g++;
    }
    final double pb = pr[best * k + c];
    if (pb >= _tkSpikeMin) {
      spikes.add(_TkSpike(best, c, pb));
    }
    f0 = g;
  }
  final List<_TkUnit> units = _tkUnits(exp, spans, wmap, words, toks);
  final List<int> own = _tkAssign(units, spikes);
  final Set<int> taken = <int>{
    for (final int o in own)
      if (o >= 0) o,
  };
  for (int ui = 0; ui < units.length; ui++) {
    final _TkUnit u = units[ui];
    final String? code = u.code;
    final String sym = u.sym;
    if (code == null || !_tkPlainLetters.contains(sym)) {
      continue;
    }
    final bool heavyExpected = code == 'M' || code == 'L';
    if (!heavyExpected && !_tkLightChecked.contains(sym)) {
      continue;
    }
    final int lo = math.max(0, u.lo - 4);
    final int hi = math.min(tkFrames, u.hi + 4);
    if (hi <= lo) {
      continue;
    }
    final Set<String> heard = <String>{};
    if (am50 != null) {
      final String family = _tkFamily[sym] ?? '';
      for (int f = lo; f < hi; f++) {
        final int c = am50[f];
        if (c != 0 && _tkPlainLetters.contains(kQpsVocab[c])) {
          heard.add(kQpsVocab[c]);
        }
      }
      bool explained = heard.contains(sym);
      for (final String h in heard) {
        if (family.contains(h)) {
          explained = true;
        }
      }
      if (!explained) {
        // nothing in this window is this letter or its confusion: the alignment may have slipped - unless the head's own spike for a heavy letter sits
        // inside the unit and is sure it is light (kha heard as fa: both heads agree there is no kha)
        final int k0 = own[ui];
        if (!(heavyExpected && k0 >= 0 && _tkGap(u, spikes[k0].frame) <= _tkErrGap && pr[spikes[k0].frame * k + 2] >= _tkSureOwn)) {
          continue;
        }
      }
    }
    final String? partner = _tkPartner[sym];
    final bool corroborated = partner != null && heard.contains(partner) && (heavyExpected ? !heard.contains(sym) : true);
    // the evidence of a unit: the spike it owns, plus the SURPLUS spikes (owned by no unit) that fall inside its own padded span
    final int sk = own[ui];
    final List<int> cands = <int>[
      if (sk >= 0) sk,
      for (int j = 0; j < spikes.length; j++)
        if (!taken.contains(j) && _tkGap(u, spikes[j].frame) <= _tkErrGap) j,
    ];
    double wrong = 0;
    double right = 0;
    String? heardCode;
    bool inside = false;
    for (final int j in cands) {
      final int f = spikes[j].frame;
      final double mof = pr[f * k + 1];
      final double light = pr[f * k + 2];
      final double low = pr[f * k + 3];
      final double w = heavyExpected ? light : mof + low;
      final double r = heavyExpected ? mof + low : light;
      if (_tkGap(u, f) <= _tkErrGap) {
        inside = true;
      }
      if (w > wrong) {
        wrong = w;
        heardCode = heavyExpected ? 'R' : (mof >= low ? 'M' : 'L');
      }
      if (r > right) {
        right = r;
      }
    }
    final double bar = heavyExpected ? _tkStrong : (_tkLightCore.contains(sym) ? _tkStrongLight : _tkStrongExt);
    bool sureRight = right >= ((heavyExpected || _tkLightCore.contains(sym)) ? _tkRightOk : _tkExtRightOk);
    bool strong = inside && wrong >= bar && !sureRight;
    bool corr = inside && wrong >= _tkCorr && corroborated && !sureRight;
    // no spike at all, but the phoneme head heard the light partner of a heavy letter and not the letter itself (ط->ت): tarqeeq, as the ear hears it
    final bool silent = cands.isEmpty && heavyExpected && corroborated;
    if ((strong || corr) && u.cls == 'madd' && heavyExpected && ui > 0 && units[ui - 1].w == u.w) {
      final int kc = own[ui - 1];
      if (kc >= 0 && spikes[kc].cls == 1 && spikes[kc].prob >= _tkCarrierOk) {
        strong = false; // the carrier letter sounds heavy: the alif is a doubt (held), not an accusation
        corr = false;
        sureRight = true;
      }
    }
    final TokenEvidence t = toks[u.p];
    if (strong || corr || silent) {
      final String shown = silent ? 'R' : (heardCode ?? 'R');
      t
        ..tkExp = code
        ..tkHeard = shown
        ..tkConf = wrong
        ..tkOther = right;
      if (u.lo >= _tkSkipFrames && (t.tier == Tier.ok || t.tier == Tier.doubt)) {
        t
          ..eventKind = 'tafkheem'
          ..eventMargin = wrong
          ..eventAlt = '$code$shown';
        _raise(t, Tier.error);
      }
    } else if (wrong >= _tkHold || (cands.isEmpty && heavyExpected && partner != null && heard.contains(partner)) || (cands.isNotEmpty && wrong >= bar && (sureRight || !inside))) {
      t
        ..tkExp = code
        ..tkHeard = heardCode ?? 'R'
        ..tkConf = wrong
        ..tkOther = right;
      _raise(t, Tier.doubt); // held for the full-context pass; a full-context (decisive) pass resolves it to ok
    }
  }
}

void _waslVowel(Float64List lpV, int frames, List<int> exp, String uthmani, List<TokenEvidence> toks) {
  final String? want = finalVowel(uthmani);
  final int last = exp.length - 1;
  if (want == null || last < 0 || kHarakatIds.contains(exp[last])) {
    return;
  }
  final int wantId = kQpsVocab.indexOf(want);
  final double base = ctcNll(lpV, kQpsClasses, 0, frames, exp);
  final double right = ctcNll(lpV, kQpsClasses, 0, frames, <int>[...exp, wantId]);
  final double ref = math.min(base, right);
  double margin = -double.maxFinite;
  int alt = -1;
  for (final int h in kHarakatIds) {
    if (h == wantId) {
      continue;
    }
    final double m = ref - ctcNll(lpV, kQpsClasses, 0, frames, <int>[...exp, h]);
    if (m > margin) {
      margin = m;
      alt = h;
    }
  }
  if (alt < 0 || margin <= _waslVowelHard) {
    return;
  }
  final TokenEvidence rec = toks[last];
  if (Tier.error.index >= rec.tier.index) {
    rec
      ..eventKind = 'wasl_vowel'
      ..eventMargin = margin
      ..eventAlt = kQpsVocab[alt] + want; // heard + expected (two code points)
  }
  _raise(rec, Tier.error);
}

// 0.9.8 — the audio handed to the final judge is the whole stash of the ayah and the reciter very often goes ON into the next one. The forced alignment must explain every
// frame, so it stretched the last letters of THIS ayah over the sounds of the NEXT one (1:3: the meem of «الرحيم» pinned on the meem of «مالك»; the fatha of that meem was judged
// as the vowel of the last letter). The cost of the expected sequence over the first t frames only FALLS where a sound of it is explained, is flat through the pause and then only
// RISES with every foreign sound: the ayah ends at the plateau that follows the LAST drop. (The global minimum is wrong when the audio STARTS with the previous ayah: 109:2.)
// The last letter's own vowel belongs to the ayah (exp + one harakah that beats exp alone) - but not a vowel behind another consonant the decode hears (8:3 «ء ُ»).
// Mirrors ayah_tail_cut in scoring.py.
const double _tailTol = 2.0;
const double _tailDrop = 3.0; // a step that lowers the cost by this much explains one of the sounds
const double _tailVowelGain = 3.0;
const int _tailVowelSpan = 8; // frames behind the plateau in which that vowel is looked for
const int _tailMinTrim = 4; // frames: less than that is only silence

int _ayahTailCut(Float64List lpC, int frames, List<int> exp) {
  if (frames < 2 || exp.isEmpty) {
    return frames;
  }
  const int v = kQpsClasses;
  final Float64List nl0 = ctcPrefixNlls(lpC, v, frames, exp);
  final Float64List nl = Float64List.fromList(nl0);
  if (!kHarakatIds.contains(exp.last)) {
    for (final int h in kHarakatIds) {
      final Float64List n2 = ctcPrefixNlls(lpC, v, frames, <int>[...exp, h]);
      for (int t = 0; t < frames; t++) {
        if (n2[t] < nl[t]) {
          nl[t] = n2[t];
        }
      }
    }
  }
  double m = nl0[0];
  for (int t = 1; t < frames; t++) {
    if (nl0[t] < m) {
      m = nl0[t];
    }
  }
  if (m > 1e6) {
    return frames;
  }
  int t0 = -1; // the LAST drop, read on exp alone: a harakah appended to exp can "explain" the vowel of the NEXT word
  for (int t = 1; t < frames; t++) {
    if (nl0[t] <= nl0[t - 1] - _tailDrop) {
      t0 = t;
    }
  }
  if (t0 < 0) {
    return frames;
  }
  final ({List<int> tokens, List<List<int>> spans}) dec = greedyDecode(lpC, v, frames);
  int wall = frames; // the first OTHER consonant heard after the last letter began: its vowel is not ours
  for (int j = 0; j < dec.tokens.length; j++) {
    if (dec.spans[j][0] >= t0 + 3 && dec.tokens[j] != exp.last && _tokenClass(dec.tokens[j]) == 'consonant') {
      wall = dec.spans[j][0];
      break;
    }
  }
  int t = t0;
  while (t + 1 < frames && nl0[t + 1] <= nl0[t0] + _tailTol) {
    t++; // the plateau of exp alone (silence, a lengthened last letter)
  }
  int end = t;
  final int stop = math.min(frames, math.min(wall, t + 1 + _tailVowelSpan));
  for (int u = t + 1; u < stop; u++) {
    if (nl[u] <= nl0[t0] + _tailTol && nl0[u] - nl[u] >= _tailVowelGain) {
      end = u; // the last letter's own vowel just behind the plateau (its first frame is the weakest: no contiguity needed)
    }
  }
  return frames - (end + 1) >= _tailMinTrim ? end + 1 : frames;
}

void _buildExpected(List<ExpectedWord> words, List<int> exp, List<int> wmap, Map<int, List<int>> ivs) {
  for (int i = 0; i < words.length; i++) {
    final int base = exp.length;
    final List<int> posMap = <int>[]; // char position inside wasl -> token offset (letter names are separated by spaces)
    for (final int cp in words[i].wasl.runes) {
      posMap.add(exp.length - base);
      if (cp == 0x20) {
        continue; // 2:1, 3:1, 19:1, 20:1, 26:1, 36:1, 40:1 ...: a separator, not a sound
      }
      final int id = kQpsVocab.indexOf(String.fromCharCode(cp));
      if (id < 0) {
        throw StateError('Symbol U+${cp.toRadixString(16)} is not in the QPS alphabet.');
      }
      exp.add(id);
      wmap.add(i);
    }
    for (final List<int> iv in words[i].intervals) {
      ivs[base + posMap[iv[0]]] = <int>[iv[1], iv[2]];
    }
  }
}

// 0.9.13 — a PAUSE between two words is a STOP on the first one (mirror of pause_stops / stopped_words / apply_stops in scoring.py). The pause is read from the forced alignment
// (the gap between the last sound of word k and the first of word k+1: 27 frames on the owner's 2:49 recording, every other gap <= 6); the word is judged in its STOP form when the FIRST sound of the
// tail of its connected form (the connecting vowel) was not pronounced. A reciter who pauses but goes on pronouncing it (a breath) keeps the connected form.
const int _pauseFrames = 15; // 0.6 s at 25 fps

// 0.9.15 - a ghunna (noon / meem with shadda) held far longer than its two counts: timed in this reader's own unit (mirror of GHUNNA_* in scoring.py)
const double _ghunnaTempoFloor = 5.0; // frames per two counts: a tempo below this is noise
const double _ghunnaDoubtRatio = 9.0;
const double _ghunnaErrorRatio = 12.0;

int _stopKeep(ExpectedWord w) {
  final List<int> sf = (w.stop ?? w.wasl).runes.toList();
  final List<int> wl = w.wasl.runes.toList();
  int k = 0;
  while (k < math.min(sf.length, wl.length) && sf[k] == wl[k]) {
    k++;
  }
  return k;
}

List<int> _stoppedWords(List<ExpectedWord> words, List<int> wmap, List<List<int>> spans, EditAlignment align) {
  final Map<int, List<int>> idx = <int, List<int>>{};
  for (int p = 0; p < wmap.length; p++) {
    idx.putIfAbsent(wmap[p], () => <int>[]).add(p);
  }
  final List<int> out = <int>[];
  for (int k = 0; k < words.length - 1; k++) {
    final List<int>? cur = idx[k];
    final List<int>? next = idx[k + 1];
    if (cur == null || next == null || spans[next.first][0] - spans[cur.last][1] < _pauseFrames) {
      continue;
    }
    final String sf = words[k].stop ?? words[k].wasl;
    final int keep = _stopKeep(words[k]);
    if (sf != words[k].wasl && keep < cur.length && align.status[cur[keep]] != 'match') {
      out.add(k);
    }
  }
  return out;
}

List<ExpectedWord> _applyStops(List<ExpectedWord> words, List<int> stops) {
  final List<ExpectedWord> out = List<ExpectedWord>.of(words);
  for (final int k in stops) {
    final ExpectedWord w = words[k];
    final int keep = _stopKeep(w);
    out[k] = ExpectedWord(
      uthmani: w.uthmani,
      wasl: w.stop ?? w.wasl,
      intervals: <List<int>>[for (final List<int> iv in w.intervals) if (iv[0] < keep) iv],
      tafkheem: w.tafkheem, // unusable by itself: its crc is of the connected form
    );
  }
  return out;
}

AyahJudgement judgeAyah(
  Float64List logits,
  int frames,
  List<ExpectedWord> words, {
  ScoringCalibration cal = const ScoringCalibration(),
  SensitivityLevel level = SensitivityLevel.balanced,
  Float64List? lp50,
  int frames50 = 0,
  bool ayahEnd = true,
  bool continues = false,
  bool tajweed = true,
  bool decisive = false,
  double tempo = 1.0,
  Float64List? tk50,
  int tkFrames = 0,
  Float64List? tkLp50,
}) {
  // tk50 / tkFrames: the tafkheem head at 50 fps (see _tafkheemNotes); null = no tafkheem notes.
  // decisive: no doubt tier (a doubt token is resolved to ok by resolveDoubts; only certain errors colour a word). ayahEnd: the last word of `words` ends the ayah (false for the live prefix of an unfinished ayah). continues: the reciter went on
  // into the next ayah (wasl). tajweed: false = the RULES of tajweed are not judged (madd lengths, ghunna, ikhfa / idgham / iqlab, qalqala); every letter, every harakah, the written shadda, a vowel on a sukun letter, a vanished madd letter, the final vowel and repeated words stay judged (the user's checkbox). Mirrors judge_ayah in scoring.py.
  if (ayahEnd && continues && words.isNotEmpty) {
    words = continueForm(words);
  }
  const int v = kQpsClasses;
  final Float64List lpV = logSoftmax(logits, v, cal.temperatureVowel);
  final Float64List lpC = logSoftmax(logits, v, cal.temperatureConsonant);

  // expected sequence
  final List<int> exp = <int>[];
  final List<int> wmap = <int>[];
  final Map<int, List<int>> ivs = <int, List<int>>{};
  _buildExpected(words, exp, wmap, ivs);

  final int framesFull = frames;
  if (ayahEnd) {
    final int cut = _ayahTailCut(lpC, frames, exp);
    if (cut < frames) {
      // the next ayah's sounds (or anything else after this one) are not judged with it
      frames = cut;
      frames50 = math.min(frames50, 2 * cut);
      tkFrames = math.min(tkFrames, 2 * cut);
    }
  }
  if (tajweed && words.length > 1) {
    final List<List<int>>? sp0 = viterbiSpans(lpC, v, frames, exp);
    if (sp0 != null) {
      final List<int> stops = _stoppedWords(words, wmap, sp0, editAlign(exp, greedyDecode(lpC, v, frames).tokens));
      if (stops.isNotEmpty) {
        words = _applyStops(words, stops);
        exp.clear();
        wmap.clear();
        ivs.clear();
        _buildExpected(words, exp, wmap, ivs);
      }
    }
  }
  final ({List<int> tokens, List<List<int>> spans}) dec = greedyDecode(lpC, v, frames);
  final List<List<int>>? spans = viterbiSpans(lpC, v, frames, exp);
  if (spans == null) {
    return AyahJudgement(
      decoded: '',
      expected: '',
      calibrationStatus: cal.status,
      level: level,
      words: const <WordJudgement>[],
      error: 'audio too short for the expected sequence',
    );
  }
  final EditAlignment align = editAlign(exp, dec.tokens);
  final _LevelShift shift = _levels[level]!;

  final Float64List? lp50v = lp50 == null ? null : logSoftmax(lp50, v, 1.0);
  List<int> dec50 = <int>[];
  EditAlignment? align50;
  if (lp50v != null) {
    dec50 = <int>[for (final (int, int) e in _emissions50(lp50v, frames50)) e.$2];
    align50 = editAlign(exp, dec50);
  }
  final List<TokenEvidence> toks = <TokenEvidence>[];
  for (int p = 0; p < exp.length; p++) {
    final String ch = kQpsVocab[exp[p]];
    final String cls = _tokenClass(exp[p]);
    final int dj = align.decodedIndex[p];
    final TokenEvidence rec = TokenEvidence(
      p: p,
      word: wmap[p],
      sym: ch,
      cls: cls,
      start: spans[p][0],
      end: spans[p][1],
      free: align.status[p],
      decoded: dj >= 0 ? kQpsVocab[dec.tokens[dj]] : null,
    );
    if (cls == 'vowel') {
      rec.carrier = _carrierOf(exp, wmap, p);
    }
    if (cls == 'vowel' || cls == 'consonant') {
      final Float64List lp = cls == 'vowel' ? lpV : lpC;
      final _Gop g = _localGop(lp, frames, exp, p, spans[p], cal);
      final List<int> sibs =
          cls == 'vowel' ? kHarakatIds : alternativesFor(exp[p]);
      rec
        ..gop = g.gop
        ..alt = g.alt == null ? null : (g.alt! < 0 ? '∅' : kQpsVocab[g.alt!])
        ..lCanon = g.lCanon
        ..lAlt = g.lAlt;
      final int lo = spans[p][0] - 1 < 0 ? 0 : spans[p][0] - 1;
      final int hi = spans[p][1] + 1 > frames ? frames : spans[p][1] + 1;
      for (final int s in sibs) {
        rec.mass[kQpsVocab[s]] = lseColumn(lp, v, lo, hi, s);
      }
      List<double> tau = cls == 'vowel' ? cal.vowelSub : cal.consonantSub;
      if (cls == 'vowel' && rec.alt == '∅') {
        tau = cal.vowelDel;
      }
      final double hard = tau[0] + shift.hard;
      final double soft = tau[1] + shift.soft;
      final bool disagree = rec.free != 'match';
      final bool geminateTail = p > 0 && exp[p - 1] == exp[p];
      rec
        ..hard = hard
        ..soft = soft;
      if (geminateTail) {
        rec
          ..gop = null
          ..tier = Tier.ok;
      } else if (disagree && g.gop < hard) {
        rec.tier = Tier.error;
      } else if (g.gop < soft) {
        rec.tier = Tier.doubt;
      }
      if (cls == 'vowel' && lp50v != null && align50 != null && !geminateTail) {
        _vowelPresence(rec, lp50v, frames50, exp, spans, p, wmap, align50, dec50);
      }
    }
    toks.add(rec);
  }

  final double speechSec = (spans.last[1] - spans.first[0]) / 25.0 / (tempo < 1e-6 ? 1e-6 : tempo);
  final double rate = speechSec > 0 ? exp.length / speechSec : double.infinity; // sounds/s of REAL speech
  // tajweed=false drops only the RULES; the shadda that is WRITTEN is tashkeel, so its words are judged anyway.
  final Set<int> writtenShadda = <int>{
    for (int i = 0; i < words.length; i++)
      if (words[i].uthmani.contains('\u0651')) i,
  };
  final Set<int> tanweenWords = <int>{
    for (int i = 0; i < words.length; i++)
      if (words[i].uthmani.contains('\u064b') || words[i].uthmani.contains('\u064c') || words[i].uthmani.contains('\u064d')) i,
  };
  _tajweedEvents(lpC, frames, exp, spans, ivs, toks, shift, lp50v, frames50, rate: rate, rules: tajweed, writtenShadda: writtenShadda, tanweenWords: tanweenWords);
  if (ayahEnd) {
    if (continues) {
      _waslVowel(lpV, frames, exp, words.last.uthmani, toks);
    } else {
      _waqfVowel(lpV, frames, exp, dec.tokens, align.insertions, toks);
    }
  }

  // a word said twice IS what follows the ayah's end: it is judged on the whole audio
  _repeatedWords(exp, wmap, framesFull == frames ? dec.tokens : greedyDecode(lpC, v, framesFull).tokens, toks);
  if (tajweed) {
    _partnerConfusion(exp, spans, wmap, toks);
    _letterConfusion(exp, toks);
  }
  if (tk50 != null && tkFrames > 0) {
    // tkLp50 = the phoneme stream of the SAME pass as tk50 (the full-context pass); without it the committed chunks' stream is used
    _tafkheemNotes(exp, spans, wmap, words, tk50, tkFrames, toks, tkLp50 ?? lp50, tkLp50 != null ? tkFrames : frames50);
    if (tajweed) {
      _emphNotes(exp, spans, wmap, words, tk50, tkFrames, toks);
    }
  }
  if (decisive) {
    resolveDoubts(toks);
  }
  final List<WordJudgement> out = <WordJudgement>[];
  for (int i = 0; i < words.length; i++) {
    final List<TokenEvidence> ts = <TokenEvidence>[
      for (final TokenEvidence t in toks)
        if (t.word == i) t,
    ];
    Tier worst = Tier.ok;
    TokenEvidence? weakest;
    for (final TokenEvidence t in ts) {
      if (t.tier.index > worst.index) {
        worst = t.tier;
      }
      if (t.gop != null && (weakest == null || t.gop! < weakest.gop!)) {
        weakest = t;
      }
    }
    if (decisive && worst == Tier.doubt) {
      worst = Tier.ok;
    }
    out.add(WordJudgement(i, words[i].uthmani, worst, weakest, ts));
  }
  return AyahJudgement(
    decoded: dec.tokens.map((int i) => kQpsVocab[i]).join(),
    expected: exp.map((int i) => kQpsVocab[i]).join(),
    calibrationStatus: cal.status,
    level: level,
    words: out,
  );
}


/// The letter that carries the vowel at token [p]: nearest earlier consonant/ghunna token of the SAME word (null if none). Mirror of `_carrier`.
String? _carrierOf(List<int> exp, List<int> wmap, int p) {
  for (int j = p - 1; j >= 0; j--) {
    if (wmap[j] != wmap[p]) {
      return null;
    }
    final String c = _tokenClass(exp[j]);
    if (c == 'consonant' || c == 'ghunna') {
      return kQpsVocab[exp[j]];
    }
  }
  return null;
}

/// Decisive policy (0.9.2), mirror of `resolve_doubts` in scoring.py: a doubt is never shown. On the gold set every kind of doubt had
/// precision <= 40% (vowel doubts: 1 true of 51), so a doubt token is resolved to ok; every certain error stays an error.
void resolveDoubts(List<TokenEvidence> toks) {
  for (final TokenEvidence t in toks) {
    if (t.tier == Tier.doubt) {
      t.tier = Tier.ok;
    }
  }
}

// ---- v2 tajweed events: literal mirror of scoring.py `_tajweed_events` --------------------------------------------
const Map<String, List<double?>> _eventTau = <String, List<double?>>{
  'nasal_plain': <double?>[-16.0, -1.4],
  'ghunna_ikhfa': <double?>[-16.0, 1.0],
  'iqlab_shafawi': <double?>[-13.0, 0.0],
  'ghunna_shadda': <double?>[-26.0, -7.7],
  'shadda_idgham': <double?>[-16.0, -2.1],
  'qalqala': <double?>[-11.0, 0.0],
  'sukun': <double?>[-32.0, -6.4],
};

String _eventKind(List<int> seq, int p, int q) {
  final int ch = seq[p];
  final int n = q - p + 1;
  if (kHarakatIds.contains(ch)) {
    return 'vowel';
  }
  if (kMaddIds.contains(ch)) {
    return 'madd';
  }
  if (ch == 38) {
    return 'qalqala';
  }
  if (ch == 39) {
    return 'ghunna_ikhfa';
  }
  if (ch == 40) {
    return 'iqlab_shafawi';
  }
  final bool nasal = ch == 24 || ch == 25;
  if (nasal && n >= 3) {
    return 'ghunna_shadda';
  }
  if (n >= 2) {
    return 'shadda_idgham';
  }
  if (nasal) {
    return 'nasal_plain';
  }
  return 'consonant';
}

List<(String, List<int>)> _eventAlts(List<int> seq, int p, int q, String kind) {
  final int ch = seq[p];
  final int n = q - p + 1;
  List<int> rep(int sym, int count) => List<int>.filled(count < 1 ? 1 : count, sym);
  switch (kind) {
    case 'qalqala':
      return <(String, List<int>)>[('delete', <int>[])];
    case 'ghunna_ikhfa':
      return <(String, List<int>)>[('izhar_n', <int>[25]), ('delete', <int>[]), ('short', rep(39, n - 1)), ('long', rep(39, n + 1))];
    case 'iqlab_shafawi':
      return <(String, List<int>)>[('izhar_n', <int>[25]), ('izhar_m', <int>[24]), ('ikhfa_n', rep(39, 3)), ('delete', <int>[])];
    case 'ghunna_shadda':
      return <(String, List<int>)>[('short2', rep(ch, n - 2)), ('short1', rep(ch, n - 1)), ('long', rep(ch, n + 1))];
    case 'shadda_idgham':
      return <(String, List<int>)>[('single', <int>[ch]), ('long', rep(ch, n + 1))];
    case 'nasal_plain':
      return <(String, List<int>)>[('ikhfa_ghunna', rep(39, 3)), ('doubled', <int>[ch, ch])];
    case 'sukun':
      return <(String, List<int>)>[for (final int h in kHarakatIds) ('+${kQpsVocab[h]}', <int>[ch, h])];
  }
  return const <(String, List<int>)>[];
}

(double, String?) _eventMargin(
    Float64List lp, int frames, List<int> seq, List<List<int>> spans, int p, int q, List<(String, List<int>)> alts) {
  const int v = kQpsClasses;
  const int k = 3;
  const int w = 10;
  final int a = p - k < 0 ? 0 : p - k;
  final int b = q + 1 + k > seq.length ? seq.length : q + 1 + k;
  final int lo = spans[a][0] - w < 0 ? 0 : spans[a][0] - w;
  final int hi = spans[b - 1][1] + w > frames ? frames : spans[b - 1][1] + w;
  final double canon = ctcNll(lp, v, lo, hi, seq.sublist(a, b));
  double best = double.infinity;
  String? name;
  for (final (String, List<int>) alt in alts) {
    final List<int> local = <int>[...seq.sublist(a, p), ...alt.$2, ...seq.sublist(q + 1, b)];
    final double val = ctcNll(lp, v, lo, hi, local);
    if (val - canon < best) {
      best = val - canon;
      name = alt.$1;
    }
  }
  return (best, name);
}

/// Madd tier from the timing ratio (2.0 == two counts). Only gross violations are errors (spike timing is noisy).
Tier judgeMaddRatio(double r, int lo, int hi) {
  if (lo >= 4) {
    if (r < 3.3) {
      return Tier.error;
    }
    if (r < 4.5) {
      return Tier.doubt;
    }
    return Tier.ok;
  }
  if (r < 1.2) {
    return Tier.doubt;
  }
  if (hi <= 2) {
    if (r > 12.0) { // word-final madd before a pause inflates r
      return Tier.error;
    }
    if (r > 7.0) {
      return Tier.doubt;
    }
  }
  return Tier.ok;
}

// Vowels from the 50 fps output (mirror of scoring.py `_vowel_presence`).
const double _vowelSubC = 0.60; // competing vowel dominates ...
const double _vowelSubE = 0.08; // ... while the expected one is (almost) absent -> error
const double _vowelSubConfirm = 0.15; // a decoded vowel substitution needs the expected vowel to be (almost) absent too
const double _vowelDoubtC = 0.30; // a competing vowel is clearly present (tilted / mixed vowel) -> doubt

void _vowelPresence(TokenEvidence rec, Float64List lp50, int frames50, List<int> exp, List<List<int>> spans, int p, List<int> wmap,
    EditAlignment align50, List<int> dec50) {
  const int v = kQpsClasses;
  final String ch = rec.sym;
  int dprev = -1;
  for (int j = p - 1; j >= 0; j--) {
    if (align50.decodedIndex[j] >= 0) {
      dprev = align50.decodedIndex[j];
      break;
    }
  }
  final List<String> gv = <String>[];
  int k = dprev + 1;
  while (k < dec50.length && kHarakatIds.contains(dec50[k])) {
    gv.add(kQpsVocab[dec50[k]]);
    k++;
  }
  final String status = gv.contains(ch) ? 'match' : (gv.isNotEmpty ? 'sub' : 'del');
  String? dsym;
  for (final String h in gv) {
    if (h != ch) {
      dsym = h;
      break;
    }
  }
  final int a = spans[p][0] * 2 - 4 < 0 ? 0 : spans[p][0] * 2 - 4;
  final int b = 2 * spans[p][1] + 4 > frames50 - 1 ? frames50 - 1 : 2 * spans[p][1] + 4;
  final List<double> pk = <double>[];
  for (final int h in kHarakatIds) {
    double m = 0;
    for (int f = a; f <= b; f++) {
      final double pr = math.exp(lp50[f * v + h]);
      if (pr > m) {
        m = pr;
      }
    }
    pk.add(m);
  }
  final double e = pk[kHarakatIds.indexOf(exp[p])];
  int ci = -1;
  double c = -1;
  for (int i = 0; i < kHarakatIds.length; i++) {
    if (kHarakatIds[i] != exp[p] && pk[i] > c) {
      c = pk[i];
      ci = i;
    }
  }
  final String comp = kQpsVocab[kHarakatIds[ci]];
  bool wordFinal = true;
  for (int j = p + 1; j < exp.length; j++) {
    if (wmap[j] == wmap[p] && !'اۦۥـ'.contains(kQpsVocab[exp[j]])) {
      wordFinal = false;
      break;
    }
  }
  Tier tier = Tier.ok;
  String alt = '∅';
  if (status == 'sub') {
    tier = e <= _vowelSubConfirm ? Tier.error : Tier.doubt;
    alt = dsym ?? '∅';
  } else if (status == 'del' && !wordFinal) {
    tier = Tier.doubt;
  }
  if (c >= _vowelSubC && e <= _vowelSubE) {
    // The window comes from the forced alignment, which slips when an earlier sound was not heard (see scoring.py): a dominating
    // competitor is an error only if the greedy decode itself read another vowel here; otherwise it is a doubt.
    tier = status == 'sub' ? Tier.error : Tier.doubt;
    alt = comp;
  } else if (c >= _vowelDoubtC && tier == Tier.ok) {
    tier = Tier.doubt;
    alt = comp;
  }
  rec
    ..vowelPeaks = pk
    ..gop = math.log(e + 1e-4) - math.log(c + 1e-4)
    ..alt = alt
    ..tier = tier;
}

// ---- evidence read straight from the student's 50 fps output (mirror of scoring.py) ---------------------------------------
// The student writes every madd count as its own spike and the qalqala / ghunna / mim-ikhfa sounds as their own symbols.
const Map<String, String> _presenceKinds = <String, String>{'ڇ': 'qalqala', '۾': 'iqlab_shafawi', 'ں': 'ghunna_ikhfa'};
const double _presenceError = 0.03; // peak posterior of the expected sound below this -> the sound is missing
const double _presenceDoubt = 0.45;
// Izhar halqi (mirror of scoring.py IZHAR_*): a SUKUN noon (not tanween) before a throat letter must be heard plainly.
const Set<String> _izharHalq = <String>{'ء', 'ه', 'ع', 'ح', 'غ', 'خ'};
const double _izharPresence = 0.5; // peak posterior of the noon below this -> error (hidden / missing); correct readings peak >= 0.999
const double _maddZeroMaxRate = 14.0; // real sounds/s above which a vanished alif is normal (sheikh's mushaf-al-hadr 28-38)
const double _maddZeroPeak = 0.05; // owner "ما"->"مَ" 0.000; a correct tartil "إلّا" 0.301
const int _repeatMinCons = 2;
const int _maddPauseGap = 24; // 50 fps frames (0.48 s) of silence after the madd: a stop, where 4-6 counts are legal

List<(int, int)> _emissions50(Float64List lp50, int frames50) {
  const int v = kQpsClasses;
  final List<(int, int)> out = <(int, int)>[];
  int prev = 0;
  for (int t = 0; t < frames50; t++) {
    int best = 0;
    double bv = lp50[t * v];
    for (int c = 1; c < v; c++) {
      if (lp50[t * v + c] > bv) {
        bv = lp50[t * v + c];
        best = c;
      }
    }
    if (best != prev && best != 0) {
      out.add((t, best));
    }
    prev = best;
  }
  return out;
}

/// Madd tier from the decoded symbol count n (one per count) and the legal range; [pausal] = the reciter stops after it.
Tier judgeMaddCount(int n, int lo, int hi, bool pausal, [bool alif = true]) {
  if (lo >= 4) {
    if (n <= 2) {
      return Tier.error;
    }
    if (n == 3 && lo >= 6) {
      return Tier.doubt;
    }
    return Tier.ok;
  }
  if (n <= 1) {
    return Tier.doubt;
  }
  if (hi <= 2) {
    if (pausal) {
      return n > 6 ? Tier.doubt : Tier.ok;
    }
    if (n >= 4) { // 2 counts stretched to 4+ (owner recording 1:2)
      return alif ? Tier.error : Tier.doubt;
    }
  }
  return Tier.ok;
}

List<String> _collapseSyms(Iterable<String> seq) {
  final List<String> out = <String>[];
  for (final String c in seq) {
    if (out.isEmpty || out.last != c) {
      out.add(c);
    }
  }
  return out;
}

List<String> _skel(Iterable<int> ids) => _collapseSyms(<String>[
      for (final int id in ids)
        if (_tokenClass(id) == 'consonant' || _tokenClass(id) == 'ghunna') ((kQpsVocab[id] == 'ں' || kQpsVocab[id] == 'ۜ') ? 'ن' : kQpsVocab[id]),
    ]);

bool _hasSeq(List<String> seq, List<String> f) {
  for (int k = 0; k + f.length <= seq.length; k++) {
    bool ok = true;
    for (int i = 0; i < f.length; i++) {
      if (seq[k + i] != f[i]) {
        ok = false;
        break;
      }
    }
    if (ok) {
      return true;
    }
  }
  return false;
}

/// Repeated word: the greedy-decode consonant skeleton holds a word's skeleton twice in a row (W W, W ء W, or W[:-1]+W when the boundary
/// merges) while the text has no such pattern. Mirrors _repeated_words in scoring.py.
void _repeatedWords(List<int> exp, List<int> wmap, List<int> dec, List<TokenEvidence> toks) {
  if (wmap.isEmpty) {
    return;
  }
  final int nw = wmap.last + 1;
  final List<String> dsk = _skel(dec);
  final List<String> refsk = _skel(exp);
  final List<List<String>> refWords = <List<String>>[
    for (int w = 0; w < nw; w++) _skel(<int>[for (int j = 0; j < exp.length; j++) if (wmap[j] == w) exp[j]]),
  ];
  for (int w = 0; w < nw; w++) {
    final List<String> wd = refWords[w];
    if (wd.length < _repeatMinCons) {
      continue;
    }
    if ((w + 1 < nw && refWords[w + 1].join() == wd.join()) || (w > 0 && refWords[w - 1].join() == wd.join())) {
      continue;
    }
    if (wd.length == 2 && ('من'.contains(wd[0]) || 'من'.contains(wd[1]))) {
      continue;
    }
    final List<List<String>> forms = <List<String>>[
      <String>[...wd, ...wd],
      <String>[...wd, 'ء', ...wd],
      if (wd.last == wd.first) <String>[...wd.sublist(0, wd.length - 1), ...wd],
    ];
    if (forms.any((List<String> f) => _hasSeq(refsk, f))) {
      continue;
    }
    if (forms.any((List<String> f) => _hasSeq(dsk, f))) {
      final int first = wmap.indexOf(w);
      toks[first]
        ..eventKind = 'repeat'
        ..eventAlt = wd.join();
      _raise(toks[first], Tier.error);
    }
  }
}

void _raise(TokenEvidence rec, Tier t) {
  if (t.index > rec.tier.index) {
    rec.tier = t;
  }
}

/// [rules] = false keeps only what is tashkeel / letters: a vowel on a sukun letter, a madd letter that vanished completely, and the
/// doubling of a letter that carries a WRITTEN shadda ([writtenShadda] = the words that have one). The madd lengths, ghunna,
/// ikhfa / idgham / iqlab and qalqala are skipped. Mirrors _tajweed_events in scoring.py.
void _tajweedEvents(Float64List lp, int frames, List<int> exp, List<List<int>> spans, Map<int, List<int>> ivs,
    List<TokenEvidence> toks, _LevelShift shift, Float64List? lp50, int frames50, {double rate = 0.0, bool rules = true, Set<int> writtenShadda = const <int>{}, Set<int> tanweenWords = const <int>{}}) {
  const int v50 = kQpsClasses;
  final List<(int, int)>? em50 = lp50 == null ? null : _emissions50(lp50, frames50);
  final List<(int, int)> runs = <(int, int)>[];
  int s0 = 0;
  while (s0 < exp.length) {
    int q = s0;
    while (q + 1 < exp.length && exp[q + 1] == exp[s0]) {
      q++;
    }
    runs.add((s0, q));
    s0 = q + 1;
  }
  // tempo: median frames from a fixed 2-count madd to the next token
  final List<int> ds = <int>[];
  for (final (int, int) r in runs) {
    final List<int> iv = ivs[r.$1] ?? <int>[2, 2];
    if (kMaddIds.contains(exp[r.$1]) && r.$2 - r.$1 + 1 == 2 && iv[0] == 2 && iv[1] == 2 && r.$2 + 1 < exp.length) {
      ds.add(spans[r.$2 + 1][0] - spans[r.$1][0]);
    }
  }
  double? tempo;
  if (ds.length >= 2) {
    ds.sort();
    final int m = ds.length ~/ 2;
    tempo = ds.length.isOdd ? ds[m].toDouble() : (ds[m - 1] + ds[m]) / 2.0;
  }
  for (final (int, int) r in runs) {
    final int p = r.$1;
    final int q = r.$2;
    final String kind = _eventKind(exp, p, q);
    final TokenEvidence rec = toks[p];
    if (kind == 'madd' && lp50 != null && em50 != null) {
      final List<int> iv = ivs[p] ?? <int>[q - p + 1, q - p + 1];
      final int a = spans[p][0] * 2 - 6 < 0 ? 0 : spans[p][0] * 2 - 6;
      final int b = q + 1 < exp.length ? 2 * spans[q + 1][0] + 2 : frames50 - 1;
      final List<int> mine = <int>[
        for (final (int, int) e in em50)
          if (e.$1 >= a && e.$1 <= b && e.$2 == exp[p]) e.$1,
      ];
      if (mine.isEmpty) {
        // no madd symbol at all in this madd's window (owner "ما" read as "مَ"); error only when the alif posterior is also ~0
        if (iv[0] <= 2 && iv[1] <= 2 && q + 1 < exp.length && kQpsVocab[exp[p]] == 'ا') {
          final int zb = b > frames50 - 1 ? frames50 - 1 : b;
          double zpk = 0;
          for (int f = a; f <= zb; f++) {
            final double pr = math.exp(lp50[f * v50 + exp[p]]);
            if (pr > zpk) {
              zpk = pr;
            }
          }
          rec
            ..maddLegal = <int>[iv[0], iv[1]]
            ..eventKind = 'madd'
            ..eventRatio = 0.0;
          if (zpk < _maddZeroPeak && rate <= _maddZeroMaxRate) {
            _raise(rec, Tier.error);
          }
        }
        continue;
      }
      if (!rules) {
        continue; // only the length of the madd is a rule
      }
      int gap = 999;
      for (final (int, int) e in em50) {
        if (e.$1 > mine.last) {
          gap = e.$1 - mine.last;
          break;
        }
      }
      final bool pausal = q + 1 >= exp.length || gap >= _maddPauseGap;
      final int n = mine.length;
      final Tier t = judgeMaddCount(n, iv[0], iv[1], pausal, kQpsVocab[exp[p]] == 'ا');
      rec
        ..maddLegal = <int>[iv[0], iv[1]]
        ..eventKind = 'madd'
        ..eventRatio = n.toDouble();
      _raise(rec, t);
      continue;
    }
    if (kind == 'madd') {
      if (!rules || tempo == null || q + 1 >= exp.length) {
        continue;
      }
      final int d = spans[q + 1][0] - spans[p][0];
      final double ratio = d / tempo * 2.0;
      final List<int> iv = ivs[p] ?? <int>[q - p + 1, q - p + 1];
      final Tier t = judgeMaddRatio(ratio, iv[0], iv[1]);
      rec
        ..maddLegal = <int>[iv[0], iv[1]]
        ..eventKind = 'madd'
        ..eventRatio = ratio;
      _raise(rec, t);
      continue;
    }
    if ((kind == 'consonant' || kind == 'nasal_plain') &&
        q == p &&
        p + 1 < exp.length &&
        !kHarakatIds.contains(exp[p + 1]) &&
        !kMaddIds.contains(exp[p + 1])) {
      final (double, String?) m = _eventMargin(lp, frames, exp, spans, p, q, _eventAlts(exp, p, q, 'sukun'));
      final List<double?> tau = _eventTau['sukun']!;
      final Tier t = m.$1 < tau[0]! + shift.hard ? Tier.error : (m.$1 < tau[1]! + shift.soft ? Tier.doubt : Tier.ok);
      if (t.index > Tier.ok.index && t.index >= rec.tier.index) {
        rec
          ..eventKind = 'sukun'
          ..eventMargin = m.$1
          ..eventAlt = m.$2;
      }
      _raise(rec, t);
    }
    if (rules &&
        lp50 != null &&
        kind == 'nasal_plain' &&
        kQpsVocab[exp[p]] == 'ن' &&
        q == p &&
        p + 1 < exp.length &&
        _izharHalq.contains(kQpsVocab[exp[p + 1]]) &&
        !tanweenWords.contains(rec.word)) {
      final int a = spans[p][0] * 2 - 6 < 0 ? 0 : spans[p][0] * 2 - 6;
      final int b = 2 * spans[q][1] + 6 > frames50 - 1 ? frames50 - 1 : 2 * spans[q][1] + 6;
      double peak = 0;
      for (int f = a; f <= b; f++) {
        final double pr = math.exp(lp50[f * v50 + exp[p]]);
        if (pr > peak) {
          peak = pr;
        }
      }
      if (peak < _izharPresence) {
        rec
          ..eventKind = 'nasal_plain'
          ..eventMargin = peak
          ..eventAlt = 'absent';
        _raise(rec, Tier.error);
        continue; // presence replaces the margin test when the noon is not there
      }
    }
    if (rules && lp50 != null && _presenceKinds.containsKey(kQpsVocab[exp[p]])) {
      final String sym = kQpsVocab[exp[p]];
      final int a = spans[p][0] * 2 - 6 < 0 ? 0 : spans[p][0] * 2 - 6;
      final int b = 2 * spans[q][1] + 6 > frames50 - 1 ? frames50 - 1 : 2 * spans[q][1] + 6;
      double peak = 0;
      for (int f = a; f <= b; f++) {
        final double pr = math.exp(lp50[f * v50 + exp[p]]);
        if (pr > peak) {
          peak = pr;
        }
      }
      final Tier t = peak < _presenceError ? Tier.error : (peak < _presenceDoubt ? Tier.doubt : Tier.ok);
      if (t.index > Tier.ok.index && t.index >= rec.tier.index) {
        rec
          ..eventKind = _presenceKinds[sym]
          ..eventMargin = peak
          ..eventAlt = 'absent';
      }
      _raise(rec, t);
      if (sym == 'ڇ' || sym == '۾') continue; // presence replaces the margin test for these two sounds
    }
    final List<double?>? tau = _eventTau[kind];
    if (tau != null && (rules || ((kind == 'shadda_idgham' || kind == 'ghunna_shadda') && writtenShadda.contains(rec.word)))) {
      final (double, String?) m = _eventMargin(lp, frames, exp, spans, p, q, _eventAlts(exp, p, q, kind));
      Tier t = Tier.ok;
      if (tau[0] != null && m.$1 < tau[0]! + shift.hard) {
        t = Tier.error;
      } else if (m.$1 < tau[1]! + shift.soft) {
        t = Tier.doubt;
      }
      rec
        ..diagKind = kind
        ..diagMargin = m.$1
        ..diagHard = tau[0] == null ? null : tau[0]! + shift.hard
        ..diagSoft = tau[1]! + shift.soft;
      if (t.index > Tier.ok.index && t.index >= rec.tier.index) {
        rec
          ..eventKind = kind
          ..eventMargin = m.$1
          ..eventAlt = m.$2;
      }
      _raise(rec, t);
    }
    if (rules && kind == 'ghunna_shadda' && tempo != null && q + 1 < exp.length) {
      final double r = (spans[q + 1][0] - spans[p][0]) / math.max(tempo, _ghunnaTempoFloor) * 2.0;
      if (r > _ghunnaErrorRatio) {
        rec
          ..eventKind = 'ghunna_shadda'
          ..eventMargin = r
          ..eventAlt = 'long'
          ..eventRatio = r;
        _raise(rec, Tier.error);
      } else if (r > _ghunnaDoubtRatio) {
        _raise(rec, Tier.doubt);
      }
    }
  }
}

_Gop _localGop(Float64List lp, int frames, List<int> seq, int p, List<int> span, ScoringCalibration cal) {
  const int v = kQpsClasses;
  final int w = cal.windowFrames;
  final int k = cal.contextTokens;
  final int lo = span[0] - w < 0 ? 0 : span[0] - w;
  final int hi = span[1] + w > frames ? frames : span[1] + w;
  final int a = p - k < 0 ? 0 : p - k;
  final int b = p + k + 1 > seq.length ? seq.length : p + k + 1;
  final List<int> sub = seq.sublist(a, b);
  final int q = p - a;
  final double lc = ctcNll(lp, v, lo, hi, sub);
  final List<int> alts = alternativesFor(seq[p]);
  if (alts.isEmpty) {
    return _Gop(cal.noGopSentinel, null, lc, null);
  }
  double best = double.infinity;
  int? bid;
  double? bl;
  for (final int alt in alts) {
    final List<int> s2 = <int>[...sub.sublist(0, q), if (alt >= 0) alt, ...sub.sublist(q + 1)];
    final double la = ctcNll(lp, v, lo, hi, s2);
    if (la - lc < best) {
      best = la - lc;
      bid = alt;
      bl = la;
    }
  }
  return _Gop(best, bid, lc, bl);
}
