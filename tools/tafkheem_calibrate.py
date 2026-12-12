#!/usr/bin/env python3
"""Calibration report for the tafkheem / tarqeeq decision, from the app's feedback exports.

    python3 tools/tafkheem_calibrate.py rafiq_feedback_20261211-1152.zip [more.zip ...]

For every record (a wav + json written by the "اعتراض" button) it runs the SAME model and the SAME judge as the app (scoring.py) and prints, for the word the reader
objected to: what the phoneme head heard, every spike of the tafkheem head (class, confidence) and the verdict.  The point is to see, per letter, how far the head's numbers are
from the reader's own truth ("المفروض مفخّم / كنت مفخّمه") - those are the numbers the thresholds in scoring.py (TK_STRONG, TK_STRONG_LIGHT, TK_CORR, TK_HOLD ...) are fitted on.
Needs: pip install onnxruntime numpy quran-transcript (the last one only to regenerate labels; the shipped assets/qps_reference.bin already has them)."""
import copy, glob, gzip, json, os, sys, tempfile, wave, zipfile
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path[:0] = [os.path.join(ROOT, "scripts"), os.path.join(ROOT, "tools/frontend_ref"), os.path.join(ROOT, "tools/scoring_ref")]
import scoring as S, whisper_stream as W, tafkheem_head as T, tafkheem_probe as P
import onnxruntime as ort


def main(zips):
    z = np.load(os.path.join(ROOT, "models_src/sifat/tafkheem_head.npz"))
    with open(os.path.join(ROOT, "models_src/tajweed_v2_hafs_int8.onnx"), "rb") as f:
        sess = ort.InferenceSession(T.add_head(f.read(), z["weight"], z["bias"]), providers=["CPUExecutionProvider"])
    filt = np.fromfile(os.path.join(ROOT, "assets/frontend/whisper_mel_filters_201x80.f32"), dtype=np.float32).reshape(201, 80)
    with gzip.open(os.path.join(ROOT, "assets/qps_reference.bin"), "rt", encoding="utf-8") as f:
        ayat = {(a["s"], a["a"]): a for a in json.load(f)["ayat"]}
    for zp in zips:
        tmp = tempfile.mkdtemp()
        zipfile.ZipFile(zp).extractall(tmp)
        for jp in sorted(glob.glob(os.path.join(tmp, "**", "*.json"), recursive=True)):
            if os.path.basename(jp) == "index.json":
                continue
            j = json.load(open(jp, encoding="utf-8"))
            wp = jp[:-5] + ".wav"
            if not os.path.exists(wp):
                continue
            s, a, wn = j["surah"], j["ayah"], j["word_number"]
            w = wave.open(wp)
            x = np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).astype(np.float32) / 32768
            f = W.finish_window(W.raw_frames(x, 0, W.frame_count(len(x)), filt))
            lp, tf = sess.run(None, {"mel": f[None]})
            lp50, tk50 = lp[0][W.LEAD_FRAMES // 2:].astype(np.float64), tf[0][W.LEAD_FRAMES // 2:].astype(np.float64)
            r = S.judge_ayah(W.to_25fps(lp50), copy.deepcopy(ayat[(s, a)]["words"]), S.Cfg(), lp50=lp50, ayah_end=True, tk50=tk50, tk_lp50=lp50, decisive=True)
            st, en = j["audio"]["word_start_s"], j["audio"]["word_end_s"]
            print("=" * 100)
            print(f"{j['word_text']}  {s}:{a} كلمة {wn} | {j['objection']['kind']} | {j['objection']['note']} | الحكم: {r['words'][wn - 1]['tier']}")
            print("  رأس الحروف :", " ".join(f"{S.VOCAB[c]}@{t * 0.02:.2f}" for t, c in P.spikes(lp50) if st - 0.2 <= t * 0.02 <= en + 0.2))
            print("  رأس التفخيم:", " ".join(f"{P.CLASS_CODE[c]}@{t * 0.02:.2f}({np.exp(tk50[t][c]):.2f})" for t, c in P.spikes(tk50) if st - 0.2 <= t * 0.02 <= en + 0.2))
            for t in r["words"][wn - 1]["tokens"]:
                if t.get("tk"):
                    ev = (t.get("event") or {}).get("kind") == "tafkheem"
                    print(f"  {'خطأ ' if ev else 'تلميح'} {t['sym']}: المطلوب {t['tk']['exp']} المسموع {t['tk']['heard']} ثقة الخطأ {t['tk']['conf']} ثقة الصحيح {t['tk']['other']}")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    main(sys.argv[1:])
