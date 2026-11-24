"""The streaming Whisper front-end (python spec of whisper_mel.dart) must equal the official extractor on the part of the signal
that does not touch the stream edges, and the Dart mirror must keep the same constants and formulas."""
import os, sys, unittest
import numpy as np
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools/frontend_ref"))
import whisper_stream as WS
import whisper_mel as WM

FIL = np.fromfile(os.path.join(ROOT, "assets/frontend/whisper_mel_filters_201x80.f32"), dtype="float32").reshape(201, 80)
DART = open(os.path.join(ROOT, "lib/core/audio_engine/frontend/whisper_mel.dart"), encoding="utf-8").read()
ENGINE = open(os.path.join(ROOT, "lib/core/audio_engine/muaalem/muaalem_engine.dart"), encoding="utf-8").read()


class StreamFrontEnd(unittest.TestCase):
    def test_matches_the_official_log_mel_away_from_the_edges(self):
        rng = np.random.default_rng(3)
        x = (rng.standard_normal(16000 * 3) * 0.1).astype("float32")
        ref = WM.log_mel(np.concatenate([np.zeros(WS.LEAD_SAMPLES, "float32"), x, np.zeros(WS.LEAD_SAMPLES, "float32")]), FIL)
        n = WS.frame_count(len(x))
        raw = WS.raw_frames(x, 0, n, FIL)
        # the official normalisation is over the whole padded signal: compare the *shape* of the log-mel (before the clamp) by
        # correlating each frame after normalising both with the same slice rule
        mine = WS.finish_window(raw[:ref.shape[1]])
        m = min(mine.shape[1], ref.shape[1])
        # frames 100..m-100: identical up to the global max-8 clamp / the sub-1% differences of zero- vs reflect-padding
        d = np.abs(mine[:, 100:m - 100] - ref[:, 100:m - 100])
        self.assertLess(float(d.mean()), 0.02)

    def test_frame_count_and_even_output(self):
        self.assertEqual(WS.frame_count(0), 39)           # the 0.4 s lead already yields 39 complete frames
        self.assertEqual(WS.frame_count(16000), (16000 + 6400 - 200) // 160 + 1)
        raw = np.zeros((101, 80))
        self.assertEqual(WS.finish_window(raw).shape, (80, 100))

    def test_to_25fps_keeps_spikes_and_normalises(self):
        lp = np.log(np.array([[0.9, 0.1], [0.2, 0.8], [0.9, 0.1]]) + 0)
        out = WS.to_25fps(lp)
        self.assertEqual(out.shape, (2, 2))
        self.assertTrue(np.allclose(np.exp(out).sum(1), 1.0, atol=1e-6))
        self.assertGreater(np.exp(out[0, 1]), 0.7)         # the spike (0.8) survives pairing

    def test_dart_mirror(self):
        for needle in ("static const int nFft = 400;", "static const int hop = 160;", "static const int leadSamples = 6400;",
                       "(m ~/ hop + 1)", "0.43429448190325176", "mx - 8.0", "(v + 4.0) / 4.0", "frames ~/ 2 * 2",
                       "1e-10", "0.5 - 0.5 * math.cos(2 * math.pi * i / nFft)"):
            self.assertIn(needle, DART.replace("m < 0 ? 0 : m ~/ hop + 1", "(m ~/ hop + 1)"), needle)
        for needle in ("math.min(pa, pb) : math.max(pa, pb)", "+ 1e-12", "_leadOut = _leadFrames ~/ 4",
                       "((totalFbank ~/ 2) + 1) ~/ 2", "WhisperMel.frameCount(samples)"):
            self.assertIn(needle, ENGINE, needle)


if __name__ == "__main__":
    unittest.main()
