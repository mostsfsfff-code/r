"""Hadr mode (fast=True): 50 fps head, letters + whole-word facts only. Offline on the gold logits (b50_* = the 50 fps head)."""
import copy, json, os, sys, unittest
import numpy as np
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path[:0] = [os.path.join(ROOT, "tools/gold"), os.path.join(ROOT, "tools/scoring_ref")]
import scoring as S
from gold import ayah

Z = np.load(os.path.join(ROOT, "tools/gold/new_gold_logits.npz"))
M = json.load(open(os.path.join(ROOT, "tools/gold/new_gold_meta.json")))


def _wrong(k):
    mm = M["wrong"][k]; ws = copy.deepcopy(ayah(mm["s"], mm["a"])["words"])
    if mm["partial_words"]: ws = ws[:mm["partial_words"]]
    r = S.judge_ayah(Z[f"b50_{k}"].astype(np.float64), ws, fast=True)
    return mm, [w["tier"] for w in r["words"] if w["word"] in mm["targets"]], r


class FastMode(unittest.TestCase):
    def test_no_false_errors_on_correct_clips(self):
        for tag in "ab":
            for k, mm in M["correct"].items():
                ws = [x for a in range(mm["a0"], mm["a1"] + 1) for x in copy.deepcopy(ayah(mm["s"], a)["words"])]
                r = S.judge_ayah(Z[f"{tag}50_{k}"].astype(np.float64), ws, fast=True)
                self.assertEqual([w["word"] for w in r["words"] if w["tier"] == "error"], [], (tag, k, mm["src"]))

    def test_catches_letter_and_word_errors(self):
        want = {"sub_ص/س", "sub_ك/ق", "word_deleted", "word_repeated"}
        got = set()
        for k in M["wrong"]:
            mm, t, _ = _wrong(k)
            if mm["type"] in want and "error" in t: got.add(mm["type"])
        self.assertEqual(got, want)

    def test_vowels_and_tajweed_are_not_judged(self):
        for k in M["wrong"]:
            mm, t, r = _wrong(k)
            if mm["type"].startswith("vowel_swap") or mm["type"] in ("qalqala", "madd_tabii_long", "iqlab"):
                self.assertNotIn("error", t, mm["type"])

    def test_missing_rule_gated_by_rate(self):
        self.assertLessEqual(S.MISSING_MAX_RATE, 20.0)


if __name__ == "__main__":
    unittest.main()
