"""Wasl vs waqf at the end of an ayah (0.8.3), the tajweed checkbox, and the continue form of the last word.
Positives are SYNTHETIC (frames of a real vowel of the same clip spliced after the last spike): they test the logic, not the model's hearing."""
import os, sys, json, copy, unittest
import numpy as np
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path[:0] = [os.path.join(ROOT, "tools/gold"), os.path.join(ROOT, "tools/scoring_ref")]
NPZ = os.path.join(ROOT, "tools/gold/new_gold_logits.npz")
META = os.path.join(ROOT, "tools/gold/new_gold_meta.json")
FX = os.path.join(ROOT, "test/fixtures/wasl_form_golden.json")


class ContinueForm(unittest.TestCase):
    def test_fixture_matches(self):
        import scoring as S
        from gold import ayah
        for c in json.load(open(FX, encoding="utf-8")):
            ws = ayah(c["s"], c["a"])["words"]
            w = S.continue_form(ws)[-1]
            self.assertEqual(w["wasl"], c["wasl"], (c["s"], c["a"]))
            self.assertEqual([list(i) for i in (w.get("intervals") or [])], c["intervals"])
            self.assertEqual(S.final_vowel(ws[-1]["uthmani"]), c["final_vowel"])

    def test_known_cases(self):
        import scoring as S
        self.assertEqual(S.final_vowel("بِٱلصَّبْرِ"), "ِ")
        self.assertEqual(S.final_vowel("عَلِيمًۭا"), "َ")       # fathatan: its alif is only a seat
        self.assertIsNone(S.final_vowel("ٱلدُّنْيَا"))            # ends in a madd alif: no harakah
        self.assertEqual(S.final_vowel("قَدِيرٌۭ"), "ُ")


@unittest.skipUnless(os.path.exists(NPZ), "new gold logits missing")
class WaslWaqf(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        import scoring as S
        from gold import ayah
        cls.S, cls.ayah = S, staticmethod(ayah)
        cls.z = np.load(NPZ)
        cls.meta = json.load(open(META, encoding="utf-8"))

    def _clips(self):
        S = self.S
        for k, m in self.meta["correct"].items():
            w = [x for a in range(m["a0"], m["a1"] + 1) for x in copy.deepcopy(self.ayah(m["s"], a)["words"])]
            want = S.final_vowel(w[-1]["uthmani"])
            if want is None or S.continue_form(w)[-1] is not w[-1]:
                continue   # a tanween-fathatan / ta marbuta ending: its wasl form already ends in the vowel, judged by the ordinary vowel GOP
            L = self.z[f"a_{k}"].astype(np.float64)
            exp, _, _ = S.build_expected(w)
            lp = S.log_softmax(L, 1.0)
            end = S.viterbi_spans(lp, exp)[-1][1]
            am = lp.argmax(-1)
            rows = {h: next((t for t in range(len(am)) if am[t] == S.CID[h]), None) for h in S.HARAKAT}
            wrong = [h for h in S.HARAKAT if h != want and rows[h] is not None]
            if rows[want] is None or not wrong:
                continue
            ins = lambda h: np.insert(L, end, np.tile(L[rows[h]], (2, 1)), axis=0)
            yield m["src"], w, L, ins(want), ins(wrong[0])

    def _last(self, r):
        return r["words"][-1]["tier"], [t["event"]["kind"] for t in r["words"][-1]["tokens"] if t.get("event", {}).get("kind") in ("waqf_vowel", "wasl_vowel")]

    def test_matrix(self):
        S, n = self.S, 0
        for src, w, clean, right, wrong in self._clips():
            n += 1
            self.assertEqual(self._last(S.judge_ayah(clean, w)), ("ok", []), src)                              # stopped, no vowel
            self.assertEqual(self._last(S.judge_ayah(clean, w, continues=True)), ("ok", []), src)               # continued, vowel not heard
            t, ev = self._last(S.judge_ayah(right, w, continues=True))                                          # WASL with the right harakah = correct
            self.assertEqual(ev, [], src)                                                                       # (ordinary GOP may still doubt spliced frames)
            self.assertNotEqual(t, "error", src)
            self.assertEqual(self._last(S.judge_ayah(wrong, w, continues=True)), ("error", ["wasl_vowel"]), src)  # wasl with a wrong harakah
            self.assertEqual(self._last(S.judge_ayah(right, w)), ("error", ["waqf_vowel"]), src)               # STOP with a harakah
        self.assertGreaterEqual(n, 4)

    def test_checkbox_off_still_judges_the_final_vowel(self):
        """The final vowel (at a stop, or when going on into the next ayah) is a HARAKAH: tashkeel, not a rule of tajweed. The "tajweed"
        checkbox off used to skip it; now it must give exactly the same verdict as with the checkbox on."""
        S = self.S
        for src, w, clean, right, wrong in self._clips():
            self.assertEqual(self._last(S.judge_ayah(right, w, tajweed=False)), self._last(S.judge_ayah(right, w)), src)
            self.assertEqual(self._last(S.judge_ayah(wrong, w, continues=True, tajweed=False)), self._last(S.judge_ayah(wrong, w, continues=True)), src)

    def test_live_prefix_never_gets_the_ayah_end_check(self):
        S = self.S
        for src, w, clean, right, wrong in self._clips():
            self.assertEqual(self._last(S.judge_ayah(right, w, ayah_end=False))[1], [], src)


if __name__ == "__main__":
    unittest.main()
