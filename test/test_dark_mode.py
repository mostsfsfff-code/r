"""Night mode (Dart cannot run here): the palette is dynamic, nothing constant depends on it, every entry point has its icon."""
import pathlib, sys, unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import dark_const_check  # noqa: E402


def read(p):
    return (ROOT / p).read_text(encoding="utf-8")


class DarkMode(unittest.TestCase):
    def test_no_const_context_contains_a_palette_getter(self):
        # a getter is not a compile-time constant: any `const Text(style: ... MushafPalette.ink)` would break the build
        self.assertEqual(dark_const_check.violations(), [])

    def test_the_detector_itself_sees_const_contexts(self):
        t = dark_const_check.strip_sc("final a = const Padding(child: Text('x', style: TextStyle(color: MushafPalette.ink)));")
        self.assertEqual(len(dark_const_check.chain(t, t.index("MushafPalette.ink"))), 1)
        t = dark_const_check.strip_sc("final a = Padding(child: Text('x', style: TextStyle(color: MushafPalette.ink)));")
        self.assertEqual(dark_const_check.chain(t, t.index("MushafPalette.ink")), [])

    def test_palettes_follow_the_mode_and_keep_emerald_and_gold(self):
        mp = read("lib/core/theme/mushaf_palette.dart"); rc = read("lib/core/theme/rafiq_colors.dart")
        for name in ("paperTop", "paperBottom", "ink", "mutedInk", "correct", "wrong", "doubt", "goldDark"):
            self.assertIn("static Color get %s => AppDarkMode.pick(" % name, mp, name)
        for name in ("bgDeepEmerald", "surfaceCard", "textPrimary", "textSecondary", "goldPrimary", "wordCorrectText", "wordErrorText"):
            self.assertIn("static Color get %s => AppDarkMode.pick(" % name, rc, name)
        for name in ("greenDeep", "gold", "goldLight", "white"):
            self.assertIn("static const Color %s =" % name, mp, name)   # the same by day and by night

    def test_switching_rebuilds_everything_and_is_saved(self):
        dm = read("lib/core/theme/dark_mode.dart")
        self.assertIn("e.markNeedsBuild();", dm)
        self.assertIn("rootElement?.visitChildren(visit)", dm)
        self.assertIn("r.markNeedsPaint();", dm)   # painters that cache nothing but answer shouldRepaint=false
        self.assertIn("dark_mode.txt", dm)
        main = read("lib/main.dart")
        self.assertIn("await AppDarkMode.load();", main)
        self.assertIn("ValueListenableBuilder<bool>", main)
        self.assertIn("brightness: AppDarkMode.isDark ? Brightness.dark : Brightness.light", read("lib/core/theme/app_theme.dart"))

    def test_the_icon_is_on_every_entry_screen(self):
        for f in ("lib/features/mushaf/mushaf_reader_frame.dart", "lib/features/mushaf/surah_index_screen.dart", "lib/features/settings/settings_screen.dart"):
            s = read(f)
            self.assertIn("onPressed: AppDarkMode.toggle", s, f)
            self.assertIn("Icons.dark_mode_rounded", s, f)
            self.assertIn("Icons.light_mode_rounded", s, f)


class HadrIsGone(unittest.TestCase):
    def test_no_hadr_left_in_the_app(self):
        import re, glob
        for f in glob.glob(str(ROOT / "lib/**/*.dart"), recursive=True):
            t = open(f, encoding="utf-8").read()
            t = t.replace("mushaf-al-hadr", "")
            self.assertIsNone(re.search(r"[Hh]adr|useFast|fastMode|\bfast:", t), f)
        self.assertFalse((ROOT / "lib/core/profile/hadr_setting.dart").exists())

    def test_the_tajweed_switch_keeps_tashkeel_and_letters(self):
        eng = read("lib/core/audio_engine/scoring/scoring_engine.dart")
        self.assertIn("rules: tajweed, writtenShadda: writtenShadda", eng)
        self.assertIn("writtenShadda.contains(rec.word)", eng)
        self.assertIn("if (!rules) {\n        continue; // only the length of the madd is a rule", eng)
        # the final vowel (waqf / wasl) is judged whatever the switch says
        self.assertNotIn("if (tajweed && !fast)", eng)
        tile = read("lib/features/memorize_engine/widgets/mushaf_chrome.dart")
        self.assertIn("الحروف والحركات والشدّة والسكون تبقى مرصودة بدقتها", tile)


if __name__ == "__main__":
    unittest.main()
