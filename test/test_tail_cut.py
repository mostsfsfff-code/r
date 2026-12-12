"""0.9.8 — the audio of the final pass often runs ON into the next ayah; the cost of the expected sequence over the first t frames finds where the ayah ends.
Records: 1:3 «الرحيم» read on into «مالك» (r1211_S001A003W02_false: the reader objected, kasra read, fatha judged) and the gold «word repeated» item (the repeat IS the tail)."""
import copy, gzip, json, os, re, sys, unittest, wave
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path[:0] = [os.path.join(ROOT, "scripts"), os.path.join(ROOT, "tools/frontend_ref"), os.path.join(ROOT, "tools/scoring_ref")]
import scoring as S, whisper_stream as W, tafkheem_head as T

MODEL = os.path.join(ROOT, "models_src", "tajweed_v2_hafs_int8.onnx")
HEAD = os.path.join(ROOT, "models_src", "sifat", "tafkheem_head.npz")
FX = os.path.join(ROOT, "test", "fixtures", "feedback")
DART = open(os.path.join(ROOT, "lib/core/audio_engine/scoring/scoring_engine.dart"), encoding="utf-8").read()
CTC = open(os.path.join(ROOT, "lib/core/audio_engine/scoring/ctc_math.dart"), encoding="utf-8").read()


class PrefixNll(unittest.TestCase):
    def test_every_prefix_equals_ctc_nll_of_that_prefix(self):
        rng = np.random.default_rng(3)
        lp = np.log(rng.dirichlet(np.ones(S.NV if hasattr(S, "NV") else 43) * 0.3, size=30))
        seq = [5, 9, 9, 12]
        got = S.ctc_prefix_nlls(lp, seq)
        for t in (8, 15, 22, 30):
            self.assertAlmostEqual(float(got[t - 1]), S.ctc_nll(lp[:t], seq), places=6)

    def test_the_cut_is_where_the_ayah_ends_and_keeps_the_silence_and_the_last_vowel(self):
        V = 43
        lp = np.full((40, V), -12.0); lp[:, 0] = -0.01
        seq = [S.CID["م"], S.CID["َ"], S.CID["د"]]
        for t, c in ((3, seq[0]), (5, seq[1]), (8, seq[2])):
            lp[t, :] = -12.0; lp[t, c] = -0.01
        lp[30, :] = -12.0; lp[30, S.CID["ل"]] = -0.01                  # a foreign sound far after the end
        cut = S.ayah_tail_cut(lp, seq)
        self.assertGreater(cut, 9)                                      # the silence after the last letter stays
        self.assertLessEqual(cut, 30)                                   # the foreign sound goes
        lp2 = lp.copy(); lp2[10, :] = -12.0; lp2[10, S.CID["ِ"]] = -0.01   # a vowel right after the last letter belongs to the ayah (the stop / wasl vowel)
        self.assertGreaterEqual(S.ayah_tail_cut(lp2, seq), 11)

    def test_dart_mirrors_the_cut(self):
        import re
        for dart, py in (("_tailTol", S.TAIL_TOL), ("_tailDrop", S.TAIL_DROP), ("_tailVowelGain", S.TAIL_VOWEL_GAIN)):
            m = re.search(r"const double %s = ([0-9.]+);" % dart, DART)
            self.assertIsNotNone(m, dart)
            self.assertEqual(float(m.group(1)), py, dart)
        for dart, py in (("_tailVowelSpan", S.TAIL_VOWEL_SPAN), ("_tailMinTrim", S.TAIL_MIN_TRIM)):
            m = re.search(r"const int %s = ([0-9]+);" % dart, DART)
            self.assertIsNotNone(m, dart)
            self.assertEqual(int(m.group(1)), py, dart)
        for needle in ("final int cut = _ayahTailCut(lpC, frames, exp);", "frames50 = math.min(frames50, 2 * cut);", "tkFrames = math.min(tkFrames, 2 * cut);",
                       "if (nl0[t] <= nl0[t - 1] - _tailDrop) {", "if (dec.spans[j][0] >= t0 + 3 && dec.tokens[j] != exp.last && _tokenClass(dec.tokens[j]) == 'consonant') {",
                       "while (t + 1 < frames && nl0[t + 1] <= nl0[t0] + _tailTol) {", "if (nl[u] <= nl0[t0] + _tailTol && nl0[u] - nl[u] >= _tailVowelGain) {",
                       "return frames - (end + 1) >= _tailMinTrim ? end + 1 : frames;",
                       "_repeatedWords(exp, wmap, framesFull == frames ? dec.tokens : greedyDecode(lpC, v, framesFull).tokens, toks);",
                       "if (!kHarakatIds.contains(exp.last)) {"):
            self.assertIn(needle, DART)
        self.assertIn("Float64List ctcPrefixNlls(Float64List lp, int v, int frames, List<int> seq) {", CTC)
        self.assertIn("out[t] = -_lae(a[sCount - 1], a[sCount - 2]);", CTC)
        py = open(os.path.join(ROOT, "tools/scoring_ref/scoring.py"), encoding="utf-8").read()
        for needle in ("drops = np.nonzero(nl0[1:] <= nl0[:-1] - TAIL_DROP)[0]", "if sp[0] >= t0 + 3 and tk_ != exp[-1] and token_class(VOCAB[tk_]) == \"consonant\":",
                       "while t + 1 < T and nl0[t + 1] <= nl0[t0] + TAIL_TOL:", "if nl[u] <= nl0[t0] + TAIL_TOL and nl0[u] - nl[u] >= TAIL_VOWEL_GAIN:",
                       "return end + 1 if T - (end + 1) >= TAIL_MIN_TRIM else T"):
            self.assertIn(needle, py)


