#!/usr/bin/env python3
"""Trains the THICKENING head (0.9.16): one linear score per encoder frame, "this light letter is read heavy". The HisnLabs tafkheem head learnt from expert recitations only and says "light"
for a thick meem / lam; the encoder does hear it. Data: test/fixtures/pairs (same word read thick and light) + the owner's objection records (POSITIVE). One reader only.
    pip install onnxruntime numpy scikit-learn && python3 scripts/train_emph_head.py"""
import copy, glob, gzip, json, os, re, sys, wave
import numpy as np
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path[:0] = [os.path.join(ROOT, "scripts"), os.path.join(ROOT, "tools/frontend_ref"), os.path.join(ROOT, "tools/scoring_ref")]
import scoring as S, whisper_stream as W, tafkheem_head as T
TRAIN_LETTERS = "بتثجحدذزسشعفكمنهل"
POSITIVE = {(1, 6, 3, "س"), (2, 16, 11, "ت"), (2, 3, 5, "ل"), (2, 6, 3, "ك"), (2, 6, 3, "ف"), (2, 17, 2, "م"), (2, 17, 5, "ن"), (2, 21, 6, "ل")}
C = 0.03


class Model:
    def __init__(self):
        import onnxruntime as ort
        with open(os.path.join(ROOT, "models_src/tajweed_v2_hafs_int8.onnx"), "rb") as f:
            self.sess = ort.InferenceSession(T.expose_encoder(f.read()), providers=["CPUExecutionProvider"])
        self.filt = np.fromfile(os.path.join(ROOT, "assets/frontend/whisper_mel_filters_201x80.f32"), dtype=np.float32).reshape(201, 80)
        with gzip.open(os.path.join(ROOT, "assets/qps_reference.bin"), "rt", encoding="utf-8") as f:
            self.ayat = {(a["s"], a["a"]): a for a in json.load(f)["ayat"]}

    def units(self, path, words):
        """[(token, word index, letter, feature)]: mean encoder vector over the letter's harakah (over the letter when it has none)."""
        w = wave.open(path)
        x = np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).astype(np.float32) / 32768
        f = W.finish_window(W.raw_frames(x, 0, W.frame_count(len(x)), self.filt))
        lp, hid = self.sess.run(None, {"mel": f[None]})
        hid = hid[0][W.LEAD_FRAMES // 2:]
        exp, wmap, _ = S.build_expected(words)
        lpc = S.log_softmax(W.to_25fps(lp[0][W.LEAD_FRAMES // 2:].astype(np.float64)), S.Cfg().cal["temperature"]["consonant"])
        spans = S.viterbi_spans(lpc, exp)
        out = []
        for p, v, wi, sym in S.emph_units(exp, wmap, TRAIN_LETTERS, words):
            a, b = max(0, 2 * spans[v][0] - 1), min(len(hid), 2 * spans[v][1] + 2)
            if b > a:
                out.append((p, wi, sym, hid[a:b].mean(0)))
        return out


def base(u):
    return "".join(re.findall("[\u0621-\u063A\u0641-\u064A\u0671]", u)).replace("\u0671", "ا").replace("\u0622", "ا")


def dataset(m):
    rows = []                                                          # (recording, ayah, letter, positive, feature, kind)
    for path in sorted(glob.glob(os.path.join(ROOT, "test/fixtures/feedback/*.wav"))):
        k = re.search(r"S(\d+)A(\d+)W(\d+)", os.path.basename(path))
        if not k:
            continue
        s, a = int(k.group(1)), int(k.group(2))
        for p, wi, sym, x in m.units(path, copy.deepcopy(m.ayat[(s, a)]["words"])):
            rows.append((os.path.basename(path), f"{s}:{a}", sym, (s, a, wi + 1, sym) in POSITIVE, x, "natural"))
    with open(os.path.join(ROOT, "test/fixtures/pairs/pairs.json"), encoding="utf-8") as f:
        clips = json.load(f)["clips"]
    for name, clip in clips.items():
        words = []
        for i, (s, a, letters) in enumerate(clip["words"]):
            w = dict(next(x for x in m.ayat[(s, a)]["words"] if base(x["uthmani"]) == base(letters)))
            w["wasl"] = (w.get("waqf") or S.stop_form(w)) if i == len(clip["words"]) - 1 else (w.get("begin") or w["wasl"])
            w["intervals"] = []
            words.append(w)
        for kind in ("thick", "thin"):
            for p, wi, sym, x in m.units(os.path.join(ROOT, "test/fixtures/pairs", clip[kind]), words):
                t = p in clip["target"]
                rows.append((f"pair:{name}:{kind}", "pair", sym, t and kind == "thick", x, f"target-{kind}" if t else "other"))
    return rows


def fit(X, y):
    from sklearn.linear_model import LogisticRegression
    from sklearn.preprocessing import StandardScaler
    sc = StandardScaler().fit(X)
    c = LogisticRegression(C=C, class_weight="balanced", max_iter=4000).fit(sc.transform(X), y)
    return c.coef_[0] / sc.scale_, float(c.intercept_[0] - np.sum(c.coef_[0] * sc.mean_ / sc.scale_))


def main():
    from sklearn.metrics import roc_auc_score
    rows = dataset(Model())
    X = np.stack([r[4] for r in rows]).astype(np.float64)
    y = np.array([r[3] for r in rows])
    rec, let = [r[0] for r in rows], [r[2] for r in rows]
    ayah, kind = np.array([r[1] for r in rows]), np.array([r[5] for r in rows])
    nat = kind == "natural"
    cv = np.zeros(len(rows))
    for g in sorted(set(ayah[nat])):
        te = nat & (ayah == g)
        w, b = fit(X[~te], y[~te])
        cv[te] = X[te] @ w + b
    names = sorted({r.split(":")[1] for r in rec if r.startswith("pair:")})
    ok = 0
    for name in names:
        te = np.array([r.startswith(f"pair:{name}:") for r in rec])
        w, b = fit(X[~te], y[~te])
        z = X @ w + b
        ok += int(z[te & (kind == "target-thick")].mean() > z[te & (kind == "target-thin")].mean())
    w, b = fit(X, y)
    final = X @ w + b
    idx = [i for i in range(len(rows)) if nat[i] and let[i] in S.EMPH_LETTERS]
    med = lambda z: {l: float(np.median([z[i] for i in idx if let[i] == l and not y[i]])) for l in S.EMPH_LETTERS}
    cm = med(cv)
    rel = np.array(S.emph_relative([cv[i] for i in idx], [let[i] for i in idx], cm, [rec[i] for i in idx]))
    yy = y[idx]
    out = {"letters": S.EMPH_LETTERS, "threshold_error": round(float(np.quantile(rel[~yy], 0.98)), 3), "threshold_doubt": round(float(np.quantile(rel[~yy], 0.95)), 3),
           "global_median": {k: round(v, 3) for k, v in med(final).items()}}
    out["validation"] = {"units": len(rows), "positives": int(y.sum()), "scored_units": len(idx), "scored_positives": int(yy.sum()), "auc_leave_one_ayah_out": round(float(roc_auc_score(yy, rel)), 3),
                         "recall_at_2pct_false": round(float(np.mean(rel[yy] > out["threshold_error"])), 2), "held_out_pairs": f"{ok}/{len(names)}"}
    np.savez(os.path.join(ROOT, "models_src/sifat/emph_head.npz"), weight=w.astype(np.float32), bias=np.float32(b))
    with open(os.path.join(ROOT, "models_src/sifat/emph_head.json"), "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, indent=1)
    print(json.dumps(out, ensure_ascii=False))


if __name__ == "__main__":
    main()
