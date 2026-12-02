"""First opening of a surah must not freeze the UI: its words are analysed in a background isolate (Dart cannot run here)."""
import pathlib, unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
DB = (ROOT / "lib/core/database/rafiq_database.dart").read_text(encoding="utf-8")
PROV = (ROOT / "lib/core/database/database_providers.dart").read_text(encoding="utf-8")


class WordsInBackground(unittest.TestCase):
    def test_analysis_runs_in_an_isolate(self):
        self.assertIn("import 'dart:isolate';", DB)
        self.assertIn("List<Map<String, Object?>> buildWordRows(List<List<Object?>> ayahs)", DB)
        self.assertIn("await Isolate.run(() => buildWordRows(input))", DB)
        build = DB[DB.index("Future<void> _buildWords("):]
        build = build[:build.index("/// The ayat of one mushaf page")]
        self.assertNotIn("analyzeTajweedRules(", build)        # no analysis left on the UI thread
        self.assertNotIn("buildPhoneticScript(", build)

    def test_one_build_per_surah_and_a_background_warm_up(self):
        self.assertIn("_building[surahId] ??=", DB)
        self.assertIn("Future<void> warmAllWords()", DB)
        self.assertIn("_closing = true;", DB)
        # 0.7.2: opening a session no longer depends on a database write or a background warm-up
        self.assertNotIn("db.warmAllWords", PROV)
        self.assertIn("_persistWords", DB)

    def test_the_isolate_function_uses_only_pure_dart(self):
        for f in ("arabic_text.dart", "tajweed_analyzer.dart", "phonetic_script_builder.dart", "tajweed_rule.dart"):
            src = (ROOT / "lib/core/tajweed" / f).read_text(encoding="utf-8")
            self.assertNotIn("package:flutter", src, f)
            self.assertNotIn("dart:ui", src, f)


if __name__ == "__main__":
    unittest.main()
