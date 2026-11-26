"""Locks the 'Manuscript' contract (parchment, ink-green, antique gold) (hex tokens, no stray colours, clean Arabic UI)."""
import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]


def read(p):
    return (ROOT / p).read_text(encoding="utf-8")


class DesignTokens(unittest.TestCase):
    def test_locked_hex_tokens(self):
        colors = read("lib/core/theme/rafiq_colors.dart").upper()
        for hx in ("F4E7BF", "0C3B2D", "FBF1D3", "FFF8E2", "C9B173", "A97B1A", "E3B64D", "80580F", "1F1707",
                   "20190D", "4C4531", "7B7059", "0A8043", "B35F00", "C21F1F", "EDC56E", "D1A245", "FAEFC9", "EBD79A",
                   "14543F", "F3DC9A", "8C2B1F"):
            self.assertIn("FF" + hx, colors, hx)

    def test_no_hardcoded_colours_outside_the_theme(self):
        for p in (ROOT / "lib").rglob("*.dart"):
            if "lib/core/theme" in str(p).replace("\\", "/"):
                continue
            text = p.read_text(encoding="utf-8")
            self.assertNotRegex(text, r"Colors\.(green|red|blue|purple|grey|orange|amber)", p)
            self.assertNotIn("Color(0x", text, p)

    def test_design_system_modules_exist(self):
        for f in ("rafiq_colors", "rafiq_typography", "rafiq_background", "gold_divider", "rafiq_primary_button",
                  "rafiq_logo_card", "technical_details"):
            self.assertTrue((ROOT / f"lib/core/theme/{f}.dart").exists(), f)

    def test_primary_button_is_single_line_56dp(self):
        b = read("lib/core/theme/rafiq_primary_button.dart")
        self.assertIn("compact ? 44 : 56", b)
        self.assertIn("maxLines: 1", b)
        self.assertIn("softWrap: false", b)

    def test_no_raw_exceptions_inside_arabic_strings(self):
        for p in (ROOT / "lib").rglob("*.dart"):
            text = p.read_text(encoding="utf-8")
            for m in re.finditer(r"'[^'\n]*[؀-ۿ][^'\n]*\$(e|error)\b[^'\n]*'", text):
                # the engine's 'fatal' text is routed to the technical box by engine_providers (Latin => technical)
                if "fatal" in text[max(0, m.start() - 30):m.start()]:
                    continue
                self.fail(f"raw exception in Arabic text: {p}: {m.group(0)}")

    def test_welcome_splash_contract(self):
        w = read("lib/features/welcome/welcome_screen.dart")
        self.assertIn("كتاب\\u00A0الله", w)
        self.assertIn("maxWidth: 280", w)
        self.assertIn("TechnicalDetails", w)
        self.assertIn("إعادة الفحص", w)

    def test_light_theme_toggle_is_gone(self):
        self.assertFalse((ROOT / "lib/core/theme/theme_mode_provider.dart").exists())


if __name__ == "__main__":
    unittest.main()
