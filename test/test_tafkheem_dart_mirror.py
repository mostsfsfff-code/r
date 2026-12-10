"""The Dart side of the tafkheem/tarqeeq notes must mirror tools/scoring_ref/scoring.py and the plumbing must be complete (Dart cannot be run here, so
the text is guarded like the rest of the scorer)."""
import os, re, sys, unittest, zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools/scoring_ref"))
import scoring as S


def read(p):
    with open(os.path.join(ROOT, p), encoding="utf-8") as f:
        return f.read()


SC = read("lib/core/audio_engine/scoring/scoring_engine.dart")
EN = read("lib/core/audio_engine/muaalem/muaalem_engine.dart")
MD = read("lib/core/audio_engine/muaalem/muaalem_model.dart")


def dart_crc32(data: bytes) -> int:
    """Line-for-line the algorithm of `crc32(String)` in scoring_engine.dart."""
    c = 0xFFFFFFFF
    for b in data:
        c ^= b
        for _ in range(8):
            c = (c >> 1) ^ 0xEDB88320 if (c & 1) != 0 else c >> 1
    return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF


class Constants(unittest.TestCase):
    def test_thresholds_match(self):
        for name, val in (("_tkNoteConf", S.TK_NOTE_CONF), ("_tkNoteGap", S.TK_NOTE_GAP), ("_tkErrConf", S.TK_ERR_CONF), ("_tkErrOther", S.TK_ERR_OTHER)):
            m = re.search(r"const double %s = ([0-9.]+);" % name, SC)
            self.assertIsNotNone(m, name)
            self.assertEqual(float(m.group(1)), val, name)
        self.assertIn("const int kTafkheemClasses = 4;", SC)
        for dart, py in (("_tkHeavyLetters", S.TK_HEAVY_LETTERS), ("_tkContextLetters", S.TK_CONTEXT_LETTERS), ("_tkPlainLetters", S.TK_PLAIN_LETTERS),
                         ("_tkLightChecked", S.TK_LIGHT_CHECKED)):
            m = re.search(r"const Set<String> %s = <String>\{([^}]*)\};" % dart, SC)
            self.assertIsNotNone(m, dart)
            self.assertEqual(set(re.findall(r"'(.)'", m.group(1))), set(py), dart)
        m = re.search(r"const Map<String, String> _tkFamily = <String, String>\{([^}]*)\};", SC)
        self.assertEqual(dict(re.findall(r"'(.)': '([^']*)'", m.group(1))), S.TK_FAMILY)
        self.assertIn(f"const int _tkSkipFrames = {S.TK_SKIP_FRAMES};", SC)
        self.assertIn(f"const int _tkActivePad = {S.TK_ACTIVE_PAD};", SC)

    def test_the_crc_algorithm_is_the_standard_one(self):
        for text in ("صصِرَااطَ", "للَااهُ", "", "ءَ"):
            self.assertEqual(dart_crc32(text.encode("utf-8")), zlib.crc32(text.encode("utf-8")))
        self.assertIn("c = (c & 1) != 0 ? (c >> 1) ^ 0xEDB88320 : c >> 1;", SC)
        self.assertIn("return t != null && t.length == wasl.runes.length && t.crc == crc32(wasl);", SC)


class Rule(unittest.TestCase):
    def test_the_rule_reads_the_same_things(self):
        for needle in ("code = codes[pos[j]] ?? 'R';", "final bool heavyExpected = code == 'M' || code == 'L';",
                       "if (code == null || !_tkPlainLetters.contains(sym)) {", "final int lo = math.max(0, 2 * spans[p][0] - 4);",
                       "if (!heavyExpected && !_tkLightChecked.contains(sym)) {", "final String family = _tkFamily[sym] ?? '';",
                       "if (_tkPlainLetters.contains(heardSym) && (heardSym == sym || family.contains(heardSym))) {",
                       "code = (sym == 'ا' && prevConsonant != null && _tkHeavyLetters.contains(prevConsonant)) ? 'M' : null;",
                       "if (!explained) {",
                       "final int hi = math.min(tkFrames, 2 * spans[e][1] + 4);", "if (wrong >= _tkNoteConf && right <= wrong - _tkNoteGap) {",
                       "final String heard = heavyExpected ? 'R' : (mof >= low ? 'M' : 'L');",
                       "if (cls == 'madd' && j > 0 && toks[idx[j - 1]].cls == 'madd') {"):
            self.assertIn(needle, SC)
        py = open(os.path.join(ROOT, "tools/scoring_ref/scoring.py"), encoding="utf-8").read()
        self.assertIn("if wrong >= TK_NOTE_CONF and right <= wrong - TK_NOTE_GAP:", py)
        self.assertIn("2 * spans[p][0] - 4", py)

    def test_it_runs_after_repeated_words_and_before_the_decisive_pass_in_both(self):
        self.assertLess(SC.index("_tafkheemNotes(exp, spans, wmap, words, tk50, tkFrames, toks, tkLp50 ?? lp50,"), SC.index("if (decisive) {"))
        py = open(os.path.join(ROOT, "tools/scoring_ref/scoring.py"), encoding="utf-8").read()
        self.assertLess(py.index("_tafkheem_notes(toks, exp, spans, wmap, words, tk50, tk_lp50 if tk_lp50 is not None else lp50)"), py.index("if decisive: resolve_doubts(toks)"))

    def test_only_a_clear_case_raises_a_tier_and_only_on_a_token_with_no_finding_of_its_own(self):
        body = SC[SC.index("void _tafkheemNotes("):SC.index("void _waslVowel(")]
        self.assertEqual(body.count("_raise("), 1)
        self.assertIn("if (wrong >= _tkErrConf && right <= _tkErrOther && lo >= _tkSkipFrames && (toks[p].tier == Tier.ok || toks[p].tier == Tier.doubt)) {", body)
        self.assertIn("..eventKind = 'tafkheem'", body)
        self.assertIn("if (f < activeLo || f > activeHi) {", body)
        py = open(os.path.join(ROOT, "tools/scoring_ref/scoring.py"), encoding="utf-8").read()
        self.assertIn('if wrong >= TK_ERR_CONF and right <= TK_ERR_OTHER and lo >= TK_SKIP_FRAMES and toks[p]["tier"] in ("ok", "doubt"):', py)


