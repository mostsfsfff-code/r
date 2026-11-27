import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../core/audio_engine/audio_capture_service.dart';
import '../../core/audio_engine/evaluation_mode.dart';
import '../../core/audio_engine/muaalem/muaalem_engine.dart';
import '../../core/audio_engine/sfx_service.dart';
import '../../core/audio_engine/scoring/scoring_engine.dart';
import '../../core/database/models.dart';
import '../../core/database/rafiq_database.dart';
import '../../core/profile/hadr_setting.dart';
import '../../core/profile/sfx_setting.dart';
import '../../core/profile/tajweed_setting.dart';
import '../../core/tajweed/mistake_kinds.dart';
import 'issue_builder.dart';
import 'word_issue.dart';

/// [tajweed]: the letters were right but a tajweed rule was not (madd, ghunna, ikhfa, qalqala…): shaded yellow, no sound.
/// [incorrect]: a wrong or missing letter/vowel/word: red, with the error sound.
enum WordStatus { pending, correct, warning, uncertain, incorrect, tajweed }

/// Everything the UI shows for ONE ayah (the whole surah is displayed at once, so every ayah keeps its own state).
class AyahProgress {
  AyahProgress(int n)
      : statuses = List<WordStatus>.filled(n, WordStatus.pending),
        shakeTokens = List<int>.filled(n, 0),
        lastTier = List<Tier?>.filled(n, null),
        streak = List<int>.filled(n, 0),
        verified = List<bool>.filled(n, false),
        quickOk = List<WordVerdict?>.filled(n, null),
        notes = List<List<EvidenceNote>>.generate(n, (int _) => <EvidenceNote>[]);

  final List<WordStatus> statuses;
  final List<int> shakeTokens;
  final Map<int, List<WordIssue>> issues = <int, List<WordIssue>>{};
  final List<Tier?> lastTier;
  final List<int> streak;

  /// Words already decided by a full-context pass: a later quick (live) verdict can no longer change them.
  final List<bool> verified;
  final List<List<EvidenceNote>> notes;

  /// Latest quick-path "correct" verdict per word. NOT shown (a word that later flips would confuse the reader);
  /// it only lets the ayah hand over to the next one and is committed at that moment, after which nothing changes.
  final List<WordVerdict?> quickOk;
  int currentWord = 0;
  int lastWordIdx = -1;
  bool complete = false;

  /// The reader began in the middle of the ayah: words before this index were not recited and are never judged.
  int firstWord = 0;
}

/// Drives one recitation session over the ayahs of a single surah with the Muaalem-mini engine.
///
/// Live: while the reciter speaks, words behind the one being read are judged and shown (a word changes colour
/// only after two consecutive identical live verdicts, to avoid flicker). When the recording stops, the engine
/// judges the complete ayah once more and that final verdict replaces the live one.
class RecitationSessionController extends ChangeNotifier {
  RecitationSessionController({
    required this.database,
    required this.engine,
    required this.capture,
    required this.surah,
    required this.ayahs,
    required this.mode,
    required this.engineAvailable,
    int startAyahIndex = 0,
    this.autoLocate = false,
  }) {
    _verdictSub = engine.verdicts.listen(_onVerdict);
    _locateSub = engine.locates.listen(_onLocate);
    _prepareAyah(startAyahIndex);
    HadrSetting.load().then((bool v) {
      _hadr = v;
      engine.hadrEnabled = v;
      notifyListeners();
    });
    SfxSetting.load().then((bool v) {
      SfxService.enabled = v;
      _sfx = v;
      notifyListeners();
    });
    SfxService.preload();
    TajweedSetting.load().then((bool v) {
      _tajweed = v;
      engine.tajweedEnabled = v;
      notifyListeners();
    });
  }

