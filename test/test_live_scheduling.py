"""Guards the live scheduling contract: no stale-audio backlog, no re-inference at stop when the tail is quiet."""
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
ENGINE = (ROOT / "lib/core/audio_engine/muaalem/muaalem_engine.dart").read_text(encoding="utf-8")
CTRL = (ROOT / "lib/features/memorize_engine/recitation_session_controller.dart").read_text(encoding="utf-8")


class LiveScheduling(unittest.TestCase):
    def test_audio_messages_only_buffer(self):
        h = ENGINE[ENGINE.index("case 'audio':"):ENGINE.index("case 'finish':")]
        self.assertIn("addAudio", h)
        self.assertNotIn("update(", h, "inference inside the message handler recreates the backlog")

    def test_passes_run_from_a_pump_that_yields(self):
        self.assertIn("Future<void> _pump(", ENGINE)
        self.assertIn("unawaited(_pump(worker, out))", ENGINE)
        self.assertIn("await Future<void>.delayed(", ENGINE)

    def test_stop_reuses_the_latest_pass_when_the_tail_is_quiet(self):
        self.assertIn("_canReuseCache()", ENGINE)
        self.assertIn("final bool reuse = _canReuseCache();", ENGINE)

    def test_finish_never_waits_in_silence_after_an_engine_failure(self):
        self.assertIn("توقّف التصحيح قبل اكتمال الحكم", ENGINE)

    def test_single_live_failure_does_not_kill_the_session(self):
        self.assertIn("fails >= 3", ENGINE)

    def test_correct_words_show_at_once_and_hints_exist(self):
        self.assertIn("w.tier == Tier.ok", CTRL)
        self.assertIn("liveHint", CTRL)

    def test_live_pass_has_constant_cost_and_matches_the_python_reference(self):
        import re
        ref = (ROOT / "tools/scoring_ref/stitch.py").read_text(encoding="utf-8")
        for dart, py in (("_winFbank", "WIN_FBANK"), ("_margin", "MARGIN"), ("_group", "GROUP")):
            d = int(re.search(rf"const int {dart} = (\d+);", ENGINE).group(1))
            p = int(re.search(rf"^{py}\s*=\s*(\d+)", ref, re.M).group(1))
            self.assertEqual(d, p, dart)
        self.assertIn("inferWindow()", ENGINE)
        live = ENGINE[ENGINE.index("final ({Float64List logits, int frames})? r = (verify || locating)"):]
        # the live pass stays on the 4 s window; only the verify pass and the short "where is the reader?" search read all the audio
        self.assertIn("(verify || locating) ? inferFull() : inferWindow()", ENGINE)
        self.assertNotIn("inferFull();\n    if (verify)", live)

    def test_quick_path_may_only_say_ok(self):
        body = ENGINE[ENGINE.index("List<Object?> encodeLive("):ENGINE.index("void emitEmpty(")]
        self.assertIn("w.tier == Tier.ok", body)
        self.assertIn("doubted = true", body)
        self.assertIn("_pending(i, reachedWord)", body)

    def test_full_context_runs_at_pauses_and_final_only_when_doubted(self):
        self.assertIn("w.answersFinal && w.suspect && w.samples - w.lastVerifySamples >= 8000 && w.paused", ENGINE)
        self.assertIn("if (doubted) {", ENGINE)
        self.assertIn("final bool windowIsWhole", ENGINE)

    def test_two_workers_run_in_parallel_with_a_safe_fallback(self):
        self.assertIn("_Link('live')", ENGINE)
        self.assertIn("_Link('verify')", ENGINE)
        self.assertIn("bool get hasVerifier", ENGINE)
        # the verify worker is optional: its failure must not fail the engine start
        self.assertIn("verify.kill();", ENGINE)
        # one worker only answers the final verdict
        self.assertIn("if (!worker.answersFinal) {", ENGINE)
        self.assertIn("!verifier, startWord, locate]", ENGINE)  # begin message: ... answersFinal, startWord, locate

    def test_verify_worker_runs_full_context_continuously(self):
        self.assertIn("} else if (w.fullContextRole) {", ENGINE)
        self.assertIn("update(isFinal: false, finishUs: 0, verify: true)", ENGINE)

    def test_a_word_is_judged_when_finished_and_quiet(self):
        self.assertIn("reach.wordDone && reach.trailing >= _wordEndBlank", ENGINE)

    def test_controller_merges_two_streams(self):
        self.assertIn("_verified[i] && !w.verified && !v.isFinal", CTRL)
        self.assertIn("if (reached > _lastWordIdx)", CTRL)
        self.assertIn("v.perf['role'] != 'verify'", CTRL)

    def test_verified_flag_travels_to_the_controller(self):
        self.assertIn("w.verified", CTRL)
        self.assertIn("verified: w.length > 3 && w[3] == true", ENGINE)

    def test_no_processing_wording_left(self):
        screen = (ROOT / "lib/features/memorize_engine/recitation_screen.dart").read_text(encoding="utf-8")
        self.assertNotIn("جارٍ التحقق من التلاوة", screen)


if __name__ == "__main__":
    unittest.main()
