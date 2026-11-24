"""Guards the on-device speed tuning (0.8.0): static checks on the Dart source (no phone/Flutter available in CI)."""
import os, re, unittest
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
rd = lambda p: open(os.path.join(ROOT, p), encoding="utf-8").read()


class AutoTune(unittest.TestCase):
    def test_tuner_is_safe(self):
        m = rd("lib/core/audio_engine/muaalem/muaalem_model.dart")
        self.assertIn("appendXnnpackProvider", m)
        self.assertRegex(m, r"diff < 0\.05")          # XNNPACK only if numerically identical
        self.assertRegex(m, r"xms < bestMs \* 0\.93")   # ... and >= 7% faster
        self.assertIn("return open(modelPath)", m)      # any tuning failure falls back to the heuristic

    def test_window_rule(self):
        e = rd("lib/core/audio_engine/muaalem/muaalem_engine.dart")
        self.assertRegex(e, r"const int _winFbank = 400;")
        self.assertRegex(e, r"const int _winFbankSlow = 300;")
        self.assertRegex(e, r"!fullContextRole && rho > _slowRho")  # the verify worker / final pass keep full context
        self.assertNotRegex(re.sub(r"//.*", "", e).replace("_winFbankSlow", "").replace("_winFbank;", ""), r"- _winFbank\)")


if __name__ == "__main__":
    unittest.main()