  /// The user's checkbox "حدر": ticked = fast-recitation model path (letters and whole words only); unticked = normal. Off by default.
  bool _hadr = false;
  bool get hadrEnabled => _hadr;
  void setHadrEnabled(bool v) {
    if (v == _hadr) {
      return;
    }
    _hadr = v;
    engine.hadrEnabled = v;
    HadrSetting.save(v);
    notifyListeners();
  }

  /// The user's switch "أصوات التطبيق": microphone and error sounds. On by default.
  bool _sfx = true;
  bool get sfxEnabled => _sfx;
  void setSfxEnabled(bool v) {
    if (v == _sfx) {
      return;
    }
    _sfx = v;
    SfxService.enabled = v;
    SfxSetting.save(v);
    notifyListeners();
  }

  /// The user's checkbox "رصد أحكام التجويد": off = only letters and harakat are judged. Applies at once (also mid-recitation).
  bool _tajweed = true;
  bool get tajweedEnabled => _tajweed;
  void setTajweedEnabled(bool v) {
    if (v == _tajweed) {
      return;
    }
    _tajweed = v;
    engine.tajweedEnabled = v;
    TajweedSetting.save(v);
    notifyListeners();
  }

  /// Provisional, hand-tuned (status GOLD5_V2 in the scoring engine); the level is not user-facing yet.
  static const SensitivityLevel level = SensitivityLevel.balanced;

  /// Continuous quiet after the last word was reached that ends the recording by itself (provisional).
  static const double _quietLevel = 0.012;
  static const int _quietMs = 1500;

  final RafiqDatabase database;
  final MuaalemEngine engine;
  final AudioCaptureService capture;
  final Surah surah;
  final List<Ayah> ayahs;
  final EvaluationMode mode;
  final bool engineAvailable;

  /// Recitation / test mode: the reader may begin ANYWHERE in the surah (any ayah, any word); the first seconds of speech are matched
  /// against the text and the session starts at the place found. Off for the guided memorization, which has its own passage.
  final bool autoLocate;

  int ayahIndex = 0;
  final Map<int, AyahProgress> _prog = <int, AyahProgress>{};

  /// State of ayah [ai] (created on demand; the screen shows the whole surah).
  AyahProgress progressFor(int ai) => _prog.putIfAbsent(ai, () => AyahProgress(ayahs[ai].words.length));
  AyahProgress get _cur => progressFor(ayahIndex);
  List<AyahWord> get targets => currentAyah.words;

  /// Any word anywhere in the surah that is coloured amber/red (drives the "tap a coloured word" hint).
  bool get hasIssuesAnywhere => _prog.values.any((AyahProgress p) => p.statuses.any((WordStatus st) =>
      st == WordStatus.warning || st == WordStatus.incorrect || st == WordStatus.uncertain || st == WordStatus.tajweed));
  List<WordStatus> get statuses => _cur.statuses;
  List<int> get shakeTokens => _cur.shakeTokens;
  Map<int, List<WordIssue>> get wordIssues => _cur.issues;
  int get currentWordIndex => _cur.currentWord;
  set currentWordIndex(int v) => _cur.currentWord = v;
  bool get ayahComplete => _cur.complete;
  set ayahComplete(bool v) => _cur.complete = v;
  List<Tier?> get _lastTier => _cur.lastTier;
  List<int> get _streak => _cur.streak;
  List<bool> get _verified => _cur.verified;
  int get _lastWordIdx => _cur.lastWordIdx;
  set _lastWordIdx(int v) => _cur.lastWordIdx = v;

  /// Last ~0.4 s of microphone audio: handed to the next ayah's session when the recitation rolls over, so the
  /// first word of the next ayah is never cut.
  final List<Float32List> _tail = <Float32List>[];
  int _tailSamples = 0;
  static const int _tailKeep = 6400;

  /// Every chunk of the CURRENT session with its start sample (engine timeline). When the reader goes straight on to the
  /// next ayah (no pause), the new session is fed from where that ayah began, not just the last 0.4 s.
  final List<Float32List> _sessChunks = <Float32List>[];
  final List<int> _sessStarts = <int>[];
  int _sessSamples = 0;
  int _nextStart = -1;
  static const int _handoverMargin = 5600; // 0.35 s before the detected start of the next ayah

