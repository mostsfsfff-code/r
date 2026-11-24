import pathlib
import sys
import unittest

import numpy as np

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / "tools/scoring_ref"))
import stitch as S  # noqa: E402


def fake_model(feats: np.ndarray) -> np.ndarray:
    """Shift-invariant stand-in with the real model's framing: 2 fbank rows stacked, then 2 stacked rows -> 1 frame."""
    n = len(feats)
    out = []
    for j in range((n + 3) // 4):
        out.append(feats[4 * j:4 * j + 4].sum(0)[:3])
    return np.array(out)


class StitchTest(unittest.TestCase):
    def test_growing_audio_equals_one_pass_for_a_shift_invariant_model(self):
        rng = np.random.default_rng(0)
        feats = rng.standard_normal((2003, 5))
        cache = np.zeros((0, 3))
        total = 40
        while total < len(feats):
            fs = S.window_start(total)
            cache = S.stitch(cache, fake_model(feats[fs:total]), fs)
            total += int(rng.integers(15, 90))
        fs = S.window_start(len(feats))
        cache = S.stitch(cache, fake_model(feats[fs:]), fs)
        np.testing.assert_allclose(cache, fake_model(feats))

    def test_window_is_constant_size_and_aligned(self):
        for total in (100, 399, 400, 401, 1234, 3000):
            fs = S.window_start(total)
            self.assertEqual(fs % S.GROUP, 0)
            self.assertLessEqual(total - fs, S.WIN_FBANK + S.GROUP - 1)

    def test_gap_is_reported(self):
        with self.assertRaises(ValueError):
            S.stitch(np.zeros((10, 3)), np.zeros((50, 3)), 4 * 40)


if __name__ == "__main__":
    unittest.main()
