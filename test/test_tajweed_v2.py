"""Guards for the v2 event-based tajweed judge (Python reference + Dart mirror structure)."""
import os, sys, unittest, re
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools/scoring_ref"))
import scoring as S


class MaddTiming(unittest.TestCase):
    def test_natural_madd_ok(self):
        for r in (1.7, 2.0, 2.3, 3.0): self.assertEqual(S.judge_madd_ratio(r, 2, 2, "balanced"), "ok")
    def test_grossly_stretched_natural_madd_is_error(self):
        self.assertEqual(S.judge_madd_ratio(13.0, 2, 2, "balanced"), "error")
        self.assertEqual(S.judge_madd_ratio(9.0, 2, 2, "balanced"), "doubt")  # word-final madd before a pause reaches ~10.6 when correct
    def test_lazim_must_be_long(self):
        self.assertEqual(S.judge_madd_ratio(2.0, 6, 6, "balanced"), "error")
        self.assertEqual(S.judge_madd_ratio(24.0, 6, 6, "balanced"), "ok")
    def test_arid_range_has_no_upper_bound(self):
        self.assertEqual(S.judge_madd_ratio(15.7, 2, 6, "balanced"), "ok")


class Structure(unittest.TestCase):
    def test_every_event_kind_has_threshold_and_message(self):
        for k in S.EVENT_TAU: self.assertIn(k, S.EVENT_MESSAGE)
    def test_dart_mirror_has_same_thresholds(self):
        d = open(os.path.join(ROOT, "lib/core/audio_engine/scoring/scoring_engine.dart"), encoding="utf-8").read()
        for k, (hard, soft) in S.EVENT_TAU.items():
            h = "null" if hard is None else repr(float(hard)); sft = repr(float(soft))
            self.assertRegex(d, rf"'{k}': <double\?>\[{re.escape(h)}, {re.escape(sft)}\]", k)
        for needle in ("judgeMaddRatio", "r < 3.3", "r > 12.0", "r < 1.2"):
            self.assertIn(needle, d)
    def test_vowel_and_consonant_taus_match_dart(self):
        d = open(os.path.join(ROOT, "lib/core/audio_engine/scoring/scoring_engine.dart"), encoding="utf-8").read()
        self.assertIn("vowelSub = const <double>[-14.5, -13.0]", d)
        self.assertIn("consonantSub = const <double>[-11.0, -4.7]", d)
        self.assertEqual(S.DEFAULT_CALIBRATION["tau"]["vowel_sub"], [-14.5, -13.0])
        self.assertEqual(S.DEFAULT_CALIBRATION["tau"]["consonant_sub"], [-11.0, -4.7])


if __name__ == "__main__": unittest.main()
