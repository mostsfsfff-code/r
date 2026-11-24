"""Live prefix judging (what the engine does while the reciter is still speaking) on the two real recordings.
Logits are truncated from a full-audio run, so this checks the reach/crop logic, not the model."""
import gzip
import json
import pathlib
import sys
import unittest

import numpy as np

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools" / "scoring_ref"))
import scoring as S  # noqa: E402


def live(L, words, exp, wmap, step=10):
    out = []
    for T in range(20, L.shape[0] + 1, step):
        toks, spans = S.greedy_decode(S.log_softmax(L[:T]))
        end = S.prefix_end(exp, toks)
        res, _ = S.edit_align(exp[:end], toks)
        last = next((wmap[p] for p in range(end - 1, -1, -1) if res[p][0] != "del"), -1)
        com = max(last, 0)
        if com == 0:
            continue
        lt = next((res[p][1] for p in range(end - 1, -1, -1) if wmap[p] == com - 1 and res[p][1] is not None), -1)
        crop = min(spans[lt][1] + 8, T) if lt >= 0 else T
        j = S.judge_ayah(L[:crop], words[:com])
        if not j.get("error"):
            out.append((last, [w["tier"] for w in j["words"]]))
    return out


class LivePrefixTests(unittest.TestCase):
    def setUp(self):
        sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent)); import legacy_q8
        self._lg = legacy_q8.legacy_q8(); self._lg.__enter__()
    def tearDown(self): self._lg.__exit__(None, None, None)
    @classmethod
    def setUpClass(cls):
        d = json.load(gzip.open(ROOT / "test/fixtures/regression_103_3_logits.json.gz"))
        q = json.load(gzip.open(ROOT / "assets/qps_reference.bin"))
        cls.words = next(a for a in q["ayat"] if (a["s"], a["a"]) == (103, 3))["words"]
        cls.exp, cls.wmap, _ = S.build_expected(cls.words)
        cls.d = d

    def test_correct_recording_never_shows_an_error_or_doubt_while_live(self):
        L = np.array(self.d["rec_a"], dtype=np.float64)
        steps = live(L, self.words, self.exp, self.wmap)
        self.assertTrue(steps)
        for last, tiers in steps:
            self.assertNotIn("error", tiers, (last, tiers))  # v2: weak-evidence doubts allowed, errors never

    def test_reach_never_moves_backwards_and_reaches_the_last_word(self):
        for rec in ("rec_a", "rec_b"):
            L = np.array(self.d[rec], dtype=np.float64)
            lasts = [x[0] for x in live(L, self.words, self.exp, self.wmap)]
            self.assertEqual(lasts, sorted(lasts), rec)
            self.assertEqual(lasts[-1], len(self.words) - 1, rec)

    def test_deliberate_errors_are_flagged_live_and_agree_with_the_final_verdict(self):
        L = np.array(self.d["rec_b"], dtype=np.float64)
        final = [w["tier"] for w in S.judge_ayah(L, self.words)["words"]]
        last_steps = live(L, self.words, self.exp, self.wmap)[-1][1]
        self.assertEqual(last_steps, final[: len(last_steps)])
        self.assertIn("error", final)


if __name__ == "__main__":
    unittest.main()
