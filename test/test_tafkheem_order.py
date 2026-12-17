"""0.9.7 — tafkheem/tarqeeq decided by the ORDER of the head's spikes (see the block comment in tools/scoring_ref/scoring.py).
Audio: the owner's six objection records of 2026-12-10 (r1210_*): five «رُصدت صحيحة وفيها خطأ» (tafkhim) and one «false».  Words carry the phonetizer's labels
as the shipped qps_reference.bin does.  Limits are recorded, not hidden: see test_the_old_sirat_take_is_a_documented_limit."""
import copy, gzip, json, os, sys, unittest, wave
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path[:0] = [os.path.join(ROOT, "scripts"), os.path.join(ROOT, "tools/frontend_ref"), os.path.join(ROOT, "tools/scoring_ref")]
import scoring as S, whisper_stream as W, tafkheem_head as T

MODEL = os.path.join(ROOT, "models_src", "tajweed_v2_hafs_int8.onnx")
HEAD = os.path.join(ROOT, "models_src", "sifat", "tafkheem_head.npz")
FX = os.path.join(ROOT, "test", "fixtures", "feedback")
AYAT = None


def ayat():
    global AYAT
    if AYAT is None:
        with gzip.open(os.path.join(ROOT, "assets/qps_reference.bin"), "rt", encoding="utf-8") as f:
            AYAT = {(a["s"], a["a"]): a for a in json.load(f)["ayat"]}
    return AYAT


class Labels(unittest.TestCase):
    def test_the_shipped_reference_carries_the_phonetizer_labels(self):
        words = [w for a in ayat().values() for w in a["words"]]
        labelled = sum(1 for w in words if "tk" in w)
        self.assertGreater(labelled / len(words), 0.9)          # 72702 of 77433 on 2026-12-10; the rest are judged by the letter rule alone


