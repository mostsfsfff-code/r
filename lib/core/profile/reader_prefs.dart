import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// The reader's text size, shared by the reading page and the recitation page so both always look the same.
/// The internal scale 1.10 is the default size and is SHOWN as 100% (see [percentOf]); the buttons + and - move it by 10% steps.
/// Below 1.0 the printed mushaf lines get smaller; above 1.0 the words are re-flowed into more lines at the larger size.
class ReaderPrefs {
  /// The default size (shown as 100%).
  static const double baseScale = 1.10;
  static const double minScale = 0.77; // 70%
  static const double maxScale = 1.76; // 160%
  static const double step = 0.11; // 10% of the default

  static final ValueNotifier<double> fontScale = ValueNotifier<double>(baseScale);

  /// The percentage shown to the reader: the default size is 100%.
  static int percentOf(double scale) => (scale / baseScale * 100).round();
  static bool _loaded = false;

  static Future<File> _file() async {
    final Directory dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    return File(p.join(dir.path, 'reader_font_scale_v2.txt'));
  }

  static double clampScale(double v) => v.clamp(minScale, maxScale).toDouble();

  /// Reads the saved size once per run (a missing or damaged file leaves the default).
  static Future<void> load() async {
    if (_loaded) {
      return;
    }
    _loaded = true;
    try {
      final File f = await _file();
      if (!await f.exists()) {
        return;
      }
      final double? v = double.tryParse((await f.readAsString()).trim());
      if (v != null && v.isFinite) {
        fontScale.value = clampScale(v);
      }
    } catch (_) {}
  }

  static void set(double v) {
    fontScale.value = clampScale((v * 100).roundToDouble() / 100);
  }

  static Future<void> save() async {
    try {
      await (await _file()).writeAsString(fontScale.value.toStringAsFixed(2), flush: true);
    } catch (_) {}
  }
}
