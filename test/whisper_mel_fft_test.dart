import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:rafiq_app/core/audio_engine/frontend/whisper_mel.dart';

/// The 16x25 FFT front-end must equal the direct 201x400 DFT it replaced (0.7.1 speed fix, no accuracy change).
void main() {
  test('WhisperMel.rawFrame (FFT) equals the direct DFT', () {
    final Uint8List fb = File('assets/frontend/whisper_mel_filters_201x80.f32').readAsBytesSync();
    final Float32List filters = Float32List.view(fb.buffer, fb.offsetInBytes, fb.lengthInBytes ~/ 4);
    final WhisperMel mel = WhisperMel(melFilters: filters);
    final math.Random rnd = math.Random(7);
    const int n = 16000 * 2;
    final Float32List x = Float32List(n);
    for (int i = 0; i < n; i++) {
      x[i] = (rnd.nextDouble() * 2 - 1) * 0.3 * math.sin(i / 37.0);
    }
    final int frames = WhisperMel.frameCount(n);
    final Float32List got = Float32List(80);
    double worst = 0;
    for (int t = 0; t < frames; t += 7) {
      mel.rawFrame(x, n, t, got, 0);
      final int s0 = WhisperMel.hop * t - WhisperMel.leadSamples - WhisperMel.nFft ~/ 2;
      final Float64List pow = Float64List(WhisperMel.nBins);
      for (int k = 0; k < WhisperMel.nBins; k++) {
        double re = 0;
        double im = 0;
        for (int i = 0; i < WhisperMel.nFft; i++) {
          final int j = s0 + i;
          if (j < 0 || j >= n) {
            continue;
          }
          final double w = 0.5 - 0.5 * math.cos(2 * math.pi * i / WhisperMel.nFft);
          final double a = 2 * math.pi * ((k * i) % WhisperMel.nFft) / WhisperMel.nFft;
          re += w * x[j] * math.cos(a);
          im += w * x[j] * math.sin(a);
        }
        pow[k] = re * re + im * im;
      }
      for (int m = 0; m < WhisperMel.nMels; m++) {
        double acc = 0;
        for (int k = 0; k < WhisperMel.nBins; k++) {
          acc += pow[k] * filters[k * WhisperMel.nMels + m];
        }
        worst = math.max(worst, (math.log(math.max(acc, 1e-10)) - got[m]).abs());
      }
    }
    expect(worst, lessThan(1e-4));
  });
}
