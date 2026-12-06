"""Word explanation + objection records + recordings (Dart cannot run here: structure guards, wire-format consistency, file naming)."""
import pathlib, re, unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]


def read(p):
    return (ROOT / p).read_text(encoding="utf-8")


ENGINE = read("lib/core/audio_engine/muaalem/muaalem_engine.dart")
CTRL = read("lib/features/memorize_engine/recitation_session_controller.dart")
STORE = read("lib/features/feedback/feedback_store.dart")
MODELS = read("lib/features/feedback/feedback_models.dart")
SHEET = read("lib/features/feedback/word_sheet.dart")
CENTER = read("lib/features/feedback/feedback_center_screen.dart")


class Evidence(unittest.TestCase):
    def test_wire_format_matches_on_both_sides(self):
        enc = ENGINE[ENGINE.index("static List<Object?> _diagOf(TokenEvidence t)"):]
        enc = enc[:enc.index("];")]
        n_enc = len([l for l in enc.split("\n")[1:] if l.strip().endswith(",")])
        dec = ENGINE[ENGINE.index("factory TokenDiag.fromWire"):]
        dec = dec[:dec.index("final int p;")]
        top = max(int(m) for m in re.findall(r"\bn\[(\d+)\]", dec))
        self.assertEqual(n_enc, top + 1)      # 26 fields written, 26 read (0.7.4: + tafkheem note, its confidence and the expected class's strength)
        self.assertEqual(top, 25)

    def test_every_word_carries_its_tokens_and_the_ayah_its_decode(self):
        self.assertIn("<Object?>[for (final TokenEvidence t in w.tokens) _diagOf(t)],", ENGINE)
        self.assertIn("..['expected'] = j.expected", ENGINE)
        self.assertIn("..['expected'] = d.j.expected", ENGINE)
        sc = read("lib/core/audio_engine/scoring/scoring_engine.dart")
        for needle in ("..hard = hard", "..diagKind = kind", "..diagMargin = m.$1"):
            self.assertIn(needle, sc)
        self.assertIn("_cur.diag[i] = w.diag;", CTRL)
        self.assertIn("_cur.decoded = v.decoded;", CTRL)


class Audio(unittest.TestCase):
    def test_each_ayah_keeps_its_recording_and_never_a_locating_phase(self):
        self.assertIn("Int16List? audioOf(int ayahIndex)", CTRL)
        self.assertIn("static const int _ayahAudioLimit = 24 * 1024 * 1024;", CTRL)
        self.assertIn("_resetSession(stash: false); // the locating audio", CTRL)
        self.assertIn("    listening = false;\n    _stashAudio();", CTRL)
        self.assertIn("WordSnapshot snapshotOf(int ai, int w)", CTRL)


class Records(unittest.TestCase):
    def test_files_are_named_by_the_app_and_deleted_together(self):
        self.assertIn("'${t.year}${_two(t.month)}${_two(t.day)}-${_two(t.hour)}${_two(t.minute)}${_two(t.second)}_${s.key}_${k.code}'", STORE)
        self.assertIn("'S${surahId.toString().padLeft(3, '0')}A${ayahNumber.toString().padLeft(3, '0')}W${(wordIndex + 1).toString().padLeft(2, '0')}'", MODELS)
        self.assertIn("for (final String ext in <String>['json', 'wav'])", STORE)
        self.assertIn("pcm16ToWav(pcm)", STORE)
        # a pair of objections in the same second must not overwrite each other
        self.assertIn("_$n", STORE)

    def test_the_record_holds_what_a_developer_needs(self):
        for needle in ("'tokens'", "'ayah_free_decode'", "'ayah_expected_sounds'", "'expected_sounds'", "'audio'", "'word_start_s'", "'settings'", "'engine'", "'build'", "'findings'", "'verdict'"):
            self.assertIn(needle, MODELS)
        for needle in ("'objection'", "'recording_file'", "'created'"):
            self.assertIn(needle, STORE)
        for k in ("missed", "false", "other"):
            self.assertIn("'%s'" % k, MODELS)

    def test_naming_pattern_example(self):
        # the same format as the Dart code, ported: date-time + surah/ayah/word + kind
        import datetime
        t = datetime.datetime(2026, 11, 29, 15, 30, 12)
        stem = "%04d%02d%02d-%02d%02d%02d_S%03dA%03dW%02d_%s" % (t.year, t.month, t.day, t.hour, t.minute, t.second, 2, 26, 5, "missed")
        self.assertEqual(stem, "20261129-153012_S002A026W05_missed")


class Screens(unittest.TestCase):
    def test_a_judged_word_opens_the_sheet_in_both_recitation_screens(self):
        rec = read("lib/features/memorize_engine/recitation_screen.dart")
        self.assertIn("onTap: st == WordStatus.pending ? null : () => _openWord(context, c, ai, i),", rec)
        self.assertIn("showWordSheet(context, snapshot: c.snapshotOf(ai, i), audio: () => c.audioOf(ai))", rec)
        self.assertNotIn("_showWordIssues", rec)
        self.assertIn("showWordSheet(context, snapshot: _c.snapshotOf(ai, i)", read("lib/features/memorize_guide/memorize_guide_screen.dart"))

    def test_sheet_has_why_objection_copy_and_delete(self):
        for needle in ("'لماذا؟'", "اعترض على هذا الحكم", "نسخ كل شيء", "للمطوّر", "حذف هذا الاعتراض", "حفظ الاعتراض والتسجيل", "ObjectionKind.values", "late final Int16List? _pcm = widget.audio();"):
            self.assertIn(needle, SHEET)

    def test_center_has_copy_one_copy_all_delete_one_delete_all_and_export(self):
        for needle in ("Icons.copy_all_rounded", "Icons.copy_rounded", "Icons.delete_outline_rounded", "Icons.delete_sweep_rounded", "FeedbackStore.exportZip()", "Share.shareXFiles"):
            self.assertIn(needle, CENTER)
        self.assertIn("share_plus:", read("pubspec.yaml"))
        self.assertIn("FeedbackCenterScreen()", read("lib/features/settings/settings_screen.dart"))

    def test_explainer_gives_a_reason_for_every_status(self):
        ex = read("lib/features/feedback/word_explainer.dart")
        for needle in ("case WordStatus.correct:", "case WordStatus.incorrect:", "case WordStatus.tajweed:", "case WordStatus.uncertain:", "case WordStatus.pending:", "limits:"):
            self.assertIn(needle, ex)


if __name__ == "__main__":
    unittest.main()
