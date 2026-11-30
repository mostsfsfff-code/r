"""The mutashabihat (similar-wording ayat): data built from the Quran text + structure guards for the screens."""
import json, pathlib, sys, unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import build_mutashabihat  # noqa: E402


def read(p):
    return (ROOT / p).read_text(encoding="utf-8")


class Data(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.asset = json.loads(read("assets/mutashabihat.json"))
        cls.d = cls.asset["ayat"]

    def test_asset_is_what_the_tool_builds(self):
        self.assertEqual(self.asset, build_mutashabihat.build())

    def test_known_similar_ayat(self):
        ids = lambda k: {e[0] for e in self.d[str(k)]}
        self.assertTrue({7141, 14006} <= ids(2049))      # "wa idh najjaynakum min ali fir'awn"
        self.assertIn(7161, ids(2058))
        self.assertIn(88006, ids(69036))
        self.assertEqual({e[0] for e in self.d["54017"] if e[2]}, {54022, 54032, 54040})  # "wa laqad yassarna al-qur'an"
        self.assertEqual(len([e for e in self.d["55013"] if e[2]]), 30)                  # the 31 repeats of "fa bi ayyi ala'i"

    def test_every_entry_is_listed_both_ways_and_sorted(self):
        for k, v in self.d.items():
            self.assertNotIn(int(k), [e[0] for e in v])
            self.assertEqual(v, sorted(v, key=lambda e: (-e[2], -e[1], e[0])))
            for o, pct, exact in v:
                back = [e for e in self.d[str(o)] if e[0] == int(k)]
                self.assertEqual(len(back), 1, (k, o)); self.assertEqual(back[0][1:], [pct, exact])
                self.assertTrue(1 <= o % 1000 and 0 <= pct <= 100)

    def test_size_is_reasonable(self):
        self.assertLess((ROOT / "assets/mutashabihat.json").stat().st_size, 250_000)


class Screens(unittest.TestCase):
    def test_asset_declared_and_providers_exist(self):
        self.assertIn("assets/mutashabihat.json", read("pubspec.yaml"))
        prov = read("lib/core/database/database_providers.dart")
        self.assertIn("mutashabihatProvider", prov); self.assertIn("quranSeedsProvider", prov)

    def test_ayah_sheet_has_the_similar_button_and_it_opens_the_sheet(self):
        info = read("lib/features/mushaf/ayah_info_sheet.dart")
        self.assertIn("_similarButton()", info)
        self.assertIn("'المتشابهات'", info)
        self.assertIn("showMutashabihatSheet(", info)
        self.assertIn("onGoToAyah", info)

    def test_similar_sheet_groups_exact_and_near_and_marks_the_differing_words(self):
        sheet = read("lib/features/mushaf/mutashabihat_sheet.dart")
        for needle in ("تطابق تام", "متشابهات في اللفظ", "wordDifferences(", "onlyInB", "كلمات تختلف", "اذهب إلى الآية", "enum _Filter"):
            self.assertIn(needle, sheet)

    def test_reader_can_go_to_the_ayah(self):
        scr = read("lib/features/mushaf/surah_screen.dart")
        self.assertIn("onGoToAyah: _goToAyah", scr)
        self.assertIn("Future<void> _goToAyah(int surahId, int ayah)", scr)

    def test_word_key_unification_matches_the_tool(self):
        dart = read("lib/core/data/mutashabihat.dart")
        for cp in ("0x0671", "0x0623", "0x0625", "0x0622", "0x0649", "0x0626", "0x0629", "0x0624", "0x08F0", "0x08F2", "0x06ED", "0x0640"):
            self.assertIn(cp, dart)


if __name__ == "__main__":
    unittest.main()
