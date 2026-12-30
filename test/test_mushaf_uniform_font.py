"""0.7.5 — one font size for the whole mushaf. The owner compared page 109 with 110 and 111: the old per-page rule fitted each page to its own median line, so
the size varied from page to page (17..30 dp at 392 dp).  Now it is `width / _pageEm` everywhere, with _pageEm = what page 109 was fitted to."""
import os, re, sys, unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools"))
LAYOUT = open(os.path.join(ROOT, "lib/features/mushaf/mushaf_page_layout.dart"), encoding="utf-8").read()


def page_em_constant():
    return float(re.search(r"const double _pageEm = ([0-9.]+);", LAYOUT).group(1))


class Uniform(unittest.TestCase):
    def test_the_size_does_not_read_the_words_of_the_page(self):
        build = LAYOUT[LAYOUT.index("Widget build(BuildContext context)"):LAYOUT.index("List<Widget> _printedRows")]
        self.assertIn("final double byWidth = (width - 1) / _pageEm;", build)
        self.assertIn("final double byHeight = room / (_printedLines * _minLineRatio);", build)
        self.assertNotIn("median * 1.06", LAYOUT)             # the old per-page rule is gone
        # whatever the page holds, `fit` is computed before any item is read for the size: no `widest` feeds byWidth
        self.assertNotRegex(build, r"byWidth = \(width - 1\) / widest")

    def test_printed_lines_are_never_broken_differently_at_the_default_size(self):
        self.assertIn("final bool reflow = scale > 1.001;", LAYOUT)
        self.assertNotIn("_maxPrintedSqueeze", LAYOUT)
        self.assertIn("printed: true", LAYOUT)
        self.assertIn("fit: BoxFit.fill", LAYOUT)          # a too wide line is condensed, not wrapped

    def test_at_most_few_lines_are_condensed_and_not_by_much(self):
        try:
            import mushaf_line_widths as M
            from PIL import features
            if not features.check("raqm"):
                self.skipTest("Pillow without raqm")
        except ImportError:
            self.skipTest("Pillow missing")
        P = M.page_line_ems()
        self.assertEqual(len(P), 604)
        lines = [e for p in P for e in p]
        self.assertLess(sum(e > page_em_constant() for e in lines) / len(lines), 0.06)
        self.assertLess(max(lines) / page_em_constant(), 1.22)

    def test_the_measured_spread_that_makes_a_per_page_size_unavoidable_to_notice(self):
        try:
            import mushaf_line_widths as M
            from PIL import features
            if not features.check("raqm"):
                self.skipTest("Pillow without raqm")
        except ImportError:
            self.skipTest("Pillow missing")
        P = M.page_line_ems()
        old = [(380 - 1) / M.old_page_em(e) for e in P]
        self.assertGreater(max(old) / min(old), 1.4)      # the old rule: sizes differed by 40% or more between pages
        lines = sorted(e for p in P for e in p)
        self.assertAlmostEqual(lines[len(lines) // 2], 14.9, delta=0.4)


if __name__ == "__main__":
    unittest.main()
