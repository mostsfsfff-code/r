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
        for name, val in (("_tkStrong", S.TK_STRONG), ("_tkStrongLight", S.TK_STRONG_LIGHT), ("_tkPartnerGop", S.TK_PARTNER_GOP), ("_tkStrongExt", S.TK_STRONG_EXT), ("_tkExtRightOk", S.TK_EXT_RIGHT_OK), ("_tkCarrierOk", S.TK_CARRIER_OK), ("_ghunnaTempoFloor", S.GHUNNA_TEMPO_FLOOR), ("_ghunnaDoubtRatio", S.GHUNNA_DOUBT_RATIO), ("_ghunnaErrorRatio", S.GHUNNA_ERROR_RATIO), ("_tailTol", S.TAIL_TOL), ("_tkRightOk", S.TK_RIGHT_OK), ("_tkSureOwn", S.TK_SURE_OWN), ("_tkCClass", S.TK_C_CLASS), ("_tkCorr", S.TK_CORR), ("_tkHold", S.TK_HOLD), ("_tkCMiss", S.TK_C_MISS), ("_tkCExtra", S.TK_C_EXTRA),
                          ("_tkSpikeMin", S.TK_SPIKE_MIN)):
            m = re.search(r"const double %s = ([0-9.]+);" % name, SC)
            self.assertIsNotNone(m, name)
            self.assertEqual(float(m.group(1)), val, name)
        for name, val in (("_tkPad", S.TK_PAD), ("_tailMinTrim", S.TAIL_MIN_TRIM), ("_tkMaxGap", S.TK_MAX_GAP), ("_tkErrGap", S.TK_ERR_GAP), ("_tkSkipFrames", S.TK_SKIP_FRAMES), ("_tkActivePad", S.TK_ACTIVE_PAD)):
            m = re.search(r"const int %s = ([0-9]+);" % name, SC)
            self.assertIsNotNone(m, name)
            self.assertEqual(int(m.group(1)), val, name)
        self.assertIn("const int kTafkheemClasses = 5;", SC)
        for dart, py in (("_tkHeavyLetters", S.TK_HEAVY_LETTERS), ("_tkContextLetters", S.TK_CONTEXT_LETTERS), ("_tkPlainLetters", S.TK_PLAIN_LETTERS),
                         ("_tkLightChecked", S.TK_LIGHT_CHECKED), ("_tkLightCore", S.TK_LIGHT_CORE)):
            m = re.search(r"const Set<String> %s = <String>\{([^}]*)\};" % dart, SC)
            self.assertIsNotNone(m, dart)
            self.assertEqual(set(re.findall(r"'(.)'", m.group(1))), set(py), dart)
        for dart, py in (("_tkFamily", S.TK_FAMILY), ("_tkPartner", S.TK_PARTNER), ("_tkPartnerRule", S.TK_PARTNER_RULE)):
            m = re.search(r"const Map<String, String> %s = <String, String>\{([^}]*)\};" % dart, SC)
            self.assertIsNotNone(m, dart)
            self.assertEqual(dict(re.findall(r"'(.)': '([^']*)'", m.group(1))), py, dart)

    def test_the_crc_algorithm_is_the_standard_one(self):
        for text in ("صصِرَااطَ", "للَااهُ", "", "ءَ"):
            self.assertEqual(dart_crc32(text.encode("utf-8")), zlib.crc32(text.encode("utf-8")))
        self.assertIn("c = (c & 1) != 0 ? (c >> 1) ^ 0xEDB88320 : c >> 1;", SC)
        self.assertIn("return t != null && t.length == wasl.runes.length && t.crc == crc32(wasl);", SC)


