"""Owner's deliberate errors read at hadr speed (2026-11-21): repeated word, madd cut to nothing, madd stretched."""
import os, sys, unittest
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path[:0] = [os.path.join(ROOT, "tools/scoring_ref"), "/home/claude/bench"]
try:
    from common import load, raw_fast, run, session, ayah
    import scoring as S
    HAVE = True
except Exception:
    HAVE = False


@unittest.skipUnless(HAVE and os.path.exists("/home/claude/bench/common.py"), "needs ORT bench")
class OwnerErrors(unittest.TestCase):
    @classmethod
    def setUpClass(cls): cls.sess = session(2)

    def judge(self, f, ays):
        x = load(os.path.join(ROOT, "test/fixtures/owner", f)); lp25, lp = run(self.sess, raw_fast(x))
        ws = [dict(w) for s, a in ays for w in ayah(s, a)["words"]]
        return S.judge_ayah(lp25, ws, lp50=lp)["words"]

    def kinds(self, words, i):
        return {(t.get("event") or {}).get("kind") for t in words[i]["tokens"] if t["tier"] == "error"}

    def test_repeat_shar(self): self.assertIn("repeat", self.kinds(self.judge("113_2.wav", [(113, 2)]), 1))
    def test_repeat_rabb(self): self.assertIn("repeat", self.kinds(self.judge("114_1.wav", [(114, 1)]), 2))
    def test_madd_cut(self):
        w = self.judge("109_2.wav", [(109, 1), (109, 2)]); self.assertEqual(w[5]["tier"], "error")
    def test_madd_stretched(self):
        w = self.judge("1_2.wav", [(1, 2)]); self.assertEqual(w[3]["tier"], "error")
