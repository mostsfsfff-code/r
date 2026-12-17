"""0.9.14 — the Mushaf tab (home) redesigned: a compact header with the brand and a one-line greeting, a "continue reading" plate and three labelled tiles, surah rows as cards.
Root cause of the ugly old page: `Ink(decoration: ...)` under the opaque `MushafPaper` was painted on the Scaffold's Material, UNDER the parchment - the green resume plate and the row hairlines never showed
(white text on cream).  Nothing may draw an `Ink` decoration under MushafPaper again."""
import os, re, unittest

ROOT = os.path.join(os.path.dirname(__file__), "..")


def read(p):
    return open(os.path.join(ROOT, p), encoding="utf-8").read()


class Home(unittest.TestCase):
    def test_no_ink_decoration_under_the_parchment(self):
        for dirpath, _, files in os.walk(os.path.join(ROOT, "lib")):
            for f in files:
                if f.endswith(".dart"):
                    self.assertNotIn("Ink(", read(os.path.relpath(os.path.join(dirpath, f), ROOT)), f)

    def test_the_home_screen_uses_the_new_pieces(self):
        s = read("lib/features/mushaf/surah_index_screen.dart")
        for needle in ("HomeHeader(", "HomeRoundButton(", "HomeResumeCard(", "HomeQuickActions(", "_greeting()", "openMemorizeSetup(context)", "openMistakeLog(context)", "showAccuracySheet(context)"):
            self.assertIn(needle, s)
        self.assertNotIn("MushafHeader(", s)
        self.assertNotIn("SurahTitleBand", s)

    def test_the_greeting_fits_one_line_and_every_hour_has_one(self):
        s = read("lib/features/mushaf/surah_index_screen.dart")
        titles = re.findall(r"return \('([^']+)', '([^']+)'\);", s)
        self.assertEqual(len(titles), 4)
        for t, d in titles:
            self.assertLessEqual(len(t), 16, t)          # at 30 pt Amiri in ~320 dp: one line

    def test_the_rows_are_cards_without_a_dotted_leader(self):
        s = read("lib/features/mushaf/surah_list.dart")
        self.assertNotIn("_LeaderPainter", s)
        self.assertIn("class _SurahRow", s)
        self.assertIn("محفوظ", s)                         # the memorisation bar says what it is
        self.assertIn("'صفحة'", s)                        # the page in a chip
        self.assertIn("borderRadius: BorderRadius.circular(18)", s)

    def test_the_header_widgets(self):
        h = read("lib/features/mushaf/home_header.dart")
        for needle in ("class HomeHeader", "class HomeRoundButton", "class HomeResumeCard", "class HomeQuickActions", "'هيا نحفظ'", "'سجل أخطائي'", "'دقة التصحيح'", "'رفيق'"):
            self.assertIn(needle, h)
        self.assertNotIn("Ink(", h)


if __name__ == "__main__":
    unittest.main()
