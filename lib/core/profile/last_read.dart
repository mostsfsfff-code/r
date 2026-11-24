import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// The surah the reader was last on (the Mushaf tab opens it again with "تابع القراءة").
class LastRead {
  static Future<File> _file() async {
    final Directory dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    return File(p.join(dir.path, 'last_surah.txt'));
  }

  static Future<int?> load() async {
    try {
      final File f = await _file();
      if (!await f.exists()) {
        return null;
      }
      final int? v = int.tryParse((await f.readAsString()).trim());
      return v != null && v >= 1 && v <= 114 ? v : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> save(int surahId) async {
    try {
      await (await _file()).writeAsString('$surahId', flush: true);
    } catch (_) {}
  }
}
