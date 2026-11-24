import os, sys, unittest
import numpy as np
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools/frontend_ref"))
import whisper_mel as W


class WhisperMel(unittest.TestCase):
    def test_shape_even_and_range(self):
        f = np.fromfile(os.path.join(ROOT, "assets/frontend/whisper_mel_filters_201x80.f32"), dtype="float32").reshape(201, 80)
        x = (np.random.default_rng(0).standard_normal(16000 * 3) * 0.1).astype("float32")
        m = W.log_mel(x, f)
        self.assertEqual(m.shape[0], 80)
        self.assertEqual(m.shape[1] % 2, 0)
        self.assertAlmostEqual(m.shape[1], 300, delta=2)                 # 100 frames per second
        self.assertLessEqual(float(m.max() - m.min()), 2.0 + 1e-5)       # clamp to max-8 in log10, scaled by 1/4


if __name__ == "__main__":
    unittest.main()
