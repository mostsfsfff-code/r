"""Regression from the first in-app objection (feedback S008A003W01, kind 'false'): the recording starts mid-sound (the first samples are already
loud) and the lam of «ٱلَّذِينَ» is not heard, so the forced alignment slips and the vowel windows land on the NEXT letter's vowel.
The word was judged 'error' (ذِ «heard fatha») although the greedy decode read the kasra. A dominating competitor is an error only when the
decode itself read another vowel (status 'sub')."""
import gzip, json, os, sys, unittest, wave
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path[:0] = [os.path.join(ROOT, "tools/frontend_ref"), os.path.join(ROOT, "tools/scoring_ref")]
import scoring as S, whisper_stream as W

MODEL = os.path.join(ROOT, "models_src", "tajweed_v2_hafs_int8.onnx")
WAV = os.path.join(ROOT, "test", "fixtures", "feedback", "S008A003W01_false.wav")


def _src(path):
    with open(os.path.join(ROOT, path), encoding="utf-8") as f:
        return f.read()


class FeedbackS008A003(unittest.TestCase):
    def test_dart_mirrors_the_guard(self):
        self.assertIn("tier = status == 'sub' ? Tier.error : Tier.doubt;", _src("lib/core/audio_engine/scoring/scoring_engine.dart"))
        self.assertIn('("error" if status == "sub" else "doubt"), comp', _src("tools/scoring_ref/scoring.py"))

    @unittest.skipUnless(os.path.exists(MODEL), "model not present")
    def test_the_objected_word_is_no_longer_an_error(self):
        import onnxruntime as ort
        filt = np.fromfile(os.path.join(ROOT, "assets/frontend/whisper_mel_filters_201x80.f32"), dtype=np.float32).reshape(201, 80)
        words = next(a for a in json.load(gzip.open(os.path.join(ROOT, "assets/qps_reference.bin"), "rt"))["ayat"] if (a["s"], a["a"]) == (8, 3))["words"]
        w = wave.open(WAV)
        x = np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).astype(np.float32) / 32768
        self.assertGreater(float(np.sqrt((x[:320] ** 2).mean())), 0.05)   # the recording begins mid-sound (no lead-in)
        f = W.finish_window(W.raw_frames(x, 0, W.frame_count(len(x)), filt))
        sess = ort.InferenceSession(MODEL, providers=["CPUExecutionProvider"])
        lp50 = sess.run(None, {"mel": f[None]})[0][0].astype(np.float64)[W.LEAD_FRAMES // 2:]
        r = S.judge_ayah(W.to_25fps(lp50), words, S.Cfg(), lp50=lp50, ayah_end=True)
        self.assertNotEqual(r["words"][0]["tier"], "error")
        d = S.judge_ayah(W.to_25fps(lp50), words, S.Cfg(), lp50=lp50, ayah_end=True, decisive=True)
        self.assertEqual(d["words"][0]["tier"], "ok")


if __name__ == "__main__":
    unittest.main()
