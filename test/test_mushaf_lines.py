"""assets/mushaf_lines.json: the printed line breaks of the Madinah mushaf must cover every word of every ayah exactly once, in order."""
import json, os, unittest
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

def is_base(c):
    o = ord(c)
    return 0x0621 <= o <= 0x063A or 0x0641 <= o <= 0x064A or o == 0x0671

def split_words(text):  # mirror of splitAyahWords in arabic_text.dart
    out = []
    for tok in text.split():
        if not any(is_base(c) for c in tok) and out:
            out[-1] += tok
        else:
            out.append(tok)
    return out

class MushafLines(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.pages = json.load(open(os.path.join(ROOT, "assets/mushaf_lines.json"), encoding="utf-8"))["pages"]
        cls.q = json.load(open(os.path.join(ROOT, "assets/quran_text.json"), encoding="utf-8"))["surahs"]

    def test_604_pages_of_15_lines_except_pages_1_and_2(self):
        self.assertEqual(len(self.pages), 604)
        self.assertEqual([i + 1 for i, p in enumerate(self.pages) if len(p) != 15], [1, 2])
        self.assertEqual(len(self.pages[0]), 8)
        self.assertEqual(len(self.pages[1]), 8)

    def test_every_word_exactly_once_in_reading_order(self):
        nxt = {}
        order = []
        for page in self.pages:
            for line in page:
                if line[0] != "t":
                    continue
                for aid, a, b in line[1]:
                    self.assertLess(a, b)
                    self.assertEqual(nxt.get(aid, 0), a, aid)  # contiguous, no gap, no repeat
                    nxt[aid] = b
                    if not order or order[-1] != aid:
                        order.append(aid)
        self.assertEqual(order, sorted(order))
        for s in self.q:
            for i, text in enumerate(s["ayahs"], 1):
                self.assertEqual(nxt.get(s["id"] * 1000 + i), len(split_words(text)), (s["id"], i))

    def test_banners_in_surah_order_and_before_each_surah_start(self):
        # reading order of every line; a banner (then the basmala) precedes the line holding ayah 1 of each surah. A banner may
        # close the previous page, with the basmala opening the next one.
        flat = [l for p in self.pages for l in p]
        self.assertEqual([l[1] for l in flat if l[0] == "h"], list(range(1, 115)))
        for i, l in enumerate(flat):
            if l[0] == "t" and l[1][0][0] % 1000 == 1 and l[1][0][1] == 0:
                surah = l[1][0][0] // 1000
                want = "h" if surah in (1, 9) else "hb"
                self.assertEqual("".join(x[0] for x in flat[i - len(want):i]), want, surah)
                self.assertEqual(flat[i - len(want)][1], surah)

    def test_basmala_everywhere_but_fatiha_and_tawba(self):
        basmalas = sum(1 for p in self.pages for l in p if l[0] == "b")
        self.assertEqual(basmalas, 112)

if __name__ == "__main__":
    unittest.main()
