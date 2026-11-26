"""Structure guards for the shared reader frame (Dart cannot run here; CI/phone verify behaviour).

The reading page and the recitation page must lay the mushaf page out identically: same frame, same bar heights, same
text size, and a page layout that depends only on its box and the text size."""
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]


def read(p):
    return (ROOT / p).read_text(encoding="utf-8")


FRAME = read("lib/features/mushaf/mushaf_reader_frame.dart")
LAYOUT = read("lib/features/mushaf/mushaf_page_layout.dart")
READ = read("lib/features/mushaf/surah_screen.dart")
REC = read("lib/features/memorize_engine/recitation_screen.dart")
GUIDE = read("lib/features/memorize_guide/memorize_guide_screen.dart")


class ReaderFrame(unittest.TestCase):
    def test_both_pages_use_the_same_frame(self):
        for src in (READ, REC):
            self.assertIn("MushafReaderFrame(", src)
            self.assertIn("fontScale", src)
            self.assertNotIn("MushafHeader(", src)  # the tall header is gone from the two reading pages
            self.assertNotIn("AnimatedSize", src)  # nothing under the page resizes it any more

    def test_memorize_guide_uses_the_frame_and_the_printed_page(self):
        self.assertIn("MushafReaderFrame(", GUIDE)
        self.assertIn("MushafPageLayout(", GUIDE)
        self.assertIn("fontScale", GUIDE)
        self.assertNotIn("WidgetSpan", GUIDE)  # the free-flowing paragraph is gone; same page layout as the other two screens
        self.assertNotIn("bottomHeight", GUIDE)
        self.assertIn("MushafMiniDock", GUIDE)
        self.assertIn("showMistakesHere", GUIDE)
        # a step's words are live only inside its range; the rest of the printed page is dimmed (masked while recalling)
        self.assertIn("maskWord(text)", GUIDE)

    def test_bar_heights_are_shared_constants(self):
        self.assertIn("const double kReaderTopBar", FRAME)
        self.assertIn("const double kReaderBottomBar", FRAME)
        self.assertNotIn("bottomHeight", FRAME + READ + REC)  # a per-screen height would change the page box

    def test_one_short_tap_toggles_the_bars(self):
        self.assertIn("onTap: _onPageTap", FRAME)
        self.assertNotIn("onLongPress", FRAME)  # a plain tap, never a long press
        self.assertIn("immersiveSticky", FRAME)
        self.assertIn("edgeToEdge", FRAME)  # restored on dispose and when the bars come back

    def test_words_do_not_swallow_the_page_tap(self):
        # reading page: a word has NO onTap (a short tap reaches the frame); the LONG press is taken by the layout, on the
        # whole ayah (words and gaps), and opens the ayah information
        i = READ.index("wordBuilder:")
        word = READ[i:READ.index("markerBuilder:", i)]
        self.assertNotIn("onTap", word)
        self.assertNotIn("onLongPress", word)
        self.assertIn("onAyahLongPress", READ)
        self.assertIn("onAyahLongPress", LAYOUT)
        self.assertIn("showAyahInfoSheet", READ)
        # recitation page: only a word that has something to explain takes the tap
        self.assertIn("onTap: flagged ?", REC)

    def test_font_size_control_is_saved_and_shared(self):
        self.assertIn("ReaderPrefs.fontScale", FRAME)
        self.assertIn("ReaderPrefs.save()", FRAME)
        self.assertIn("حجم الخط", FRAME)
        prefs = read("lib/core/profile/reader_prefs.dart")
        self.assertIn("minScale", prefs)
        self.assertIn("maxScale", prefs)

    def test_layout_depends_only_on_box_and_scale(self):
        self.assertIn("this.fontScale = 1.0", LAYOUT)
        self.assertIn("_reflowRows", LAYOUT)  # larger text re-flows the lines
        self.assertIn("_printedRows", LAYOUT)  # normal / smaller text keeps the 15 printed lines
        self.assertNotIn("MediaQuery", LAYOUT)  # no hidden dependency on the screen chrome

    def test_actions_are_folded_into_one_menu(self):
        self.assertIn("MushafBarMenu", REC)
        for label in ("إعدادات التلاوة", "أخطائي هنا", "سجل أخطائي", "عن دقة التصحيح"):
            self.assertIn(label, REC)

    def test_no_stray_colours(self):
        for src in (FRAME, READ, REC):
            self.assertNotIn("Color(0x", src)
            self.assertNotIn("Colors.", src.replace("RafiqColors.", ""))
        self.assertNotIn("Colors.", GUIDE)


if __name__ == "__main__":
    unittest.main()


class ConstantPageBox(unittest.TestCase):
    """The page never changes size: the bars float OVER it with a half-transparent background."""

    def test_page_box_is_constant_and_bars_overlay(self):
        self.assertNotIn("AnimatedPadding", FRAME)
        self.assertIn("_barAlpha", FRAME)
        self.assertIn("withValues(alpha: _barAlpha", FRAME)
        self.assertIn("final double topPad = _safeTop * 0.6 + 4;", FRAME)
        # the padding of the page does not depend on whether the bars are shown
        i = FRAME.index("final double topPad")
        self.assertNotIn("_chrome", FRAME[i:i + 120])

    def test_ayah_is_one_continuous_band_with_long_press(self):
        self.assertIn("class _AyahRun", LAYOUT)
        self.assertIn("HitTestBehavior.opaque", LAYOUT)
        self.assertIn("highlightAyahId", LAYOUT)

    def test_paging_is_prepared_ahead(self):
        self.assertIn("allowImplicitScrolling: true", READ)
        self.assertIn("prefetchPagesAround", READ)
        self.assertIn("MushafPagePhysics", READ)
        db = read("lib/core/database/database_providers.dart")
        self.assertIn("pageAyahsProvider = FutureProvider.family", db)
