"""Bounded-cost chunked inference (the candidate replacement for re-running the model over the whole ayah).
Every chunk of C seconds is decoded ONCE from a window [start-L, start+C+R]; only its centre C seconds of logits are kept.
Cost per audio second = (L+C+R)/C * 0.07..0.1 s  (constant, independent of the ayah length), latency >= R + window cost.
Front-end: 'online' = cumulative mean/var of everything heard so far + a prior from OTHER recordings (leave-one-out);
           'win'    = per-window stats (stateless).
Usage: python chunked_stream.py L C R online|win   (needs MUAALEM_ONNX and tools/gold/gold.py helpers)"""
import os, sys, json, time, glob, pickle
import numpy as np
sys.path[:0] = [os.path.join(os.path.dirname(os.path.abspath(__file__)), "../gold")]
from gold import *   # F, S, mel, win, sess, load, logits, ayah

HOP = 640


def prior_stats(skip_lm, all_lm):
    n = 0; s1 = 0; s2 = 0
    for k, lm in all_lm.items():
        if k == skip_lm: continue
        n += len(lm); s1 = s1 + lm.sum(0); s2 = s2 + (lm ** 2).sum(0)
    mu = s1 / n
    return mu, s2 / n - mu ** 2


def norm_online(lm_slice_end, lm, prior, n0):
    n = lm_slice_end
    c1 = lm[:n].sum(0); c2 = (lm[:n] ** 2).sum(0)
    mu_p, var_p = prior
    m = (c1 + n0 * mu_p) / (n + n0)
    v = (c2 + n0 * (var_p + mu_p ** 2)) / (n + n0) - m ** 2
    return m, np.sqrt(v * (n + n0) / (n + n0 - 1) + 1e-7)


def run_window(feat):
    if len(feat) % 2: feat = np.vstack([feat, np.full((1, 80), 1.0)])
    f = feat.reshape(1, len(feat) // 2, 160).astype("float32")
    return sess().run(None, {"input_features": f})[0][0].astype(np.float64)


def chunked(x, lm, L, C, R, mode, prior=None, n0=300):
    n = len(x); nmel = 1 + (n - 400) // 160
    total_frames = ((nmel + 1) // 2 + 1) // 2
    out = []; cost = 0.0; nwin = 0
    cf = int(round(C * 25)); k = 0
    while k * cf < total_frames:
        a = k * cf                                   # first committed frame (global)
        b = min(total_frames, a + cf)
        start_fr = max(0, a - int(round(L * 25)))    # window start frame (global), multiple of HOP by construction
        end_mel = min(nmel, (b + int(round(R * 25))) * 4)   # audio available at decision time
        s_mel = start_fr * 4
        if mode == "online":
            m, sd = norm_online(end_mel, lm, prior, n0)
            feat = (lm[s_mel:end_mel] - m) / sd
        else:
            w = lm[s_mel:end_mel]; feat = (w - w.mean(0)) / np.sqrt(w.var(0, ddof=1) + 1e-7)
        Lg = run_window(feat)
        out.append(Lg[a - start_fr:b - start_fr]); cost += (end_mel - s_mel) / 100; nwin += 1; k += 1
    return np.vstack(out)[:total_frames], cost


