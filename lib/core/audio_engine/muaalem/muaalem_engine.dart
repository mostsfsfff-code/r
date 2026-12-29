import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import '../frontend/whisper_mel.dart';
import '../scoring/ctc_math.dart';
import '../scoring/qps_reference.dart';
import '../scoring/qps_vocab.dart';
import '../scoring/quality.dart';
import '../scoring/scoring_engine.dart';
import 'muaalem_model.dart';

/// One suspicious token inside a word, ready for the UI to describe in Arabic.
class EvidenceNote {
  const EvidenceNote({
    required this.cls,
    required this.sym,
    required this.tier,
    this.decoded,
    this.alt,
    this.maddGot,
    this.maddLegal,
    this.eventKind,
    this.eventDetail,
    this.carrier,
  });

  /// Token class: 'vowel' | 'consonant' | 'madd' | ... as produced by the scoring engine.
  final String cls;
  final String sym;
  final Tier tier;
  final String? decoded;
  final String? alt;
  final int? maddGot;
  final List<int>? maddLegal;

  /// v2 tajweed event ('madd', 'ghunna_ikhfa', 'qalqala', 'sukun', ...) and its detail (alternative heard / timing ratio).
  final String? eventKind;
  final String? eventDetail;

  /// For a vowel note: the letter (QPS symbol) that carries the harakah.
  final String? carrier;
}

/// Decisive policy (0.9.2): a full-context verdict never shows a doubt. The gold-set measurement (REPORT_0_9_2_AR.md) found every kind
/// of doubt to be at most 40% precise, so it is resolved to "correct" and only certain errors are reported. Quick-window (unverified)
/// verdicts are unchanged: they still say only "correct" or stay pending.
const bool kDecisiveDoubts = true;

/// Everything the judge knew about ONE token (one sound) of a word: what was expected, what the model heard, the score and the
/// thresholds it was compared with, and the tajweed event that was tested. Frames are 25 per second from the start of the ayah's audio.
class TokenDiag {
  const TokenDiag({
    required this.p,
    required this.sym,
    required this.cls,
    required this.free,
    required this.tier,
    this.decoded,
    this.gop,
    this.alt,
    this.start = 0,
    this.end = 0,
    this.hard,
    this.soft,
    this.eventKind,
    this.eventAlt,
    this.eventMargin,
    this.eventHard,
    this.eventSoft,
    this.eventRatio,
    this.maddGot,
    this.maddLegal,
    this.carrier,
    this.lCanon,
    this.lAlt,
    this.tafkheem,
    this.tafkheemConf,
    this.tafkheemOther,
  });

  /// Advisory tafkheem note: expected code + heard code ('MR' = heavy expected, light heard), the head's confidence and the expected class's strength.
  final String? tafkheem;
  final double? tafkheemConf;
  final double? tafkheemOther;

  factory TokenDiag.fromWire(List<Object?> n) => TokenDiag(
        p: n[0]! as int,
        sym: n[1]! as String,
        cls: n[2]! as String,
        free: n[3]! as String,
        decoded: n[4] as String?,
        tier: Tier.values[n[5]! as int],
        gop: (n[6] as num?)?.toDouble(),
        alt: n[7] as String?,
        start: n[8]! as int,
        end: n[9]! as int,
        hard: (n[10] as num?)?.toDouble(),
        soft: (n[11] as num?)?.toDouble(),
        eventKind: n[12] as String?,
        eventAlt: n[13] as String?,
        eventMargin: (n[14] as num?)?.toDouble(),
        eventHard: (n[15] as num?)?.toDouble(),
        eventSoft: (n[16] as num?)?.toDouble(),
        eventRatio: (n[17] as num?)?.toDouble(),
        maddGot: n[18] as int?,
        maddLegal: (n[19] as List<Object?>?)?.map((Object? x) => (x! as num).toInt()).toList(),
        carrier: n[20] as String?,
        lCanon: (n[21] as num?)?.toDouble(),
        lAlt: (n[22] as num?)?.toDouble(),
        tafkheem: n.length > 23 ? n[23] as String? : null,
        tafkheemConf: n.length > 24 ? (n[24] as num?)?.toDouble() : null,
        tafkheemOther: n.length > 25 ? (n[25] as num?)?.toDouble() : null,
      );

  final int p;
  final String sym;
  final String cls;

  /// How the free (unconstrained) decode compared with the expected sound: 'match' | 'sub' | 'del'.
  final String free;
  final String? decoded;
  final Tier tier;
  final double? gop;
  final String? alt;
  final int start;
  final int end;
  final double? hard;
  final double? soft;
  final String? eventKind;
  final String? eventAlt;
  final double? eventMargin;
  final double? eventHard;
  final double? eventSoft;
  final double? eventRatio;
  final int? maddGot;
  final List<int>? maddLegal;
  final String? carrier;
  final double? lCanon;
  final double? lAlt;

  Map<String, Object?> toJson() => <String, Object?>{
        'p': p,
        'sym': sym,
        'class': cls,
        'free_decode': free,
        'decoded': decoded,
        'tier': tier.name,
        'gop': gop,
        'gop_error_below': hard,
        'gop_doubt_below': soft,
        'alt': alt,
        'frame_start': start,
        'frame_end': end,
        'event': eventKind,
        'event_heard': eventAlt,
        'event_margin': eventMargin,
        'event_error_below': eventHard,
        'event_doubt_below': eventSoft,
        'madd_ratio': eventRatio,
        'madd_counts_heard': maddGot,
        'madd_counts_legal': maddLegal,
        'carrier_letter': carrier,
        'loglik_expected': lCanon,
        'loglik_alt': lAlt,
        if (tafkheem != null) 'tafkheem_note': <String, Object?>{'expected_heard': tafkheem, 'confidence': tafkheemConf, 'expected_class_strength': tafkheemOther},
      };
}

class WordVerdict {
  const WordVerdict({required this.tier, required this.reached, required this.notes, this.verified = false, this.diag = const <TokenDiag>[]});

  /// Every token of the word with its evidence (empty while the word is still pending).
  final List<TokenDiag> diag;

  /// true = decided by a full-context pass (safe to show at once); false = quick live window verdict.
  final bool verified;

  /// null = not judged yet (pending or still being recited).
  final Tier? tier;
  final bool reached;
  final List<EvidenceNote> notes;
}

class EngineVerdict {
  const EngineVerdict({
    required this.sid,
    required this.isFinal,
    required this.words,
    required this.decoded,
    required this.perf,
    this.error,
    this.nextStartSample = -1,
  });

  final int sid;
  final bool isFinal;
  final List<WordVerdict> words;
  final String decoded;
  final Map<String, Object?> perf;
  final String? error;

  /// Sample (16 kHz, from the start of this session's audio) where the NEXT ayah's first word began, or -1 while the reader
  /// has not entered it. Lets the controller hand the audio over without waiting for a silence.
  final int nextStartSample;
}

/// Where in the surah the reader is, found from the first seconds of audio (no expected ayah needed).
class LocateResult {
  const LocateResult({required this.sid, required this.found, required this.surah, required this.ayah, required this.word, required this.distance});

  final int sid;

  /// false = the audio could not be matched to the surah (too little speech / noise): start from the beginning of the ayah.
  final bool found;

  /// Where the recitation begins: surah (1..114), 1-based ayah number and 0-based word index. Anywhere in the Quran.
  final int surah;
  final int ayah;
  final int word;

  /// Edit distance of the match over the number of decoded sounds (0 = perfect).
  final double distance;
}

/// One worker isolate. 'live' = quick 4 s window passes (cursor + instant green); 'verify' = continuous full-context
/// passes (authoritative doubts/errors, final verdict). Two isolates run in parallel so a slow full pass never freezes
/// the live cursor.
class _Link {
  _Link(this.role);

  final String role;
  Isolate? isolate;
  SendPort? port;
  ReceivePort? events;
  final ReceivePort exit = ReceivePort();
  Completer<int> ready = Completer<int>();

  void kill() {
    isolate?.kill(priority: Isolate.immediate);
    isolate = null;
    events?.close();
    exit.close();
  }
}

/// Client of the engine isolates. All model work (front-end, ONNX, scoring) runs in the workers; this class only
/// forwards audio and decodes verdicts.
class MuaalemEngine {
  _Link? _live;
  _Link? _verify;
  final StreamController<EngineVerdict> _verdicts = StreamController<EngineVerdict>.broadcast();
  final StreamController<LocateResult> _locates = StreamController<LocateResult>.broadcast();

  /// Words skipped at the start of a session (the reader began in the middle of the ayah): the worker judges the rest and the
  /// verdicts are padded in front so the controller always sees one entry per word of the ayah.
  final Map<int, int> _skips = <int, int>{};
  int _nextSid = 0;
  bool _isReady = false;
  int warmUpMs = 0;

  /// false = the second (full-context) worker could not start; the live worker then does everything (slower errors).
  bool get hasVerifier => _verify != null;

  /// Perf/quality of the most recent FINAL verdict (shown in the accuracy sheet).
  Map<String, Object?> lastPerf = const <String, Object?>{};

  bool get isReady => _isReady;
  Stream<EngineVerdict> get verdicts => _verdicts.stream;
  Stream<LocateResult> get locates => _locates.stream;

  Future<void> _spawn(
    _Link link, {
    required String modelPath,
    required Uint8List melFilters,
    required Uint8List qpsGzip,
    required int threads,
  }) async {
    final ReceivePort events = ReceivePort();
    link.events = events;
    events.listen((Object? m) => _onEvent(link, m));
    link.exit.listen((Object? _) {
      if (identical(link, _live)) {
        _isReady = false;
      }
      if (!link.ready.isCompleted) {
        link.ready.completeError(StateError('تعطّل محرك التصحيح أثناء التشغيل. أعد المحاولة.'));
      }
      if (identical(link, _verify)) {
        _verify = null; // the live worker continues alone
      }
    });
    link.isolate = await Isolate.spawn<List<Object?>>(
      _workerMain,
      <Object?>[
        events.sendPort,
        modelPath,
        TransferableTypedData.fromList(<TypedData>[melFilters]),
        TransferableTypedData.fromList(<TypedData>[qpsGzip]),
        link.role,
        threads,
      ],
      errorsAreFatal: true,
      onExit: link.exit.sendPort,
    );
    await link.ready.future.timeout(
      const Duration(seconds: 120),
      onTimeout: () => throw StateError('انتهت مهلة تشغيل محرك التصحيح.'),
    );
  }

