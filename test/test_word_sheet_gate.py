"""0.7.3 — the word sheet opens only for a word the engine has judged; and the app opens without waiting for the engine."""
import os
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def read(p):
    with open(os.path.join(ROOT, p), encoding="utf-8") as f:
        return f.read()


class WordSheetGate(unittest.TestCase):
    def test_an_unjudged_word_does_not_open_the_sheet(self):
        self.assertIn("onTap: st == WordStatus.pending ? null : () => _openWord(context, c, ai, i),", read("lib/features/memorize_engine/recitation_screen.dart"))
        guide = read("lib/features/memorize_guide/memorize_guide_screen.dart")
        self.assertIn("onTap: st == WordStatus.pending ? null : () {", guide)
        self.assertLess(guide.index("unawaited(_c.stopListening()); // the microphone"), guide.index("unawaited(showWordSheet("))


class FastStart(unittest.TestCase):
    def test_the_app_opens_once_the_model_is_installed_not_when_the_engine_is_up(self):
        w = read("lib/features/welcome/welcome_screen.dart")
        self.assertIn("prep.stage == PrepStage.working && prep.progress >= 0.92", w)
        self.assertIn("if (dbReady && (prep.stage == PrepStage.ready || engineStarting)) {", w)

    def test_the_engine_is_ready_with_the_live_worker_alone(self):
        e = read("lib/core/audio_engine/muaalem/muaalem_engine.dart")
        self.assertIn("unawaited(verifyStart);\n    _isReady = true;", e)
        self.assertNotIn("await verifyStart;", e)

    def test_screens_follow_the_engine_when_it_comes_up_late(self):
        c = read("lib/features/memorize_engine/recitation_session_controller.dart")
        self.assertIn("bool engineAvailable;", c)
        self.assertIn("void setEngine({required bool available, required bool preparing})", c)
        for p in ("lib/features/memorize_engine/recitation_screen.dart", "lib/features/memorize_guide/memorize_guide_screen.dart"):
            self.assertIn("ref.listenManual<PrepState>(", read(p))


if __name__ == "__main__":
    unittest.main()