class Plumbing(unittest.TestCase):
    def test_model_reads_the_second_output_without_changing_the_first(self):
        for needle in ("Float32List? lastTafkheem;", "int lastTafkheemClasses = 0;", "outputs.length > 1 && outputs[1] != null",
                       "return (logits: Float32List.fromList(flat), frames: flat.length ~/ kQpsClasses);"):
            self.assertIn(needle, MD)

    def test_engine_carries_the_stream_like_the_phoneme_stream(self):
        self.assertEqual(EN.count("stitchedTkFrames = 0;"), 3)                    # the field + 2 resets
        self.assertEqual(EN.count("lpTkLogits = null;"), 3)                       # 2 resets + the stream-less branch (the inconsistent case is the ternary)
        for needle in ("_blankSilenceN(tkRaw, out50.frames, kTafkheemClasses, fromFrame, w.frames)",
                       "stitchedTk[dst * k + i] = ltk[a50 * k + i];",
                       "lpTkLogits = stitchedTkFrames == stitched50Frames ?",
                       "tk50: (lp50Logits == null || lpTkLogits == null) ? null :",
                       ": ((l50 == null || lpTkLogits == null) ? null : Float64List.sublistView(lpTkLogits!, 0, crop50 * kTafkheemClasses)),"):
            self.assertIn(needle, EN)
        self.assertEqual(len(re.findall(r"tkFrames:", EN)), 2)

    def test_the_final_verdict_takes_the_tafkheem_decision_from_one_full_context_pass(self):
        for needle in ("({Float64List tk, Float64List lp, int frames})? _fullHeads() {", "if (total < 16 || total > _fullPassMaxFrames) {",
                       "_run(0, total); // sets last50 / last50Frames / lastTk for the window = everything", "final int lead = 2 * _leadOut;",
                       "const int _fullPassMaxFrames = 2960;",
                       "final ({Float64List tk, Float64List lp, int frames})? fh = (fullContextRole && tajweed && l50 != null) ? _fullHeads() : null;",
                       "tkLp50: fh == null ? null : Float64List.sublistView(fh.lp, 0, fhN * v),"):
            self.assertIn(needle, EN)
        self.assertIn("Float64List? tkLp50,", SC)
        self.assertIn("_tafkheemNotes(exp, spans, wmap, words, tk50, tkFrames, toks, tkLp50 ?? lp50, tkLp50 != null ? tkFrames : frames50);", SC)

    def test_notes_travel_as_tier_ok_notes_and_are_decoded_unchanged(self):
        self.assertIn("<Object?>['tafkheem', t.sym, Tier.ok.index, null, null, null, null, 'tafkheem', '${t.tkExp}${t.tkHeard}', null],", EN)
        iss = read("lib/features/memorize_engine/issue_builder.dart")
        self.assertIn("bool isTafkheemNote(EvidenceNote n) => n.eventKind == 'tafkheem';", iss)
        self.assertIn("if (!anySure) {\n    out.addAll(buildTafkheemIssues(allNotes));", iss)
        ctrl = read("lib/features/memorize_engine/recitation_session_controller.dart")
        self.assertIn("final List<WordIssue> advice = buildTafkheemIssues(w.notes);", ctrl)
        self.assertIn("wordIssues[i] = advice;", ctrl)

    def test_reference_loader_reads_the_optional_labels(self):
        q = read("lib/core/audio_engine/scoring/qps_reference.dart")
        for needle in ("final Object? rawTk = w['tk'];", "tafkheem: labels,"):
            self.assertIn(needle, q)

    def test_the_model_is_shipped_with_the_head_and_pinned(self):
        pm = read("scripts/prepare_tajweed_model.py")
        self.assertIn('SHA256_WITH_HEAD = "4612aba35c04b1c2e99e3a28381ef114574747067a90916556dc211c14e40081"', pm)
        self.assertIn("BYTES_WITH_HEAD = 25908486", pm)
        wf = read(".github/workflows/main.yml")
        self.assertIn("scripts/merge_tafkheem.py --qps assets/qps_reference.bin --check", wf)


if __name__ == "__main__":
    unittest.main()
