"""Evidence for the tafkheem/tarqeeq head (0.7.4), from the owner's four deliberate-error recordings (feedback kind 'missed', category tafkhim, 2026-12-05).
What was done on purpose is read from the head's own output, so this is a record of what the head DOES on those clips, not a claim about the intention:
  * «فِرْعَوْنَ»  the ra is light by rule (sakin after a kasra) -> the head calls it HEAVY with p ~ 1.0  (a heavy ra where a light one is required)
  * «ٱلصِّرَٰطَ»  the first spike of the sad is LIGHT, p ~ 0.99, and so is the alif after the ra (light where heavy is required)
  * «ٱللَّهُ»     no lam spike at all; the alif after it is LIGHT, p ~ 0.9
  * «خَـٰلِدِينَ» the kha is 'low heavy' (class 3), p ~ 0.9, and a ya is glided in
Class ids: 1 heavy, 2 light, 3 low heavy.  The weights are the ones the CI probe fetched (revision b3b0503d, cosine 0.99996 with our ONNX)."""
import json, os, sys, unittest, wave
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path[:0] = [os.path.join(ROOT, "scripts"), os.path.join(ROOT, "tools/frontend_ref"), os.path.join(ROOT, "tools/scoring_ref")]
import tafkheem_head as T, tafkheem_probe as P, whisper_stream as W, scoring as S

MODEL = os.path.join(ROOT, "models_src", "tajweed_v2_hafs_int8.onnx")
HEAD = os.path.join(ROOT, "models_src", "sifat", "tafkheem_head.npz")
FX = os.path.join(ROOT, "test", "fixtures", "feedback")


@unittest.skipUnless(os.path.exists(MODEL) and os.path.exists(HEAD), "model or head weights missing")
class HeadOnDeliberateErrors(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        import onnxruntime as ort
        z = np.load(HEAD)
        cls.sess = ort.InferenceSession(T.add_head(open(MODEL, "rb").read(), z["weight"], z["bias"]), providers=["CPUExecutionProvider"])
        cls.filt = np.fromfile(os.path.join(ROOT, "assets/frontend/whisper_mel_filters_201x80.f32"), dtype=np.float32).reshape(201, 80)

    def spikes_in_word(self, key):
        wav = os.path.join(FX, f"{key}_missed.wav")
        j = json.load(open(os.path.join(FX, f"{key}_missed.json"), encoding="utf-8"))
        a, b = j["audio"]["word_start_s"], j["audio"]["word_end_s"]
        _, lp, tf = P.clip_outputs(self.sess, wav, W, self.filt)
        ph = [(t, S.VOCAB[c]) for t, c in P.spikes(lp) if S.VOCAB[c] not in "َُِ"]
        out = []
        for t, cl in P.spikes(tf):
            if a - 0.1 <= t * 0.02 <= b + 0.1 and ph:
                out.append((min(ph, key=lambda p: abs(p[0] - t))[1], cl, float(np.exp(tf[t][cl]))))
        return out

    def test_a_heavy_ra_where_a_light_one_is_required(self):
        sp = self.spikes_in_word("S002A049W05")                                      # فِرْعَوْنَ
        self.assertTrue(any(l == "ر" and c == 1 and p >= 0.9 for l, c, p in sp), sp)

    def test_a_light_sad_and_a_light_alif_where_heavy_is_required(self):
        sp = self.spikes_in_word("S001A006W02")                                      # ٱلصِّرَٰطَ
        self.assertTrue(any(l == "ص" and c == 2 and p >= 0.9 for l, c, p in sp), sp)
        self.assertTrue(any(l == "ا" and c == 2 and p >= 0.9 for l, c, p in sp), sp)

    def test_a_light_alif_after_the_lam_of_allah(self):
        sp = self.spikes_in_word("S112A001W03")                                      # ٱللَّهُ
        self.assertTrue(any(l == "ا" and c == 2 and p >= 0.85 for l, c, p in sp), sp)

    def test_a_low_heavy_kha(self):
        sp = self.spikes_in_word("S004A057W11")                                      # خَـٰلِدِينَ
        self.assertTrue(any(l == "خ" and c == 3 and p >= 0.85 for l, c, p in sp), sp)


if __name__ == "__main__":
    unittest.main()
