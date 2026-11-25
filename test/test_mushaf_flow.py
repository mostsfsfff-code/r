"""Structure guards: whole-surah mushaf view and seamless ayah rollover (Dart cannot run here; CI/phone verify behaviour)."""
import os, unittest
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
def rd(p):
    with open(os.path.join(ROOT, p), encoding="utf-8") as f: return f.read()
class MushafFlow(unittest.TestCase):
    def test_controller_rolls_over_without_stopping(self):
        c = rd("lib/features/memorize_engine/recitation_session_controller.dart")
        for n in ("_rollOver", "_everyWordDecided", "_tail", "AyahProgress", "progressFor", "jumpToAyah"):
            self.assertIn(n, c)
        self.assertIn("engine.feed(_sid, samples)", c)  # capture callback follows the CURRENT session
    def test_screen_shows_whole_surah(self):
        s = rd("lib/features/memorize_engine/recitation_screen.dart")
        # the surah is shown page by page, each page laid out line by line like the printed mushaf (MushafPageLayout)
        for n in ("PageView.builder", "MushafPageLayout", "MushafAyahMedallion", "_curWordKey", "_follow"):
            self.assertIn(n, s)
        self.assertNotIn("WidgetSpan", s)  # a free-flowing paragraph is what scattered the words
        self.assertNotIn("Colors.", s.replace("RafiqColors.", ""))
if __name__ == "__main__": unittest.main()
