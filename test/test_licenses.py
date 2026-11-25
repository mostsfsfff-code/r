"""Guards license compliance: bundled notices are complete and unchanged, fonts match their licenses, and the notices stay
out of the Quran screens (they appear only on the Sources & Licenses page)."""
import hashlib, os, re, unittest

ROOT = os.path.join(os.path.dirname(__file__), "..")


def read(p):
    return open(os.path.join(ROOT, p), encoding="utf-8").read()


TANZIL = (
    "Tanzil Quran Text (Uthmani, Version 1.1)\n"
    "Copyright (C) 2007-2021 Tanzil Project\n"
    "License: Creative Commons Attribution 3.0\n\n"
    "This copy of the Quran text is carefully produced, highly verified and continuously monitored by a group of "
    "specialists in Tanzil Project.\n\n"
    "Source: https://tanzil.net\n"
    "Updates: https://tanzil.net/updates/\n"
)


class LicenseTests(unittest.TestCase):
    def test_tanzil_notice_unchanged(self):
        self.assertEqual(read("assets/licenses/Tanzil-NOTICE.txt"), TANZIL)

    def test_amiri_license_full_and_correct_holder(self):
        t = read("assets/licenses/Amiri-OFL.txt")
        self.assertTrue(t.startswith("Copyright 2010-2022 The Amiri Project Authors (https://github.com/aliftype/amiri)."))
        for needle in ("SIL OPEN FONT LICENSE Version 1.1 - 26 February 2007", "PREAMBLE", "PERMISSION & CONDITIONS", "TERMINATION", "DISCLAIMER"):
            self.assertIn(needle, t)
        for f in ("Amiri-OFL.txt", "AmiriQuran-OFL.txt"):  # the copy shipped beside the fonts must be the same text
            self.assertEqual(read("assets/fonts/" + f), t)
        self.assertNotIn("Cairo", t)

    def test_tajawal_license_matches_font_folder(self):
        self.assertEqual(read("assets/licenses/Tajawal-OFL.txt"), read("assets/fonts/Tajawal-OFL.txt"))
        self.assertIn("Boutros", read("assets/licenses/Tajawal-OFL.txt"))

    def test_registered_in_pubspec(self):
        pub = read("pubspec.yaml")
        self.assertIn("- assets/licenses/", pub)
        for f in ("Amiri-Regular.ttf", "Amiri-Bold.ttf", "AmiriQuran-Regular.ttf"):
            self.assertIn("assets/fonts/" + f, pub)

    def test_font_files_are_amiri_1003(self):
        try:
            from fontTools.ttLib import TTFont
        except ImportError:
            self.skipTest("fontTools missing")
        for f, fam in (("Amiri-Regular.ttf", "Amiri"), ("Amiri-Bold.ttf", "Amiri"), ("AmiriQuran-Regular.ttf", "Amiri Quran")):
            n = TTFont(os.path.join(ROOT, "assets/fonts", f))["name"]
            self.assertEqual(n.getDebugName(5), "Version 1.003")
            self.assertEqual(n.getDebugName(1), fam)
            self.assertIn("The Amiri Project Authors", n.getDebugName(0))

    def test_every_quran_codepoint_in_quran_font(self):
        try:
            from fontTools.ttLib import TTFont
        except ImportError:
            self.skipTest("fontTools missing")
        import json
        cmap = TTFont(os.path.join(ROOT, "assets/fonts/AmiriQuran-Regular.ttf")).getBestCmap()
        chars = set()
        for s in json.loads(read("assets/quran_text.json"))["surahs"]:
            for a in s["ayahs"]:
                chars.update(a)
        self.assertEqual([hex(ord(c)) for c in sorted(chars) if ord(c) not in cmap], [])

    def test_no_spacing_that_breaks_arabic_shaping(self):
        for dp, _, fs in os.walk(os.path.join(ROOT, "lib")):
            for f in fs:
                if f.endswith(".dart"):
                    self.assertNotRegex(open(os.path.join(dp, f), encoding="utf-8").read(), r"letterSpacing|wordSpacing", f)

    def test_notices_only_on_licenses_page(self):
        offenders = []
        for dp, _, fs in os.walk(os.path.join(ROOT, "lib")):
            for f in fs:
                if not f.endswith(".dart") or f == "licenses_screen.dart":
                    continue
                src = open(os.path.join(dp, f), encoding="utf-8").read()
                if re.search(r"Tanzil Project|Amiri Project Authors|licenses/", src):
                    offenders.append(f)
        self.assertEqual(offenders, [])

    def test_settings_links_to_page(self):
        s = read("lib/features/settings/settings_screen.dart")
        self.assertIn("LicensesScreen", s)
        self.assertIn("المصادر والتراخيص", s)


if __name__ == "__main__":
    unittest.main()
