"""Regression on the owner's 2nd batch: 20 correct clips (Husary/Shuraym) + 16 deliberate-error clips, run through the shipped pipeline
(tajweed-v2 student, streaming Whisper front-end, chunk levels a=(4,1,0.8) and b=(1,4,0.6)). Data = fp16 25 fps logits only (no audio).
Numbers pinned here are what the thresholds in scoring.py were calibrated on."""
import os, sys, json, copy, unittest
import numpy as np
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path[:0] = [os.path.join(ROOT, "tools/gold"), os.path.join(ROOT, "tools/scoring_ref")]
NPZ = os.path.join(ROOT, "tools/gold/new_gold_logits.npz")
META = os.path.join(ROOT, "tools/gold/new_gold_meta.json")


def _words(ayah, s, a0, a1):
    out = []
    for a in range(a0, a1 + 1):
        out += copy.deepcopy(ayah(s, a)["words"])
    return out


@unittest.skipUnless(os.path.exists(NPZ), "new gold logits missing")
class NewGold(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        import scoring as S
        from gold import ayah
        cls.S, cls.ayah = S, staticmethod(ayah)
        cls.z = np.load(NPZ)
        cls.meta = json.load(open(META, encoding="utf-8"))

    def test_no_false_errors_on_correct_recordings(self):
        bad, partner = [], []
        for tag in ("a", "b"):
            for k, m in self.meta["correct"].items():
                r = self.S.judge_ayah(self.z[f"{tag}_{k}"].astype(np.float64), _words(self.ayah, m["s"], m["a0"], m["a1"]), lp50=self.z[f"{tag}50_{k}"].astype(np.float64))
                for w in r["words"]:
                    if w["tier"] != "error":
                        continue
                    ts = [t for t in w["tokens"] if t["tier"] == "error"]
                    if ts and all((t.get("event") or {}).get("kind") == "tafkheem" and t.get("gop") is not None for t in ts):
                        partner.append((tag, m["src"], w["word"]))       # the 0.9.10 PARTNER rule (owner asked for strictness)
                    else:
                        bad.append((tag, m["src"], w["word"]))
        self.assertEqual(bad, [])
        # 8 partner flags on 20 expert clips x 2 chunk settings (0.2 per clip) is what gop <= 7.5 costs (measured 2026-12-12); raise TK_PARTNER_GOP only knowingly
        self.assertLessEqual(len(partner), 8, partner)

    def test_doubts_on_correct_words_stay_rare(self):
        for tag in ("a", "b"):
            doubts = words = 0
            for k, m in self.meta["correct"].items():
                r = self.S.judge_ayah(self.z[f"{tag}_{k}"].astype(np.float64), _words(self.ayah, m["s"], m["a0"], m["a1"]), lp50=self.z[f"{tag}50_{k}"].astype(np.float64))
                doubts += sum(w["tier"] == "doubt" for w in r["words"]); words += len(r["words"])
            self.assertLessEqual(doubts / words, 0.10, tag)

    def test_error_or_doubt_catches_most_deliberate_errors(self):
        for tag in ("a", "b"):
            hit = 0
            for k, m in self.meta["wrong"].items():
                ws = _words(self.ayah, m["s"], m["a"], m["a"])
                if m["partial_words"]: ws = ws[:m["partial_words"]]
                r = self.S.judge_ayah(self.z[f"{tag}_{k}"].astype(np.float64), ws, lp50=self.z[f"{tag}50_{k}"].astype(np.float64))
                hit += any(w["tier"] != "ok" for w in r["words"] if w["word"] in m["targets"])
            self.assertGreaterEqual(hit, 14, tag)

    def test_specific_deliberate_errors_are_errors_at_both_levels(self):
        """qalqala missing (#1, #2) and lazim madd cut to 2 counts (#16) are read from decoded symbols/counts: errors at every level."""
        want = {"1": "qalqala", "2": "qalqala", "16": "madd_lazim_short"}
        for tag in ("a", "b"):
            for k, m in self.meta["wrong"].items():
                if m["item"] not in want: continue
                ws = _words(self.ayah, m["s"], m["a"], m["a"])
                if m["partial_words"]: ws = ws[:m["partial_words"]]
                r = self.S.judge_ayah(self.z[f"{tag}_{k}"].astype(np.float64), ws, lp50=self.z[f"{tag}50_{k}"].astype(np.float64))
                self.assertTrue(any(w["tier"] == "error" for w in r["words"] if w["word"] in m["targets"]), (tag, m["item"]))

    def test_vowel_swaps_are_errors_at_both_levels(self):
        """Station 1 (tashkeel): every deliberately changed vowel (word-final and initial) is an ERROR, in the final pass and with the live
        crop; the vowel verdict comes from the 50 fps decode, not from timing-sensitive GOP margins."""
        n = 0
        for tag in ("a", "b"):
            for k, m in self.meta["wrong"].items():
                if not m["item"].startswith("v"): continue
                ws = _words(self.ayah, m["s"], m["a"], m["a"])
                r = self.S.judge_ayah(self.z[f"{tag}_{k}"].astype(np.float64), ws, lp50=self.z[f"{tag}50_{k}"].astype(np.float64))
                for i in m["targets"]:
                    n += 1
                    self.assertEqual(r["words"][i]["tier"], "error", (tag, m["item"], i))
        self.assertEqual(n, 12)

    def test_missing_shadda_or_idgham_is_an_error(self):
        """shadda_idgham used to be doubt-only (resolved to ok => never reported). Its hard bound (-16) sits just below the worst correct
        margin of 186 correct tokens (-15.1); the owner's idgham-without-ghunna clip (w13, margin -31.9) is now an error at both levels."""
        for tag in ("a", "b"):
            k = "w13"
            m = self.meta["wrong"][k]
            ws = _words(self.ayah, m["s"], m["a"], m["a"])
            if m["partial_words"]: ws = ws[:m["partial_words"]]
            r = self.S.judge_ayah(self.z[f"{tag}_{k}"].astype(np.float64), ws, lp50=self.z[f"{tag}50_{k}"].astype(np.float64))
            self.assertTrue(any(t["tier"] == "error" and (t.get("event") or {}).get("kind") == "shadda_idgham"
                                for t in r["words"][2]["tokens"]), tag)

    def test_tajweed_off_drops_only_the_rules(self):
        """The checkbox "tajweed" off: no madd lengths / ghunna / ikhfa / idgham / iqlab / qalqala, but every letter, harakah and the
        WRITTEN shadda are still judged (it used to drop shadda, sukun and the final vowel too), and nothing correct becomes an error."""
        for tag in ("a", "b"):
            for k, m in self.meta["correct"].items():
                ws = _words(self.ayah, m["s"], m["a0"], m["a1"])
                r = self.S.judge_ayah(self.z[f"{tag}_{k}"].astype(np.float64), ws, lp50=self.z[f"{tag}50_{k}"].astype(np.float64), tajweed=False, decisive=True)
                self.assertEqual(sum(w["tier"] == "error" for w in r["words"]), 0, (tag, k))
        def caught(k):
            m = self.meta["wrong"][k]; ws = _words(self.ayah, m["s"], m["a"], m["a"])
            if m["partial_words"]: ws = ws[:m["partial_words"]]
            r = self.S.judge_ayah(self.z[f"a_{k}"].astype(np.float64), ws, lp50=self.z[f"a50_{k}"].astype(np.float64), tajweed=False, decisive=True)
            return any(r["words"][i]["tier"] == "error" for i in m["targets"] if i < len(r["words"]))
        for k in ("w02", "w04", "w15"):       # a wrong letter, and the shadda dropped (twice)
            self.assertTrue(caught(k), k)
        for k in ("w05", "w06", "w09", "w10", "w13", "w14"):   # madd lengths, qalqala, iqlab, idgham, ikhfa: rules, not judged
            self.assertFalse(caught(k), k)

    def test_deliberate_errors_detected(self):
        for tag in ("a", "b"):
            hit, total = 0, 0
            for k, m in self.meta["wrong"].items():
                ws = _words(self.ayah, m["s"], m["a"], m["a"])
                if m["partial_words"]: ws = ws[:m["partial_words"]]
                r = self.S.judge_ayah(self.z[f"{tag}_{k}"].astype(np.float64), ws, lp50=self.z[f"{tag}50_{k}"].astype(np.float64))
                total += 1
                hit += any(w["tier"] == "error" for w in r["words"] if w["word"] in m["targets"])
            self.assertEqual(total, 19)
            self.assertGreaterEqual(hit, 10, tag)


if __name__ == "__main__":
    unittest.main()
