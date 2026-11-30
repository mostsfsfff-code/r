"""No red that turns green: a full-context verdict may change a word's colour only when two such verdicts in a row agree (and, for a red or
yellow, the reader is already past the word). The Dart rule is ported here and run on the sequences that used to flicker."""
import pathlib, unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
CTRL = (ROOT / "lib/features/memorize_engine/recitation_session_controller.dart").read_text(encoding="utf-8")

OK, DOUBT, ERROR = "ok", "doubt", "error"
PENDING, CORRECT, UNCERTAIN, INCORRECT, TAJWEED = "pending", "correct", "uncertain", "incorrect", "tajweed"


class Word:
    """One word of an ayah of n words, fed with full-context verdicts as the controller does."""
    def __init__(self, i, n):
        self.i, self.n, self.shown, self.vt, self.vs = i, n, PENDING, None, 0
    def verdict(self, tier, reached):
        self.vs = self.vs + 1 if self.vt == tier else 1
        self.vt = tier
        if self.may_show(tier, reached):
            self.shown = {OK: CORRECT, DOUBT: UNCERTAIN, ERROR: INCORRECT}[tier]
    def may_show(self, t, reached):   # port of _mayShow
        same = {OK: self.shown == CORRECT, DOUBT: self.shown == UNCERTAIN, ERROR: self.shown in (INCORRECT, TAJWEED)}[t]
        if same: return True
        if t == OK and self.shown == PENDING: return True
        if self.vs < 2: return False
        if t != OK and not (self.i < reached or self.i == self.n - 1): return False
        return True


class Hysteresis(unittest.TestCase):
    def test_a_red_that_is_gone_at_the_next_pass_is_never_shown(self):
        w = Word(2, 8)
        for tier in (ERROR, OK, OK, OK):          # the prefix judged it wrong; with more audio it is right
            w.verdict(tier, reached=4)
            self.assertNotEqual(w.shown, INCORRECT)
        self.assertEqual(w.shown, CORRECT)

    def test_a_real_error_is_shown_at_the_second_pass(self):
        w = Word(2, 8)
        w.verdict(ERROR, reached=4); self.assertEqual(w.shown, PENDING)
        w.verdict(ERROR, reached=4); self.assertEqual(w.shown, INCORRECT)

    def test_no_red_while_the_reader_is_still_on_the_word(self):
        w = Word(3, 8)
        for _ in range(4): w.verdict(ERROR, reached=3)   # the word is the last one reached: its context is incomplete
        self.assertEqual(w.shown, PENDING)
        w.verdict(ERROR, reached=4); self.assertEqual(w.shown, INCORRECT)   # the reader moved on

    def test_the_last_word_of_the_ayah_does_not_wait_for_a_word_that_does_not_exist(self):
        w = Word(7, 8)
        w.verdict(ERROR, reached=7); w.verdict(ERROR, reached=7)
        self.assertEqual(w.shown, INCORRECT)

    def test_green_is_immediate_and_a_shown_red_needs_two_oks_to_clear(self):
        w = Word(1, 8)
        w.verdict(OK, reached=3); self.assertEqual(w.shown, CORRECT)
        w2 = Word(1, 8); w2.verdict(ERROR, 5); w2.verdict(ERROR, 5); self.assertEqual(w2.shown, INCORRECT)
        w2.verdict(OK, 5); self.assertEqual(w2.shown, INCORRECT)    # one ok is not enough to flip it back
        w2.verdict(OK, 5); self.assertEqual(w2.shown, CORRECT)

    def test_a_flapping_verdict_never_changes_anything(self):
        w = Word(2, 8)
        for tier in (ERROR, OK, ERROR, OK, ERROR):
            w.verdict(tier, reached=6)
        # ok at the first alternation shows green at once; then errors never get two in a row
        self.assertEqual(w.shown, CORRECT)

    def test_the_dart_rule_is_the_one_ported_here(self):
        self.assertIn("bool _mayShow(int i, WordVerdict w, int reached)", CTRL)
        self.assertIn("if (_vStreak[i] < 2) {", CTRL)
        self.assertIn("if (t != Tier.ok && !(i < reached || i == targets.length - 1)) {", CTRL)
        self.assertIn("if (t == Tier.ok && shown == WordStatus.pending) {", CTRL)
        self.assertIn("if (_mayShow(i, w, reached)) {", CTRL)
        self.assertIn("if (v.isFinal) {\n        _apply(i, w);", CTRL)     # the final verdict is authoritative


if __name__ == "__main__":
    unittest.main()
