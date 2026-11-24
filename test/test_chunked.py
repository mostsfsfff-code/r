import pathlib
import re
import sys
import unittest

import numpy as np

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools/scoring_ref"))
import chunked as K  # noqa: E402


def fake_model(feats: np.ndarray) -> np.ndarray:
    """Shift-invariant stand-in for the student: odd last frame dropped, 4 mel frames -> 1 frame at 25 fps."""
    m = len(feats) // 2 * 2
    return np.array([feats[4 * j:min(4 * j + 4, m)].sum(0)[:3] for j in range(K.out_frames(len(feats)))])


def run(feats, level, arrivals, final=True):
    cache = np.zeros((0, 3)); committed = 0; cost = 0; passes = 0
    total = 0
    for step in arrivals:
        total = min(len(feats), total + step)
        while True:
            p = K.plan(total, committed, level, False)
            if p is None: break
            fs, fe, to = p
            cache = K.commit(cache, fake_model(feats[fs:fe]), fs, committed, to); committed = to
            cost += fe - fs; passes += 1
    total = len(feats)
    while final:
        p = K.plan(total, committed, level, True)
        if p is None: break
        fs, fe, to = p
        cache = K.commit(cache, fake_model(feats[fs:fe]), fs, committed, to); committed = to
        cost += fe - fs
    return cache, cost, passes


class ChunkedTest(unittest.TestCase):
    def test_every_level_reproduces_one_pass_for_a_shift_invariant_model(self):
        rng = np.random.default_rng(1)
        for n in (61, 300, 301, 999, 2003, 6001):
            feats = rng.standard_normal((n, 5))
            for level in range(len(K.LEVELS)):
                arrivals = [int(x) for x in rng.integers(5, 400, 400)]
                cache, _, _ = run(feats, level, arrivals)
                np.testing.assert_allclose(cache, fake_model(feats), err_msg=f"n={n} level={level}")

    def test_cost_is_linear_in_audio_not_quadratic(self):
        rng = np.random.default_rng(2)
        feats = rng.standard_normal((12000, 5))                # 120 s
        _, cost, _ = run(feats, 0, [30] * 400)
        L, C, R = K.LEVELS[0]
        self.assertLessEqual(cost / len(feats), (L + C + R) / C * 1.15)

    def test_windows_start_aligned_and_are_bounded(self):
        for total in (300, 777, 5000):
            for committed in (0, 25, 50, 333):
                for level in range(len(K.LEVELS)):
                    p = K.plan(total, committed, level, False)
                    if p is None: continue
                    fs, fe, to = p
                    L, C, R = K.LEVELS[level]
                    self.assertEqual(fs % K.GROUP, 0)
                    self.assertLessEqual(fe - fs, (L + K.MAX_COMMIT_S + R) * 100 + 8)
                    self.assertLessEqual(fs // K.GROUP, committed)

    def test_nothing_to_do_until_a_chunk_plus_right_context_exists(self):
        L, C, R = K.LEVELS[0]
        need = (round(C * 25) + round(R * 25)) * 4
        self.assertIsNone(K.plan(need - 8, 0, 0, False))
        self.assertIsNotNone(K.plan(need, 0, 0, False))

    def test_final_completes_a_short_clip(self):
        self.assertIsNone(K.plan(150, 0, 0, False))
        self.assertEqual(K.plan(150, 0, 0, True)[2], K.out_frames(150))

    def test_slow_device_gets_a_cheaper_level_and_fast_one_the_best(self):
        self.assertEqual(K.choose_level(0.05), 0)
        self.assertGreater(K.choose_level(0.3), 1)
        self.assertEqual(K.choose_level(5.0), len(K.LEVELS) - 1)

    def test_controller_degrades_then_recovers(self):
        lv, st = 0, 0
        lv, st = K.next_level(lv, 5.0, st); self.assertEqual(lv, 1)
        for _ in range(K.AHEAD_COOLDOWN + K.AHEAD_STREAK - 1): lv, st = K.next_level(lv, 0.1, st)
        self.assertEqual(lv, 1)                      # cooldown: no flapping right after degrading
        lv, st = K.next_level(lv, 0.1, st); self.assertEqual(lv, 0)
        lv, st = 4, 0
        lv, st = K.next_level(lv, 9.0, st); self.assertEqual(lv, 4)   # already the cheapest

    def test_dart_mirror_has_the_same_constants(self):
        d = (ROOT / "lib/core/audio_engine/muaalem/muaalem_engine.dart").read_text(encoding="utf-8")
        for needle in ("_chunkLevels", "inferChunked", "_chunkPlan", "_chooseLevel", "_nextLevel",
                       "(4.0, 1.0, 0.8)", "(3.0, 2.0, 0.8)", "(2.0, 2.0, 0.6)", "(1.0, 3.0, 0.6)", "(1.0, 4.0, 0.6)",
                       "_maxCommitSeconds = 6.0", "_targetLoad = 0.75", "_behindDownSeconds = 2.0", "_aheadUpSeconds = 0.7", "_aheadStreak = 4", "_aheadCooldown = 16"):
            self.assertIn(needle, d, needle)


if __name__ == "__main__":
    unittest.main()
