"""The Madinah mushaf page map: 604 pages, every one of the 6 236 ayat on exactly one page, known anchors, and the
search normaliser (Python mirror of lib/features/mushaf/surah_search.dart)."""
import bisect, json, os, pathlib, sys, unittest
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools"))
def load(p):
    with open(os.path.join(ROOT, p), encoding="utf-8") as f: return json.load(f)

def norm(s):
    out = []
    for ch in s:
        c = ord(ch)
        if 0x064B <= c <= 0x065F or c in (0x0670, 0x0640) or 0x06D6 <= c <= 0x06ED: continue
        if 0x0660 <= c <= 0x0669: out.append(chr(0x30 + c - 0x0660)); continue
        m = {0x0622: "ا", 0x0623: "ا", 0x0625: "ا", 0x0671: "ا", 0x0629: "ه", 0x0649: "ي", 0x0624: "و", 0x0626: "ي"}
        if c in m: out.append(m[c]); continue
        if c in (0x27, 0x2019, 0x2D): continue
        out.append(ch.lower())
    return "".join(out).strip()

class Pages(unittest.TestCase):
    def setUp(self):
        self.p = load("assets/mushaf_pages.json")
        self.text = load("assets/quran_text.json")["surahs"]
        self.starts = [tuple(x) for x in self.p["pages"]]
    def page(self, s, a): return bisect.bisect_right(self.starts, (s, a))
    def test_matches_the_printed_lines_and_the_tanzil_juz(self):
        import gen_mushaf_pages
        self.assertEqual(gen_mushaf_pages.build()["pages"], self.p["pages"])
        self.assertEqual(gen_mushaf_pages.build()["juz"], self.p["juz"])
    def test_604_pages_ascending_and_valid(self):
        self.assertEqual(len(self.starts), 604); self.assertEqual(len(self.p["juz"]), 30)
        self.assertEqual(self.starts, sorted(set(self.starts)))
        counts = {s["id"]: len(s["ayahs"]) for s in self.text}
        for s, a in self.starts: self.assertTrue(1 <= a <= counts[s])
        self.assertEqual(self.starts[0], (1, 1))
    def test_every_ayah_on_exactly_one_page(self):
        seen = {}
        for s in self.text:
            for a in range(1, len(s["ayahs"]) + 1): seen[self.page(s["id"], a)] = seen.get(self.page(s["id"], a), 0) + 1
        self.assertEqual(sum(seen.values()), 6236); self.assertEqual(sorted(seen), list(range(1, 605)))
    def test_known_anchors(self):
        self.assertEqual(self.starts[201], (9, 94))   # page 202 starts at 9:94
        self.assertEqual(self.starts[202], (9, 100))  # ... and ends at 9:99
        for s, pg in ((2, 2), (18, 293), (36, 440), (55, 531), (56, 534), (67, 562), (78, 582), (112, 604)):
            self.assertEqual(self.page(s, 1), pg, s)
        self.assertEqual(self.page(2, 255), 42)       # Ayat al-Kursi
    def test_search_finds_every_ayah_with_the_word(self):
        q = norm("الرحمن")
        hits = [(s["id"], i + 1) for s in self.text for i, t in enumerate(s["ayahs"]) if q in norm(t)]
        self.assertGreater(len(hits), 40)
        self.assertIn((55, 1), hits)
        self.assertEqual(norm("ٱلرَّحْمَـٰنِ"), "الرحمن")
        self.assertIn((2, 255), [(s["id"], i + 1) for s in self.text for i, t in enumerate(s["ayahs"]) if norm("الحي القيوم") in norm(t)])
if __name__ == "__main__": unittest.main()


class Quarters(unittest.TestCase):
    """The 240 quarters of the hizb (rub' al-hizb), copied from Tanzil: the mushaf prints its mark before each one."""
    def setUp(self):
        self.p = load("assets/mushaf_pages.json")
        self.text = load("assets/quran_text.json")["surahs"]
    def test_240_valid_ascending_and_matching_the_xml(self):
        import gen_mushaf_pages
        q = [tuple(x) for x in self.p["quarters"]]
        self.assertEqual(len(q), 240); self.assertEqual(q, sorted(set(q)))
        self.assertEqual(self.p["quarters"], gen_mushaf_pages.build()["quarters"])
        counts = {s["id"]: len(s["ayahs"]) for s in self.text}
        for s, a in q: self.assertTrue(1 <= a <= counts[s])
        self.assertEqual(q[0], (1, 1)); self.assertEqual(q[1], (2, 26))
    def test_every_juz_opens_with_a_quarter_and_every_eighth_quarter_is_a_juz(self):
        # 8 quarters per juz: an independent check that the 240 positions are the right ones
        for k, j in enumerate(self.p["juz"]): self.assertEqual(self.p["quarters"][8 * k], j)
    def test_the_layout_prints_the_mark_before_the_first_word_and_keeps_it_with_that_word(self):
        layout = (pathlib.Path(__file__).resolve().parents[1] / "lib/features/mushaf/mushaf_page_layout.dart").read_text(encoding="utf-8")
        self.assertIn("_Item.rub(seg.ayahId, q)", layout)
        self.assertIn("if (seg.from == 0) {", layout)
        self.assertIn("flat[i].quarter > 0", layout)  # never alone at the end of a line
        self.assertIn("RubElHizbMark(", layout)
        for f in ("lib/features/mushaf/surah_screen.dart", "lib/features/memorize_engine/recitation_screen.dart"):
            self.assertIn("quarterAt:", (pathlib.Path(__file__).resolve().parents[1] / f).read_text(encoding="utf-8"), f)
