import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]


class AnalysisOptionsTests(unittest.TestCase):
    def test_stale_nested_project_copies_are_excluded_from_analysis(self):
        text = (ROOT / "analysis_options.yaml").read_text(encoding="utf-8")
        self.assertIn("exclude:", text)
        self.assertIn("rafiq_final_work/**", text)
        self.assertIn("rafiq_v*/**", text)


if __name__ == "__main__":
    unittest.main()
