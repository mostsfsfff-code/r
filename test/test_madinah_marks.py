"""The tanween marks are drawn as in the Madinah mushaf (Dart cannot run here: structure + a data mirror of the rule)."""
import json, pathlib, re, unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]


def read(p):
    return (ROOT / p).read_text(encoding="utf-8")


ARABIC = read("lib/core/tajweed/arabic_text.dart")
DB = read("lib/core/database/rafiq_database.dart")


class MadinahMarks(unittest.TestCase):
    def test_display_sites_use_the_madinah_words(self):
        for f in ("lib/features/memorize_engine/recitation_screen.dart", "lib/features/mushaf/surah_screen.dart", "lib/features/mushaf/page_prefetch.dart"):
            src = read(f)
            self.assertIn("splitAyahWordsForDisplay(a.text)", src, f)
            self.assertNotIn("splitAyahWords(a.text)", src, f)

    def test_open_tanween_rule(self):
        self.assertIn("0x08F0", ARABIC)
        self.assertIn("0x08F1", ARABIC)
        self.assertIn("0x08F2", ARABIC)
        self.assertIn("firstSoundLetter(words[w + 1])?.base == ArabicChars.baa", ARABIC)  # iqlab keeps the small meem

    def test_db_is_reseeded_and_analysis_keeps_the_original_text(self):
        self.assertIn("_dbVersion = 3", DB)
        self.assertIn("'text': shown[w]", DB)
        self.assertIn("parseArabicWord(words[w])", DB)  # tajweed analysis on the original text

    def test_data_mirror_every_assimilated_tanween_loses_its_meem_except_iqlab(self):
        q = json.loads(read("assets/quran_text.json"))["surahs"]
        kept = converted = 0
        for s in q:
            for t in s["ayahs"]:
                ws = [w for w in re.split(r"\s+", t) if w]
                for i, w in enumerate(ws):
                    for m in re.finditer("[\u064b\u064c\u064d][\u06e2\u06ed]", w):
                        nxt = next((c for c in (ws[i + 1] if i + 1 < len(ws) else "") if "\u0621" <= c <= "\u064a"), "")
                        if i + 1 < len(ws) and nxt == "\u0628":
                            kept += 1
                        else:
                            converted += 1
        self.assertEqual((kept, converted), (292, 6690))


if __name__ == "__main__":
    unittest.main()
