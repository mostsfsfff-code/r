"""The printed page is the Madinah mushaf 1441H drawn with the King Fahd Complex's QCF4 page fonts: 15 fixed lines, one size."""
import json, os, unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
read = lambda p: open(os.path.join(ROOT, p), encoding="utf-8").read()
LINES = json.loads(read("assets/mushaf_lines.json"))["pages"]
GLYPHS = json.loads(read("assets/qcf_glyphs.json"))
AYAHS = json.loads(read("assets/madina_text.json"))["ayahs"]
LAYOUT = read("lib/features/mushaf/mushaf_page_layout.dart")


class Printed(unittest.TestCase):
    def test_every_page_has_its_fifteen_lines(self):
        self.assertEqual(len(LINES), 604)
        self.assertEqual([i + 1 for i, p in enumerate(LINES) if len(p) != 15], [1, 2])

    def test_every_word_of_the_app_has_exactly_one_glyph(self):
        self.assertEqual([len(g[1]) for _, g in sorted(GLYPHS["ayahs"].items(), key=lambda kv: int(kv[0]))], [len(a) for a in AYAHS])

    def test_every_full_line_is_about_the_same_width_so_one_size_fits(self):
        widths = []
        for page in LINES[2:]:
            for line in page:
                if line[0] != "t":
                    continue
                w = 0
                for aid, a, b in line[1]:
                    g = GLYPHS["ayahs"][str(aid)]
                    w += sum(g[2][a:b]) + (g[6] if a == 0 else 0) + (g[4] if b == len(g[1]) else 0)
                widths.append(w / GLYPHS["unitsPerEm"])
        full = [w for w in widths if w >= 14]
        self.assertGreater(len(full) / len(widths), 0.95)
        self.assertGreater(sum(15.5 <= w <= 16.8 for w in full) / len(full), 0.95)
        self.assertLess(max(full), 17.5)

    def test_the_fonts_travel_in_the_full_apk_only(self):
        pubspec = read("pubspec.yaml")
        self.assertIn("    - assets/fonts/qcf/\n", pubspec)
        self.assertNotIn("family: QCF", pubspec)  # loaded from the phone's storage
        for n in range(1, 48):
            self.assertTrue(os.path.getsize(os.path.join(ROOT, f"assets/fonts/qcf/QCF4_Hafs_{n:02d}_W.ttf")) > 100_000)
        self.assertIn("rm -f assets/fonts/qcf/*.ttf", read(".github/workflows/main.yml"))
        self.assertIn("await _install();", read("lib/core/data/qcf_glyphs.dart"))

    def test_the_size_does_not_read_the_words_or_the_text_setting(self):
        self.assertIn("final double byWidth = (width - 1) / _pageEm;", LAYOUT)
        self.assertNotIn("reflow =", LAYOUT)


if __name__ == "__main__":
    unittest.main()