  bool listening = false;
  bool busy = false;
  bool surahComplete = false;

  /// Index of the ayah where the reader chose to end (long-press on its number); null = read on to the end of the surah.
  int? endAyahIndex;

  /// The chosen passage was read to its last ayah (and it is not the end of the surah).
  bool rangeComplete = false;

  /// Guided memorization: false while the text is on screen and only being read (nothing is added to the mastery scores).
  bool recordResults = true;

  /// First ayah of the current guided pass (-1 = not in a guided pass).
  int _passFrom = -1;
  int get lastAyahIndex => endAyahIndex ?? ayahs.length - 1;
  bool showFirstLetter = false;
  String? errorMessage;

  /// Soft, non-blocking live hint (cannot align / too noisy) shown while recording.
  String? liveHint;
  final List<double> levels = <double>[];

  /// Perf of the last session (inference time, real-time factor, verdict lag), for the About sheet.
  Map<String, Object?> lastPerf = const <String, Object?>{};

  /// Perf/quality of the latest live verdict (input-quality dot while recording).
  Map<String, Object?> livePerf = const <String, Object?>{};

  StreamSubscription<EngineVerdict>? _verdictSub;
  StreamSubscription<LocateResult>? _locateSub;

  /// A locating session is running: audio is collected until the engine says where in the surah the reader is.
  bool _locating = false;
  int _sid = 0;
  bool _disposed = false;
  bool _finishing = false;

  int _quietSinceMs = -1;
  Timer? _advanceTimer;
  Timer? _finishGuard;

  Ayah get currentAyah => ayahs[ayahIndex];

  void _prepareAyah(int index) {
    ayahIndex = index.clamp(0, ayahs.length - 1);
    _prog[ayahIndex] = AyahProgress(currentAyah.words.length);
    _quietSinceMs = -1;
  }

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  Future<void> toggleListening() async {
    if (busy) {
      return;
    }
    if (listening) {
      await stopListening();
    } else {
      await startListening();
    }
  }

  Future<void> startListening() async {
    if (!engineAvailable || !engine.isReady) {
      errorMessage = 'النموذج الصوتي غير جاهز بعد.';
      _notify();
      return;
    }
    busy = true;
    errorMessage = null;
    liveHint = null;
    _cancelAdvance();
    _notify();
    try {
      if (!await capture.requestPermission()) {
        errorMessage = 'لا يمكن التصحيح دون إذن الميكروفون. فعّله من إعدادات الجهاز.';
        return;
      }
      if (ayahComplete || statuses.any((WordStatus s) => s != WordStatus.pending)) {
        _prepareAyah(ayahIndex);
      }
      _finishing = false;
      // The microphone sound goes out BEFORE recording starts and is waited for, so it is never heard by the model.
      if (await SfxService.play(Sfx.micOn)) {
        await Future<void>.delayed(const Duration(milliseconds: 230));
      }
      _locating = autoLocate;
      _sid = engine.beginSession(surah.id, currentAyah.number, level, locate: _locating);
      if (_locating) {
        liveHint = 'أبحث عن موضع قراءتك… ابدأ من أي آية أو كلمة';
      }
      levels.clear();
      _tail.clear();
      _tailSamples = 0;
      _resetSession();
      await capture.start((Float32List samples, double level) {
        if (_sid == 0 || _finishing) {
          return;
        }
        _tail.add(samples);
        _tailSamples += samples.length;
        while (_tail.length > 1 && _tailSamples - _tail.first.length >= _tailKeep) {
          _tailSamples -= _tail.removeAt(0).length;
        }
        _sessChunks.add(samples);
        _sessStarts.add(_sessSamples);
        _sessSamples += samples.length;
        engine.feed(_sid, samples);
        levels.add(level);
        if (levels.length > 48) {
          levels.removeAt(0);
        }
        _checkQuiet(level);
        _notify();
      });
      listening = true;
    } catch (e) {
      errorMessage = 'تعذّر بدء الاستماع. تأكد من إذن الميكروفون ثم أعد المحاولة.';
    } finally {
      busy = false;
      _notify();
    }
  }