  /// Spawns the workers and waits until the model is loaded and warmed up. Throws a [StateError] (Arabic) on failure.
  /// The verify worker is optional: if it cannot start, the live worker carries on alone.
  Future<void> start({
    required String modelPath,
    required Uint8List melFilters,
    required Uint8List qpsGzip,
  }) async {
    if (_isReady) {
      return;
    }
    final int cores = Platform.numberOfProcessors;
    final _Link live = _Link('live');
    final _Link verify = _Link('verify');
    _live = live;
    _verify = verify;
    Future<void> startVerify() => _spawn(
          verify,
          modelPath: modelPath,
          melFilters: melFilters,
          qpsGzip: qpsGzip,
          threads: cores >= 8 ? 3 : 2,
        ).then<void>((_) {}, onError: (Object _) {
          verify.kill();
          if (identical(_verify, verify)) {
            _verify = null;
          }
        });
    // First launch on this device = the workers auto-tune (measure thread counts). They must do it one after the other,
    // otherwise each measures the other's load. Later launches load the cached choice and start in parallel as before.
    // 0.7.2: no measuring at start-up any more (it ran inside the 120 s start window, so a slow phone could time out and then
    // time out again on every retry because the result was only cached once it finished). Both workers start in parallel.
    // 0.7.3: the engine is ready as soon as the LIVE worker is. The verify worker (the full-context pass at the end of an ayah) finishes
    // loading in the background; a session that begins before it is up simply runs on the live worker alone (every use is null-safe).
    final Future<void> verifyStart = startVerify();
    try {
      await _spawn(
        live,
        modelPath: modelPath,
        melFilters: melFilters,
        qpsGzip: qpsGzip,
        threads: cores >= 6 ? 2 : 1,
      );
    } catch (_) {
      live.kill();
      verify.kill();
      _live = null;
      _verify = null;
      rethrow;
    }
    unawaited(verifyStart);
    _isReady = true;
  }

  void _onEvent(_Link link, Object? m) {
    if (m is! List<Object?>) {
      return;
    }
    switch (m[0]) {
      case 'port':
        link.port = m[1]! as SendPort;
      case 'ready':
        if (identical(link, _live)) {
          warmUpMs = m[1]! as int;
        }
        if (!link.ready.isCompleted) {
          link.ready.complete(m[1]! as int);
        }
      case 'fatal':
        if (!link.ready.isCompleted) {
          link.ready.completeError(StateError(m[1]! as String));
        }
      case 'locate':
        _locates.add(LocateResult(
          sid: m[1]! as int,
          found: m[2]! as bool,
          surah: m[3]! as int,
          ayah: m[4]! as int,
          word: m[5]! as int,
          distance: (m[6]! as num).toDouble(),
        ));
      case 'verdict':
        final List<Object?> raw = m[4]! as List<Object?>;
        if (m[2]! as bool && m[6] == null) {
          lastPerf = Map<String, Object?>.from(m[5]! as Map<Object?, Object?>);
        }
        final int skipped = _skips[m[1]! as int] ?? 0;
        _verdicts.add(EngineVerdict(
          sid: m[1]! as int,
          isFinal: m[2]! as bool,
          decoded: m[3]! as String,
          words: <WordVerdict>[
            for (int k = 0; k < skipped; k++) const WordVerdict(tier: null, reached: false, notes: <EvidenceNote>[]),
            for (final Object? w in raw) _decodeWord(w! as List<Object?>),
          ],
          perf: Map<String, Object?>.from(m[5]! as Map<Object?, Object?>),
          error: m[6] as String?,
          nextStartSample: m.length > 7 ? (m[7] as int? ?? -1) : -1,
        ));
    }
  }

  static WordVerdict _decodeWord(List<Object?> w) {
    final int t = w[0]! as int;
    return WordVerdict(
      tier: t < 0 ? null : Tier.values[t],
      reached: w[1]! as bool,
      verified: w.length > 3 && w[3] == true,
      diag: w.length > 4 ? <TokenDiag>[for (final Object? d in w[4]! as List<Object?>) TokenDiag.fromWire(d! as List<Object?>)] : const <TokenDiag>[],
      notes: <EvidenceNote>[
        for (final Object? raw in w[2]! as List<Object?>) _note(raw! as List<Object?>),
      ],
    );
  }

  static EvidenceNote _note(List<Object?> n) {
    return EvidenceNote(
      cls: n[0]! as String,
      sym: n[1]! as String,
      tier: Tier.values[n[2]! as int],
      decoded: n[3] as String?,
      alt: n[4] as String?,
      maddGot: n[5] as int?,
      maddLegal: (n[6] as List<Object?>?)?.map((Object? x) => (x! as num).toInt()).toList(),
      eventKind: n.length > 7 ? n[7] as String? : null,
      eventDetail: n.length > 8 ? n[8] as String? : null,
      carrier: n.length > 9 ? n[9] as String? : null,
    );
  }

  /// The user's tajweed checkbox: false = the RULES of tajweed are not judged (madd lengths, ghunna, ikhfa / idgham / iqlab,
  /// qalqala). Letters, harakat, the written shadda, a vowel on a sukun letter, the final vowel and repeated words stay judged.
  bool _tajweed = true;
  bool get tajweedEnabled => _tajweed;
  set tajweedEnabled(bool v) {
    _tajweed = v;
    _live?.port?.send(<Object?>['tajweed', v]);
    _verify?.port?.send(<Object?>['tajweed', v]);
  }

  /// Starts a session for one ayah. The result ids are used for every following call.
  ///
  /// [startWord]: the reader begins at this word of the ayah (0 = the first word); the words before it are not judged.
  /// [locate]: no ayah is expected yet: the first seconds of audio are matched against the WHOLE Quran ([locates] reports where
  /// the reader is, in any surah); [surah] / [ayah] are only the hint used to choose between repeated phrases.
  int beginSession(int surah, int ayah, SensitivityLevel level, {int startWord = 0, bool locate = false}) {
    final int sid = ++_nextSid;
    if (_skips.length > 64) {
      _skips.clear();
    }
    _skips[sid] = startWord;
    final int us = DateTime.now().microsecondsSinceEpoch;
    final bool verifier = _verify?.port != null;
    _live?.port?.send(<Object?>['tajweed', _tajweed]); // a restarted worker never forgets the checkbox
    _verify?.port?.send(<Object?>['tajweed', _tajweed]);
    _live?.port?.send(<Object?>['begin', sid, surah, ayah, level.index, us, !verifier, startWord, locate]);
    _verify?.port?.send(<Object?>['begin', sid, surah, ayah, level.index, us, true, startWord, locate]);
    return sid;
  }

  void feed(int sid, Float32List samples) {
    final int us = DateTime.now().microsecondsSinceEpoch;
    _live?.port?.send(<Object?>['audio', sid, samples, us]);
    _verify?.port?.send(<Object?>['audio', sid, samples, us]);
  }

  /// Ends the recording: exactly one worker answers with the final verdict (`isFinal`).
  void finish(int sid) {
    final int us = DateTime.now().microsecondsSinceEpoch;
    _live?.port?.send(<Object?>['finish', sid, us]);
    _verify?.port?.send(<Object?>['finish', sid, us]);
  }

  void cancel(int sid) {
    _live?.port?.send(<Object?>['cancel', sid]);
    _verify?.port?.send(<Object?>['cancel', sid]);
  }

  void dispose() {
    _live?.kill();
    _verify?.kill();
    _live = null;
    _verify = null;
    _isReady = false;
    unawaited(_verdicts.close());
    unawaited(_locates.close());
  }
}

// ------------------------------------------------------------------------------------------------ worker

const int _maxSeconds = 90; // chunked decoding has constant cost, so long ayat (2:255, 2:282) fit
const int _minFrames = 40; // frames of REAL audio (0.4 s) before the first pass
const int _leadFrames = WhisperMel.leadFrames; // virtual silence the model expects before the audio (40 mel frames)
const int _leadOut = _leadFrames ~/ 4; // ... = 10 frames at 25 fps, dropped from what the judge sees
const int _fullPassMaxFrames = 2960; // 29.6 s of mel frames (lead included): the most one full-context pass may hold (the model takes 30 s)
const int _minNewSamples = 2400; // a live pass starts as soon as the previous one ended and 0.15 s of new audio exists
const int _reuseExtraSamples = 4800; // at stop, <= 0.3 s unheard audio never needs a new pass
const int _reuseMaxExtraSamples = 16000 * 3; // ... and up to 3 s of it if it is quiet (the usual auto-stop case)
const double _reuseQuietRatio = 0.15; // RMS of the unheard tail relative to the whole recording
const int _cropMargin = 8;
const int _verifyMinNewSamples = 3200; // the verify worker re-runs when 0.3 s of new audio exists
const int _lookWords = 3; // words of the NEXT ayah appended to the expected sequence: the last word of an ayah is judged once the reader moves on (no silence needed)
const int _wordEndBlank = 10; // model frames (0.4 s) of silence after a completed word => it is finished
const double _slowRho = 0.25; // measured compute/audio ratio above which the live window shrinks (slow phones)
const int _winFbankSlow = 300; // ... to 3.0 s: -25% compute per pass; the final verdict never depends on the live window
const int _winFbank = 400; // live window: the last 4.0 s of audio (mirror of tools/scoring_ref/stitch.py)
const int _group = 4; // mel frames per 25 fps frame (2 per 50 fps frame)
const int _margin = 25; // model frames at a window's left edge that never overwrite the cache
const int _pauseSamples = 9600; // 0.6 s: "the reader paused" when the tail is this quiet
const double _minRms = 0.002; // provisional quiet gate (RMS of -1..1 samples)

// ---- chunk-commit scheduling: literal mirror of tools/scoring_ref/chunked.py ------------------------------------------
const int _fps = 25; // model frames per second
// Speaking-rate normalisation (0.7.2). Measured on a real fast recording (18 sounds/s): token error 36.6% at tempo 1.0,
// 28.1% at 0.85, 20.8% at 0.7, 18.1% at 0.6. The model is rate-limited, so fast readers are slowed down IN THE MEL DOMAIN
// (linear resampling of the log-mel frames along time: pitch and spectrum untouched, cost = 1/tempo of the mel+model work).
const double _rateTarget = 11.0; // sounds/s the model handles well
const double _rateHigh = 13.0; // slow the audio down only above this rate
const double _tempoMin = 0.55;
const int _tempoCheckSamples = 24000; // re-evaluate at most every 1.5 s of audio
const int _stretchCap = 2; // buffers hold up to 1/_tempoMin <= 2x the frames
/// (left context, chunk, right context) seconds, lowest latency first (cost per audio second = (L+C+R)/C passes of the cheap student).
/// Measured on 36 clips: 0 false errors and 8-9 of 16 deliberate errors found at every level.
const List<(double, double, double)> _chunkLevels = <(double, double, double)>[
  (4.0, 1.0, 0.8),
  (3.0, 2.0, 0.8),
  (2.0, 2.0, 0.6),
  (1.0, 3.0, 0.6),
  (1.0, 4.0, 0.6),
];
const double _maxCommitSeconds = 6.0;
const double _targetLoad = 0.75;
const double _behindDownSeconds = 2.0;
const double _aheadUpSeconds = 0.7;
const int _aheadStreak = 4;
const int _aheadCooldown = 16;

