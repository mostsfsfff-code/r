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
        self.assertIn(f"const double _tkNoteConf = {S.TK_NOTE_CONF};", SC)
        self.assertIn(f"const double _tkNoteGap = {S.TK_NOTE_GAP};", SC)
        self.assertIn("const Set<String> _tkLightChecked = <String>{" + ", ".join(f"'{c}'" for c in "رلا") + "};", SC)
        self.assertIn("const int kTafkheemClasses = 4;", SC)

    def test_the_crc_algorithm_is_the_standard_one(self):
        for text in ("صصِرَااطَ", "للَااهُ", "", "ءَ"):
            self.assertEqual(dart_crc32(text.encode("utf-8")), zlib.crc32(text.encode("utf-8")))
        self.assertIn("c = (c & 1) != 0 ? (c >> 1) ^ 0xEDB88320 : c >> 1;", SC)
        self.assertIn("return t != null && t.length == wasl.runes.length && t.crc == crc32(wasl);", SC)


class Rule(unittest.TestCase):
    def test_the_rule_reads_the_same_things(self):
        for needle in ("final String code = codes[pos[j]] ?? 'R';", "final bool heavyExpected = code == 'M' || code == 'L';",
                       "if (!heavyExpected && !_tkLightChecked.contains(sym)) {", "final int lo = math.max(0, 2 * spans[p][0] - 4);",
                       "final int hi = math.min(tkFrames, 2 * spans[e][1] + 4);", "if (wrong >= _tkNoteConf && right <= wrong - _tkNoteGap) {",
                       "final String heard = heavyExpected ? 'R' : (mof >= low ? 'M' : 'L');",
                       "if (cls == 'vowel' || (cls == 'madd' && j > 0 && toks[idx[j - 1]].cls == 'madd')) {"):
            self.assertIn(needle, SC)
        py = open(os.path.join(ROOT, "tools/scoring_ref/scoring.py"), encoding="utf-8").read()
        self.assertIn("if wrong >= TK_NOTE_CONF and right <= wrong - TK_NOTE_GAP:", py)
        self.assertIn("2 * spans[p][0] - 4", py)

    def test_it_runs_after_repeated_words_and_before_the_decisive_pass_in_both(self):
        self.assertLess(SC.index("_tafkheemNotes(exp, spans, wmap, words, tk50, tkFrames, toks);"), SC.index("if (decisive) {"))
        py = open(os.path.join(ROOT, "tools/scoring_ref/scoring.py"), encoding="utf-8").read()
        self.assertLess(py.index("_tafkheem_notes(toks, exp, spans, wmap, words, tk50)"), py.index("if decisive: resolve_doubts(toks)"))

    def test_the_note_never_touches_a_tier(self):
        body = SC[SC.index("void _tafkheemNotes("):SC.index("void _waslVowel(")]
        self.assertNotIn(".tier", body.replace("toks[p].cls", ""))
        self.assertNotIn("_raise(", body)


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
                       "tk50: (l50 == null || lpTkLogits == null) ? null :"):
            self.assertIn(needle, EN)
        self.assertEqual(len(re.findall(r"tkFrames:", EN)), 2)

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
