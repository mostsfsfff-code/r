"""Hadr (fast recitation) root-cause fixes, 2026-11-26.
1. A quick-window 'correct' must never end an ayah in hadr (it cancelled the full-context pass: everything plausible was accepted).
2. Hadr letters use a stricter threshold (-8, measured: letter-swap recall 85.3% -> 91.8%, 0 false alarms).
3. The verify worker re-runs every 0.1 s in hadr."""
import os, sys, json, gzip, unittest
import numpy as np
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path[:0] = [os.path.join(ROOT, "tools/scoring_ref")]
import scoring as S


def src(p): return open(os.path.join(ROOT, p), encoding="utf-8").read()


class Source(unittest.TestCase):
    def test_handover_waits_for_verified_in_hadr(self):
        s = src("lib/features/memorize_engine/recitation_session_controller.dart")
        self.assertIn("(!_hadr && p.quickOk[i] != null)", s)

    def test_fast_tau_in_dart(self):
        s = src("lib/core/audio_engine/scoring/scoring_engine.dart")
        self.assertIn("consonantSubFast = const <double>[-8.0, -8.0]", s)
        self.assertIn("fast ? cal.consonantSubFast : cal.consonantSub", s)

    def test_verify_cadence(self):
        s = src("lib/core/audio_engine/muaalem/muaalem_engine.dart")
        self.assertIn("_verifyMinNewSamplesHadr = 1600", s)

    def test_python_mirror(self):
        self.assertEqual(S.DEFAULT_CALIBRATION["tau"]["consonant_sub_fast"], [-8.0, -8.0])


class Gold(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.Q = {(a["s"], a["a"]): a for a in json.load(gzip.open(os.path.join(ROOT, "assets/qps_reference.bin"), "rt"))["ayat"]}
        cls.m = json.load(open(os.path.join(ROOT, "tools/gold/new_gold_meta.json")))
        cls.z = np.load(os.path.join(ROOT, "tools/gold/new_gold_logits.npz"))

    def words(self, s, a0, a1): return [dict(w) for a in range(a0, a1 + 1) for w in self.Q[(s, a)]["words"]]

    def test_no_false_alarm_on_correct_hadr(self):
        bad = 0
        for k in ("c01", "c03", "c05", "c07", "c09", "c11", "c13", "c15", "c17", "c19"):
            v = self.m["correct"][k]
            r = S.judge_ayah(self.z[f"a50_{k}"].astype(float), self.words(v["s"], v["a0"], v["a1"]), fast=True, decisive=True)
            bad += sum(w["tier"] != "ok" for w in r["words"])
        self.assertEqual(bad, 0)

    def test_real_letter_errors_found(self):
        hit = 0
        keys = [k for k, v in self.m["wrong"].items() if v["type"].startswith("sub_") or v["type"] in ("word_deleted", "word_repeated")]
        for k in keys:
            v = self.m["wrong"][k]
            r = S.judge_ayah(self.z[f"a50_{k}"].astype(float), self.words(v["s"], v["a"], v["a"]), fast=True, decisive=True)
            fl = {i for i, w in enumerate(r["words"]) if w["tier"] != "ok"}
            hit += bool(fl & set(v["targets"]))
        self.assertGreaterEqual(hit, 4)


if __name__ == "__main__":
    unittest.main()