  void _checkQuiet(double level) {
    final int last = targets.length - 1;
    if (_lastWordIdx < last) {
      _quietSinceMs = -1;
      return;
    }
    final int now = DateTime.now().millisecondsSinceEpoch;
    if (level >= _quietLevel) {
      _quietSinceMs = -1;
    } else if (_quietSinceMs < 0) {
      _quietSinceMs = now;
    } else if (now - _quietSinceMs >= _quietMs) {
      _quietSinceMs = -1;
      unawaited(stopListening());
    }
  }

  /// Stops the microphone and asks the engine for the final verdict of the whole ayah.
  Future<void> stopListening() async {
    if (!listening || _finishing) {
      return;
    }
    _finishing = true;
    busy = true;
    _notify();
    try {
      await capture.stop();
    } catch (_) {}
    listening = false;
    unawaited(SfxService.play(Sfx.micOff));
    if (_locating) {
      // Stopped before the position was found: nothing to judge.
      _locating = false;
      if (_sid != 0) {
        engine.cancel(_sid);
        _sid = 0;
      }
      liveHint = null;
      errorMessage = 'لم أسمع ما يكفي لتحديد موضع قراءتك. أعد المحاولة وأكمل القراءة بضع ثوانٍ.';
      busy = false;
      _finishing = false;
      _notify();
      return;
    }
    if (_sid != 0) {
      final int sid = _sid;
      engine.finish(sid);
      _finishGuard?.cancel();
      _finishGuard = Timer(const Duration(seconds: 25), () {
        if (!_disposed && _sid == sid && busy) {
          errorMessage = 'تأخّر محرك التصحيح في الردّ. أعد المحاولة.';
          busy = false;
          _finishing = false;
          _sid = 0;
          _notify();
        }
      });
    }
    _notify();
  }

  /// The engine matched the first seconds of speech to the surah: jump to that ayah and carry on from that word, replaying the audio
  /// already collected so not a single word is lost.
  void _onLocate(LocateResult r) {
    if (_disposed || !_locating || r.sid != _sid) {
      return;
    }
    _locating = false;
    int ai = ayahIndex;
    int word = 0;
    if (r.found && r.ayah >= 1 && r.ayah <= ayahs.length) {
      ai = r.ayah - 1;
      word = r.word.clamp(0, ayahs[ai].words.length - 1).toInt();
      if (endAyahIndex != null && ai > endAyahIndex!) {
        endAyahIndex = null; // the reader started after the old end: that end no longer means anything
      }
    }
    final int oldSid = _sid;
    final List<Float32List> replay = List<Float32List>.of(_sessChunks);
    _prepareAyah(ai);
    _cur.firstWord = word;
    _cur.currentWord = word;
    surahComplete = false;
    rangeComplete = false;
    _sid = engine.beginSession(surah.id, currentAyah.number, level, startWord: word);
    engine.cancel(oldSid);
    _resetSession();
    for (final Float32List chunk in replay) {
      _sessChunks.add(chunk);
      _sessStarts.add(_sessSamples);
      _sessSamples += chunk.length;
      engine.feed(_sid, chunk);
    }
    liveHint = r.found ? null : 'لم أتعرّف على موضع قراءتك، فأبدأ من أول الآية.';
    errorMessage = null;
    _notify();
  }

