"""Wiring of "هيا نحفظ معاً" and "أخطائي هنا". The plan logic itself is tested in test/memorize_flow_test.dart."""
import os, unittest

ROOT = os.path.join(os.path.dirname(__file__), "..")


def read(p):
    return open(os.path.join(ROOT, p), encoding="utf-8").read()


class GuideWiring(unittest.TestCase):
    def test_entry_points(self):
        self.assertIn("openMemorizeSetup", read("lib/features/mushaf/surah_screen.dart"))
        self.assertIn("openMemorizeSetup", read("lib/features/mushaf/surah_index_screen.dart"))
        self.assertIn("هيا نحفظ معاً", read("lib/features/mushaf/surah_screen.dart"))

    def test_guide_runs_the_flow_through_guided_passes(self):
        g = read("lib/features/memorize_guide/memorize_guide_screen.dart")
        for needle in ("beginPass(from: s.from, to: s.to, record: s.graded)", "_flow.completePass(clean: clean)", "passDone", "passClean", "markPassByHand"):
            self.assertIn(needle, g)
        # the text is hidden only in the graded (recall) steps and only for words not yet read
        self.assertIn("hidden: !s.visible && st == WordStatus.pending", g)

    def test_visible_readings_do_not_touch_mastery(self):
        c = read("lib/features/memorize_engine/recitation_session_controller.dart")
        i = c.index("if (!recordResults) {")
        self.assertIn("recordAyahResult", c[i:i + 200])
        self.assertLess(c.index("_logMistakes(ayahIndex);\n      final int heard"), len(c))  # mistakes are still logged

    def test_setup_offers_both_splits_and_repetitions(self):
        s = read("lib/features/memorize_guide/memorize_setup_screen.dart")
        for needle in ("آيات في كل جزء", "عدد الأجزاء", "كم مرة يُكرَّر كل جزء", "splitSizes", "buildChunks"):
            self.assertIn(needle, s)

    def test_mistakes_here_buttons(self):
        for p in ("lib/features/mushaf/surah_screen.dart", "lib/features/memorize_engine/recitation_screen.dart", "lib/features/memorize_guide/memorize_guide_screen.dart"):
            self.assertIn("showMistakesHere", read(p), p)
        self.assertIn("أخطائي هنا", read("lib/features/mistakes/mistakes_here.dart"))


if __name__ == "__main__":
    unittest.main()
