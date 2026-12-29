"""0.9.16 - the thickening head: trained on the owner's paired recordings + objection records; fifth column of the tafkheem output."""
import copy, json, os, sys, unittest
import numpy as np
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path[:0] = [os.path.join(ROOT, "scripts"), os.path.join(ROOT, "tools/frontend_ref"), os.path.join(ROOT, "tools/scoring_ref")]
import scoring as S


def read(p):
    with open(os.path.join(ROOT, p), encoding="utf-8") as f:
        return f.read()


class Head(unittest.TestCase):
    def test_constants_match_the_trained_head_in_python_and_dart(self):
        c = json.loads(read("models_src/sifat/emph_head.json"))
        self.assertEqual((S.EMPH_LETTERS, S.EMPH_ERROR, S.EMPH_DOUBT, S.EMPH_MEDIAN), (c["letters"], c["threshold_error"], c["threshold_doubt"], c["global_median"]))
        d = read("lib/core/audio_engine/scoring/scoring_engine.dart")
        for needle in (f"const double _emphError = {c['threshold_error']};", f"const double _emphDoubt = {c['threshold_doubt']};", "const int kTafkheemClasses = 5;",
                       "_emphNotes(exp, spans, wmap, words, tk50, tkFrames, toks);"):
            self.assertIn(needle, d)

    def test_the_score_is_relative_to_the_readers_own_letters(self):
        r = S.emph_relative([1.0, 1.0, 9.0], ["م", "م", "م"], {"م": 0.0})
        self.assertEqual(r, [-4.0, -4.0, 8.0])
        self.assertEqual(S.emph_relative([2.0], ["ل"], {"ل": -5.0}), [7.0])

    def test_a_high_score_is_an_error_and_no_score_is_silence(self):
        for value, want in ((S.EMPH_MEDIAN["م"] + S.EMPH_ERROR + 1, "error"), (S.EMPH_MEDIAN["م"], "ok"), (-1000.0, "ok")):
            toks = [{"tier": "ok"}, {"tier": "ok"}]
            S._emph_notes(toks, [S.CID["م"], S.CID["َ"]], [[20, 21], [21, 23]], [0, 0], [{"uthmani": "مَ"}], np.full(100, value))
            self.assertEqual(toks[0]["tier"], want, value)


if __name__ == "__main__":
    unittest.main()