@unittest.skipUnless(os.path.exists(MODEL) and os.path.exists(HEAD), "model or head weights missing")
class Rahim(unittest.TestCase):
    def test_the_alif_meem_that_runs_on_into_the_next_ayah_is_not_judged_with_it(self):
        import onnxruntime as ort
        z = np.load(HEAD)
        with open(MODEL, "rb") as f:
            sess = ort.InferenceSession(T.add_head(f.read(), z["weight"], z["bias"]), providers=["CPUExecutionProvider"])
        filt = np.fromfile(os.path.join(ROOT, "assets/frontend/whisper_mel_filters_201x80.f32"), dtype=np.float32).reshape(201, 80)
        with gzip.open(os.path.join(ROOT, "assets/qps_reference.bin"), "rt", encoding="utf-8") as f:
            ay = {(a["s"], a["a"]): a for a in json.load(f)["ayat"]}
        w = wave.open(os.path.join(FX, "r1211_S001A003W02_false.wav"))
        x = np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).astype(np.float32) / 32768
        f = W.finish_window(W.raw_frames(x, 0, W.frame_count(len(x)), filt))
        lp, tf = sess.run(None, {"mel": f[None]})
        lp50 = lp[0][W.LEAD_FRAMES // 2:].astype(np.float64)
        words = copy.deepcopy(ay[(1, 3)]["words"])
        r = S.judge_ayah(W.to_25fps(lp50), words, S.Cfg(), lp50=lp50, ayah_end=True, continues=True, decisive=True)
        self.assertEqual(r["words"][1]["tier"], "ok")                    # before: wasl_vowel error (fatha of the next ayah's meem)
        lp_c = S.log_softmax(W.to_25fps(lp50), S.Cfg().cal["temperature"]["consonant"])
        exp = S.build_expected(S.continue_form(copy.deepcopy(ay[(1, 3)]["words"])))[0]
        self.assertLess(S.ayah_tail_cut(lp_c, exp), len(lp_c) - 20)       # ~1.5 s of «مالك ...» are cut


if __name__ == "__main__":
    unittest.main()
