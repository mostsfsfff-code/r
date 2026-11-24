import 'dart:math' as math;
import 'dart:typed_data';

/// Streaming Whisper log-mel front-end for the tajweed-v2 student (Whisper-base encoder, 80 mel bins).
/// LITERAL mirror of `tools/frontend_ref/whisper_stream.py` (guarded by `test/test_whisper_stream.py`).
///
/// Model timeline = audio timeline + [leadSamples] of silence (the model was trained on clips that start and end with
/// silence). Mel frame `t` (10 ms hop) is centred at audio sample `160*t - leadSamples`; its 400-sample periodic Hann window
/// reads audio samples `[160t-lead-200, 160t-lead+200)` (zeros outside `[0, n)`). Raw frames are cached as `ln(mel power)`;
/// every model pass normalises its own slice with [finishWindow] (log10, clamp to max-8, `(x+4)/4`) and drops an odd frame.
class WhisperMel {
  WhisperMel({required Float32List melFilters}) : _filters = melFilters {
    if (melFilters.length != nBins * nMels) {
      throw StateError('مرشّحات الميل غير صالحة: ${melFilters.length}');
    }
    _hann = Float64List(nFft);
    for (int i = 0; i < nFft; i++) {
      _hann[i] = 0.5 - 0.5 * math.cos(2 * math.pi * i / nFft);
    }
    // 400 = 16 x 25 (Cooley-Tukey, one stage): X[k] = sum_a W400^(a*k) * Y_a[k mod 25],  Y_a[k2] = sum_b x[16b + a] * W25^(b*k2).
    // ~5x fewer multiply-adds than the direct 201x400 DFT it replaces; identical result to ~1e-13 (test/fft_equiv_test).
    _c25 = Float64List(_n2 * _n2);
    _s25 = Float64List(_n2 * _n2);
    for (int b = 0; b < _n2; b++) {
      for (int k2 = 0; k2 < _n2; k2++) {
        final double a = 2 * math.pi * ((b * k2) % _n2) / _n2;
        _c25[b * _n2 + k2] = math.cos(a);
        _s25[b * _n2 + k2] = math.sin(a);
      }
    }
    _c400 = Float64List(nFft);
    _s400 = Float64List(nFft);
    for (int i = 0; i < nFft; i++) {
      final double a = 2 * math.pi * i / nFft;
      _c400[i] = math.cos(a);
      _s400[i] = math.sin(a);
    }
    // The mel filters are triangles: keep only the non-zero bin range of every mel channel.
    _lo = Int32List(nMels);
    _hi = Int32List(nMels);
    for (int m = 0; m < nMels; m++) {
      int lo = nBins;
      int hi = 0;
      for (int k = 0; k < nBins; k++) {
        if (_filters[k * nMels + m] != 0) {
          if (k < lo) {
            lo = k;
          }
          hi = k + 1;
        }
      }
      _lo[m] = lo > hi ? 0 : lo;
      _hi[m] = hi;
    }
  }

  static const int nFft = 400;
  static const int hop = 160;
  static const int nMels = 80;
  static const int nBins = 201;
  static const int leadSamples = 6400; // 0.4 s
  static const int leadFrames = leadSamples ~/ hop; // 40 mel frames = 10 frames at 25 fps

  final Float32List _filters; // [201, 80] row-major (bin-major)
  late final Float64List _hann;
  static const int _n1 = 16;
  static const int _n2 = 25;
  late final Float64List _c25;
  late final Float64List _s25;
  late final Float64List _c400;
  late final Float64List _s400;
  late final Int32List _lo;
  late final Int32List _hi;
  final Float64List _yr = Float64List(_n1 * _n2);
  final Float64List _yi = Float64List(_n1 * _n2);
  final Float64List _seg = Float64List(nFft);
  final Float64List _pow = Float64List(nBins);

  /// Frames whose whole window lies inside the [nSamples] heard so far (model timeline, lead included).
  static int frameCount(int nSamples) {
    final int m = nSamples + leadSamples - nFft ~/ 2;
    return m < 0 ? 0 : m ~/ hop + 1;
  }

  /// Writes the 80 `ln(mel power)` values of frame [t] into [out] at [offset].
  void rawFrame(Float32List audio, int n, int t, Float32List out, int offset) {
    final int s0 = hop * t - leadSamples - nFft ~/ 2;
    final int a = math.max(s0, 0);
    final int b = math.min(s0 + nFft, n);
    final double floorLn = math.log(1e-10);
    if (b <= a) {
      for (int m = 0; m < nMels; m++) {
        out[offset + m] = floorLn;
      }
      return;
    }
    for (int i = 0; i < nFft; i++) {
      final int j = s0 + i;
      _seg[i] = (j >= 0 && j < n) ? _hann[i] * audio[j] : 0.0;
    }
    // stage 1: for every a in 0..15 a 25-point DFT of the decimated sequence x[16b + a] (real input)
    for (int a2 = 0; a2 < _n1; a2++) {
      for (int k2 = 0; k2 < _n2; k2++) {
        double re = 0;
        double im = 0;
        for (int b = 0; b < _n2; b++) {
          final double v = _seg[_n1 * b + a2];
          re += v * _c25[b * _n2 + k2];
          im += v * _s25[b * _n2 + k2];
        }
        _yr[a2 * _n2 + k2] = re;
        _yi[a2 * _n2 + k2] = im;
      }
    }
    // stage 2: X[k] = sum_a W400^(a*k) Y_a[k mod 25]   (W = cos + i sin of 2*pi*n/400, the sign convention of the original DFT)
    for (int k = 0; k < nBins; k++) {
      final int k2 = k % _n2;
      double re = 0;
      double im = 0;
      int w = 0;
      for (int a2 = 0; a2 < _n1; a2++) {
        final double c = _c400[w];
        final double sn = _s400[w];
        final double yr = _yr[a2 * _n2 + k2];
        final double yi = _yi[a2 * _n2 + k2];
        re += yr * c - yi * sn;
        im += yi * c + yr * sn;
        w += k;
        if (w >= nFft) {
          w -= nFft;
        }
      }
      _pow[k] = re * re + im * im;
    }
    for (int m = 0; m < nMels; m++) {
      double acc = 0;
      for (int k = _lo[m]; k < _hi[m]; k++) {
        acc += _pow[k] * _filters[k * nMels + m];
      }
      out[offset + m] = math.log(math.max(acc, 1e-10));
    }
  }

  /// [raw] = `[frames, 80]` of `ln(mel power)`. Returns the model input `[80, even]` (channel-first) and the even frame count.
  static ({Float32List mel, int frames}) finishWindow(Float32List raw, int frames) {
    final int f = frames ~/ 2 * 2;
    final Float32List out = Float32List(nMels * f);
    const double invLn10 = 0.43429448190325176; // 1 / ln(10)
    double mx = -1e30;
    for (int t = 0; t < f; t++) {
      for (int m = 0; m < nMels; m++) {
        final double v = raw[t * nMels + m] * invLn10;
        out[m * f + t] = v;
        if (v > mx) {
          mx = v;
        }
      }
    }
    final double lo = mx - 8.0;
    for (int i = 0; i < out.length; i++) {
      final double v = out[i] < lo ? lo : out[i];
      out[i] = (v + 4.0) / 4.0;
    }
    return (mel: out, frames: f);
  }
}
