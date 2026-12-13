"""Waqf: a harakah pronounced after the last letter of the ayah must be an error (it used to be ignored: edit_align's
insertions were computed but never judged). Negatives = the 20 certified-correct clips x 2 chunk levels (must never fire);
positives = SYNTHETIC (2 real damma frames of the same clip spliced after the last spike) -- they test the logic, not the
model's hearing. Real recordings of the mistake are still needed."""
import os, sys, json, copy, unittest
import numpy as np
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path[:0] = [os.path.join(ROOT, "tools/gold"), os.path.join(ROOT, "tools/scoring_ref")]
NPZ = os.path.join(ROOT, "tools/gold/new_gold_logits.npz")
META = os.path.join(ROOT, "tools/gold/new_gold_meta.json")


@unittest.skipUnless(os.path.exists(NPZ), "new gold logits missing")
class WaqfVowel(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        import scoring as S
        from gold import ayah
        cls.S, cls.ayah = S, staticmethod(ayah)
        cls.z = np.load(NPZ)
        cls.meta = json.load(open(META, encoding="utf-8"))

    def _words(self, m):
        return [w for a in range(m["a0"], m["a1"] + 1) for w in copy.deepcopy(self.ayah(m["s"], a)["words"])]

    def _waqf(self, r):
        return [t for t in r["words"][-1]["tokens"] if t.get("event", {}).get("kind") == "waqf_vowel"]

    def test_never_fires_on_correct_clips(self):
        for tag in ("a", "b"):
            for k, m in self.meta["correct"].items():
                r = self.S.judge_ayah(self.z[f"{tag}_{k}"].astype(np.float64), self._words(m))
                self.assertEqual(self._waqf(r), [], (tag, m["src"]))

    def test_owner_recordings_103_3_untouched(self):
        # regression found by the Dart golden test: rec_b reaches margin -2.92 (the first threshold -3 doubted a correct word)
        import gzip
        d = json.load(gzip.open(os.path.join(ROOT, "test/fixtures/regression_103_3_logits.json.gz")))
        q = json.load(gzip.open(os.path.join(ROOT, "assets/qps_reference.bin")))
        words = next(a for a in q["ayat"] if (a["s"], a["a"]) == (103, 3))["words"]
        old = self.S.TK_PARTNER_GOP
        self.S.TK_PARTNER_GOP = -1e9       # these logits are the OLD model's: the 0.9.10 partner rule is calibrated on the shipped student only
        try:
            for rec in ("rec_a", "rec_b"):
                r = self.S.judge_ayah(np.array(d[rec], dtype=np.float64), words)
                self.assertEqual(self._waqf(r), [], rec)
                self.assertEqual(r["words"][-1]["tier"], "ok", rec)
        finally:
            self.S.TK_PARTNER_GOP = old

    def test_trailing_vowel_is_error(self):
        S, n = self.S, 0
        for k, m in self.meta["correct"].items():
            w = self._words(m)
            L = self.z[f"a_{k}"].astype(np.float64)
            exp, _, _ = S.build_expected(w)
            lp = S.log_softmax(L, 1.0)
            fr = [t for t in range(len(lp)) if lp[t].argmax() == S.CID["ُ"]]
            if not fr:
                continue
            end = S.viterbi_spans(lp, exp)[-1][1]
            r = S.judge_ayah(np.insert(L, end, np.tile(L[fr[0]], (2, 1)), axis=0), w)
            self.assertEqual(r["words"][-1]["tier"], "error", m["src"])
            self.assertEqual(self._waqf(r)[0]["event"]["alt"], "ُ")
            n += 1
        self.assertGreaterEqual(n, 5)


if __name__ == "__main__":
    unittest.main()
