"""0.9.11 — the Quran is DRAWN in the Madinah mushaf's own script: the King Fahd Complex font UthmanicHafs v3.0 with the text made for it (assets/madina_text.json),
while the engine keeps judging / searching the Tanzil text.  These guards keep the two in step (word for word) and the font unmodified."""
import hashlib, json, os, re, sys, unicodedata, unittest

ROOT = os.path.join(os.path.dirname(__file__), "..")
sys.path.insert(0, os.path.join(ROOT, "tools"))
from fontTools.ttLib import TTFont

FONT = os.path.join(ROOT, "assets/fonts/UthmanicHafs-v3.0.ttf")
FONT_SHA = "5c47602425fb4190327ab9e1a2e8ed2f53dceaf595d8ccc29ac32b8b209ad398"   # the hash @quran.ws/text records for the publisher's UthmanicHafs-v-3.0.zip
BASE = re.compile("[\u0621-\u063A\u0641-\u064A\u0671]")


def read(p):
    return open(os.path.join(ROOT, p), encoding="utf-8").read()


def app_words(text):                      # splitAyahWords (lib/core/tajweed/arabic_text.dart)
    out = []
    for tok in re.split(r"\s+", text):
        if not tok:
            continue
        if not BASE.search(tok) and out:
            out[-1] += tok
        else:
            out.append(tok)
    return out


