"""Guards the automatic-install wiring (no import step may come back)."""
import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]


def read(p):
    return (ROOT / p).read_text(encoding="utf-8")


class InstallWiringTests(unittest.TestCase):
    def test_no_manual_import_flow_remains(self):
        self.assertNotIn("file_picker", read("pubspec.yaml"))
        for p in (ROOT / "lib").rglob("*.dart"):
            text = p.read_text(encoding="utf-8")
            self.assertNotIn("FilePicker", text, p)
            self.assertNotIn("installModelFiles", text, p)

    def test_workflow_bundles_the_model_in_chunks(self):
        wf = read(".github/workflows/main.yml")
        self.assertIn("scripts/split_model.py", wf)
        # GITHUB_WORKFLOW_COPY is only a convenience copy for uploads that hide dot-folders; it may lag behind.
        self.assertIn("gh release create", wf)
        self.assertIn("    - assets/models/", read("pubspec.yaml"))

    def test_light_and_full_builds_share_one_signing_key(self):
        wf = read(".github/workflows/main.yml")
        self.assertIn("scripts/dev_signing/rafiq-dev.keystore", wf)
        self.assertTrue((ROOT / "scripts/dev_signing/rafiq-dev.keystore").exists())
        self.assertLess(wf.index("Build FULL release APKs"), wf.index("Build LIGHT release APKs"))
        self.assertIn("rm -f assets/models/muaalem_q8.part*", wf)
        self.assertIn("--build-number=$((1000 + GITHUB_RUN_NUMBER))", wf)
        self.assertIn("test -f assets/models/model_pack.json", wf)

    def test_installer_verifies_the_sha256_and_uses_a_marker(self):
        src = read("lib/core/audio_engine/muaalem/model_installer.dart")
        self.assertIn("crypto.sha256.bind", src)
        self.assertIn("digest.toString() != sha", src)
        self.assertIn("model.sha256", src)

    def test_the_screen_uses_the_new_engine_only(self):
        screen = read("lib/features/memorize_engine/recitation_screen.dart")
        self.assertIn("muaalemEngineProvider", screen)
        self.assertNotIn("TechReport", screen)
        self.assertNotIn("kDebugMode", screen)
        self.assertFalse((ROOT / "lib/core/audio_engine/frame").exists())

    def test_the_wasl_word_count_matches_the_quran_seed(self):
        # splitAyahWords attaches a lone waqf sign to the previous word; QPS has no such token.
        import gzip, json
        q = json.load(gzip.open(ROOT / "assets/qps_reference.bin"))
        ref = {(a["s"], a["a"]): len(a["words"]) for a in q["ayat"]}
        text = json.load(open(ROOT / "assets/quran_text.json", encoding="utf-8"))
        self.assertEqual(len(text["surahs"]), 114)
        for sur in text["surahs"]:
            sid = sur["id"]
            for i, t in enumerate(sur["ayahs"], 1):
                words = []
                for tok in t.split():
                    if not re.search("[ء-ي]", tok) and words:
                        words[-1] += tok
                    else:
                        words.append(tok)
                self.assertEqual(len(words), ref[(sid, i)], (sid, i))


if __name__ == "__main__":
    unittest.main()