  void _onVerdict(EngineVerdict v) {
    if (_disposed || v.sid != _sid) {
      return;
    }
    if (v.error != null) {
      errorMessage = v.error;
      if (v.isFinal) {
        busy = false;
        _finishing = false;
      }
      _notify();
      return;
    }
    if (v.words.length != targets.length) {
      errorMessage = 'عدد كلمات مرجع النطق (${v.words.length}) لا يطابق نص الآية (${targets.length}).';
      busy = false;
      _notify();
      return;
    }
    final bool fromLive = v.perf['role'] != 'verify';
    if (fromLive) {
      livePerf = v.perf;
    }
    final double audioMs = (v.perf['audioMs'] as num?)?.toDouble() ?? 0;
    final double snr = (v.perf['snrDb'] as num?)?.toDouble() ?? 99;
    final bool anyReached = v.words.any((WordVerdict w) => w.reached);
    if (!fromLive) {
      // the full-context worker lags by a pass: it never touches the live hints
    } else if (!v.isFinal && snr < 8 && audioMs > 2000) {
      liveHint = 'الضوضاء مرتفعة جدًا فلا أستطيع الحكم. ابتعد عن الضجيج وقرّب الهاتف من فمك.';
    } else if (!v.isFinal && !anyReached && audioMs > 5000) {
      liveHint = 'لم أتعرّف على القراءة بعد. اقرأ الآية المعروضة بصوت واضح وقرّب الهاتف.';
    } else {
      liveHint = null;
    }
    if (v.nextStartSample >= 0) {
      _nextStart = v.nextStartSample; // the reader is already in the next ayah: latest estimate of where it began
    }
    int reached = -1;
    for (int i = 0; i < v.words.length; i++) {
      if (v.words[i].reached) {
        reached = i;
      }
    }
    if (reached > _lastWordIdx) {
      _lastWordIdx = reached; // the cursor only moves forward (the verify worker lags behind the live one)
    }
    currentWordIndex = _lastWordIdx < 0 ? 0 : _lastWordIdx;
    for (int i = 0; i < v.words.length; i++) {
      final WordVerdict w = v.words[i];
      if (w.tier == null) {
        continue;
      }
      if (_verified[i] && !w.verified && !v.isFinal) {
        continue;
      }
      if (w.verified || v.isFinal) {
        _verified[i] = true;
      }
      _streak[i] = _lastTier[i] == w.tier ? _streak[i] + 1 : 1;
      _lastTier[i] = w.tier;
      // A word is coloured ONLY by a full-context decision (verified/final): never green first and re-judged later.
      // A quick "correct" is remembered silently (quickOk) so the hand-over to the next ayah does not wait.
      if (v.isFinal || w.verified) {
        _apply(i, w);
        _cur.quickOk[i] = null;
      } else if (w.tier == Tier.ok && statuses[i] == WordStatus.pending) {
        _cur.quickOk[i] = w;
      }
    }
    if (!v.isFinal && listening && !_finishing && _everyWordDecided()) {
      if (ayahIndex < lastAyahIndex) {
        _rollOver();
      } else {
        unawaited(stopListening());
      }
    }
    _flushSounds();
    if (v.isFinal) {
      liveHint = null;
      _finishGuard?.cancel();
      lastPerf = v.perf;
      if (v.perf['noisy'] == true) {
        errorMessage = 'ضوضاء الخلفية عالية: التنبيهات الحمراء خُفّضت إلى «غير حاسم». جرّب مكاناً أهدأ.';
      }
      busy = false;
      _finishing = false;
      _sid = 0;
      _onFinal(v);
    }
    _notify();
  }

  void _apply(int i, WordVerdict w) {
    final WordStatus next = switch (w.tier!) {
      Tier.ok => WordStatus.correct,
      Tier.doubt => WordStatus.uncertain,
      Tier.error => _onlyTajweed(w.notes) ? WordStatus.tajweed : WordStatus.incorrect,
    };
    if (next == WordStatus.incorrect && statuses[i] != WordStatus.incorrect) {
      shakeTokens[i]++;
      _errorSoundPending = true; // tajweed words never set this: they are shaded in silence
    }
    statuses[i] = next;
    _cur.notes[i] = w.notes;
    if (next == WordStatus.correct) {
      wordIssues.remove(i);
    } else {
      wordIssues[i] = _issuesFor(w);
    }
  }

