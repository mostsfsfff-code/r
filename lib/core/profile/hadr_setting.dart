import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// The user's "رصد أحكام التجويد" checkbox, kept as a one-character file in the app's private storage (same place as the profile).
/// true (default) = tajweed is judged; false = only letters and harakat.
class HadrSetting {
  static Future<File> _file() async {
    final Directory dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    return File(p.join(dir.path, 'hadr_enabled.txt'));
  }

  static Future<bool> load() async {
    try {
      final File f = await _file();
      return await f.exists() && (await f.readAsString()).trim() == '1';
    } catch (_) {
      return false;
    }
  }

  static Future<void> save(bool enabled) async {
    try {
      await (await _file()).writeAsString(enabled ? '1' : '0', flush: true);
    } catch (_) {}
  }
}
