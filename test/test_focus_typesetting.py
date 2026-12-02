"""A focused passage ("لنحفظ معًا") is typeset like a page of print: balanced lines, no lone word, no giant text for a short passage.
The Dart algorithm (_wrapBalanced + _focusFont) is ported here and run on real ayat with an estimated word width."""
import json, pathlib, re, unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
LAYOUT = (ROOT / "lib/features/mushaf/mushaf_page_layout.dart").read_text(encoding="utf-8")
GAP_EM, MARKER_EM = 0.16, 1.5   # as in mushaf_page_layout.dart (a medallion is about 1.5 em wide)
MARKS = re.compile("[\u064b-\u065f\u0670\u06d6-\u06ed\u08f0-\u08f2\u0640]")


def em(word):          # a rough width in em: base letters count, marks are free
    return 0.55 * len(MARKS.sub("", word)) + 0.1


def units_of(ayat):
    """[[(kind, em)]...] one unit per word, the ayah medallion glued behind the last word of each ayah."""
    units = []
    for words in ayat:
        for i, w in enumerate(words):
            u = [("w", em(w))]
            if i == len(words) - 1: u.append(("m", MARKER_EM))
            units.append(u)
    return units


def wrap_balanced(units, width, font):          # port of _wrapBalanced
    n = len(units); nat = GAP_EM * font
    uw = [sum(e for _, e in u) * font + (len(u) - 1) * nat for u in units]
    best = [float("inf")] * (n + 1); frm = [0] * (n + 1); best[0] = 0
    for j in range(1, n + 1):
        used = 0
        for i in range(j - 1, -1, -1):
            used += uw[i] + (nat if i < j - 1 else 0)
            if used > width and i < j - 1: break
            last = j == n
            slack = 0 if used > width else (width - used) / width
            cost = 0 if last else slack * slack
            if j - i == 1 and n > 1: cost += 0.35 if last else 1.2
            if best[i] + cost < best[j]: best[j], frm[j] = best[i] + cost, i
    out, j = [], n
    while j > 0:
        out.append(units[frm[j]:j]); j = frm[j]
    return out[::-1]


def wrap_greedy(units, width, font):            # the old way
    nat = GAP_EM * font; out, cur, used = [], [], 0
    for u in units:
        w = sum(e for _, e in u) * font + (len(u) - 1) * nat
        add = w if not cur else nat + w
        if cur and used + add > width: out.append(cur); cur, used, add = [], 0, w
        cur.append(u); used += add
    return out + ([cur] if cur else [])


def focus_font(units, width, height):           # port of _focusFont
    words = len(units); fits = 16; have = False
    f = 40.0
    while f >= 16:
        ls = wrap_balanced(units, width, f)
        if len(ls) * f * 1.95 <= height:
            if not have: fits, have = f, True
            if not (words > 3 and any(len(l) < 2 for l in ls)): return f
        f -= 1
    return fits if have else 16


class Typesetting(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        q = json.loads((ROOT / "assets/quran_text.json").read_text(encoding="utf-8"))["surahs"]
        cls.q = {s["id"]: [[w for w in re.split(r"\s+", a) if w] for a in s["ayahs"]] for s in q}

    def test_the_two_ayat_of_an_nazi_at_no_longer_take_a_line_per_word(self):
        ayat = self.q[79][:2]        # وَٱلنَّـٰزِعَـٰتِ غَرْقًا ۝ وَٱلنَّـٰشِطَـٰتِ نَشْطًا ۝
        units = units_of(ayat)
        width, height = 340, 520
        old = wrap_greedy(units, width, 54)        # the old fill-the-page choice went up to 54
        self.assertTrue(any(len(l) == 1 for l in old))             # the reported bug: a word alone on a line
        f = focus_font(units, width, height)
        lines = wrap_balanced(units, width, f)
        self.assertLessEqual(f, 40)
        self.assertTrue(all(len(l) >= 2 for l in lines), (f, lines))
        self.assertLessEqual(len(lines) * f * 1.95, height)

    def test_no_lone_word_in_any_passage_of_the_short_surahs(self):
        bad = 0; total = 0
        for sid in (78, 79, 80, 87, 91, 93, 99, 100, 103, 105, 108, 112):
            ayat = self.q[sid]
            for a in range(0, len(ayat) - 1, 2):
                units = units_of(ayat[a:a + 2])
                if len(units) <= 3: continue
                total += 1
                f = focus_font(units, 340, 560)
                ls = wrap_balanced(units, 340, f)
                if any(len(l) < 2 for l in ls): bad += 1
        self.assertGreater(total, 40)
        self.assertLessEqual(bad, total * 0.05, (bad, total))      # nearly never: only when a single word is wider than half the page

    def test_lines_are_balanced_not_one_long_and_one_short(self):
        units = units_of(self.q[2][:2])
        ls = wrap_balanced(units, 340, 28)
        widths = [sum(sum(e for _, e in u) * 28 + 0.16 * 28 for u in l) for l in ls[:-1]]
        self.assertTrue(widths and max(widths) - min(widths) < 0.35 * 340, widths)


class DartMatches(unittest.TestCase):
    def test_the_dart_code_has_the_same_rules(self):
        for needle in ("List<List<_Item>> _wrapBalanced(List<_Item> flat, double width, double font)",
                       "cost += last ? 0.35 : 1.2; // a lone word on a line",
                       "double _focusFont(List<_Item> flat, double width, double height)",
                       "for (double f = 40; f >= 16; f -= 1)",
                       "final bool lone = words > 3 && ls.any((List<_Item> l) => l.where(_isWord).length < 2);",
                       "_reflowRows(context, items, width, f, balanced: true)",
                       "maxStretch: balanced ? 1.9 : null"):
            self.assertIn(needle, LAYOUT)


if __name__ == "__main__":
    unittest.main()
