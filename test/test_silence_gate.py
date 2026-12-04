"""Regression from the second in-app objection (feedback S055A070W03, kind 'false'): 2.5 s of room noise (bursts up to rms 0.008) before the
reading. The chunk-commit worker decoded those chunks from windows holding only noise, each window normalised on its own loudest frame, so the
student wrote phantom sounds there («تَمَمَلَمَتَس»); the judge fitted the first words onto them and blamed the real speech.
Fix: a window whose loudest frame is below GATE_POWER is blank, and so is any row with a quiet 80 ms around it (whisper_stream.py, mirrored in
muaalem_engine.dart `_blankSilence`)."""
import gzip, json, os, sys, unittest, wave
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path[:0] = [os.path.join(ROOT, "tools/frontend_ref"), os.path.join(ROOT, "tools/scoring_ref")]
import scoring as S, whisper_stream as W

MODEL = os.path.join(ROOT, "models_src", "tajweed_v2_hafs_int8.onnx")
WAV = os.path.join(ROOT, "test", "fixtures", "feedback", "S055A070W03_false.wav")
V = S.VOCAB


def _src(path):
    with open(os.path.join(ROOT, path), encoding="utf-8") as f:
        return f.read()


def _decode(lp):
    out, prev = [], -1
    for c in lp.argmax(1):
        if c != prev and c != 0:
            out.append(V[c])
        prev = c
    return "".join(out)


class SilenceGate(unittest.TestCase):
    def test_dart_mirrors_the_constants_and_the_call(self):
        d = _src("lib/core/audio_engine/muaalem/muaalem_engine.dart")
        for needle in ("static const double _gatePower = 0.1;", "static const double _quietPower = 0.06;", "static const int _quietContext = 3;",
                       "_blankSilence(out50.logits, out50.frames, fromFrame, w.frames)", "final bool speechless = peak < _gatePower;"):
            self.assertIn(needle, d)
        self.assertEqual((W.GATE_POWER, W.QUIET_POWER, W.QUIET_CONTEXT), (0.1, 0.06, 3))

    def test_a_loud_window_is_never_gated(self):
        self.assertFalse(W.speechless(np.full((10, 80), 0.0)))      # ln 1 per bin = power 80: speech
        self.assertTrue(W.speechless(np.full((10, 80), -12.0)))     # ln 6e-6 per bin = power 5e-4: noise

    @unittest.skipUnless(os.path.exists(MODEL), "model not present")
    def test_noise_only_windows_decode_to_nothing_and_the_whole_clip_is_unchanged(self):
        import onnxruntime as ort
        filt = np.fromfile(os.path.join(ROOT, "assets/frontend/whisper_mel_filters_201x80.f32"), dtype=np.float32).reshape(201, 80)
        sess = ort.InferenceSession(MODEL, providers=["CPUExecutionProvider"])
        w = wave.open(WAV)
        x = np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).astype(np.float32) / 32768

        def run(sec, gate):
            xs = x[: int(sec * 16000)]
            raw = W.raw_frames(xs, 0, W.frame_count(len(xs)), filt)
            f = W.finish_window(raw)
            lp = sess.run(None, {"mel": f[None]})[0][0].astype(np.float64)
            if gate:
                lp = W.blank_rows(lp) if W.speechless(raw) else W.quiet_rows(lp, raw[:f.shape[1]])
            return lp[W.LEAD_FRAMES // 2:]

        for sec in (1.0, 2.0, 2.4):                       # the reader has not started yet
            self.assertNotEqual(_decode(run(sec, False)), "", sec)   # the phantom exists without the gate ...
            self.assertEqual(_decode(run(sec, True)), "", sec)       # ... and is gone with it
        a, b = run(8.32, False), run(8.32, True)
        self.assertEqual(_decode(a), _decode(b))          # speech is untouched
        words = next(a_ for a_ in json.load(gzip.open(os.path.join(ROOT, "assets/qps_reference.bin"), "rt"))["ayat"] if (a_["s"], a_["a"]) == (55, 70))["words"]
        ra = S.judge_ayah(W.to_25fps(a), words, S.Cfg(), lp50=a, ayah_end=True)
        rb = S.judge_ayah(W.to_25fps(b), words, S.Cfg(), lp50=b, ayah_end=True)
        self.assertEqual([x_["tier"] for x_ in ra["words"]], [x_["tier"] for x_ in rb["words"]])
        self.assertNotEqual(rb["words"][2]["tier"], "error")   # «حِسَانٌ» was the objected word


if __name__ == "__main__":
    unittest.main()