int _outFrames(int totalFbank) => ((totalFbank ~/ 2) + 1) ~/ 2; // odd last mel frame dropped; 2 mel -> 1 (50 fps); 2 -> 1 (25 fps)

({int fs, int fe, int to})? _chunkPlan(int total, int committed, int level, bool isFinal) {
  final (double, double, double) lv = _chunkLevels[level];
  final int lf = (lv.$1 * _fps).round();
  final int cf = (lv.$2 * _fps).round();
  final int rf = (lv.$3 * _fps).round();
  final int avail = _outFrames(total);
  final int limit = isFinal ? avail : avail - rf;
  if (limit - committed < (isFinal ? 1 : cf)) {
    return null;
  }
  final int to = math.min(limit, committed + (_maxCommitSeconds * _fps).round());
  final int fs = math.max(0, committed - lf) * _group;
  final int fe = math.min(total, (to + rf) * _group);
  return (fs: fs, fe: fe, to: to);
}

int _chooseLevel(double rho) {
  for (int i = 0; i < _chunkLevels.length; i++) {
    final (double, double, double) lv = _chunkLevels[i];
    if (rho * (lv.$1 + lv.$2 + lv.$3) / lv.$2 <= _targetLoad) {
      return i;
    }
  }
  return _chunkLevels.length - 1;
}

({int level, int streak}) _nextLevel(int level, double excessS, int streak) {
  if (excessS > _behindDownSeconds && level < _chunkLevels.length - 1) {
    return (level: level + 1, streak: -_aheadCooldown);
  }
  if (excessS < _aheadUpSeconds) {
    final int s = streak + 1;
    if (s >= _aheadStreak && level > 0) {
      return (level: level - 1, streak: -(_aheadCooldown ~/ 2));
    }
    return (level: level, streak: s);
  }
  return (level: level, streak: 0);
}

class _Worker {
  _Worker(this.send, this.model, this.fbank, this.qps, {required this.fullContextRole, this.rho = 0.3});

  /// Device benchmark: seconds of compute per second of audio for one plain model pass (picks the chunk level).
  final double rho;
  bool tajweed = true;
  double realRate = 0;
  double wordRate = 0; // words reached per second of real speech (robust when the decode drops sounds)

  /// Live window in fbank frames: 4 s normally, 3 s on a slow device (the verify worker and the final pass are unaffected).
  int get win => (!fullContextRole && rho > _slowRho) ? _winFbankSlow : _winFbank;

  /// true = the 'verify' worker (continuous full-context passes); false = the 'live' worker (4 s window passes).
  final bool fullContextRole;

  /// Only one worker sends the final verdict; the other just stops.
  bool answersFinal = true;

  final SendPort send;
  final MuaalemModel model;
  final WhisperMel fbank;
  final QpsReference qps;

  int sid = 0;
  SensitivityLevel level = SensitivityLevel.balanced;
  List<ExpectedWord> words = const <ExpectedWord>[];
  int nw = 0; // words of the CURRENT ayah (exp/wmap also hold `look` words of the next one)
  int look = 0;
  List<int> exp = <int>[];
  List<int> wmap = <int>[];
  final Float32List audio = Float32List(16000 * _maxSeconds);
  int samples = 0;
  int lastUpdateSamples = 0;
  final Float32List raw = Float32List((16000 * _maxSeconds ~/ 160 + _leadFrames + 8) * 80);
  int rawFrames = 0;
  // Tempo normalisation: `cur` is what the model sees (raw frames when tempo == 1, otherwise the stretched copy `rawS`).
  final Float32List rawS = Float32List((16000 * _maxSeconds ~/ 160 + _leadFrames + 8) * _stretchCap * 80);
  int sFrames = 0;
  double tempo = 1.0; // carried across sessions: a fast reader stays fast on the next ayah
  double pendingTempo = 1.0;
  int tempoCheckAt = 0;
  Float32List get cur => tempo == 1.0 ? raw : rawS;
  int get curFrames => tempo == 1.0 ? rawFrames : sFrames;
  int lastFeedUs = 0;
  bool tooLong = false;
  bool active = false;
  bool pendingFinish = false;
  int finishUs = 0;
  // Logits of the latest pass over audio[0, passSamples): a quiet tail at stop reuses them instead of a new pass.
  final Float64List stitched = Float64List((_maxSeconds * 25 + 64) * _stretchCap * kQpsClasses);
  int stitchedFrames = 0;
  String lastDiag = ''; // evidence lines of the last final verdict (vowel peaks, madd counts...) shown in the accuracy sheet
  // The same committed chunks at 50 fps (log-probs): decoded madd counts and the presence of qalqala / ghunna / mim sounds are read here.
  final Float64List stitched50 = Float64List((_maxSeconds * 50 + 128) * _stretchCap * kQpsClasses);
  int stitched50Frames = 0;
  Float32List? last50; // 50 fps output of the latest _run
  int last50Frames = 0;
  Float64List? lp50Logits; // what the judge gets next (verify role only); lead already dropped
  int lp50Frames = 0;
  // The tafkheem/tarqeeq head, carried exactly like the 50 fps phoneme stream above (same rows, K = kTafkheemClasses columns).
  final Float64List stitchedTk = Float64List((_maxSeconds * 50 + 128) * _stretchCap * kTafkheemClasses);
  int stitchedTkFrames = 0;
  Float32List? lastTk; // tafkheem rows of the latest _run (null = the model has no such output)
  Float64List? lpTkLogits; // what the judge gets next, aligned with lp50Logits
  bool suspect = false; // the quick live path doubted a word: a full-context pass decides at the next pause
  int lastVerifySamples = 0;
  int chunkLevel = 0; // index into _chunkLevels (0 = most accurate)
  int aheadStreak = 0;
  double lastInferMs = 0;
  double energy = 0;
  List<List<Object?>?> verified = <List<Object?>?>[];
  Float64List? cacheLogits;
  int cacheFrames = 0;
  int passSamples = 0;
  double judgeMax = 0;
  double snrDb = 99;
  bool noisy = false;

  double busyMs = 0;
  double inferMax = 0;
  double inferSum = 0;
  int updates = 0;
  double lagSum = 0;
  double lagMax = 0;

  void begin(int s, int surah, int ayah, int lv, {int skip = 0, bool locate = false}) {
    sid = s;
    locating = locate;
    locDone = false;
    _locLastM = 0;
    locHintSurah = surah;
    locHintAyah = ayah;
    answersFinal = true;
    active = true;
    pendingFinish = false;
    cacheLogits = null;
    cacheFrames = 0;
    passSamples = 0;
    judgeMax = 0;
    stitchedFrames = 0;
    stitched50Frames = 0;
    stitchedTkFrames = 0;
    lp50Logits = null;
    lpTkLogits = null;
    lp50Frames = 0;
    suspect = false;
    lastVerifySamples = 0;
    chunkLevel = _chooseLevel(rho);
    aheadStreak = 0;
    energy = 0;
    level = SensitivityLevel.values[lv];
    samples = 0;
    lastUpdateSamples = 0;
    rawFrames = 0;
    sFrames = 0;
    pendingTempo = tempo;
    tempoCheckAt = 0;
    tooLong = false;
    snrDb = 99;
    noisy = false;
    busyMs = 0;
    inferMax = 0;
    inferSum = 0;
    updates = 0;
    lagSum = 0;
    lagMax = 0;
    final QpsAyah a = qps.ayah(surah, locate ? 1 : ayah);
    words = skip > 0 ? a.words.sublist(math.min(skip, a.words.length - 1)) : a.words;
    nw = words.length;
    final QpsAyah? nx = qps.tryAyah(surah, (locate ? 1 : ayah) + 1);
    look = nx == null ? 0 : math.min(_lookWords, nx.words.length);
    final List<ExpectedWord> ahead = <ExpectedWord>[...words, if (nx != null) ...nx.words.sublist(0, look)];
    verified = List<List<Object?>?>.filled(words.length, null);
    exp = <int>[];
    wmap = <int>[];
    for (int i = 0; i < ahead.length; i++) {
      for (final int cp in ahead[i].wasl.runes) {
        if (cp == 0x20) {
          continue; // letter names (2:1, 3:1 ...) are separated by spaces: a separator, not a sound (same rule as judgeAyah)
        }
        exp.add(kQpsVocab.indexOf(String.fromCharCode(cp)));
        wmap.add(i);
      }
    }
  }

  // ---- locating the reader (no ayah chosen): match the decoded sounds against the consonant skeleton of the WHOLE Quran --------
  bool locating = false;
  bool locDone = false;
  int locHintSurah = 1;
  int locHintAyah = 1;
  int _locLastM = 0;
  bool _locBuilt = false;
  List<int> _locRef = <int>[];
  final List<int> _locWordStart = <int>[]; // index in _locRef where each word begins
  final List<int> _locWordSurah = <int>[];
  final List<int> _locWordAyah = <int>[];
  final List<int> _locWordIdx = <int>[];

  /// Only the letters (ids 1..28: hamza .. ya): vowels, madd signs and the tajweed signs of the model are left out.
  static bool _isSkeletonId(int id) => id >= 1 && id <= 28;

  /// Consonant skeleton of all 114 surahs (shadda / repeated letters collapsed): robust to the vowel, madd and tajweed slips the
  /// judge is for. Built once per worker (about a quarter of a million letters).
  void _buildLocateIndex() {
    if (_locBuilt) {
      return;
    }
    final List<int> ref = <int>[];
    for (int su = 1; su <= 114; su++) {
      for (int a = 1;; a++) {
        final QpsAyah? ay = qps.tryAyah(su, a);
        if (ay == null) {
          break;
        }
        for (int w = 0; w < ay.words.length; w++) {
          _locWordStart.add(ref.length);
          _locWordSurah.add(su);
          _locWordAyah.add(a);
          _locWordIdx.add(w);
          for (final int cp in ay.words[w].wasl.runes) {
            if (cp == 0x20) {
              continue;
            }
            final int id = kQpsVocab.indexOf(String.fromCharCode(cp));
            if (_isSkeletonId(id) && (ref.isEmpty || ref.last != id)) {
              ref.add(id);
            }
          }
        }
      }
    }
    _locRef = ref;
    _locBuilt = true;
  }

  void _emitLocate(bool found, int surah, int ayah, int word, double distance) {
    locDone = true;
    send.send(<Object?>['locate', sid, found, surah, ayah, word, distance]);
  }