@unittest.skipUnless(os.path.exists(MODEL) and os.path.exists(HEAD), "model or head weights missing")
class SixRecords(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        import onnxruntime as ort
        z = np.load(HEAD)
        with open(MODEL, "rb") as f:
            cls.sess = ort.InferenceSession(T.add_head(f.read(), z["weight"], z["bias"]), providers=["CPUExecutionProvider"])
        cls.filt = np.fromfile(os.path.join(ROOT, "assets/frontend/whisper_mel_filters_201x80.f32"), dtype=np.float32).reshape(201, 80)

    def judge(self, name, key, prefix="r1210"):
        w = wave.open(os.path.join(FX, f"{prefix}_{name}.wav"))
        x = np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).astype(np.float32) / 32768
        f = W.finish_window(W.raw_frames(x, 0, W.frame_count(len(x)), self.filt))
        lp, tf = self.sess.run(None, {"mel": f[None]})
        lp50 = lp[0][W.LEAD_FRAMES // 2:].astype(np.float64)
        tk50 = tf[0][W.LEAD_FRAMES // 2:].astype(np.float64)
        return S.judge_ayah(W.to_25fps(lp50), copy.deepcopy(ayat()[key]["words"]), S.Cfg(), lp50=lp50, ayah_end=True, tk50=tk50, tk_lp50=lp50, decisive=True)

    def errors(self, r, word):
        return [(t["sym"], t["event"]["alt"]) for t in r["words"][word]["tokens"] if t["tier"] == "error" and (t.get("event") or {}).get("kind") == "tafkheem"]

    def test_a_thick_sin_next_to_a_light_ta_is_found(self):
        # «المستقيم»: the head says M for the sin (0.96) and R for the next unit 2 frames later; the old window rule let the R cancel the M
        r = self.judge("S001A006W03_missed", (1, 6))
        self.assertIn(("س", "RM"), self.errors(r, 2))
        self.assertEqual(r["words"][2]["tier"], "error")

    def test_a_light_ra_where_a_heavy_one_is_required_is_found(self):
        r = self.judge("S001A006W02_missed", (1, 6))             # «الصراط»: needs the label (ra)
        self.assertIn(("ر", "MR"), self.errors(r, 1))

    def test_a_ta_heard_instead_of_a_ta_emphatic_is_found(self):
        r = self.judge("S001A007W01_missed", (1, 7))             # «صراط»: the phoneme head hears ت, the tafkheem head has no spike for the letter
        self.assertIn(("ط", "MR"), self.errors(r, 0))
        self.assertEqual(r["words"][0]["tier"], "error")

    def test_a_light_sad_is_found(self):
        r = self.judge("S002A011W11_missed", (2, 11))            # «مُصْلِحُونَ»
        self.assertIn(("ص", "MR"), self.errors(r, 10))

    def test_a_thick_ta_is_found(self):
        r = self.judge("S002A016W11_missed", (2, 16))            # «مُهْتَدِينَ» (the reader was not certain: the head is borderline, 0.89)
        self.assertIn(("ت", "RM"), self.errors(r, 10))

    def test_a_borderline_ghain_is_not_an_error(self):
        r = self.judge("S001A007W06_false", (1, 7))              # «المغضوب»: the head says light with p = 0.55 only; the reader objected (false)
        self.assertEqual([e for e in self.errors(r, 5)], [])

    # ---- the six records of 2026-12-11 (r1211_*) --------------------------------------------------------------------------------
    def test_1211_a_thick_sin_at_075_is_found(self):
        r = self.judge("S001A006W03_missed", (1, 6), "r1211")      # «المستقيم» again: M 0.75 for the sin, R 0.75 for the next unit; a light letter read heavy needs only 0.60
        self.assertIn(("س", "RM"), self.errors(r, 2))

    def test_1211_a_thick_lam_of_salat_is_found(self):
        r = self.judge("S002A003W05_missed", (2, 3), "r1211")      # «الصلاة»: the lam is light
        self.assertIn(("ل", "RM"), self.errors(r, 4))

    def test_1211_a_thin_kha_is_found_although_the_phoneme_head_heard_fa(self):
        r = self.judge("S002A007W01_missed", (2, 7), "r1211")      # «ختم»: the head's own spike says light with 1.0 inside the kha; the phoneme head heard fa
        self.assertIn(("خ", "MR"), self.errors(r, 0))

    def test_1211_the_alif_of_allah_is_not_an_error_when_the_lam_is_heavy(self):
        r = self.judge("S002A007W02_false", (2, 7), "r1211")       # «الله»: M, M, R bunched around the alif; the reader was certain it was right
        self.assertEqual(self.errors(r, 1), [])

    def test_1211_kafaru_is_a_documented_limit(self):
        # «كفروا» with a thick kaf and fa: the head says light for both (R 0.64 / 0.96) - nothing to find
        r = self.judge("S002A006W03_missed", (2, 6), "r1211")
        self.assertEqual(self.errors(r, 2), [])

    # ---- 2026-12-12: the owner's «الحرف الأقل ثقة هو المطلوب رصده» ------------------------------------------------------------------------
    def test_1212_the_least_confident_letter_against_its_partner_is_flagged(self):
        r = self.judge("S001A006W03_missed", (1, 6), "r1212")     # «المستقيم» (the 5th take): sin 7.1 against «ص» (the other consonants 10..99); the tafkheem head says light 0.85
        self.assertIn(("س", "RM"), self.errors(r, 2))
        self.assertEqual(r["words"][2]["tier"], "error")

    def test_the_partner_rule_needs_only_the_phoneme_head(self):
        toks = [{"class": "consonant", "gop": 6.0, "alt": "ص", "tier": "ok"}]
        S._partner_confusion(toks, [S.CID["س"]], [[30, 31]], [0])
        self.assertEqual(toks[0]["tier"], "error")
        self.assertEqual(toks[0]["event"]["alt"], "RM")
        for gop, alt, sym in ((8.0, "ص", "س"), (6.0, "ث", "س"), (6.0, "ق", "ك"), (-3.0, "ك", "ق")):        # above the bar / not the partner / ك ق are not in the rule
            t = [{"class": "consonant", "gop": gop, "alt": alt, "tier": "ok"}]
            S._partner_confusion(t, [S.CID[sym]], [[30, 31]], [0])
            self.assertEqual(t[0]["tier"], "ok", (gop, alt, sym))
        t = [{"class": "consonant", "gop": 1.0, "alt": "س", "tier": "ok"}]
        S._partner_confusion(t, [S.CID["ص"]], [[3, 4]], [0])                                                # inside the first 0.24 s: no verdict
        self.assertEqual(t[0]["tier"], "ok")

    # ---- 0.9.12: a letter heard AS its neighbour ------------------------------------------------------------------------------------
    def test_1213_a_dhal_heard_as_tha_is_an_error(self):
        r = self.judge("S002A051W07_missed", (2, 51), "r1213")     # «ٱتَّخَذْتُمُ»: free decode «sub ث» (the app measured gop 2.1, this machine 6.2) was resolved to ok
        self.assertEqual(r["words"][6]["tier"], "error")
        self.assertEqual([t["sym"] for t in r["words"][6]["tokens"] if t["tier"] == "error"], ["ذ"])

    def test_the_letter_confusion_rule(self):
        mk = lambda free, dec, gop, tier="ok": [{"class": "consonant", "free": free, "decoded": dec, "gop": gop, "tier": tier}]
        for sym, heard, gop, want in (("ذ", "ث", 2.1, "error"), ("ذ", "ز", None, "error"), ("ث", "ذ", 9.0, "error"), ("ذ", "ث", 12.0, "ok"),
                                      ("ذ", "ل", 1.0, "ok"), ("س", "ش", -3.0, "ok"), ("ت", "د", 3.3, "ok")):
            t = mk("sub", heard, gop)
            S._letter_confusion(t, [S.CID[sym]])
            self.assertEqual(t[0]["tier"], want, (sym, heard, gop))
        t = mk("match", "ذ", 1.0)
        S._letter_confusion(t, [S.CID["ذ"]])
        self.assertEqual(t[0]["tier"], "ok")

    def test_the_old_sirat_take_is_a_documented_limit(self):
        # the owner's older «صِرَٰطَ» (note: رققت الصاد): the phoneme head hears ص and ط, the tafkheem head says HEAVY for the sad (M 0.95), ra and alif.
        # Every piece of evidence the model has says the take is heavy, so no verdict is possible without accusing against the model.
        w = wave.open(os.path.join(FX, "S001A007W01_missed.wav"))
        x = np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).astype(np.float32) / 32768
        f = W.finish_window(W.raw_frames(x, 0, W.frame_count(len(x)), self.filt))
        lp, tf = self.sess.run(None, {"mel": f[None]})
        lp50 = lp[0][W.LEAD_FRAMES // 2:].astype(np.float64)
        tk50 = tf[0][W.LEAD_FRAMES // 2:].astype(np.float64)
        r = S.judge_ayah(W.to_25fps(lp50), copy.deepcopy(ayat()[(1, 7)]["words"]), S.Cfg(), lp50=lp50, ayah_end=True, tk50=tk50, tk_lp50=lp50, decisive=True)
        self.assertEqual(self.errors(r, 0), [])


class Units(unittest.TestCase):
    def test_assignment_keeps_the_order_and_lets_a_spike_serve_one_unit(self):
        u = lambda lo, hi: {"lo": lo, "hi": hi, "code": None}
        units = [u(10, 12), u(20, 22), u(30, 32)]
        spikes = [(11, 2, 0.9), (21, 1, 0.9), (31, 2, 0.9)]
        self.assertEqual(S._tk_assign(units, spikes), [0, 1, 2])
        self.assertEqual(S._tk_assign(units, spikes[:2]), [0, 1, None])           # the last unit has no spike
        self.assertEqual(S._tk_assign(units[:2], [(11, 2, 0.9), (12, 1, 0.9), (21, 2, 0.9)]), [0, 2])   # two spikes inside one unit: the nearer-in-order keeps it
        self.assertEqual(S._tk_assign([u(10, 12)], [(80, 2, 0.9)]), [None])       # too far to belong
        # the class tie-breaker: two spikes M, M for units (light, heavy) - the second M belongs to the heavy unit, not to the light one
        lt, hv = dict(u(10, 12), code="R"), dict(u(20, 22), code="M")
        self.assertEqual(S._tk_assign([lt, hv], [(11, 2, 0.9), (21, 1, 0.9)]), [0, 1])

    def test_spikes_are_the_peaks_of_runs_of_one_class(self):
        P = np.zeros((10, 4)); P[:, 0] = 1
        P[2:5, 1] = [0.5, 0.9, 0.6]; P[2:5, 0] = 1 - P[2:5, 1]
        P[6, 2] = 0.95; P[6, 0] = 0.05
        sp = S._tk_spikes(P, P.argmax(1))
        self.assertEqual([(f, c) for f, c, _ in sp], [(3, 1), (6, 2)])


if __name__ == "__main__":
    unittest.main()
