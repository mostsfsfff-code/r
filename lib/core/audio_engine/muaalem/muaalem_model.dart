import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:onnxruntime_v2/onnxruntime_v2.dart';

import '../scoring/qps_vocab.dart';

/// ONNX Runtime wrapper for the tajweed-v2 student (HisnLabs, Whisper-base encoder, int8, Hafs baked in):
/// `mel` float32 `[1, 80, T]` -> `logprobs` float32 `[1, T/2, 43]` (50 frames/s, log-softmax). MUST only be used inside the engine isolate.
///
/// There is no fallback: a missing or mismatching file throws a [StateError] with an Arabic message.
class MuaalemModel {
  MuaalemModel._(this._session, this._options, {this.threads = 0, this.xnnpack = false});

  /// Intra-op threads / XNNPACK of THIS session (shown in the accuracy sheet).
  final int threads;
  final bool xnnpack;

  static MuaalemModel open(String modelPath, {int threads = 0}) {
    if (!File(modelPath).existsSync()) {
      throw StateError('ملف النموذج غير موجود: $modelPath');
    }
    OrtEnv.instance.init();
    final OrtSessionOptions options = OrtSessionOptions();
    final int th = threads > 0 ? threads : (Platform.numberOfProcessors >= 6 ? 3 : 2);
    options.setIntraOpNumThreads(th);
    options.setInterOpNumThreads(1);
    final OrtSession session = OrtSession.fromFile(File(modelPath), options);
    return MuaalemModel._(session, options, threads: th);
  }

  static OrtSession _load(String modelPath, OrtSessionOptions options) => OrtSession.fromFile(File(modelPath), options);

  static const String inputName = 'mel';

  // ---- on-device auto-tuning -------------------------------------------------------------------------------------
  // Phones differ wildly (a T612 has 2 fast A75 + 6 slow A55 cores: a 3rd thread lands on a slow core and the whole pass
  // waits for it). Guessing from the core count is wrong; so the first launch MEASURES 1..N threads (and XNNPACK) on the
  // real model with a 4 s window and keeps the fastest. The result is cached, so later launches just load.
  static const int tuneVersion = 1;

  static File _tuneFile(String modelPath, String role) {
    final int size = File(modelPath).lengthSync();
    return File('${Directory.systemTemp.path}/rafiq_ort_tune_v${tuneVersion}_${role}_${size}_${Platform.numberOfProcessors}.txt');
  }

  static bool hasTuneCache(String modelPath, String role) {
    try {
      return _tuneFile(modelPath, role).existsSync();
    } catch (_) {
      return false;
    }
  }

  /// Opens the model with the fastest measured configuration for this device (cached after the first launch).
  /// Falls back to the plain heuristic of [open] if anything about tuning fails: tuning can only ever make things faster.
  static MuaalemModel openTuned(String modelPath, {required String role, bool allowTune = true}) {
    final int cores = Platform.numberOfProcessors;
    final File cache = _tuneFile(modelPath, role);
    try {
      if (cache.existsSync()) {
        final List<String> f = cache.readAsStringSync().trim().split(',');
        final int th = int.parse(f[0]);
        final bool xnn = f.length > 1 && f[1] == '1';
        return _open(modelPath, th, xnn);
      }
    } catch (_) {
      try {
        cache.deleteSync();
      } catch (_) {}
    }
    if (!allowTune) {
      return open(modelPath);
    }
    try {
      final MuaalemModel best = _tune(modelPath, cores);
      try {
        cache.writeAsStringSync('${best.threads},${best.xnnpack ? 1 : 0}');
      } catch (_) {}
      return best;
    } catch (_) {
      return open(modelPath);
    }
  }

  static MuaalemModel _open(String modelPath, int threads, bool xnnpack) {
    OrtEnv.instance.init();
    final OrtSessionOptions options = OrtSessionOptions();
    options.setIntraOpNumThreads(threads);
    options.setInterOpNumThreads(1);
    if (xnnpack && !options.appendXnnpackProvider()) {
      options.release();
      throw StateError('XNNPACK unavailable');
    }
    return MuaalemModel._(_load(modelPath, options), options, threads: threads, xnnpack: xnnpack);
  }

  /// Median ms of [runs] passes over a deterministic 4 s input (after one warm-up pass).
  double _timeMs({int runs = 5}) {
    const int frames = 400;
    final Float32List x = Float32List(80 * frames);
    for (int i = 0; i < x.length; i++) {
      x[i] = math.sin(i * 0.0137) * 0.6 - 0.2;
    }
    run(x, frames);
    final List<double> t = <double>[];
    for (int r = 0; r < runs; r++) {
      final Stopwatch sw = Stopwatch()..start();
      run(x, frames);
      t.add(sw.elapsedMicroseconds / 1000.0);
    }
    t.sort();
    return t[t.length ~/ 2];
  }

  void _discard() {
    _session.release();
    _options.release();
  }