  // Trigram index of the skeleton (CSR layout): where every run of three letters occurs. It points the search at the few places
  // that can match, so one search is a few thousand cell updates instead of ten million (same answers on the 23 recordings).
  static const int _triKeys = 28 * 28 * 28;
  Int32List _triStart = Int32List(0);
  Int32List _triPos = Int32List(0);

  void _buildTrigramIndex() {
    final List<int> r = _locRef;
    final int n = r.length;
    final Int32List counts = Int32List(_triKeys + 1);
    for (int p = 0; p + 2 < n; p++) {
      counts[(((r[p] - 1) * 28 + (r[p + 1] - 1)) * 28 + (r[p + 2] - 1)) + 1]++;
    }
    for (int k = 0; k < _triKeys; k++) {
      counts[k + 1] += counts[k];
    }
    final Int32List fill = Int32List.fromList(counts);
    final Int32List pos = Int32List(counts[_triKeys]);
    for (int p = 0; p + 2 < n; p++) {
      final int key = ((r[p] - 1) * 28 + (r[p + 1] - 1)) * 28 + (r[p + 2] - 1);
      pos[fill[key]++] = p;
    }
    _triStart = counts;
    _triPos = pos;
  }

  /// One locating pass on the audio heard so far. Semi-global edit distance (free start and end) of the decoded skeleton against
  /// the places of the whole Quran that share at least two runs of three letters with it; the reader begins at the word whose start
  /// is nearest to the best match start. Validated on the model's real output for 23 recordings: 20 right, none wrong, the rest
  /// simply not decided yet (wrong hint included).
  void locateStep(Float64List logits, int frames) {
    if (locDone) {
      return;
    }
    final ({List<int> tokens, List<List<int>> spans}) dec = greedyDecode(logits, kQpsClasses, frames);
    final List<int> d = <int>[];
    for (final int t in dec.tokens) {
      if (_isSkeletonId(t) && (d.isEmpty || d.last != t)) {
        d.add(t);
      }
    }
    // 8 sounds already place the reader; a slow, tartil reciter says few sounds per second, so wait as long as needed:
    // give up only after 30 s of audio.
    final bool enough = d.length >= 8;
    final bool late = samples >= 16000 * 30;
    if (!enough && !late) {
      return;
    }
    if (!enough) {
      _emitLocate(false, 0, 0, 0, 1.0);
      return;
    }
    if (d.length > 40) {
      d.removeRange(40, d.length);
    }
    if (d.length < _locLastM + 2 && d.length < 40 && !late) {
      return;
    }
    _locLastM = d.length;
    if (!_locBuilt) {
      _buildLocateIndex();
      _buildTrigramIndex();
    }
    final List<int> r = _locRef;
    final int n = r.length;
    final int m = d.length;
    if (n == 0) {
      _emitLocate(false, 0, 0, 0, 1.0);
      return;
    }
    // 1) where can it be? Votes of the shared trigrams, by start position (buckets of 8).
    final Map<int, int> votes = <int, int>{};
    for (int i = 0; i + 2 < m; i++) {
      final int key = ((d[i] - 1) * 28 + (d[i + 1] - 1)) * 28 + (d[i + 2] - 1);
      final int from = _triStart[key];
      final int to = _triStart[key + 1];
      if (to - from > 400) {
        continue; // a run that common says nothing
      }
      for (int q = from; q < to; q++) {
        final int bucket = (_triPos[q] - i) >> 3;
        votes[bucket] = (votes[bucket] ?? 0) + 1;
      }
    }
    final List<int> buckets = <int>[for (final MapEntry<int, int> e in votes.entries) if (e.value >= 2) e.key];
    if (buckets.isEmpty) {
      if (late) {
        _emitLocate(false, 0, 0, 0, 1.0);
      }
      return;
    }
    buckets.sort((int x, int y) => votes[y]!.compareTo(votes[x]!));
    final List<List<int>> wins = <List<int>>[
      for (final int b in buckets.take(60)) <int>[math.max(0, b * 8 - 12), math.min(n, b * 8 + 8 + m + 12)],
    ]..sort((List<int> x, List<int> y) => x[0].compareTo(y[0]));
    final List<List<int>> merged = <List<int>>[];
    for (final List<int> w in wins) {
      if (merged.isNotEmpty && w[0] <= merged.last[1]) {
        merged.last[1] = math.max(merged.last[1], w[1]);
      } else {
        merged.add(<int>[w[0], w[1]]);
      }
    }
    // 2) the exact distance inside those windows only
    final List<int> endDist = <int>[];
    final List<int> endStart = <int>[];
    for (final List<int> w in merged) {
      final int lo = w[0];
      final int len = w[1] - w[0];
      Int32List prevD = Int32List(len + 1);
      Int32List prevS = Int32List(len + 1);
      Int32List curD = Int32List(len + 1);
      Int32List curS = Int32List(len + 1);
      for (int j = 0; j <= len; j++) {
        prevS[j] = j;
      }
      for (int i = 1; i <= m; i++) {
        curD[0] = i;
        curS[0] = 0;
        final int di = d[i - 1];
        for (int j = 1; j <= len; j++) {
          int best = prevD[j - 1] + (r[lo + j - 1] == di ? 0 : 1);
          int start = prevS[j - 1];
          final int up = prevD[j] + 1;
          if (up < best) {
            best = up;
            start = prevS[j];
          }
          final int left = curD[j - 1] + 1;
          if (left < best) {
            best = left;
            start = curS[j - 1];
          }
          curD[j] = best;
          curS[j] = start;
        }
        final Int32List td = prevD;
        prevD = curD;
        curD = td;
        final Int32List ts = prevS;
        prevS = curS;
        curS = ts;
      }
      for (int j = 1; j <= len; j++) {
        endDist.add(prevD[j]);
        endStart.add(prevS[j] + lo);
      }
    }
    int bestD = m + 1;
    for (final int e in endDist) {
      if (e < bestD) {
        bestD = e;
      }
    }
    // few sounds: at most ONE wrong sound; more sounds: up to a third wrong (a slip of the reciter, or of the model)
    final int allowed = m >= 12 ? (m * 0.34).floor() : 1;
    if (bestD > allowed) {
      if (late) {
        _emitLocate(false, 0, 0, 0, bestD / m);
      }
      return;
    }
    final int hintId = locHintSurah * 1000 + locHintAyah;
    int hintWord = 0;
    for (int k = 0; k < _locWordAyah.length; k++) {
      if (_locWordSurah[k] * 1000 + _locWordAyah[k] >= hintId) {
        hintWord = k;
        break;
      }
    }
    // Among the ends with the best distance (an exactly repeated phrase gives several), take the one nearest to the hinted ayah.
    int chosenStart = -1;
    int chosenGap = 1 << 30;
    for (int k = 0; k < endDist.length; k++) {
      if (endDist[k] != bestD) {
        continue;
      }
      final int gap = (_locWordStart[hintWord] - endStart[k]).abs();
      if (chosenStart < 0 || gap < chosenGap) {
        chosenStart = endStart[k];
        chosenGap = gap;
      }
    }
    // The same words (or almost) in ANOTHER place of the Quran make the answer a guess: keep listening, the next words tell them
    // apart. Only at 40 sounds does the hint decide.
    if (m < 40) {
      final int slack = m < 12 ? 1 : 0;
      for (int k = 0; k < endDist.length; k++) {
        if (endDist[k] <= bestD + slack && (endStart[k] - chosenStart).abs() > m + 3) {
          if (late) {
            _emitLocate(false, 0, 0, 0, bestD / m);
          }
          return;
        }
      }
    }
    int word = 0;
    int bestGap = 1 << 30;
    for (int k = 0; k < _locWordStart.length; k++) {
      final int g = (_locWordStart[k] - chosenStart).abs();
      if (g < bestGap) {
        bestGap = g;
        word = k;
      }
    }
    _emitLocate(true, _locWordSurah[word], _locWordAyah[word], _locWordIdx[word], bestD / m);
  }

  Map<String, Object?> perf(int audioSamples) {
    final double audioMs = audioSamples / 16.0;
    return <String, Object?>{
      'updates': updates,
      'inferMsMean': updates == 0 ? 0 : (inferSum / updates).round(),
      'inferMsMax': inferMax.round(),
      'workerRtf': audioMs <= 0 ? 0.0 : double.parse((busyMs / audioMs).toStringAsFixed(2)),
      'lagMsMean': updates == 0 ? 0 : (lagSum / updates).round(),
      'lagMsMax': lagMax.round(),
      'judgeMsMax': judgeMax.round(),
      'audioMs': audioMs.round(),
      'snrDb': double.parse(snrDb.toStringAsFixed(1)),
      'noisy': noisy,
      'role': fullContextRole ? 'verify' : 'live',
      'chunkLevel': chunkLevel,
      'rho': double.parse(rho.toStringAsFixed(2)),
      'ortThreads': model.threads,
      'xnnpack': model.xnnpack,
      'liveWindowS': win / 100,
      'realRate': double.parse(realRate.toStringAsFixed(1)),
      'tempo': tempo,
      'diag': lastDiag,
    };
  }

  void addAudio(Float32List x, int us) {
    final int room = audio.length - samples;
    if (x.length > room) {
      tooLong = true;
    }
    final int n = math.min(room, x.length);
    audio.setRange(samples, samples + n, x);
    for (int i = 0; i < n; i++) {
      energy += x[i] * x[i];
    }
    samples += n;
    lastFeedUs = us;
  }

  /// Computes the raw frames of the new audio and the quality proxy. Returns the fbank frame count (< _minFrames: too short).
  int _featurize() {
    final int totalRaw = WhisperMel.frameCount(samples); // model timeline: includes the 40 lead frames
    if (totalRaw - _leadFrames < _minFrames) {
      return 0;
    }
    for (int f = rawFrames; f < totalRaw; f++) {
      fbank.rawFrame(audio, samples, f, raw, f * 80);
    }
    rawFrames = totalRaw;
    if (totalRaw - _leadFrames >= kQualityMinFrames) {
      snrDb = snrProxyDb(Float32List.sublistView(raw, _leadFrames * 80, totalRaw * 80), totalRaw - _leadFrames);
      noisy = snrDb < kCapBelowDb;
    }
    if (pendingTempo != tempo) {
      _applyTempo(pendingTempo);
    }
    if (tempo == 1.0) {
      return totalRaw;
    }
    // stretched stream: frames [0, lead) are copied, the rest is the raw audio frames resampled by `tempo` (< 1 = slower)
    if (sFrames < _leadFrames) {
      for (int i = 0; i < _leadFrames * 80; i++) {
        rawS[i] = raw[i];
      }
      sFrames = _leadFrames;
    }
    while ((sFrames + 1) * 80 <= rawS.length) {
      final double pos = _leadFrames + (sFrames - _leadFrames) * tempo;
      final int i0 = pos.floor();
      if (i0 + 1 > rawFrames - 1) {
        break;
      }
      final double w = pos - i0;
      final int a = i0 * 80;
      final int o = sFrames * 80;
      for (int c = 0; c < 80; c++) {
        rawS[o + c] = raw[a + c] * (1 - w) + raw[a + 80 + c] * w;
      }
      sFrames++;
    }
    return sFrames;
  }

