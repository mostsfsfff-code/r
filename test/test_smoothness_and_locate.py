"""Structure guards (Dart cannot run here): page turns stay smooth, and the reader is found wherever he starts."""
import pathlib, re, unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]


def read(p):
    return (ROOT / p).read_text(encoding="utf-8")


CTRL = read("lib/features/memorize_engine/recitation_session_controller.dart")
ENGINE = read("lib/core/audio_engine/muaalem/muaalem_engine.dart")
LAYOUT = read("lib/features/mushaf/mushaf_page_layout.dart")
READ = read("lib/features/mushaf/surah_screen.dart")
PHYS = read("lib/features/mushaf/page_physics.dart")
PREF = read("lib/features/mushaf/page_prefetch.dart")
CHROME = read("lib/features/memorize_engine/widgets/mushaf_chrome.dart")


class Smooth(unittest.TestCase):
    def test_a_microphone_level_never_notifies_the_whole_screen(self):
        chunk = CTRL[CTRL.index("levels.add(level);"):]
        chunk = chunk[:chunk.index("Future<void> _adopt(")]  # the rest of _onChunk (the method that handles one microphone chunk)
        self.assertNotIn("_notify()", chunk)
        self.assertIn("levelTick.value++", chunk)
        self.assertIn("listenable: c.levelTick", CHROME)

    def test_pages_are_their_own_layers_and_unchanged_pages_are_not_rebuilt(self):
        self.assertIn("RepaintBoundary(", LAYOUT)
        self.assertIn("bool operator ==(Object other) =>", READ)
        self.assertNotIn("TweenAnimationBuilder", READ)  # an Opacity fade made a full-page offscreen layer for every new page

    def test_snappy_page_physics_and_budgeted_prefetch(self):
        self.assertIn("stiffness: 140", PHYS)
        self.assertNotIn("stiffness: 78", PHYS)
        self.assertNotIn("measureMushafWord", PREF)          # nothing to measure: widths come with the glyphs
        self.assertIn("Duration(milliseconds: 120)", PREF)



class Stamped(unittest.TestCase):
    def test_recitation_and_guide_pages_rebuild_only_when_their_words_change(self):
        w = read("lib/features/memorize_engine/widgets/recitation_widgets.dart")
        self.assertIn("class StampedChild", w)
        self.assertIn("bool operator ==(Object other) => other is StampedChild && other.stamp == stamp;", w)
        rec = read("lib/features/memorize_engine/recitation_screen.dart")
        self.assertIn("StampedChild(", rec); self.assertIn("_stampOf(c, mushaf, page, hide, fontScale)", rec)
        self.assertIn("Object.hashAll(p.statuses)", rec)
        self.assertIn("StampedChild(", read("lib/features/memorize_guide/memorize_guide_screen.dart"))


class Locate(unittest.TestCase):
    def test_few_sounds_are_enough_and_a_slow_reciter_is_waited_for(self):
        self.assertIn("d.length >= 8", ENGINE)
        self.assertIn("samples >= 16000 * 30", ENGINE)
        self.assertIn("id >= 1 && id <= 28", ENGINE)           # letters only
        self.assertIn("(verify || locating) ? inferFull() : inferWindow()", ENGINE)  # all the audio, not the last 4 s
        self.assertIn("m >= 12 ? (m * 0.34).floor() : 1", ENGINE)
        self.assertIn("(endStart[k] - chosenStart).abs() > m + 3", ENGINE)  # ambiguous short match: keep listening

    def test_the_search_covers_the_whole_quran_and_follows_the_reader_into_another_surah(self):
        self.assertIn("for (int su = 1; su <= 114; su++)", ENGINE)
        self.assertIn("final int surah;", ENGINE)                       # LocateResult carries the surah
        self.assertIn("send.send(<Object?>['locate', sid, found, surah, ayah, word, distance]);", ENGINE)
        self.assertIn("if (m < 40) {", ENGINE)                         # the same words elsewhere: listen on, the hint decides only at 40 sounds
        cap = read("lib/core/audio_engine/audio_capture_service.dart")
        self.assertIn("void redirect(", cap)                           # the microphone is handed over, never stopped
        self.assertIn("if (r.found && r.surah != surah.id)", CTRL)
        self.assertIn("RecitationHandoff release(LocateResult found)", CTRL)
        self.assertIn("if (!_released) {", CTRL)                       # the old controller must not dispose the running recording
        rec = read("lib/features/memorize_engine/recitation_screen.dart")
        self.assertIn("_controller.onSwitchSurah = _switchSurah;", rec)
        self.assertIn("pushReplacement<void, void>(", rec)
        self.assertIn("handoff: handoff,", rec)

    def test_the_search_is_windowed_by_trigrams_not_ten_million_cells(self):
        self.assertIn("_buildTrigramIndex()", ENGINE)
        self.assertIn("if (e.value >= 2) e.key", ENGINE)      # only places that share two runs of three letters are searched
        self.assertIn("buckets.take(60)", ENGINE)
        self.assertNotIn("Int32List prevD = Int32List(n + 1);", ENGINE)  # the full-Quran row is gone

    def test_the_screen_follows_the_found_place(self):
        rec = read("lib/features/memorize_engine/recitation_screen.dart")
        self.assertIn("_follow(c, pages);", rec)
        self.assertIn("autoLocate: widget.mode == EvaluationMode.recite", rec)
        self.assertIn("_cur.currentWord = word;", CTRL)


if __name__ == "__main__":
    unittest.main()
