"""Does a short sliding window + cached old frames reproduce the full-audio logits? (real model, 2 recordings)"""
import sys; sys.path.insert(0, __import__('os').path.dirname(__file__))
from noise_gain_robustness import *
HOP = 640  # one model frame = 640 samples (40 ms)

def stitched(x, step_s, ctx_s, margin_s):
    """Live emulation: every step_s run the model on [end-ctx_s-step_s-margin_s, end]; overwrite frames from start+margin on."""
    n = len(x); cache = np.zeros((0, 43)); costs = []
    ends = list(np.arange(step_s, n / 16000, step_s)) + [n / 16000]
    for e in ends:
        end = int(e * 16000)
        start = max(0, (end - int((ctx_s + margin_s) * 16000)) // HOP * HOP)
        t0 = time.time(); L = logits(x[start:end]); costs.append((end - start) / 16000)
        f0 = start // HOP
        if f0 == 0:
            cache = L; continue
        target = min(f0 + int(margin_s * 25), cache.shape[0])
        keep = target                       # seam: nearest frame at/after target where BOTH runs say blank (no token is cut)
        for c in range(target, min(cache.shape[0], f0 + L.shape[0]) - 1):
            if cache[c].argmax() == 0 and L[c - f0].argmax() == 0:
                keep = c; break
        cache = np.vstack([cache[:keep], L[keep - f0:]])
    return cache, costs

def stitched_gstats(x, step_s, ctx_s, margin_s):
    """Same, but the window is normalised with the statistics of ALL audio heard so far (not of the window alone)."""
    n = len(x); cache = np.zeros((0, 43)); costs = []
    LM = F.log_mel(x, mel, win)                 # whole-file log-mel (frame f only depends on samples 160f..160f+400)
    ends = list(np.arange(step_s, n / 16000, step_s)) + [n / 16000]
    for e in ends:
        end = int(e * 16000); nf = 1 + (end - 400) // 160
        if nf < 40: continue
        mu = LM[:nf].mean(0); sd = np.sqrt(LM[:nf].var(0, ddof=1) + 1e-7)
        start = max(0, (end - int((ctx_s + margin_s) * 16000)) // HOP * HOP); f0s = start // 160
        w = (LM[f0s:nf] - mu) / sd
        if len(w) % 2: w = np.vstack([w, np.full((1, 80), 1.0)])
        feats = w.reshape(1, len(w) // 2, 160).astype('float32')
        L = sess.run(None, {'input_features': feats})[0][0].astype(np.float64); costs.append((end - start) / 16000)
        f0 = start // HOP
        if f0 == 0: cache = L; continue
        keep = min(f0 + int(margin_s * 25), cache.shape[0])
        cache = np.vstack([cache[:keep], L[keep - f0:]])
    return cache, costs

def dec(L):
    t, _ = S.greedy_decode(S.log_softmax(L)); return ''.join(S.VOCAB[i] for i in t) if hasattr(S, 'VOCAB') else t

if __name__ == '__main__':
    for n in 'ab':
        x = load(n); full = logits(x); tf, rf = tiers(full)
        print(f'--- rec_{n}: {len(x)/16000:.1f}s  FULL tiers {tf}')
        for step, ctx, mar in [(0.5, 2.0, 1.0), (0.5, 3.0, 1.0), (0.5, 4.0, 1.0), (0.4, 2.0, 0.6)]:
            L, costs = (stitched_gstats if len(sys.argv) > 1 else stitched)(x, step, ctx, mar)
            m = min(len(L), len(full)); agree = (L[:m].argmax(1) == full[:m].argmax(1)).mean()
            t, r = tiers(L)
            print(f'step={step} ctx={ctx} margin={mar}: frames={len(L)}/{len(full)} argmax-agree={agree:.3f} tiers={t} same={t==tf} mean-window={np.mean(costs):.1f}s')