  /// A new tempo invalidates everything computed on the old time axis (the audio itself is kept).
  void _applyTempo(double t) {
    tempo = t;
    sFrames = 0;
    stitchedFrames = 0;
    stitched50Frames = 0;
    stitchedTkFrames = 0;
    cacheLogits = null;
    cacheFrames = 0;
    passSamples = 0;
    lp50Logits = null;
    lpTkLogits = null;
    lp50Frames = 0;
    lastVerifySamples = 0;
    aheadStreak = 0;
  }


  /// The speaking rate is measured for the accuracy sheet only.
  void _updateFastMode(int reachedTokens, List<List<int>> spans, int lastWord, int decodedTokens) {
    if (spans.length < 12) return;
    final double sec = (spans.last[1] - spans.first[0]) / _fps;
    if (sec < 1.0 || reachedTokens < 12) return;
    realRate = reachedTokens / sec / tempo;
    wordRate = lastWord >= 0 ? (lastWord + 1) / sec / tempo : 0;
  }

  /// Reads the reader's real speaking rate (expected sounds reached per second of speech) and schedules a tempo change.
  void _calibrateTempo(int reachedTokens, List<List<int>> spans) {
    if (spans.length < 20 || samples - tempoCheckAt < _tempoCheckSamples) {
      return;
    }
    tempoCheckAt = samples;
    final double secStretched = (spans.last[1] - spans.first[0]) / _fps;
    if (secStretched < 2.0 || reachedTokens < 20) {
      return;
    }
    final double rate = reachedTokens / secStretched / tempo; // sounds per second of REAL speech
    double f = rate > _rateHigh ? _rateTarget / rate : 1.0;
    f = (math.min(1.0, math.max(_tempoMin, f)) * 20).round() / 20; // 0.05 steps
    if ((f - tempo).abs() >= 0.1) {
      pendingTempo = f;
    }
  }

  ({Float32List logits, int frames}) _run(int fromFrame, int total) {
    final ({Float32List mel, int frames}) w = WhisperMel.finishWindow(
      Float32List.sublistView(cur, fromFrame * 80, total * 80),
      total - fromFrame,
    );
    final Stopwatch sw = Stopwatch()..start();
    final ({Float32List logits, int frames}) out50 = model.run(w.mel, w.frames);
    final double ms = sw.elapsedMicroseconds / 1000.0;
    inferSum += ms;
    inferMax = math.max(inferMax, ms);
    lastInferMs = ms;
    final Float32List lp50 = _blankSilence(out50.logits, out50.frames, fromFrame, w.frames);
    last50 = lp50;
    last50Frames = out50.frames;
    final Float32List? tkRaw = model.lastTafkheem;
    lastTk = (tkRaw != null && model.lastTafkheemClasses == kTafkheemClasses && tkRaw.length == out50.frames * kTafkheemClasses)
        ? _blankSilenceN(tkRaw, out50.frames, kTafkheemClasses, fromFrame, w.frames)
        : null;
    return _to25fps(lp50, out50.frames);
  }

  // ---- speechless-window gate and quiet rows (mirror of `whisper_stream.speechless` / `quiet_rows`; 0.7.3) -----------------------
  // Each pass normalises its window on the window's loudest frame, so a window with only room noise is stretched until the noise looks
  // like speech and the student writes phantom sounds there; the verify worker commits such a chunk once and the judge then fits the
  // first words onto the phantoms and blames the real speech (feedback S055A070W03). Frame power = sum(exp(ln mel)) = ~760 * rms^2.
  static const double _gatePower = 0.1; // a window whose loudest frame is below this has no speech: every row blank (rms ~0.011)
  static const double _quietPower = 0.06; // a row with 80 ms around it all below this is blank (rms ~0.009)
  static const int _quietContext = 3; // mel frames either side of the two a 50 fps row covers

  /// [lp] 50 fps log-probs of the window [fromFrame, fromFrame + melFrames) of [cur]. Returns [lp] itself when nothing is silent,
  /// otherwise a copy with the silent rows set to blank (log 1) and every other class to log 1e-10.
  Float32List _blankSilence(Float32List lp, int rows, int fromFrame, int melFrames) => _blankSilenceN(lp, rows, kQpsClasses, fromFrame, melFrames);

  /// The same mask for any head with [classes] columns (class 0 = blank): the phoneme stream (43) and the tafkheem head (4).
  Float32List _blankSilenceN(Float32List lp, int rows, int classes, int fromFrame, int melFrames) {
    if (melFrames <= 0 || rows <= 0) {
      return lp;
    }
    final int v = classes;
    final Float64List power = Float64List(melFrames);
    final Float32List mel = cur;
    double peak = 0;
    for (int t = 0; t < melFrames; t++) {
      double sum = 0;
      final int base = (fromFrame + t) * 80;
      for (int k = 0; k < 80; k++) {
        sum += math.exp(mel[base + k]);
      }
      power[t] = sum;
      if (sum > peak) {
        peak = sum;
      }
    }
    final bool speechless = peak < _gatePower;
    // loud[t] = number of frames in [0, t) that are NOT quiet (prefix counts: a row is quiet when its whole neighbourhood has none)
    final Int32List loud = Int32List(melFrames + 1);
    for (int t = 0; t < melFrames; t++) {
      loud[t + 1] = loud[t] + (power[t] < _quietPower ? 0 : 1);
    }
    Float32List? out;
    for (int j = 0; j < rows; j++) {
      bool blank = speechless;
      if (!blank) {
        final int lo = math.max(0, 2 * j - _quietContext);
        final int hi = math.min(melFrames, 2 * j + 2 + _quietContext);
        blank = hi > lo && loud[hi] - loud[lo] == 0;
      }
      if (blank) {
        out ??= Float32List.fromList(lp);
        for (int c = 0; c < v; c++) {
          out[j * v + c] = c == 0 ? 0.0 : (v == kTafkheemClasses && c >= kTafkheemProbs ? -1000.0 : -23.0); // -1000 = no thickening score in silence
        }
      }
    }
    return out ?? lp;
  }

  /// 50 fps log-probs -> 25 fps (mirror of `whisper_stream.to_25fps`): non-blank = max over the pair, blank = min, renormalised.
  /// Spikes survive and the judge keeps its 25 fps contract.
  static ({Float32List logits, int frames}) _to25fps(Float32List lp, int f50) {
    const int v = kQpsClasses;
    final int f25 = (f50 + 1) ~/ 2;
    final Float32List out = Float32List(f25 * v);
    final Float64List q = Float64List(v);
    for (int j = 0; j < f25; j++) {
      final int a = 2 * j;
      final bool pair = a + 1 < f50;
      double sum = 0;
      for (int c = 0; c < v; c++) {
        final double pa = math.exp(lp[a * v + c]);
        if (!pair) {
          q[c] = pa;
        } else {
          final double pb = math.exp(lp[(a + 1) * v + c]);
          q[c] = c == 0 ? math.min(pa, pb) : math.max(pa, pb);
        }
        sum += q[c];
      }
      for (int c = 0; c < v; c++) {
        out[j * v + c] = math.log(q[c] / sum + 1e-12);
      }
    }
    return (logits: out, frames: f25);
  }

  /// What the judge sees: the committed frames without the 10 lead frames (the model timeline starts 0.4 s before the audio).
  ({Float64List logits, int frames})? _audioView(Float64List all, int frames) {
    if (frames <= _leadOut) {
      return null;
    }
    const int v = kQpsClasses;
    return (logits: Float64List.sublistView(all, _leadOut * v, frames * v), frames: frames - _leadOut);
  }

  /// FULL-context pass over everything heard so far (cost grows with the ayah). Used to decide doubts, at pauses and at stop.
  ({Float64List logits, int frames})? inferFull() {
    if (fullContextRole) {
      return inferChunked(); // the verify worker never re-runs the whole ayah: bounded-cost chunk-commit instead
    }
    final int total = _featurize();
    if (total == 0) {
      return null;
    }
    final ({Float32List logits, int frames}) out = _run(0, total);
    final Float64List l = Float64List(out.logits.length);
    for (int i = 0; i < l.length; i++) {
      l[i] = out.logits[i];
    }
    final ({Float64List logits, int frames})? view = _audioView(l, out.frames);
    if (view == null) {
      return null;
    }
    cacheLogits = view.logits;
    cacheFrames = view.frames;
    passSamples = samples;
    return view;
  }

  /// CHUNK-COMMIT pass (verify worker): decodes the next chunk once, from a window with left and right context, and commits
  /// only that chunk's frames. Cost per audio second is constant (mirror of `tools/scoring_ref/chunked.py`, guarded by
  /// `test/test_chunked.py`). Returns null when there is nothing new to judge (never an empty verdict), except at the final
  /// pass, which completes every remaining frame and returns all committed logits.
  ({Float64List logits, int frames})? inferChunked({bool isFinal = false}) {
    final int total = _featurize();
    if (total == 0) {
      return null;
    }
    const int v = kQpsClasses;
    bool ran = false;
    while (true) {
      final ({int fs, int fe, int to})? p = _chunkPlan(total, stitchedFrames, chunkLevel, isFinal);
      if (p == null) {
        break;
      }
      final (double, double, double) lv = _chunkLevels[chunkLevel];
      final int rf = (lv.$3 * _fps).round();
      final double excessS = (_outFrames(total) - rf - stitchedFrames) / _fps - lv.$2;
      final ({Float32List logits, int frames}) out = _run(p.fs, p.fe);
      final int f0 = p.fs ~/ _group;
      final int src = stitchedFrames - f0;
      final int n = p.to - stitchedFrames;
      if (src < 0 || out.frames < src + n || p.to > stitched.length ~/ v) {
        throw StateError('chunk window does not cover the planned frames');
      }
      for (int i = 0; i < n * v; i++) {
        stitched[stitchedFrames * v + i] = out.logits[src * v + i];
      }
      final Float32List? l50 = last50;
      if (l50 != null) {
        final int a50 = 2 * stitchedFrames - 2 * f0; // first 50 fps row of this chunk inside the window
        final int b50 = math.min(2 * p.to - 2 * f0, last50Frames);
        final int dst = 2 * stitchedFrames;
        if (a50 >= 0 && b50 > a50 && dst + (b50 - a50) <= stitched50.length ~/ v) {
          for (int i = 0; i < (b50 - a50) * v; i++) {
            stitched50[dst * v + i] = l50[a50 * v + i];
          }
          stitched50Frames = dst + (b50 - a50);
          final Float32List? ltk = lastTk;
          const int k = kTafkheemClasses;
          if (ltk != null && ltk.length >= b50 * k && (dst + (b50 - a50)) * k <= stitchedTk.length && stitchedTkFrames == dst) {
            for (int i = 0; i < (b50 - a50) * k; i++) {
              stitchedTk[dst * k + i] = ltk[a50 * k + i];
            }
            stitchedTkFrames = dst + (b50 - a50);
          }
        }
      }
      stitchedFrames = p.to;
      ran = true;
      if (!isFinal) {
        final ({int level, int streak}) nl = _nextLevel(chunkLevel, excessS, aheadStreak);
        chunkLevel = nl.level;
        aheadStreak = nl.streak;
        break; // one chunk per call: the verdict of what was just committed must not wait for a long catch-up
      }
    }
    if (stitchedFrames == 0 || (!isFinal && !ran)) {
      return null;
    }
    final int lead50 = 2 * _leadOut;
    if (stitched50Frames > lead50) {
      lp50Logits = Float64List.sublistView(stitched50, lead50 * v, stitched50Frames * v);
      lp50Frames = stitched50Frames - lead50;
      // the tafkheem rows exist only when EVERY committed chunk had them (same row count as the phoneme stream)
      lpTkLogits = stitchedTkFrames == stitched50Frames ? Float64List.sublistView(stitchedTk, lead50 * kTafkheemClasses, stitched50Frames * kTafkheemClasses) : null;
    } else {
      lp50Logits = null;
      lpTkLogits = null;
      lp50Frames = 0;
    }
    return _audioView(stitched, stitchedFrames);
  }