  static MuaalemModel _tune(String modelPath, int cores) {
    final List<int> counts = cores >= 8 ? <int>[1, 2, 3, 4] : (cores >= 6 ? <int>[1, 2, 3] : (cores >= 4 ? <int>[1, 2] : <int>[1]));
    MuaalemModel? best;
    double bestMs = double.infinity;
    for (final int th in counts) {
      final MuaalemModel m = _open(modelPath, th, false);
      final double ms = m._timeMs();
      if (ms < bestMs * 0.97) {
        best?._discard();
        best = m;
        bestMs = ms;
      } else {
        m._discard();
        if (ms > bestMs * 1.08) {
          break; // more threads got clearly slower (slow cores): no point trying further
        }
      }
    }
    if (best == null) {
      throw StateError('no candidate');
    }
    // XNNPACK at the winning thread count: accepted only if it is >= 7% faster AND numerically the same model.
    try {
      final MuaalemModel x = _open(modelPath, best.threads, true);
      final Float32List probe = Float32List(80 * 200);
      for (int i = 0; i < probe.length; i++) {
        probe[i] = math.sin(i * 0.0291) * 0.5;
      }
      final Float32List a = best.run(probe, 200).logits;
      final Float32List b = x.run(probe, 200).logits;
      double diff = 0;
      for (int i = 0; i < a.length; i++) {
        diff = math.max(diff, (a[i] - b[i]).abs());
      }
      final double xms = x._timeMs();
      if (diff < 0.05 && xms < bestMs * 0.93) {
        best._discard();
        return x;
      }
      x._discard();
    } catch (_) {}
    return best;
  }

  final OrtSession _session;
  final OrtSessionOptions _options;

  /// The tafkheem/tarqeeq head of the LATEST [run] (`tafkheem` output, `[frames/2, K]` row-major log-probs at 50 fps, K = [lastTafkheemClasses]),
  /// or null when the model has no such output or it could not be read. A side channel on purpose: the record [run] returns is unchanged.
  Float32List? lastTafkheem;
  int lastTafkheemClasses = 0;

  static List<double> _flatten(OrtValue value) {
    final List<double> flat = <double>[];
    void walk(Object? v) {
      if (v is List) {
        for (final Object? e in v) {
          walk(e);
        }
      } else if (v is num) {
        flat.add(v.toDouble());
      } else {
        throw StateError('عنصر مخرجات غير متوقع: ${v.runtimeType}');
      }
    }

    walk(value.value);
    return flat;
  }

  /// [mel] is `[80, frames]` row-major (channel-first, even [frames]). Returns `[frames/2, 43]` row-major log-probs (50 fps) and the count.
  ({Float32List logits, int frames}) run(Float32List mel, int frames) {
    final OrtValueTensor x = OrtValueTensor.createTensorWithDataList(mel, <int>[1, 80, frames]);
    final OrtRunOptions runOptions = OrtRunOptions();
    List<OrtValue?>? outputs;
    try {
      outputs = _session.run(runOptions, <String, OrtValue>{inputName: x});
    } finally {
      runOptions.release();
      x.release();
    }
    if (outputs.isEmpty || outputs[0] == null) {
      throw StateError('مخرجات النموذج فارغة.');
    }
    final OrtValue first = outputs[0]!;
    final List<double> flat = _flatten(first);
    first.release();
    // the tafkheem head (second output) is optional: any problem reading it only means "no tafkheem for this pass"
    lastTafkheem = null;
    lastTafkheemClasses = 0;
    if (outputs.length > 1 && outputs[1] != null && flat.isNotEmpty && flat.length % kQpsClasses == 0) {
      try {
        final List<double> t = _flatten(outputs[1]!);
        final int rows = flat.length ~/ kQpsClasses;
        if (t.isNotEmpty && t.length % rows == 0) {
          lastTafkheemClasses = t.length ~/ rows;
          lastTafkheem = Float32List.fromList(t);
        }
      } catch (_) {
        lastTafkheem = null;
        lastTafkheemClasses = 0;
      }
    }
    for (final OrtValue? o in outputs.skip(1)) {
      o?.release();
    }
    if (flat.length % kQpsClasses != 0) {
      throw StateError('شكل مخرجات النموذج لا يطابق $kQpsClasses صنفًا.');
    }
    return (logits: Float32List.fromList(flat), frames: flat.length ~/ kQpsClasses);
  }

  /// One inference on silence so the first live update does not pay graph/allocator warm-up.
  int warmUp({int frames = 250}) {
    final Stopwatch sw = Stopwatch()..start();
    run(Float32List(80 * frames), frames);
    return sw.elapsedMilliseconds;
  }

  /// Seconds of compute per second of audio for one plain pass (2.5 s of silence, measured after [warmUp]).
  double benchmarkRho({int frames = 250}) {
    final Stopwatch sw = Stopwatch()..start();
    run(Float32List(80 * frames), frames);
    return sw.elapsedMicroseconds / 1e6 / (frames * 0.01);
  }

  void dispose() {
    _session.release();
    _options.release();
    OrtEnv.instance.release();
  }
}
