"""Generates test/fixtures/scoring_golden.json (consumed by the Dart port tests and by test_scoring_ref.py)."""
import gzip, json, os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import scoring as S
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
rng = np.random.default_rng(11)
cases = []
for k in range(6):  # small CTC cases: nll + viterbi spans + edit alignment
    T, V = 9 + k, 6
    lg = rng.standard_normal((T, V)); lp = S.log_softmax(lg)
    seq = [int(x) for x in rng.integers(1, V, size=3 + k % 3)]
    sp = S.viterbi_spans(lp, seq)
    cases.append({"logits": np.round(lg, 6).tolist(), "seq": seq, "nll": round(S.ctc_nll(lp, seq), 6),
                  "spans": [list(x) for x in sp] if sp else None})
edit = []
for _ in range(6):
    a = [int(x) for x in rng.integers(1, 5, size=7)]; b = [int(x) for x in rng.integers(1, 5, size=6)]
    r, i = S.edit_align(a, b)
    edit.append({"exp": a, "dec": b, "align": [list(x) for x in r], "ins": {str(k): v for k, v in i.items()}})
prefix = []
for k in range(8):
    a = [int(x) for x in rng.integers(1, 6, size=14)]
    cut = int(rng.integers(0, 15))
    b = list(a[:cut])
    if b and k % 2 == 0:
        b[int(rng.integers(0, len(b)))] = int(rng.integers(1, 6))
    if b and k % 3 == 0:
        b.pop(len(b) // 2)
    prefix.append({"exp": a, "dec": b, "end": S.prefix_end(a, b)})
import quality as Q
quality = []
for k in range(4):
    fr = rng.normal(5 + 2 * k, 1 + k, size=(60 + 17 * k, 80)).astype(np.float32)
    quality.append({"frames": fr.shape[0], "raw": np.round(fr, 5).ravel().tolist(), "snr": round(Q.snr_proxy_db(np.round(fr, 5)), 6)})
ref = json.load(gzip.open(os.path.join(ROOT, "assets/qps_reference.bin"), "rt"))["ayat"]
words = next(a for a in ref if (a["s"], a["a"]) == (103, 3))["words"]
fx = json.load(gzip.open(os.path.join(ROOT, "test/fixtures/regression_103_3_logits.json.gz"), "rt"))
reg = {}
for rec in ("rec_a", "rec_b"):
    lg = np.array(fx[rec], dtype="float32")
    for lvl in ("strict", "balanced", "maximum"):
        r = S.judge_ayah(lg, words, S.Cfg(level=lvl))
        reg[f"{rec}/{lvl}"] = {"decoded": r["decoded"], "tiers": [w["tier"] for w in r["words"]],
                               "weakest_gop": [None if w["weakest"] is None else w["weakest"]["gop"] for w in r["words"]]}
json.dump({"calibration_status": S.DEFAULT_CALIBRATION["calibration_status"], "ctc": cases, "edit": edit, "prefix": prefix, "quality": quality, "regression": reg},
          open(os.path.join(ROOT, "test/fixtures/scoring_golden.json"), "w"), ensure_ascii=False, indent=1)
print("ok", list(reg))

# ---- stream accumulator golden ----
import stream_frames as SF
rng2 = np.random.default_rng(21)
acc = SF.FrameAccumulator(6, 3, 4)
wins = []
for w in range(5):
    start = w * 4
    lg = rng2.standard_normal((10, 6)); lp = S.log_softmax(lg)
    acc.add_window(lp, start, at_ayah_start=(w == 0), last=(w == 4))
    wins.append({"start": start, "start_flag": w == 0, "last": w == 4, "logits": np.round(lg, 6).tolist(),
                 "final_upto": acc.final_upto})
upto = acc.known_upto()
# the golden must use the same rounded logits the test will feed back
acc2 = SF.FrameAccumulator(6, 3, 4)
for w in wins:
    acc2.add_window(S.log_softmax(np.array(w["logits"])), w["start"], w["start_flag"], w["last"])
stream = {"v": 6, "left_margin": 3, "lag": 4, "windows": wins, "known_upto": acc2.known_upto(),
          "frames": {str(a): np.round(acc2.frame(a), 6).tolist() for a in (0, 5, 12, 21, 25)}}
g = json.load(open(os.path.join(ROOT, "test/fixtures/scoring_golden.json")))
g["stream"] = stream
json.dump(g, open(os.path.join(ROOT, "test/fixtures/scoring_golden.json"), "w"), ensure_ascii=False, indent=1)
print("stream ok", stream["known_upto"], [w["final_upto"] for w in wins])

# ---- 50 fps evidence golden (decoded madd counts + presence of qalqala/ghunna/mim sounds) ----
meta = json.load(open(os.path.join(ROOT, "tools/gold/new_gold_meta.json"), encoding="utf-8"))
z = np.load(os.path.join(ROOT, "tools/gold/new_gold_logits.npz"))
counts = []
def add_case(name, key, s_, a_, partial=None):
    ws = next(a for a in ref if (a["s"], a["a"]) == (s_, a_))["words"]
    if partial: ws = ws[:partial]
    lg = np.round(z["a_" + key].astype("float64"), 4); l50 = np.round(z["a50_" + key].astype("float64"), 4)
    r = S.judge_ayah(lg, ws, S.Cfg(), lp50=l50)
    counts.append({"name": name, "s": s_, "a": a_, "partial": partial or 0, "frames": int(lg.shape[0]), "frames50": int(l50.shape[0]),
                   "logits": lg.tolist(), "lp50": l50.tolist(), "tiers": [w["tier"] for w in r["words"]]})
for k, m in meta["wrong"].items():
    if m["item"] in ("1", "15", "16", "v9v"):
        add_case("wrong#" + m["item"], k, m["s"], m["a"], m["partial_words"])
m0 = next((k, m) for k, m in meta["correct"].items() if m["a0"] == m["a1"] and m["s"] in (104, 105, 108))
add_case("correct " + m0[1]["src"], m0[0], m0[1]["s"], m0[1]["a0"])
g = json.load(open(os.path.join(ROOT, "test/fixtures/scoring_golden.json")))
g["counts"] = counts
json.dump(g, open(os.path.join(ROOT, "test/fixtures/scoring_golden.json"), "w"), ensure_ascii=False)
print("counts ok", [(c["name"], c["tiers"]) for c in counts])
