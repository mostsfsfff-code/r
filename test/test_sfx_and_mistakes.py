"""Guards the sound effects, the yellow tajweed shading, the mistake log and the free start/end of a recitation."""
import os, re, sys, unittest, wave, tempfile, pathlib

ROOT = os.path.join(os.path.dirname(__file__), "..")
sys.path.insert(0, ROOT)


def read(p):
    return open(os.path.join(ROOT, p), encoding="utf-8").read()


class SoundFiles(unittest.TestCase):
    def test_wavs_short_quiet_mono(self):
        for n in ("mic_on", "mic_off", "error"):
            with wave.open(os.path.join(ROOT, "assets/sfx", n + ".wav")) as w:
                self.assertEqual((w.getnchannels(), w.getsampwidth()), (1, 2))
                self.assertLess(w.getnframes() / w.getframerate(), 0.3, n)  # short: must not linger over the recitation
                self.assertGreater(w.getnframes() / w.getframerate(), 0.1, n)

    def test_three_sounds_are_distinct(self):
        blobs = [open(os.path.join(ROOT, "assets/sfx", n + ".wav"), "rb").read() for n in ("mic_on", "mic_off", "error")]
        self.assertEqual(len(set(blobs)), 3)

    def test_registered_and_loaded_by_the_native_side(self):
        self.assertIn("- assets/sfx/", read("pubspec.yaml"))
        from scripts.patch_android import main_activity_source, patch_main_activity
        src = main_activity_source("com.rafiq.rafiq_app")
        for needle in ("package com.rafiq.rafiq_app", "rafiq/sfx", "SoundPool", "assets/sfx/", "USAGE_ASSISTANCE_SONIFICATION"):
            self.assertIn(needle, src)
        root = pathlib.Path(tempfile.mkdtemp())
        d = root / "kotlin/com/rafiq/rafiq_app"
        d.mkdir(parents=True)
        (d / "MainActivity.kt").write_text("package com.rafiq.rafiq_app\n\nclass MainActivity : FlutterActivity()\n")
        self.assertTrue(patch_main_activity(root))
        self.assertFalse(patch_main_activity(root))  # idempotent
        self.assertIn("rafiq/sfx", (d / "MainActivity.kt").read_text())
        for name in ("mic_on", "mic_off", "error"):
            self.assertIn("'%s'" % name, read("lib/core/audio_engine/sfx_service.dart"))


class WiringRules(unittest.TestCase):
    c = read("lib/features/memorize_engine/recitation_session_controller.dart")

    def test_error_sound_only_for_red_words_never_tajweed(self):
        c = self.c
        self.assertIn("Tier.error => _onlyTajweed(w.notes) ? WordStatus.tajweed : WordStatus.incorrect", c)
        # the pending flag is set in exactly one place, inside the `incorrect` branch
        self.assertEqual(c.count("_errorSoundPending = true"), 1)
        i = c.index("_errorSoundPending = true")
        self.assertIn("next == WordStatus.incorrect", c[i - 200:i])
        self.assertEqual(c.count("Sfx.error"), 1)

    def test_mic_sounds_before_start_and_after_stop(self):
        c = self.c
        self.assertLess(c.index("Sfx.micOn"), c.index("await capture.start("))  # never recorded
        self.assertGreater(c.index("Sfx.micOff"), c.index("await capture.stop();"))

    def test_mistakes_logged_for_red_and_yellow_and_partial_ayah(self):
        c = self.c
        self.assertIn("st != WordStatus.incorrect && st != WordStatus.tajweed", c)
        self.assertIn("_logMistakes(ayahIndex);", c)  # reader stopped inside an ayah

    def test_free_start_and_end(self):
        c = self.c
        self.assertIn("int get lastAyahIndex", c)
        self.assertIn("if (ayahIndex < lastAyahIndex) {\n        _rollOver();", c)
        self.assertIn("toggleEndAyah", c)
        s = read("lib/features/memorize_engine/recitation_screen.dart")
        self.assertIn("onAyahLongPress", s)  # a long press on an ayah opens its sheet, which holds "الوقوف هنا"
        self.assertIn("c.toggleEndAyah(ai)", s)
        self.assertIn("c.jumpToAyah(ai)", s)

    def test_screens_and_icons(self):
        self.assertIn("سجل أخطائي", read("lib/features/mushaf/home_header.dart"))
        self.assertIn("onMistakes: () => openMistakeLog(context),", read("lib/features/mushaf/surah_index_screen.dart"))
        self.assertIn("openMistakeLog", read("lib/features/memorize_engine/recitation_screen.dart"))
        log = read("lib/features/mistakes/mistake_log_screen.dart")
        for needle in ("_PageLine", "_SurahBand", "SurahScreen(initialPage", "pages?.pageOf("):
            self.assertIn(needle, log)
        self.assertIn("tajweedShade", read("lib/features/memorize_engine/widgets/recitation_widgets.dart"))

    def test_tajweed_classification_covers_engine_event_kinds(self):
        kinds = read("lib/core/tajweed/mistake_kinds.dart")
        for k in ("madd", "ghunna_ikhfa", "nasal_plain", "iqlab_shafawi", "ghunna_shadda", "shadda_idgham", "qalqala", "waqf_vowel"):
            self.assertIn("'%s'" % k, kinds)
        for k in ("vowel", "word_missing", "repeat", "sukun", "wasl_vowel"):  # reading errors stay red
            self.assertNotIn("  '%s',\n" % k, kinds.split("};")[0])


if __name__ == "__main__":
    unittest.main()
