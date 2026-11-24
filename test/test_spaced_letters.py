"""Ayat that spell the letter names (2:1 'الم', 19:1, 20:1, 36:1, 40:1 ...) contain a space inside the word's wasl form.
The judge used to raise on them (Dart: StateError U+20); the space must be skipped and madd-interval positions shifted."""
import os, sys, unittest
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path[:0] = [os.path.join(ROOT, "tools/gold"), os.path.join(ROOT, "tools/scoring_ref")]
import scoring as S
from gold import ayah, Q


class SpacedLetters(unittest.TestCase):
    def test_build_expected_accepts_every_ayah(self):
        for a in Q:
            ids, wmap, iv = S.build_expected(a["words"])
            self.assertEqual(len(ids), len(wmap))
            self.assertEqual(len(ids), sum(len(w["wasl"].replace(" ", "")) for w in a["words"]))

    def test_interval_positions_follow_the_removed_spaces(self):
        for s_, a_ in ((2, 1), (20, 1), (19, 1)):
            w = ayah(s_, a_)["words"][0]
            ids, wmap, iv = S.build_expected([w])
            for pos, lo, hi in (w.get("intervals") or []):
                token = pos - w["wasl"][:pos].count(" ")
                self.assertIn(token, iv)
                self.assertEqual(S.VOCAB[ids[token]], w["wasl"][pos])

    def test_dart_skips_the_space(self):
        d = open(os.path.join(ROOT, "lib/core/audio_engine/scoring/scoring_engine.dart"), encoding="utf-8").read()
        self.assertIn("if (cp == 0x20) {", d)
        self.assertIn("ivs[base + posMap[iv[0]]]", d)


if __name__ == "__main__":
    unittest.main()
