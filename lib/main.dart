import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme/app_theme.dart';
import 'core/theme/dark_mode.dart';
import 'features/welcome/welcome_screen.dart';
import 'core/data/madina_text.dart';
import 'core/data/qcf_glyphs.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppDarkMode.load(); // the app opens in the mode it was left in
  await MadinaText.ensureLoaded(); // the Quran is drawn from this text (before any screen: an installed app never reloads its seeds)
  await MushafGlyphs.ensureLoaded(); // the printed shapes of every word
  runApp(const ProviderScope(child: RafiqApp()));
}

class RafiqApp extends StatelessWidget {
  const RafiqApp({super.key});

  @override
  Widget build(BuildContext context) {
    // Day or night: the palettes read [AppDarkMode] when a theme is built, so the theme is rebuilt whenever the mode changes.
    return ValueListenableBuilder<bool>(
      valueListenable: AppDarkMode.notifier,
      builder: (BuildContext context, bool dark, Widget? _) => MaterialApp(
        title: 'رَفِيق',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: ThemeMode.light, // both themes are the same: the palette itself switches
        builder: (BuildContext context, Widget? child) {
          return Directionality(
            textDirection: TextDirection.rtl,
            child: child ?? const SizedBox.shrink(),
          );
        },
        home: const WelcomeScreen(),
      ),
    );
  }
}
