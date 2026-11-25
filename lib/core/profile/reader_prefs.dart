import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// The reader's text size, shared by the reading page and the recitation page so both always look the same.
/// 1.0 = the printed mushaf lines fitted to the screen width; below 1 the same lines get smaller;
/// above 1 the words are re-flowed into more lines at the larger size and the page scrolls.
class ReaderPrefs {
  static const double minScale = 0.8;
  static const double maxScale = 1.6;
  static const double step = 0.05;

  static final ValueNotifier<double> fontScale = ValueNotifier<double>(1.0);
  static bool _loaded = false;

  static Future<File> _file() async {
    final Directory dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    return File(p.join(dir.path, 'reader_font_scale.txt'));
  }

  static double clampScale(double v) => v.clamp(minScale, maxScale).toDouble();

  /// Reads the saved size once per run (a missing or damaged file leaves 1.0).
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