  /// One error sound per batch of verdicts, however many words turned red in it (never two within 400 ms).
  bool _errorSoundPending = false;
  int _lastErrorSoundMs = 0;

  void _flushSounds() {
    if (!_errorSoundPending) {
      return;
    }
    _errorSoundPending = false;
    final int now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastErrorSoundMs < 400) {
      return;
    }
    _lastErrorSoundMs = now;
    unawaited(SfxService.play(Sfx.error));
  }

  static String? _kindOf(EvidenceNote n) => n.eventKind ?? n.cls;

  /// A certain error whose every certain finding is a tajweed rule: the reading itself was right.
  static bool _onlyTajweed(List<EvidenceNote> notes) {
    final Iterable<EvidenceNote> sure = notes.where((EvidenceNote n) => n.tier == Tier.error);
    return sure.isNotEmpty && sure.every((EvidenceNote n) => isTajweedKind(_kindOf(n)));
  }

  /// The reciter-facing findings of one word, built from the evidence that produced its verdict (see issue_builder.dart).
  List<WordIssue> _issuesFor(WordVerdict w) => buildWordIssues(w.notes);

  /// All words of the current ayah have a verdict on screen and the last one was reached.
  bool _everyWordDecided() {
    final AyahProgress p = _cur;
    // Hadr: a quick-window "correct" is NOT a decision. Handing over on it cancelled the full-context pass, so every word that sounded
    // plausible in the short window was accepted for good (the "listens to anyone" bug). Wait for the verified verdict instead.
    return p.lastWordIdx == p.statuses.length - 1 &&
        Iterable<int>.generate(p.statuses.length)
            .every((int i) => i < p.firstWord || p.statuses[i] != WordStatus.pending || (!_hadr && p.quickOk[i] != null));
  }

  /// Seamless hand-over: the reciter keeps speaking, the next ayah's session starts at once (no stop, no final pass).
  void _rollOver() {
    final int oldSid = _sid;
    final int from = _nextStart < 0 ? -1 : math.max(0, _nextStart - _handoverMargin);
    final List<Float32List> replay = <Float32List>[];
    if (from >= 0) {
      for (int i = 0; i < _sessChunks.length; i++) {
        final Float32List c = _sessChunks[i];
        final int end = _sessStarts[i] + c.length;
        if (end <= from) {
          continue;
        }
        final int skip = math.max(0, from - _sessStarts[i]);
        replay.add(skip == 0 ? c : Float32List.sublistView(c, skip));
      }
    } else {
      replay.addAll(_tail); // the previous ayah ended in silence: only the last 0.4 s belongs to the next one
    }
    for (int i = 0; i < _cur.quickOk.length; i++) {
      final WordVerdict? q = _cur.quickOk[i];
      if (q != null && statuses[i] == WordStatus.pending) {
        _apply(i, q); // final decision of an ayah we are leaving: shown once, never revised
      }
      _cur.quickOk[i] = null;
    }
    _flushSounds();
    _completeAyah(ayahIndex);
    ayahIndex++;
    _prepareAyah(ayahIndex);
    _sid = engine.beginSession(surah.id, currentAyah.number, level);
    engine.cancel(oldSid);
    _resetSession();
    for (final Float32List chunk in replay) {
      _sessChunks.add(chunk);
      _sessStarts.add(_sessSamples);
      _sessSamples += chunk.length;
      engine.feed(_sid, chunk);
    }
    liveHint = null;
    errorMessage = null;
  }

  void _resetSession() {
    _sessChunks.clear();
    _sessStarts.clear();
    _sessSamples = 0;
    _nextStart = -1;
  }

  /// Writes the red and yellow words of ayah [ai] into the mistake log (one row per word, with the rule that failed).
  void _logMistakes(int ai) {
    final AyahProgress p = progressFor(ai);
    final Ayah ayah = ayahs[ai];
    for (int i = 0; i < p.statuses.length; i++) {
      final WordStatus st = p.statuses[i];
      if (st != WordStatus.incorrect && st != WordStatus.tajweed) {
        continue;
      }
      final bool tajweed = st == WordStatus.tajweed;
      EvidenceNote? pick;
      for (final EvidenceNote n in p.notes[i]) {
        if (n.tier == Tier.error && isTajweedKind(_kindOf(n)) == tajweed) {
          pick = n;
          break;
        }
      }
      unawaited(database
          .logMistake(
            ayahId: ayah.id,
            wordPosition: i,
            wordText: ayah.words[i].text,
            ruleType: pick == null ? 'word' : (_kindOf(pick) ?? 'word'),
            message: tajweed ? 'خطأ تجويد' : 'خطأ في النطق',
          )
          .catchError((Object _) {}));
    }
  }

  /// Marks ayah [ai] finished: records the result and logs the mistakes.
  void _completeAyah(int ai) {
    final AyahProgress p = progressFor(ai);
    final Ayah ayah = ayahs[ai];
    int ok = 0;
    for (final WordStatus st in p.statuses) {
      if (st == WordStatus.correct) {
        ok++;
      }
    }
    _logMistakes(ai);
    p.complete = true;
    if (!recordResults) {
      return;
    }
    unawaited(database
        .recordAyahResult(
          ayahId: ayah.id,
          wordsChecked: p.statuses.length - p.firstWord,
          wordsCorrect: ok,
          tajweedChecked: p.statuses.length - p.firstWord,
          tajweedPassed: ok,
        )
        .catchError((Object _) {}));
  }

  void _onFinal(EngineVerdict v) {
    final int first = _cur.firstWord;
    if (Iterable<int>.generate(statuses.length).any((int i) => i >= first && statuses[i] == WordStatus.pending)) {
      // The reader stopped inside this ayah (or words were never heard): the words that WERE judged still reach the mistake
      // log, but the ayah is not recorded as read and nothing is shown as correct for the rest.
      _logMistakes(ayahIndex);
      final int heard = statuses.where((WordStatus s) => s != WordStatus.pending).length;
      errorMessage = heard == 0
          ? 'لم تُسمع كلمات الآية. اقرأ بصوت أوضح أو قرّب الهاتف.'
          : 'قُيّمت الكلمات التي قرأتها فقط. أعد الآية كاملة لتُحتسب.';
      return;
    }
    final bool allOk = Iterable<int>.generate(statuses.length).every((int i) => i < first || statuses[i] == WordStatus.correct);
    _completeAyah(ayahIndex);
    if (ayahIndex >= ayahs.length - 1) {
      surahComplete = true;
    } else if (ayahIndex >= lastAyahIndex) {
      rangeComplete = true;
    } else if (allOk) {
      _advanceTimer = Timer(const Duration(milliseconds: 600), () {
        if (!_disposed && ayahComplete && !listening) {
          nextAyah();
        }
      });
    }
  }

  void _cancelAdvance() {
    _advanceTimer?.cancel();
    _advanceTimer = null;
  }

  Future<void> _stopIfListening() async {
    _cancelAdvance();
    _locating = false;
    if (listening) {
      _finishing = true;
      try {
        await capture.stop();
      } catch (_) {}
      listening = false;
    }
    if (_sid != 0) {
      engine.cancel(_sid);
      _sid = 0;
    }
    busy = false;
    _finishing = false;
  }

  Future<void> _goTo(int index, {bool fresh = false}) async {
    await _stopIfListening();
    errorMessage = null;
    surahComplete = false;
    rangeComplete = false;
    if (fresh) {
      _prepareAyah(index);
    } else {
      ayahIndex = index.clamp(0, ayahs.length - 1);
      _quietSinceMs = -1;
    }
    _notify();
  }

  Future<void> nextAyah() async {
    if (ayahIndex < ayahs.length - 1) {
      await _goTo(ayahIndex + 1);
    }
  }

  Future<void> previousAyah() async {
    if (ayahIndex > 0) {
      await _goTo(ayahIndex - 1);
    }
  }

  /// Tapping an ayah in the mushaf view: the next recitation starts from it.
  Future<void> jumpToAyah(int index) async {
    if (endAyahIndex != null && index > endAyahIndex!) {
      endAyahIndex = null; // starting after the old end: that end no longer means anything
    }
    await _goTo(index);
  }

  /// Guided memorization: a fresh pass over ayahs [from]..[to] (indexes), stopping by itself after [to].
  /// [record] = false for readings with the text visible (they log mistakes but do not move the mastery scores).
  Future<void> beginPass({required int from, required int to, required bool record}) async {
    await _stopIfListening();
    final int a = from.clamp(0, ayahs.length - 1);
    final int b = to.clamp(a, ayahs.length - 1);
    for (int i = a; i <= b; i++) {
      _prog[i] = AyahProgress(ayahs[i].words.length);
    }
    recordResults = record;
    _passFrom = a;
    endAyahIndex = b;
    ayahIndex = a;
    surahComplete = false;
    rangeComplete = false;
    errorMessage = null;
    liveHint = null;
    _quietSinceMs = -1;
    _notify();
  }

  /// Without the audio model the reader judges himself: marks ayahs [from]..[to] as read, all right or not, and ends the pass.
  void markPassByHand({required int from, required int to, required bool clean}) {
    for (int i = from; i <= to; i++) {
      final AyahProgress p = progressFor(i);
      for (int w = 0; w < p.statuses.length; w++) {
        p.statuses[w] = clean ? WordStatus.correct : WordStatus.incorrect;
      }
      p.complete = true;
    }
    ayahIndex = to;
    surahComplete = to >= ayahs.length - 1;
    rangeComplete = !surahComplete;
    _notify();
  }

  /// The guided pass was read to its last ayah and judged.
  bool get passDone => _passFrom >= 0 && (surahComplete || rangeComplete) && ayahIndex == lastAyahIndex && ayahComplete;

  /// Every word of the guided pass was heard and none was a certain letter/vowel/word error (yellow tajweed words and
  /// doubtful ones do not fail a recall; they are in the mistake log).
  bool get passClean {
    if (_passFrom < 0) {
      return false;
    }
    for (int i = _passFrom; i <= lastAyahIndex; i++) {
      for (final WordStatus st in progressFor(i).statuses) {
        if (st == WordStatus.pending || st == WordStatus.incorrect) {
          return false;
        }
      }
    }
    return true;
  }

  /// Long-press on an ayah number: read up to and including this ayah, then stop by itself. Pressing the same ayah again
  /// clears it. Returns a short message for the reader (null = nothing to say).
  String? toggleEndAyah(int index) {
    if (endAyahIndex == index) {
      endAyahIndex = null;
      rangeComplete = false;
      _notify();
      return 'أُلغي حدّ النهاية: ستستمر القراءة حتى آخر السورة';
    }
    if (index < ayahIndex) {
      return 'اختر آية النهاية بعد الآية التي تبدأ منها';
    }
    endAyahIndex = index;
    rangeComplete = false;
    _notify();
    return 'ستنتهي القراءة عند الآية ${ayahs[index].number}';
  }

  Future<void> restartAyah() => _goTo(ayahIndex, fresh: true);

  void toggleFirstLetter() {
    showFirstLetter = !showFirstLetter;
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelAdvance();
    _finishGuard?.cancel();
    unawaited(_verdictSub?.cancel());
    unawaited(_locateSub?.cancel());
    if (_sid != 0) {
      engine.cancel(_sid);
    }
    unawaited(capture.dispose());
    super.dispose();
  }
}
