"""0.9.15 — the five objection records of 2026-12-17 (build 0.9.14+50): a ghunna held 2.4 s, a thick noon, an alif contradicting its heavy carrier, and the limits that stay."""
import copy, gzip, json, os, sys, unittest, wave
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path[:0] = [os.path.join(ROOT, "scripts"), os.path.join(ROOT, "tools/frontend_ref"), os.path.join(ROOT, "tools/scoring_ref")]
import scoring as S, whisper_stream as W, tafkheem_head as T

MODEL = os.path.join(ROOT, "models_src", "tajweed_v2_hafs_int8.onnx")
HEAD = os.path.join(ROOT, "models_src", "sifat", "tafkheem_head.npz")
FX = os.path.join(ROOT, "test", "fixtures", "feedback")
DART = open(os.path.join(ROOT, "lib/core/audio_engine/scoring/scoring_engine.dart"), encoding="utf-8").read()


def reference():
    with gzip.open(os.path.join(ROOT, "assets/qps_reference.bin"), "rt", encoding="utf-8") as f:
        return {(a["s"], a["a"]): a for a in json.load(f)["ayat"]}


@unittest.skipUnless(os.path.exists(MODEL) and os.path.exists(HEAD), "model or head weights missing")
class Records(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        import onnxruntime as ort
        z = np.load(HEAD)
        with open(MODEL, "rb") as f:
            cls.sess = ort.InferenceSession(T.add_head(f.read(), z["weight"], z["bias"]), providers=["CPUExecutionProvider"])
        cls.filt = np.fromfile(os.path.join(ROOT, "assets/frontend/whisper_mel_filters_201x80.f32"), dtype=np.float32).reshape(201, 80)
        cls.ref = reference()

    def judge(self, name, key):
        w = wave.open(os.path.join(FX, f"r1217_{name}.wav"))
        x = np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).astype(np.float32) / 32768
        f = W.finish_window(W.raw_frames(x, 0, W.frame_count(len(x)), self.filt))
        lp, tf = self.sess.run(None, {"mel": f[None]})
        lp50 = lp[0][W.LEAD_FRAMES // 2:].astype(np.float64)
        tk50 = tf[0][W.LEAD_FRAMES // 2:].astype(np.float64)
        return S.judge_ayah(W.to_25fps(lp50), copy.deepcopy(self.ref[key]["words"]), S.Cfg(), lp50=lp50, ayah_end=True, tk50=tk50, tk_lp50=lp50, decisive=True)

    def test_a_ghunna_held_far_too_long_is_an_error(self):
        r = self.judge("S002A021W02_missed", (2, 21))                      # «ٱلنَّاسُ»: the nasal lasted 2.4 s, the model still emitted its usual four noons
        w = r["words"][1]
        self.assertEqual(w["tier"], "error")
        ev = [t["event"] for t in w["tokens"] if t["tier"] == "error"]
        self.assertEqual([(e["kind"], e["alt"]) for e in ev], [("ghunna_shadda", "long")])
        self.assertGreater(ev[0]["ratio"], S.GHUNNA_ERROR_RATIO)

    def test_a_thick_noon_with_nothing_against_it_is_found(self):
        r = self.judge("S002A017W05_missed", (2, 17))                      # «نَارࣰا»: M 0.75 and no light spike in the unit
        self.assertEqual(r["words"][4]["tier"], "error")
        self.assertEqual([(t["sym"], t["event"]["alt"]) for t in r["words"][4]["tokens"] if t["tier"] == "error" and t.get("event", {}).get("kind") == "tafkheem"], [("ن", "RM")])

    def test_the_documented_limits_the_heads_hear_light_for_a_thick_meem_and_lam(self):
        # «كَمَثَلِ» (thick meem) and «خَلَقَكُمْ» (thick lam): the tafkheem head says R 1.00 for both and the phoneme head hears plain م / ل.
        # Tried and rejected on this data: the F2 of the next vowel (no separation) and a classifier on the encoder vectors (leave-one-ayah-out AUC 0.37..0.40).
        self.assertEqual(self.judge("S002A017W02_missed", (2, 17))["words"][1]["tier"], "ok")
        self.assertEqual(self.judge("S002A021W06_missed", (2, 21))["words"][5]["tier"], "ok")


class Rules(unittest.TestCase):
    def test_the_ghunna_ratio_constants(self):
        self.assertEqual((S.GHUNNA_TEMPO_FLOOR, S.GHUNNA_DOUBT_RATIO, S.GHUNNA_ERROR_RATIO), (5.0, 9.0, 12.0))      # expert clips reach 8.8 (2 counts = 2.0)

    def test_the_carrier_rule_holds_an_alif_whose_heavy_letter_sounds_heavy(self):
        # unit 0: a heavy letter with an M spike 1.0; unit 1: its alif with only an R spike 1.0 inside it -> doubt, not error
        toks = [{"class": "consonant", "tier": "ok", "sym": "ض"}, {"class": "madd", "tier": "ok", "sym": "ا"}]
        exp = [S.CID["ض"], S.CID["ا"]]
        spans = [[20, 24], [24, 36]]
        wmap = [0, 0]
        words = [{"wasl": "ضا", "tk": None}]
        P = np.zeros((200, 4)); P[:, 0] = 1.0
        P[44, :] = [0, 1, 0, 0]       # the carrier: M at frame 44 (50 fps)
        P[60, :] = [0, 0, 1, 0]       # the alif: R at frame 60
        lp50 = np.full((200, S.NV if hasattr(S, "NV") else 43), -20.0); lp50[:, 0] = -0.01
        lp50[44, 0] = -20; lp50[44, S.CID["ض"]] = -0.01
        lp50[60, 0] = -20; lp50[60, S.CID["ا"]] = -0.01
        S._tafkheem_notes(toks, exp, spans, wmap, [{"wasl": "ضا", "uthmani": "ضا"}], np.log(np.maximum(P, 1e-9)), lp50)
        self.assertEqual(toks[1]["tier"], "doubt")

    def test_dart_mirrors_the_rules(self):
        for needle in ("const double _ghunnaTempoFloor = 5.0;", "if (rules && kind == 'ghunna_shadda' && tempo != null && q + 1 < exp.length) {",
                       "final double r = (spans[q + 1][0] - spans[p][0]) / math.max(tempo, _ghunnaTempoFloor) * 2.0;", "..eventAlt = 'long'",
                       "if (kc >= 0 && spikes[kc].cls == 1 && spikes[kc].prob >= _tkCarrierOk) {"):
            self.assertIn(needle, DART)
        py = open(os.path.join(ROOT, "tools/scoring_ref/scoring.py"), encoding="utf-8").read()
        for needle in ('if rules and kind == "ghunna_shadda" and tempo is not None and q + 1 < len(syms):', "/ max(tempo, GHUNNA_TEMPO_FLOOR) * 2.0",
                       "if kc is not None and spikes[kc][1] == 1 and spikes[kc][2] >= TK_CARRIER_OK:"):
            self.assertIn(needle, py)


if __name__ == "__main__":
    unittest.main()
