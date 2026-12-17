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

    def test_printed_lines_are_used_only_where_they_fit_and_never_change_the_size(self):
        self.assertIn("const double _maxPrintedSqueeze = 1.08;", LAYOUT)
        self.assertIn("if (widest * font > width * _maxPrintedSqueeze) {\n            reflow = true;", LAYOUT)

    def test_page_em_keeps_99_percent_of_the_printed_lines_as_printed(self):
        # 0.9.12: it used to be the width page 109 was fitted to (13.76 em in AmiriQuran); in the Madinah font 68% of the printed lines were wider than the page at that size and the
        # owner had to set the text to 70%.  Now: the 99th percentile of the printed lines / the squeeze (tools/mushaf_line_widths.page_em).
        try:
            import mushaf_line_widths as M
            from PIL import features
            if not features.check("raqm"):
                self.skipTest("Pillow without raqm")
        except ImportError:
            self.skipTest("Pillow missing")
        P = M.page_line_ems()
        self.assertEqual(len(P), 604)
        self.assertEqual(M.page_em(), page_em_constant())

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
        self.assertAlmostEqual(lines[len(lines) // 2], 15.9, delta=0.4)


if __name__ == "__main__":
    unittest.main()