class Rule(unittest.TestCase):
    def test_the_rule_reads_the_same_things(self):
        for needle in ("code = codes[pos[j]] ?? 'R';", "final bool heavyExpected = code == 'M' || code == 'L';",
                       "if (code == null || !_tkPlainLetters.contains(sym)) {", "final int lo = math.max(0, u.lo - 4);", "final int hi = math.min(tkFrames, u.hi + 4);",
                       "if (!heavyExpected && !_tkLightChecked.contains(sym)) {", "final String family = _tkFamily[sym] ?? '';",
                       "code = (sym == 'ا' && prevConsonant != null && _tkHeavyLetters.contains(prevConsonant)) ? 'M' : null;",
                       "if (!explained) {",
                       "final bool corroborated = partner != null && heard.contains(partner) && (heavyExpected ? !heard.contains(sym) : true);",
                       "bool strong = inside && wrong >= bar && !sureRight;", "bool corr = inside && wrong >= _tkCorr && corroborated && !sureRight;",
                       "if ((strong || corr) && u.cls == 'madd' && heavyExpected && ui > 0 && units[ui - 1].w == u.w) {", "if (kc >= 0 && spikes[kc].cls == 1 && spikes[kc].prob >= _tkCarrierOk) {",
                       "final bool silent = cands.isEmpty && heavyExpected && corroborated;",
                       "(cands.isEmpty && heavyExpected && partner != null && heard.contains(partner)) || (cands.isNotEmpty && wrong >= bar && (sureRight || !inside))",
                       "final double bar = heavyExpected ? _tkStrong : (_tkLightCore.contains(sym) ? _tkStrongLight : _tkStrongExt);",
                       "bool sureRight = right >= ((heavyExpected || _tkLightCore.contains(sym)) ? _tkRightOk : _tkExtRightOk);", "final double w = heavyExpected ? light : mof + low;",
                       "if (!taken.contains(j) && _tkGap(u, spikes[j].frame) <= _tkErrGap) j,",
                       "final bool miss = uc != null && (spikes[j - 1].cls == 2) == (uc == 'M' || uc == 'L');",
                       "heardCode = heavyExpected ? 'R' : (mof >= low ? 'M' : 'L');",
                       "(toks[idx[k + 1]].cls == 'consonant' || toks[idx[k + 1]].cls == 'ghunna') && exp[idx[k + 1]] == exp[p]",
                       "final double c = dp[i - 1][j - 1] + 0.9 * g / _tkMaxGap + (miss ? _tkCClass : 0.0);"):
            self.assertIn(needle, SC)
        py = open(os.path.join(ROOT, "tools/scoring_ref/scoring.py"), encoding="utf-8").read()
        for needle in ("bar = TK_STRONG if heavy_expected else (TK_STRONG_LIGHT if sym in TK_LIGHT_CORE else TK_STRONG_EXT)",
                       "sure_right = right >= (TK_RIGHT_OK if heavy_expected or sym in TK_LIGHT_CORE else TK_EXT_RIGHT_OK)",
                       "if (strong or corr) and u[\"cls\"] == \"madd\" and heavy_expected and ui > 0 and units[ui - 1][\"w\"] == u[\"w\"]:",
                       "strong = inside and wrong >= bar and not sure_right", "corr = inside and wrong >= TK_CORR and corroborated and not sure_right",
                       "silent = not cands and heavy_expected and corroborated",
                       "elif wrong >= TK_HOLD or (not cands and heavy_expected and partner is not None and partner in heard) or (cands and wrong >= bar and (sure_right or not inside)):",
                       "c = dp[i - 1][j - 1] + 0.9 * g / TK_MAX_GAP + (TK_C_CLASS if miss else 0.0)", "lo, hi = max(0, u[\"lo\"] - 4), min(F, u[\"hi\"] + 4)"):
            self.assertIn(needle, py)

    def test_the_partner_rule_is_mirrored(self):
        body = SC[SC.index("void _partnerConfusion("):SC.index("/// [tk] = log-probs")]
        for needle in ("if (t.cls != 'consonant' || gop == null || (t.tier != Tier.ok && t.tier != Tier.doubt)) {", "final String? partner = _tkPartnerRule[sym];",
                       "if (partner == null || t.alt != partner || gop > _tkPartnerGop) {",
                       "if (p > 0 && wmap[p - 1] == wmap[p] && exp[p - 1] == exp[p] && toks[p - 1].cls == 'consonant') {",
                       "if (2 * spans[p][0] < _tkSkipFrames) {", "..tkConf = math.min(1.0, 0.5 + (_tkPartnerGop - gop) / (2 * _tkPartnerGop))",
                       "..eventAlt = '$code$heard';", "_raise(t, Tier.error);"):
            self.assertIn(needle, body)
        self.assertIn("if (tajweed) {\n    _partnerConfusion(exp, spans, wmap, toks);\n    _letterConfusion(exp, toks);\n  }", SC)
        self.assertIn("const Map<String, String> _tkLetterConfusion = <String, String>{'ذ': 'ثز', 'ث': 'ذ', 'ز': 'ذ'};", SC)
        self.assertIn("const double _tkLetterConfusionGop = 10.0;", SC)
        self.assertIn("if (t.cls != 'consonant' || t.free != 'sub' || (t.tier != Tier.ok && t.tier != Tier.doubt)) {", SC)
        py = open(os.path.join(ROOT, "tools/scoring_ref/scoring.py"), encoding="utf-8").read()
        self.assertIn("if tajweed:\n        _partner_confusion(toks, exp, spans, wmap)\n        _letter_confusion(toks, exp)", py)
        self.assertEqual(S.TK_LETTER_CONFUSION_GOP, 10.0)
        self.assertEqual(S.TK_LETTER_CONFUSION, {"ذ": "ثز", "ث": "ذ", "ز": "ذ"})

    def test_it_runs_after_repeated_words_and_before_the_decisive_pass_in_both(self):
        self.assertLess(SC.index("_tafkheemNotes(exp, spans, wmap, words, tk50, tkFrames, toks, tkLp50 ?? lp50,"), SC.index("if (decisive) {"))
        py = open(os.path.join(ROOT, "tools/scoring_ref/scoring.py"), encoding="utf-8").read()
        self.assertLess(py.index("_tafkheem_notes(toks, exp, spans, wmap, words, tk50, tk_lp50 if tk_lp50 is not None else lp50)"), py.index("if decisive: resolve_doubts(toks)"))

    def test_a_proof_raises_an_error_a_weak_hint_only_a_doubt_and_never_before_the_start(self):
        body = SC[SC.index("void _tafkheemNotes("):SC.index("void _waslVowel(")]
        self.assertEqual(body.count("_raise("), 2)
        self.assertIn("if (u.lo >= _tkSkipFrames && (t.tier == Tier.ok || t.tier == Tier.doubt)) {", body)
        self.assertIn("..eventKind = 'tafkheem'", body)
        self.assertIn("_raise(t, Tier.error);", body)
        self.assertIn("_raise(t, Tier.doubt);", body)
        py = open(os.path.join(ROOT, "tools/scoring_ref/scoring.py"), encoding="utf-8").read()
        self.assertIn('if u["lo"] >= TK_SKIP_FRAMES and toks[p]["tier"] in ("ok", "doubt"):', py)
        self.assertIn('_raise(toks[p], "doubt")', py)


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
        self.assertIn('SHA256_WITH_HEAD = "70e5df806f69e67f2d53dde29a4c7c44fe841fe62f6b794d9c302e332b94375b"', pm)
        self.assertIn("BYTES_WITH_HEAD = 25910862", pm)
        wf = read(".github/workflows/main.yml")
        self.assertIn("scripts/merge_tafkheem.py --qps assets/qps_reference.bin --check", wf)


if __name__ == "__main__":
    unittest.main()