  /// LIVE pass: the model sees only the last 4 s (constant cost) and the result is stitched onto the cached logits
  /// (`tools/scoring_ref/stitch.py` is the reference; `test/test_stitch.py` guards the index maths).
  ({Float64List logits, int frames})? inferWindow() {
    final int total = _featurize();
    if (total == 0) {
      return null;
    }
    int fs = math.max(0, (total - win) ~/ _group * _group);
    if (fs > 0 && fs ~/ _group > stitchedFrames) {
      fs = 0; // a gap (very slow device): restart from the beginning instead of leaving frames unfilled
    }
    final ({Float32List logits, int frames}) out = _run(fs, total);
    const int v = kQpsClasses;
    final int f0 = fs ~/ _group;
    final int keep = f0 == 0 ? 0 : math.min(f0 + _margin, stitchedFrames);
    final int src = keep - f0;
    final int rows = math.min(out.frames - src, stitched.length ~/ v - keep);
    for (int i = 0; i < rows * v; i++) {
      stitched[keep * v + i] = out.logits[src * v + i];
    }
    stitchedFrames = keep + rows;
    return _audioView(stitched, stitchedFrames);
  }

  /// true when the last 0.6 s is much quieter than the recording as a whole (the reader paused).
  bool get paused {
    if (samples < _pauseSamples * 2 || samples <= 0) {
      return false;
    }
    double tail = 0;
    for (int i = samples - _pauseSamples; i < samples; i++) {
      tail += audio[i] * audio[i];
    }
    final double rmsTail = math.sqrt(tail / _pauseSamples);
    final double rmsAll = math.sqrt(energy / samples);
    return rmsTail < _reuseQuietRatio * rmsAll;
  }

  /// At stop: the latest pass is final enough when what it has not heard is (almost) only quiet.
  bool _canReuseCache() {
    if (cacheLogits == null || passSamples <= 0) {
      return false;
    }
    final int extra = samples - passSamples;
    if (extra <= _reuseExtraSamples) {
      return true;
    }
    if (extra > _reuseMaxExtraSamples) {
      return false;
    }
    double eTail = 0;
    for (int i = passSamples; i < samples; i++) {
      eTail += audio[i] * audio[i];
    }
    double eHead = 0;
    for (int i = 0; i < passSamples; i++) {
      eHead += audio[i] * audio[i];
    }
    final double rmsTail = math.sqrt(eTail / extra);
    final double rmsHead = math.sqrt(eHead / passSamples);
    return rmsTail < _reuseQuietRatio * rmsHead;
  }

  /// One word on the wire: [tier, reached, notes, verified].
  List<Object?> _entry(WordJudgement w, bool isVerified) {
    // Decisive policy: in a full-context verdict a doubt token is dropped and the word is "error" only if a token is a certain error.
    final bool decide = kDecisiveDoubts && isVerified;
    final Tier base = decide ? (w.tokens.any((TokenEvidence t) => t.tier == Tier.error) ? Tier.error : Tier.ok) : w.tier;
    // Noisy input: the model cannot be trusted to say "error", so it is capped to "doubt" (the only place a doubt is still shown).
    final Tier shown = (noisy && base == Tier.error) ? Tier.doubt : base;
    return <Object?>[
      shown.index,
      true,
      <Object?>[
        for (final TokenEvidence t in w.tokens)
          if (t.tier != Tier.ok && !(decide && t.tier == Tier.doubt))
            <Object?>[
              t.cls,
              t.sym,
              (noisy && t.tier == Tier.error ? Tier.doubt : t.tier).index,
              t.decoded,
              t.alt,
              t.maddGot,
              t.maddLegal,
              t.eventKind,
              t.eventKind == 'madd' ? (t.eventRatio ?? 0).toStringAsFixed(1) : t.eventAlt,
              t.carrier,
            ],
        // advisory tafkheem/tarqeeq notes (weaker evidence, tier ok: they never change a verdict); a CLEAR case is an error token with eventKind 'tafkheem' in the
        // list above. Detail = expected code + heard code, e.g. 'MR' = heavy expected, light heard
        for (final TokenEvidence t in w.tokens)
          if (t.tkHeard != null && t.tier == Tier.ok) <Object?>['tafkheem', t.sym, Tier.ok.index, null, null, null, null, 'tafkheem', '${t.tkExp}${t.tkHeard}', null],
      ],
      isVerified,
      // every token of the word with all of its evidence (the "why this verdict?" sheet and the objection record)
      <Object?>[for (final TokenEvidence t in w.tokens) _diagOf(t)],
    ];
  }

  static double? _r2(double? v) => v == null ? null : double.parse(v.toStringAsFixed(2));

  /// One token with everything the judge knew about it, compact: see TokenDiag.fromWire.
  static List<Object?> _diagOf(TokenEvidence t) => <Object?>[
        t.p,
        t.sym,
        t.cls,
        t.free,
        t.decoded,
        t.tier.index,
        _r2(t.gop),
        t.alt,
        t.start,
        t.end,
        _r2(t.hard),
        _r2(t.soft),
        t.diagKind ?? t.eventKind,
        t.eventAlt,
        _r2(t.diagMargin ?? t.eventMargin),
        _r2(t.diagHard),
        _r2(t.diagSoft),
        _r2(t.eventRatio),
        t.maddGot,
        t.maddLegal,
        t.carrier,
        _r2(t.lCanon),
        _r2(t.lAlt),
        t.tkHeard == null ? null : '${t.tkExp}${t.tkHeard}',
        _r2(t.tkConf),
        _r2(t.tkOther),
      ];

  List<Object?> _pending(int i, int reachedWord) => <Object?>[-1, i <= reachedWord, const <Object?>[], false];

  /// Final verdict: every judged word comes from a full-context decision.
  List<Object?> encode(AyahJudgement j, int judgedWords, int reachedWord, bool isFinal) {
    return <Object?>[
      for (int i = 0; i < words.length; i++)
        (i < judgedWords && i < j.words.length) ? _entry(j.words[i], true) : _pending(i, reachedWord),
    ];
  }

  /// Live verdict. A full-context decision (verified) always wins. The quick window path may only say "correct":
  /// anything it doubts stays pending (no colour) and arms [suspect] so the next pause runs a full-context pass.
  List<Object?> encodeLive(AyahJudgement j, int committed, int reachedWord, {required bool fullContext}) {
    final List<Object?> out = <Object?>[];
    bool doubted = false;
    for (int i = 0; i < words.length; i++) {
      if (i < committed && i < j.words.length) {
        final WordJudgement w = j.words[i];
        if (fullContext) {
          final List<Object?> e = _entry(w, true);
          verified[i] = e;
          out.add(e);
        } else if (verified[i] != null) {
          out.add(verified[i]);
        } else if (w.tier == Tier.ok) {
          out.add(_entry(w, false));
        } else {
          doubted = true;
          out.add(_pending(i, reachedWord));
        }
      } else {
        out.add(verified[i] ?? _pending(i, reachedWord));
      }
    }
    suspect = fullContext ? false : doubted;
    return out;
  }

  void emitEmpty(bool isFinal, String? error, int reached) {
    send.send(<Object?>[
      'verdict',
      sid,
      isFinal,
      '',
      <Object?>[
        for (int i = 0; i < words.length; i++) <Object?>[-1, i <= reached, const <Object?>[]],
      ],
      perf(samples),
      error,
    ]);
  }

  /// How far the reciter got: the word of the last expected token that the decode matched (or substituted).
  ({int lastWord, List<int> tokens, List<List<int>> spans, EditAlignment al, bool wordDone, int trailing, int end}) _reach(Float64List lp, int frames) {
    // Fast recitation: 25 fps merges neighbouring sounds (about 18 sounds/s needs > 25 frames/s once repeats need blanks),
    // so when the model's native 50 fps output is available the decode is read from it and mapped back to 25 fps spans.
    ({List<int> tokens, List<List<int>> spans}) dec;
    final Float64List? l50 = lp50Logits;
    if (l50 != null && lp50Frames >= 2 * frames - 2 && lp50Frames > 0) {
      final ({List<int> tokens, List<List<int>> spans}) d50 = greedyDecode(l50, kQpsClasses, math.min(lp50Frames, 2 * frames));
      dec = (tokens: d50.tokens, spans: <List<int>>[for (final List<int> sp in d50.spans) <int>[sp[0] ~/ 2, math.min((sp[1] + 1) ~/ 2, frames)]]);
    } else {
      dec = greedyDecode(lp, kQpsClasses, frames);
    }
    // Align the decode to the START of the ayah (a partial recitation must not be scattered over the whole ayah).
    final int end = prefixEnd(exp, dec.tokens);
    final EditAlignment al = editAlign(exp.sublist(0, end), dec.tokens);
    int lastWord = -1;
    for (int p = end - 1; p >= 0; p--) {
      if (al.status[p] != 'del') {
        lastWord = wmap[p];
        break;
      }
    }
    // Has the reciter FINISHED the last reached word? (all its tokens matched, then the model stayed blank for a while)
    bool wordDone = false;
    if (lastWord >= 0) {
      int lastTokenOfWord = end - 1;
      while (lastTokenOfWord + 1 < exp.length && wmap[lastTokenOfWord + 1] == lastWord) {
        lastTokenOfWord++;
      }
      wordDone = lastTokenOfWord < end && al.status[lastTokenOfWord] != 'del';
    }
    final int trailing = dec.spans.isEmpty ? 0 : frames - dec.spans.last[1];
    return (lastWord: lastWord, tokens: dec.tokens, spans: dec.spans, al: al, wordDone: wordDone, trailing: trailing, end: end);
  }

