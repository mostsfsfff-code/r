"""The animated loader with its quotes, the staggered entrances, the warm greeting (Dart cannot run here: structure + verse accuracy)."""
import json, pathlib, re, unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]


def read(p):
    return (ROOT / p).read_text(encoding="utf-8")


LOADER = read("lib/core/theme/rafiq_loader.dart")
SOURCES = {"المزمل": 73, "القمر": 54, "الإسراء": 17, "الرعد": 13}


class Loader(unittest.TestCase):
    def test_every_quoted_ayah_is_copied_from_the_apps_own_text(self):
        q = json.loads(read("assets/quran_text.json"))["surahs"]
        found = re.findall(r"LoaderQuote\('([^']+)', '([^']+)', quranic: true\)", LOADER)
        self.assertGreaterEqual(len(found), 4)
        for text, src in found:
            name, num = re.search(r"(.+) (\S+)$", src).groups()
            ayah = int(num.translate(str.maketrans("٠١٢٣٤٥٦٧٨٩", "0123456789")))
            self.assertIn(text, q[SOURCES[name] - 1]["ayahs"][ayah - 1].replace("\u06e2", ""), src)

    def test_hadiths_have_their_narrators_and_the_mix_is_varied(self):
        quotes = re.findall(r"LoaderQuote\('([^']+)', '([^']+)'(?:, quranic: true)?\)", LOADER)
        self.assertGreaterEqual(len(quotes), 12)
        sources = [s for _, s in quotes]
        for must in ("رواه البخاري", "رواه مسلم", "رواه الترمذي", "متفق عليه"):
            self.assertIn(must, sources)

    def test_it_moves_and_the_text_changes_and_is_small(self):
        self.assertIn("..repeat();", LOADER)                       # always turning
        self.assertIn("Timer.periodic(const Duration(milliseconds: 5600)", LOADER)   # a new line every few seconds
        self.assertIn("AnimatedSwitcher(", LOADER)
        self.assertIn("fontSize: 14.5", LOADER)                    # below the usual body size: never in the way
        self.assertIn("reduceMotion(context)", LOADER)             # calm for those who ask for it
        self.assertNotRegex(LOADER, r"letterSpacing|wordSpacing")  # Arabic shaping (the repo's rule)

    def test_the_static_spinner_is_gone_from_the_screens(self):
        import glob
        for f in glob.glob(str(ROOT / "lib/**/*.dart"), recursive=True):
            src = open(f, encoding="utf-8").read()
            for m in re.finditer(r"Center\(child: CircularProgressIndicator\(\)\)", src):
                self.fail(f)
        for f in ("lib/features/mushaf/surah_screen.dart", "lib/features/welcome/welcome_screen.dart", "lib/features/memorize_engine/recitation_screen.dart"):
            self.assertIn("RafiqLoader()", read(f), f)


class Motion(unittest.TestCase):
    def test_lists_arrive_one_after_another(self):
        self.assertIn("List<Widget> staggerIn(", read("lib/core/theme/app_motion.dart"))
        for f in ("lib/features/settings/settings_screen.dart", "lib/features/teacher_dashboard/stats_screen.dart", "lib/features/mistakes/mistake_log_screen.dart", "lib/features/memorize_guide/memorize_setup_screen.dart"):
            self.assertIn("staggerIn(<Widget>[", read(f), f)
        self.assertIn("FadeSlideIn(delay:", read("lib/features/feedback/feedback_center_screen.dart"))

    def test_the_home_greets_by_the_time_of_day(self):
        s = read("lib/features/mushaf/surah_index_screen.dart")
        self.assertIn("(String, String) _greeting()", s)
        self.assertIn("greeting: hello.$1,", s)
        for needle in ("صباح النور", "طاب يومك", "مساؤك طمأنينة", "ليلتك سكينة"):
            self.assertIn(needle, s)


if __name__ == "__main__":
    unittest.main()
