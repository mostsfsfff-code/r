import 'dart:typed_data';

/// Mirror of `tools/scoring_ref/quality.py` (input-quality gate). Thresholds are PROVISIONAL.
const double kRefuseBelowDb = 8.0;
const double kCapBelowDb = 18.0;
const int kQualityMinFrames = 50;

/// `4.3429 * (P90 - P10)` of the per-frame mean raw log-mel (integer-index percentiles, like the Python reference).
double snrProxyDb(Float32List raw, int frames) {
  final Float64List e = Float64List(frames);
  for (int t = 0; t < frames; t++) {
    double s = 0;
    for (int m = 0; m < 80; m++) {
      s += raw[t * 80 + m];
    }
    e[t] = s / 80.0;
  }
  final List<double> sorted = e.toList()..sort();
  final double p10 = sorted[(frames - 1) * 10 ~/ 100];
  final double p90 = sorted[(frames - 1) * 90 ~/ 100];
  return 4.342944819032518 * (p90 - p10);
}
