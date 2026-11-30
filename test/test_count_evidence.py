"""Decoded-count madd judgement and presence of qalqala / ghunna / mim sounds (50 fps evidence), python spec + Dart mirror."""
import os, sys, unittest
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools/scoring_ref"))
import scoring as S

DART = open(os.path.join(ROOT, "lib/core/audio_engine/scoring/scoring_engine.dart"), encoding="utf-8").read()
ENGINE = open(os.path.join(ROOT, "lib/core/audio_engine/muaalem/muaalem_engine.dart"), encoding="utf-8").read()


class MaddCount(unittest.TestCase):
    def test_natural_madd(self):
        j = S.judge_madd_count
        self.assertEqual(j(2, 2, 2, False), "ok")
        self.assertEqual(j(3, 2, 2, False), "ok")
        self.assertEqual(j(4, 2, 2, False), "error")      # alif stretched to 4+ (owner recording 1:2)
        self.assertEqual(j(4, 2, 2, False, False), "doubt")  # silah waw/ya: only a doubt
        self.assertEqual(j(5, 2, 2, False), "error")
        self.assertEqual(j(1, 2, 2, False), "doubt")      # shortened
        self.assertEqual(j(4, 2, 2, True), "ok")          # at a stop 2-6 counts are legal
        self.assertEqual(j(7, 2, 2, True), "doubt")

    def test_lazim_and_long(self):
        j = S.judge_madd_count
        self.assertEqual(j(2, 6, 6, False), "error")      # owner's deliberate error #16 decodes as 2 counts
        self.assertEqual(j(3, 6, 6, False), "doubt")
        self.assertEqual(j(4, 6, 6, False), "ok")         # the student under-counts 6 as 4
        self.assertEqual(j(3, 4, 6, False), "ok")
        self.assertEqual(j(2, 4, 6, False), "error")

    def test_ranges(self):
        j = S.judge_madd_count
        for n in (2, 3, 4, 5, 6): self.assertEqual(j(n, 2, 6, False), "ok")
        self.assertEqual(j(1, 2, 5, False), "doubt")


class DartMirror(unittest.TestCase):
    def test_constants_and_functions(self):
        for needle in ("_presenceError = 0.03", "_presenceDoubt = 0.45", "_maddPauseGap = 24", "judgeMaddCount(", "_emissions50(",
                       "2 * spans[q + 1][0] + 2", "spans[p][0] * 2 - 6", "2 * spans[q][1] + 6", "if (sym == 'ڇ' || sym == '۾') continue;",
                       "Float64List? lp50", "int frames50 = 0",
                       "_vowelSubC = 0.60", "_vowelSubE = 0.08", "_vowelSubConfirm = 0.15", "_vowelDoubtC = 0.30", "void _vowelPresence(",
                       "gv.contains(ch) ? 'match' : (gv.isNotEmpty ? 'sub' : 'del')", "tier = e <= _vowelSubConfirm ? Tier.error : Tier.doubt;"):
            self.assertIn(needle, DART, needle)
        self.assertEqual((S.VOWEL_SUB_C, S.VOWEL_SUB_E, S.VOWEL_SUB_CONFIRM, S.VOWEL_DOUBT_C), (0.60, 0.08, 0.15, 0.30))
        self.assertEqual(S.PRESENCE_ERROR, 0.03); self.assertEqual(S.PRESENCE_DOUBT, 0.45); self.assertEqual(S.MADD_PAUSE_GAP, 24)

    def test_engine_feeds_the_judge(self):
        for needle in ("lastDiag", "_diagLines(", "stitched50", "lp50Logits", "lp50: lp50Logits == null ? null", "final int lead50 = 2 * _leadOut;", "min(2 * p.to - 2 * f0, last50Frames)"):
            self.assertIn(needle.replace("min(", "math.min(") if needle.startswith("min(") else needle, ENGINE, needle)


if __name__ == "__main__":
    unittest.main()