  /// Frame where the audio of [word] (its last matched token) ends, +margin: the judge must not see the next ayah's sound.
  int _cropAfter(int word, EditAlignment al, List<List<int>> spans, int frames) {
    int lastTok = -1;
    for (int p = al.status.length - 1; p >= 0; p--) {
      if (wmap[p] == word && al.decodedIndex[p] >= 0) {
        lastTok = al.decodedIndex[p];
        break;
      }
    }
    return lastTok >= 0 ? math.min(spans[lastTok][1] + _cropMargin, frames) : frames;
  }

  /// Audio sample (16 kHz) where the next ayah's first heard token begins, or -1 while the reader is still inside this ayah.
  int _nextAyahStart(EditAlignment al, List<List<int>> spans) {
    for (int p = 0; p < al.status.length; p++) {
      if (wmap[p] >= nw && al.decodedIndex[p] >= 0) {
        return (spans[al.decodedIndex[p]][0] * 640 * tempo).round(); // 25 fps frames -> REAL samples (view frames exclude the lead; tempo undoes the stretch)
      }
    }
    return -1;
  }

  /// [verify] runs a FULL-context pass instead of the quick window (used at a pause when a word is in doubt).
  void update({required bool isFinal, required int finishUs, bool verify = false}) {
    if (tooLong) {
      emitEmpty(isFinal, 'الآية أطول من $_maxSeconds ثانية؛ قسّم التلاوة.', -1);
      return;
    }
    final Stopwatch busy = Stopwatch()..start();
    if (isFinal) {
      _final(busy, finishUs);
      return;
    }
    // Locating reads ALL the audio heard so far (the 4 s window of the quick pass would hold too few sounds of a slow reciter).
    final ({Float64List logits, int frames})? r = (verify || locating) ? inferFull() : inferWindow();
    if (verify) {
      lastVerifySamples = samples;
    }
    if (locating) {
      if (r != null) {
        locateStep(r.logits, r.frames);
      }
      busyMs += busy.elapsedMicroseconds / 1000.0;
      return;
    }
    if (r == null && fullContextRole) {
      busyMs += busy.elapsedMicroseconds / 1000.0;
      return; // no new chunk yet: keep the verdict already shown
    }
    if (r == null) {
      emitEmpty(false, null, -1);
      return;
    }
    if (snrDb < kRefuseBelowDb) {
      busyMs += busy.elapsedMicroseconds / 1000.0;
      emitEmpty(false, null, -1);
      return;
    }
    const int v = kQpsClasses;
    const ScoringCalibration cal = ScoringCalibration();
    // Live: find how far the reciter got, judge only the words behind the one being spoken.
    final Float64List lp = logSoftmax(r.logits, v, cal.temperatureConsonant);
    final ({int lastWord, List<int> tokens, List<List<int>> spans, EditAlignment al, bool wordDone, int trailing, int end}) reach = _reach(lp, r.frames);
    final int lastWord = reach.lastWord;
    _calibrateTempo(reach.end, reach.spans);
    _updateFastMode(reach.end, reach.spans, lastWord, reach.tokens.length);
    final ({List<int> tokens, List<List<int>> spans}) dec = (tokens: reach.tokens, spans: reach.spans);
    final EditAlignment al = reach.al;
    // A word is judged once the reciter moved on to the next one, or finished it and went quiet for ~0.4 s.
    int committed = lastWord > 0 ? lastWord : 0;
    if (lastWord >= 0 && reach.wordDone && reach.trailing >= _wordEndBlank) {
      committed = lastWord + 1;
    }
    // The reader already moved into the next ayah: every word of THIS ayah is finished (no silence needed).
    committed = math.min(committed, nw);
    final int nextStart = lastWord >= nw ? _nextAyahStart(al, dec.spans) : -1;
    final String decodedText = dec.tokens.map((int i) => kQpsVocab[i]).join();
    if (committed == 0) {
      busyMs += busy.elapsedMicroseconds / 1000.0;
      emitEmpty(false, null, lastWord);
      return;
    }
    int lastTok = -1;
    for (int p = al.status.length - 1; p >= 0; p--) {
      if (wmap[p] == committed - 1 && al.decodedIndex[p] >= 0) {
        lastTok = al.decodedIndex[p];
        break;
      }
    }
    int crop = lastTok >= 0 ? dec.spans[lastTok][1] + _cropMargin : r.frames;
    crop = math.min(crop, r.frames);
    final List<ExpectedWord> prefix = words.sublist(0, committed);
    final Stopwatch jsw = Stopwatch()..start();
    final int crop50 = math.min(2 * crop, lp50Frames);
    final AyahJudgement j = judgeAyah(
      Float64List.sublistView(r.logits, 0, crop * v),
      crop,
      prefix,
      cal: cal,
      level: level,
      lp50: lp50Logits == null ? null : Float64List.sublistView(lp50Logits!, 0, crop50 * v),
      frames50: lp50Logits == null ? 0 : crop50,
      tk50: (lp50Logits == null || lpTkLogits == null) ? null : Float64List.sublistView(lpTkLogits!, 0, crop50 * kTafkheemClasses),
      tkFrames: (lp50Logits == null || lpTkLogits == null) ? 0 : crop50,
      ayahEnd: committed >= nw,
      continues: lastWord >= nw,
      tajweed: tajweed,
      tempo: tempo,
    );
    judgeMax = math.max(judgeMax, jsw.elapsedMicroseconds / 1000.0);
    busyMs += busy.elapsedMicroseconds / 1000.0;
    if (j.error != null) {
      // A live hiccup (e.g. too few frames for the prefix) must not interrupt the reciter: the final pass reports.
      emitEmpty(false, null, lastWord);
      return;
    }
    updates++;
    final double lag = (DateTime.now().microsecondsSinceEpoch - lastFeedUs) / 1000.0;
    lagSum += lag;
    lagMax = math.max(lagMax, lag);
    send.send(<Object?>[
      'verdict',
      sid,
      false,
      decodedText,
      encodeLive(j, committed, lastWord, fullContext: verify),
      perf(samples)
        ..['expected'] = j.expected
        ..['calibration'] = j.calibrationStatus,
      null,
      nextStart,
    ]);
  }

  /// Compact evidence for tuning: every vowel that is not clearly fine (peaks of fatha F / damma D / kasra K) and every madd / event
  /// that was flagged, so a screenshot of the accuracy sheet tells what the model heard.
  String _diagLines(AyahJudgement j) {
    final StringBuffer b = StringBuffer();
    int lines = 0;
    String f(double x) => x.toStringAsFixed(2);
    for (final WordJudgement w in j.words) {
      for (final TokenEvidence t in w.tokens) {
        if (lines >= 16) {
          break;
        }
        final List<double>? pk = t.vowelPeaks;
        if (pk != null) {
          final int ei = kHarakatIds.indexOf(kQpsVocab.indexOf(t.sym));
          double comp = 0;
          for (int i = 0; i < 3; i++) {
            if (i != ei && pk[i] > comp) comp = pk[i];
          }
          if (t.tier != Tier.ok || comp >= 0.2 || (ei >= 0 && pk[ei] < 0.5)) {
            b.writeln('w${w.word + 1} ${t.sym} F${f(pk[0])} D${f(pk[1])} K${f(pk[2])} ${t.tier.name}');
            lines++;
          }
        } else if (t.eventKind != null && t.tier != Tier.ok) {
          b.writeln('w${w.word + 1} ${t.eventKind} ${t.eventRatio != null ? 'n=${t.eventRatio}' : f(t.eventMargin ?? 0)} ${t.tier.name}');
          lines++;
        }
      }
    }
    return b.isEmpty ? 'no flagged evidence' : b.toString().trimRight();
  }

  ({AyahJudgement j, int reached})? _judgeFinal(({Float64List logits, int frames}) r, ScoringCalibration cal) {
    const int v = kQpsClasses;
    final Float64List lpF = logSoftmax(r.logits, v, cal.temperatureConsonant);
    final reachF = _reach(lpF, r.frames);
    final int reachedF = reachF.lastWord;
    if (reachedF < 0) {
      emitEmpty(true, 'لم نسمع تلاوة واضحة. أعد المحاولة في مكان هادئ.', -1);
      return null;
    }
    // The reader stopped INSIDE the ayah (before its last word): judge only what was said, exactly like the live path.
    // Forcing the whole ayah onto a short recording squeezes the unheard words into a few frames, shifts the spans of the heard
    // words (invented errors), and would run the ayah-final waqf test on a word nobody read. A last word that was cut off
    // mid-way is left un-judged (never green, never red).
    final bool partial = reachedF < nw - 1;
    final int committed = partial ? (reachF.wordDone ? reachedF + 1 : reachedF) : nw;
    if (partial && committed <= 0) {
      emitEmpty(true, 'توقفت قبل إتمام أول كلمة. أعد المحاولة.', reachedF);
      return null;
    }
    // The reader may already be in the next ayah (continuous recitation): judge only this ayah's sound.
    final int crop = partial
        ? _cropAfter(committed - 1, reachF.al, reachF.spans, r.frames)
        : (reachedF >= nw ? _cropAfter(nw - 1, reachF.al, reachF.spans, r.frames) : r.frames);
    final int crop50 = math.min(2 * crop, lp50Frames);
    final Stopwatch jsw = Stopwatch()..start();
    _updateFastMode(reachF.end, reachF.spans, reachedF, reachF.tokens.length);
    final Float64List? l50 = lp50Logits == null ? null : (crop50 == lp50Frames ? lp50Logits : Float64List.sublistView(lp50Logits!, 0, crop50 * v));
    // the tafkheem decision comes from ONE full-context pass (verify role, tajweed rules on); otherwise from the committed chunks as before
    final ({Float64List tk, Float64List lp, int frames})? fh = (fullContextRole && tajweed && l50 != null) ? _fullHeads() : null;
    final int fhN = fh == null ? 0 : math.min(fh.frames, crop50);
    final AyahJudgement j = judgeAyah(
      crop == r.frames ? r.logits : Float64List.sublistView(r.logits, 0, crop * v),
      crop,
      partial ? words.sublist(0, committed) : words,
      cal: cal,
      level: level,
      lp50: l50,
      frames50: l50 == null ? 0 : crop50,
      tk50: fh != null
          ? Float64List.sublistView(fh.tk, 0, fhN * kTafkheemClasses)
          : ((l50 == null || lpTkLogits == null) ? null : Float64List.sublistView(lpTkLogits!, 0, crop50 * kTafkheemClasses)),
      tkFrames: fh != null ? fhN : ((l50 == null || lpTkLogits == null) ? 0 : crop50),
      tkLp50: fh == null ? null : Float64List.sublistView(fh.lp, 0, fhN * v),
      ayahEnd: !partial,
      continues: reachedF >= nw, // the reader went on into the next ayah: wasl, the last letter keeps its harakah
      tajweed: tajweed,
      tempo: tempo,
    );
    judgeMax = math.max(judgeMax, jsw.elapsedMicroseconds / 1000.0);
    lastDiag = _diagLines(j);
    return (j: j, reached: partial ? committed - 1 : math.min(reachedF, nw - 1));
  }

