import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Night mode of the whole app. The palettes ([MushafPalette], [RafiqColors]) read [isDark] every time a colour is asked for, so
/// switching only has to (1) flip the flag, (2) save it, (3) build every screen again: [set] does all three, from any screen.
///
/// The night look keeps the manuscript idea: the parchment becomes a warm dark paper, the ink becomes cream, the gold stays gold,
/// the emerald bars stay emerald, and the word colours (correct / doubt / wrong) get brighter so they read on the dark page.
class AppDarkMode {
  AppDarkMode._();

  static final ValueNotifier<bool> notifier = ValueNotifier<bool>(false);
  static bool _loaded = false;

  static bool get isDark => notifier.value;

  /// [light] by day, [dark] by night: how every palette token picks its value.
  static Color pick(Color light, Color dark) => notifier.value ? dark : light;

  static Future<File> _file() async {
    final Directory dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    return File(p.join(dir.path, 'dark_mode.txt'));
  }

  /// Reads the saved choice (call before the first frame, so the app opens in the mode it was left in).
  static Future<void> load() async {
    if (_loaded) {
      return;
    }
    _loaded = true;
    try {
      final File f = await _file();
      if (await f.exists()) {
        notifier.value = (await f.readAsString()).trim() == '1';
      }
    } catch (_) {
      // a missing or damaged file leaves the day look
    }
  }

  /// Switches the whole app. Safe to call from any screen: every widget is marked for a new build, so the screen that is open,
  /// the ones below it and the open sheets all change at once, and nothing else (scroll positions, recitation, navigation) is touched.
  static Future<void> set(bool dark) async {
    if (dark == notifier.value) {
      return;
    }
    notifier.value = dark;
    rebuildEverything();
    try {
      await (await _file()).writeAsString(dark ? '1' : '0', flush: true);
    } catch (_) {}
  }

  static Future<void> toggle() => set(!notifier.value);

  /// Marks every element of the tree dirty: colours that were read from the palette while building are read again.
  static void rebuildEverything() {
    void visit(Element e) {
      e.markNeedsBuild();
      e.visitChildren(visit);
    }

    WidgetsBinding.instance.rootElement?.visitChildren(visit);

    // Custom painters read the palette while painting and often answer "no need to repaint" for the same fields: paint everything again.
    void repaint(RenderObject r) {
      r.markNeedsPaint();
      r.visitChildren(repaint);
    }

    final RenderObject? root = WidgetsBinding.instance.rootElement?.renderObject;
    if (root != null) {
      repaint(root);
    }
  }
}