class Asset(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.m = json.loads(read("assets/madina_text.json"))
        cls.q = json.loads(read("assets/quran_text.json"))["surahs"]
        cls.cmap = TTFont(FONT).getBestCmap()

    def test_every_ayah_has_exactly_the_apps_words(self):
        k = 0
        for s in self.q:
            for a, text in enumerate(s["ayahs"], 1):
                self.assertEqual(len(self.m["ayahs"][k]), len(app_words(text)), (s["id"], a))
                k += 1
        self.assertEqual(k, 6236)
        self.assertEqual(len(self.m["ayahs"]), 6236)

    def test_the_same_tanzil_ayah_is_always_displayed_the_same_way(self):
        self.assertEqual(self.m["conflicts"], [])
        seen = {}
        k = 0
        for s in self.q:
            for text in s["ayahs"]:
                self.assertEqual(seen.setdefault(text, self.m["ayahs"][k]), self.m["ayahs"][k])
                k += 1

    def test_the_font_draws_every_code_point_of_the_display_text(self):
        cps = {ch for a in self.m["ayahs"] for w in a for ch in w} | {ch for w in self.m["words"].values() for ch in w}
        self.assertEqual(sorted(hex(ord(c)) for c in cps if ord(c) not in self.cmap), [])

    def test_no_word_starts_with_a_mark_and_the_known_words_are_right(self):
        for a in self.m["ayahs"]:
            for w in a:
                self.assertTrue(BASE.search(w[0]) is not None or w[0] in "\u0640", w)
        nfc = lambda ws: [unicodedata.normalize("NFC", w) for w in ws]       # the release writes the shadda before the vowel, NFC after it: canonically the same text
        self.assertEqual(nfc(self.m["ayahs"][0]), nfc(["بِسۡمِ", "ٱللَّهِ", "ٱلرَّحۡمَٰنِ", "ٱلرَّحِيمِ"]))
        self.assertIn(unicodedata.normalize("NFC", "هُدࣰى"), nfc(self.m["ayahs"][8]))      # 2:2, the open tanween the mushaf prints
        k = sum(len(s["ayahs"]) for s in self.q[:14]) + 6                    # 15:7: «لَّوۡمَا» is printed as one word and split in two for the app's word grid
        self.assertEqual(nfc(self.m["ayahs"][k][:2]), nfc(["لَّوۡ", "مَا"]))
        # the release's own encoding: the sukun is U+06E1 (37148 times) and the rounded zero of the silent letters is U+0652 (3988 times); Tanzil has U+0652 and U+06DF there
        cnt = {c: sum(w.count(c) for a in self.m["ayahs"] for w in a) for c in ("\u06e1", "\u0652", "\u06df")}
        self.assertGreater(cnt["\u06e1"], 30000)
        self.assertEqual(cnt["\u06df"], 0)


class Font(unittest.TestCase):
    def test_the_font_is_the_publishers_unmodified_file(self):
        self.assertEqual(hashlib.sha256(open(FONT, "rb").read()).hexdigest(), FONT_SHA)

    def test_the_license_beside_it_is_the_fonts_own_text(self):
        f = TTFont(FONT)
        eula = next(n.toUnicode() for n in f["name"].names if n.nameID == 13 and n.platformID == 3).replace("\r\n", "\n").replace("\r", "\n").strip()
        self.assertIn(eula, read("assets/licenses/KFGQPC-UthmanicHafs-LICENSE.txt"))
        self.assertIn("Free of Cost", eula)

    def test_the_page_layout_is_fitted_so_that_the_printed_lines_fit(self):
        import mushaf_line_widths as W
        em = W.page_em()
        self.assertIn(f"const double _pageEm = {em};", read("lib/features/mushaf/mushaf_page_layout.dart"))
        self.assertIn("const double _maxPrintedSqueeze = %s;" % W.SQUEEZE, read("lib/features/mushaf/mushaf_page_layout.dart"))
        lines = [e for p in W.page_line_ems() for e in p]
        self.assertLessEqual(sum(1 for e in lines if e > em * W.SQUEEZE) / len(lines), 0.011)       # at most ~1% of the printed lines are poured again


class Wiring(unittest.TestCase):
    def test_pubspec(self):
        pub = read("pubspec.yaml")
        self.assertIn("- assets/madina_text.json", pub)
        self.assertIn("family: UthmanicHafs", pub)
        self.assertIn("asset: assets/fonts/UthmanicHafs-v3.0.ttf", pub)

    def test_the_display_text_is_loaded_before_the_first_screen_and_the_font_falls_back_without_it(self):
        self.assertIn("await MadinaText.ensureLoaded();", read("lib/main.dart"))
        m = read("lib/core/data/madina_text.dart")
        self.assertIn("static String get fontFamily => isLoaded ? madinaFamily : 'AmiriQuran';", m)
        self.assertIn("static FontWeight get weight => isLoaded ? FontWeight.w600 : FontWeight.w400;", m)
        self.assertIn("rootBundle.loadString('assets/quran_text.json')", m)        # self-contained: the seeds are loaded only when the database is created

    def test_the_display_hook_and_the_loader(self):
        self.assertIn("MadinaText.ayahWords(text) ?? madinahWords(splitAyahWords(text))", read("lib/core/tajweed/arabic_text.dart"))
        self.assertIn("await MadinaText.load(<String>[for (final SurahSeed s in seeds) ...s.ayahs]);", read("lib/core/data/quran_seed.dart"))
        self.assertIn("static const String madinaFamily = 'UthmanicHafs';", read("lib/core/data/madina_text.dart"))

    def test_every_screen_that_draws_quran_words_uses_the_madinah_font(self):
        for p in ("features/memorize_engine/recitation_screen.dart", "features/mushaf/surah_screen.dart", "features/mushaf/mutashabihat_sheet.dart",
                  "features/memorize_engine/widgets/recitation_widgets.dart", "features/mushaf/surah_list.dart", "features/mushaf/ayah_info_sheet.dart"):
            s = read("lib/" + p)
            self.assertIn("MadinaText.fontFamily", s, p)
            self.assertNotIn("'UthmanicHafs'", s, p)                                                # never the Madinah font by name: only while the display text is loaded
        layout = read("lib/features/mushaf/mushaf_page_layout.dart")
        self.assertIn("TextStyle(fontFamily: MadinaText.fontFamily, fontWeight: MadinaText.weight, fontSize: 100)", layout)   # the width the layout measures is the width of the font+weight that draws
        self.assertNotIn("TextStyle(fontFamily: 'AmiriQuran', fontSize: 100)", layout)
        self.assertIn("Text(ayahDisplayText(ayah.text)", read("lib/features/mushaf/surah_list.dart"))
        self.assertIn("Text(ayahDisplayText(ayah.text)", read("lib/features/mushaf/ayah_info_sheet.dart"))

    def test_words_read_from_the_database_are_the_display_words(self):
        db = read("lib/core/database/rafiq_database.dart")
        self.assertIn("(row['id']! as int): splitAyahWordsForDisplay(row['text']! as String),", db)
        self.assertIn("text: (shownWords != null && position < shownWords.length) ? shownWords[position] : row['text'] as String,", db)

    def test_the_licenses_page_credits_the_font(self):
        s = read("lib/features/settings/licenses_screen.dart")
        self.assertIn("kfgqpcLicenseAsset = 'assets/licenses/KFGQPC-UthmanicHafs-LICENSE.txt'", s)
        self.assertIn("King Fahd Glorious Quran Printing Complex", s)


if __name__ == "__main__":
    unittest.main()