  /// 0.7.8 — the tafkheem/tarqeeq head and the phoneme head of ONE pass over ALL the audio (the lead dropped), or null when that is not possible.
  /// The committed chunks see only ~6 s of context and the head's verdicts degrade with it (measured: 7 of 10 deliberate errors found on chunks, 10 of 10 on a
  /// full-context pass, no false error either way), so the tafkheem decision alone is taken from this pass; every other verdict keeps its calibrated chunks.
  /// The model takes at most 30 s: a longer recording keeps the committed chunks' head.
  ({Float64List tk, Float64List lp, int frames})? _fullHeads() {
    final int total = curFrames;
    if (total < 16 || total > _fullPassMaxFrames) {
      return null;
    }
    try {
      _run(0, total); // sets last50 / last50Frames / lastTk for the window = everything
      final Float32List? tk = lastTk;
      final Float32List? lp = last50;
      final int rows = last50Frames;
      const int k = kTafkheemClasses;
      const int v = kQpsClasses;
      final int lead = 2 * _leadOut;
      if (tk == null || lp == null || rows <= lead || tk.length != rows * k || lp.length != rows * v) {
        return null;
      }
      final int n = rows - lead;
      final Float64List tkD = Float64List(n * k);
      for (int i = 0; i < n * k; i++) {
        tkD[i] = tk[lead * k + i];
      }
      final Float64List lpD = Float64List(n * v);
      for (int i = 0; i < n * v; i++) {
        lpD[i] = lp[lead * v + i];
      }
      return (tk: tkD, lp: lpD, frames: n);
    } catch (_) {
      return null;
    }
  }

  /// Final verdict. Instant in the common case: the latest pass is reused when the unheard tail is quiet; the quick
  /// window result is accepted only when it finds nothing to doubt, otherwise ONE full-context pass decides.
  void _final(Stopwatch busy, int finishUs) {
    const ScoringCalibration cal = ScoringCalibration();
    final bool reuse = _canReuseCache();
    final ({Float64List logits, int frames})? first =
        reuse ? (logits: cacheLogits!, frames: cacheFrames) : (fullContextRole ? inferChunked(isFinal: true) : inferWindow());
    if (first == null) {
      emitEmpty(true, null, -1);
      return;
    }
    if (snrDb < kRefuseBelowDb) {
      busyMs += busy.elapsedMicroseconds / 1000.0;
      emitEmpty(true, 'الضوضاء مرتفعة جدًا فلا يمكن الحكم بثقة. انتقل إلى مكان أهدأ وقرّب الهاتف.', -1);
      return;
    }
    // Provisional quiet gate: a recording with almost no energy is not judged at all.
    if (math.sqrt(energy / samples) < _minRms) {
      busyMs += busy.elapsedMicroseconds / 1000.0;
      emitEmpty(true, 'لم يُسمع صوت كافٍ. قرّب الهاتف من فمك وتأكد من الميكروفون.', -1);
      return;
    }
    ({AyahJudgement j, int reached})? d = _judgeFinal(first, cal);
    if (d == null) {
      busyMs += busy.elapsedMicroseconds / 1000.0;
      return;
    }
    final bool windowIsWhole = curFrames - _leadFrames < win + _group; // a short ayah: the window WAS the full context
    if (!reuse && !windowIsWhole && !fullContextRole) {
      bool doubted = false;
      for (int i = 0; i <= d.reached && i < d.j.words.length; i++) {
        if (d.j.words[i].tier != Tier.ok) {
          doubted = true;
        }
      }
      if (doubted) {
        final ({Float64List logits, int frames})? full = inferFull();
        if (full == null) {
          emitEmpty(true, null, -1);
          return;
        }
        d = _judgeFinal(full, cal);
        if (d == null) {
          busyMs += busy.elapsedMicroseconds / 1000.0;
          return;
        }
      }
    }
    busyMs += busy.elapsedMicroseconds / 1000.0;
    updates++;
    final double lag = (DateTime.now().microsecondsSinceEpoch - finishUs) / 1000.0;
    lagSum += lag;
    lagMax = math.max(lagMax, lag);
    // Words after the last one the reciter reached were never heard: they stay un-judged (never green).
    send.send(<Object?>[
      'verdict',
      sid,
      true,
      d.j.decoded,
      encode(d.j, d.reached + 1, d.reached, true),
      perf(samples)
        ..['expected'] = d.j.expected
        ..['calibration'] = d.j.calibrationStatus,
      d.j.error,
    ]);
  }
}

Future<void> _workerMain(List<Object?> args) async {
  final SendPort out = args[0]! as SendPort;
  final ReceivePort inbox = ReceivePort();
  late final _Worker worker;
  try {
    final Uint8List mel = (args[2]! as TransferableTypedData).materialize().asUint8List();
    final Uint8List gz = (args[3]! as TransferableTypedData).materialize().asUint8List();
    final WhisperMel fbank = WhisperMel(
      melFilters: Float32List.view(mel.buffer, mel.offsetInBytes, mel.lengthInBytes ~/ 4),
    );
    final QpsReference qps = QpsReference.fromGzipBytes(gz);
    final bool verifyRole = args.length > 4 && args[4] == 'verify';
    final int threads = args.length > 5 ? args[5]! as int : 0;
    final bool noTune = Platform.environment['RAFIQ_NO_TUNE'] == '1'; // desktop test rigs (stub ORT): measuring them is meaningless
    final String role = verifyRole ? 'verify' : 'live';
    // A cached measurement from an earlier build is still honoured; otherwise the plain, fast heuristic is used.
    final MuaalemModel model = (!noTune && MuaalemModel.hasTuneCache(args[1]! as String, role))
        ? MuaalemModel.openTuned(args[1]! as String, role: role, allowTune: false)
        : MuaalemModel.open(args[1]! as String, threads: threads);
    final int warm = model.warmUp();
    final double rho = model.benchmarkRho();
    worker = _Worker(out, model, fbank, qps, fullContextRole: verifyRole, rho: rho);
    out.send(<Object?>['port', inbox.sendPort]);
    out.send(<Object?>['ready', warm]);
  } catch (e) {
    out.send(<Object?>['fatal', 'تعذّر تشغيل محرك التصحيح: $e']);
    return;
  }
  inbox.listen((Object? m) {
    if (m is! List<Object?>) {
      return;
    }
    try {
      switch (m[0]) {
        case 'tajweed':
          worker.tajweed = m[1] == true;
        case 'begin':
          worker.begin(m[1]! as int, m[2]! as int, m[3]! as int, m[4]! as int, skip: m.length > 7 ? (m[7] as int? ?? 0) : 0, locate: m.length > 8 && m[8] == true);
          worker.answersFinal = m.length > 6 ? m[6] == true : true;
        case 'audio':
          // Buffer only. The pump below runs the passes on the LATEST audio (a queue of stale audio can never build up).
          if (m[1] == worker.sid && worker.active) {
            worker.addAudio(m[2]! as Float32List, m[3]! as int);
          }
        case 'finish':
          if (m[1] == worker.sid) {
            if (!worker.answersFinal) {
              worker.active = false;
            } else if (worker.active) {
              worker.pendingFinish = true;
              worker.finishUs = m[2]! as int;
            } else {
              worker.emitEmpty(true, 'توقّف التصحيح قبل اكتمال الحكم. أعد المحاولة.', -1);
            }
          }
        case 'cancel':
          if (m[1] == worker.sid) {
            worker.sid = 0;
            worker.active = false;
            worker.pendingFinish = false;
          }
      }
    } catch (e) {
      out.send(<Object?>[
        'verdict',
        worker.sid,
        m[0] == 'finish',
        '',
        <Object?>[],
        <Object?, Object?>{},
        'حدث خطأ غير متوقع في محرك التصحيح. أعد المحاولة.',
      ]);
    }
  });
  unawaited(_pump(worker, out));
}

/// Runs the passes back to back on the latest audio. Awaiting between passes lets the isolate drain every queued
/// audio message first, so a slow device falls behind by at most ONE pass instead of an ever-growing backlog.
Future<void> _pump(_Worker w, SendPort out) async {
  int fails = 0;
  while (true) {
    await Future<void>.delayed(const Duration(milliseconds: 6));
    if (!w.active) {
      fails = 0;
      continue;
    }
    final bool finalPass = w.pendingFinish;
    try {
      if (finalPass) {
        w.pendingFinish = false;
        w.active = false;
        w.update(isFinal: true, finishUs: w.finishUs);
      } else if (w.fullContextRole) {
        // Verify worker: full-context passes back to back on the latest audio (never queued).
        if (w.samples - w.lastUpdateSamples >= _verifyMinNewSamples) {
          w.lastUpdateSamples = w.samples;
          w.update(isFinal: false, finishUs: 0, verify: true);
        }
      } else if (w.answersFinal && w.suspect && w.samples - w.lastVerifySamples >= 8000 && w.paused) {
        // Single-worker fallback: the reader paused and the quick path doubted a word: decide it with the full context.
        w.lastUpdateSamples = w.samples;
        w.update(isFinal: false, finishUs: 0, verify: true);
      } else if (w.samples - w.lastUpdateSamples >= _minNewSamples) {
        w.lastUpdateSamples = w.samples;
        w.update(isFinal: false, finishUs: 0);
      }
      fails = 0;
    } catch (_) {
      fails++;
      // A single failed live pass is skipped (the next one starts from fresh audio); the session only ends on repetition.
      if (finalPass || fails >= 3) {
        w.active = false;
        out.send(<Object?>[
          'verdict',
          w.sid,
          finalPass,
          '',
          <Object?>[],
          <Object?, Object?>{},
          'حدث خطأ غير متوقع في محرك التصحيح. أعد المحاولة.',
        ]);
      }
    }
  }
}
