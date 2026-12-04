"""0.7.3 — izhar halqi, from an owner objection (feedback S022A011W08, kind 'missed'): in «فَإِنْ أَصَابَهُ» the sukun noon before the hamza must be heard
plainly; the owner hid it (ikhfa) and the app said nothing. A sukun noon (NOT tanween) followed by a throat letter ء ه ع ح غ خ is an error when its peak
posterior is below IZHAR_PRESENCE; the correct recordings of the gold set all peak >= 0.999 there."""
import copy, gzip, json, os, sys, unittest, wave
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path[:0] = [os.path.join(ROOT, "tools/frontend_ref"), os.path.join(ROOT, "tools/scoring_ref"), os.path.join(ROOT, "tools/gold")]
import scoring as S, whisper_stream as W

MODEL = os.path.join(ROOT, "models_src", "tajweed_v2_hafs_int8.onnx")
WAV = os.path.join(ROOT, "test", "fixtures", "feedback", "S022A011W08_missed.wav")
NPZ = os.path.join(ROOT, "tools/gold/new_gold_logits.npz")
META = os.path.join(ROOT, "tools/gold/new_gold_meta.json")


def src(p):
    with open(os.path.join(ROOT, p), encoding="utf-8") as f:
        return f.read()


def ayat():
    return {(a["s"], a["a"]): a for a in json.load(gzip.open(os.path.join(ROOT, "assets/qps_reference.bin"), "rt"))["ayat"]}


class IzharPresence(unittest.TestCase):
    def test_dart_mirrors_the_rule(self):
        d = src("lib/core/audio_engine/scoring/scoring_engine.dart")
        for needle in ("const Set<String> _izharHalq = <String>{'ء', 'ه', 'ع', 'ح', 'غ', 'خ'};", "const double _izharPresence = 0.5;",
                       "!tanweenWords.contains(rec.word)", "..eventAlt = 'absent';", "tanweenWords: tanweenWords"):
            self.assertIn(needle, d)
        self.assertEqual((S.IZHAR_PRESENCE, "".join(sorted(S.IZHAR_HALQ))), (0.5, "".join(sorted("ءهعحغخ"))))
        self.assertIn("'absent' => 'لم تُظهر النون الساكنة", src("lib/features/memorize_engine/issue_builder.dart"))

    @unittest.skipUnless(os.path.exists(MODEL), "model not present")
    def test_the_hidden_noon_of_fa_in_is_an_error(self):
        import onnxruntime as ort
        filt = np.fromfile(os.path.join(ROOT, "assets/frontend/whisper_mel_filters_201x80.f32"), dtype=np.float32).reshape(201, 80)
        w = wave.open(WAV)
        x = np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).astype(np.float32) / 32768
        f = W.finish_window(W.raw_frames(x, 0, W.frame_count(len(x)), filt))
        lp50 = ort.InferenceSession(MODEL, providers=["CPUExecutionProvider"]).run(None, {"mel": f[None]})[0][0].astype(np.float64)[W.LEAD_FRAMES // 2:]
        r = S.judge_ayah(W.to_25fps(lp50), ayat()[(22, 11)]["words"], S.Cfg(), lp50=lp50, ayah_end=True)
        word = r["words"][7]                                    # فَإِنْ
        self.assertEqual(word["tier"], "error")
        noon = next(t for t in word["tokens"] if t["sym"] == "ن")
        self.assertEqual((noon["tier"], noon["event"]["kind"], noon["event"]["alt"]), ("error", "nasal_plain", "absent"))

    @unittest.skipUnless(os.path.exists(NPZ), "gold logits missing")
    def test_no_correct_izhar_noon_is_flagged_and_tanween_is_left_alone(self):
        z, meta, A = np.load(NPZ), json.load(open(META, encoding="utf-8")), ayat()
        seen = 0
        for tag in ("a", "b"):
            for k, m in meta["correct"].items():
                ws = [w for a in range(m["a0"], m["a1"] + 1) for w in copy.deepcopy(A[(m["s"], a)]["words"])]
                r = S.judge_ayah(z[f"{tag}_{k}"].astype(float), ws, lp50=z[f"{tag}50_{k}"].astype(float))
                for w in r["words"]:
                    for t in w["tokens"]:
                        ev = t.get("event") or {}
                        if ev.get("alt") == "absent" and ev.get("kind") == "nasal_plain":
                            seen += 1
        self.assertEqual(seen, 0)


if __name__ == "__main__":
    unittest.main()
