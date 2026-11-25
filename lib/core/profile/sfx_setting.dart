import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// The user's "أصوات التطبيق" switch, kept as a one-character file in the app's private storage (same place as the profile).
/// true (default) = the microphone and error sounds play.
class SfxSetting {
  static Future<File> _file() async {
    final Directory dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    return File(p.join(dir.path, 'sfx_enabled.txt'));
  }

  static Future<bool> load() async {
    try {
      final File f = await _file();
      return !await f.exists() || (await f.readAsString()).trim() != '0';
    } catch (_) {
      return true;
    }
  }

  static Future<void> save(bool enabled) async {
    try {
      await (await _file()).writeAsString(enabled ? '1' : '0', flush: true);
    } catch (_) {}
  }
}
