"""Streaming front-end test: causal (cumulative) mean/variance normalisation + a prior instead of whole-utterance statistics.
(1) full run with online features vs the standard per-utterance baseline; (2) sliding windows over the SAME online features."""
import sys; sys.path.insert(0, __import__('os').path.dirname(__file__))
from noise_gain_robustness import *
HOP = 640
def online_feats(lm, prior, n0):
    mu_p, var_p = prior
    n = np.arange(1, len(lm) + 1)[:, None]
    c1 = np.cumsum(lm, 0); c2 = np.cumsum(lm ** 2, 0)
    m = (c1 + n0 * mu_p) / (n + n0)
    v = (c2 + n0 * (var_p + mu_p ** 2)) / (n + n0) - m ** 2
    return (lm - m) / np.sqrt(v * (n + n0) / (n + n0 - 1) + 1e-7)
def stack(f):
    if len(f) % 2: f = np.vstack([f, np.full((1, 80), 1.0)])
    return f.reshape(1, len(f) // 2, 160).astype('float32')
def run(f): return sess.run(None, {'input_features': stack(f)})[0][0].astype(np.float64)
def stats(x):
    lm = F.log_mel(x, mel, win); return lm.mean(0), lm.var(0)
if __name__ == '__main__':
    X = {n: load(n) for n in 'ab'}; LM = {n: F.log_mel(X[n], mel, win) for n in 'ab'}
    for n in 'ab':
        other = 'b' if n == 'a' else 'a'                       # prior from the OTHER recording (no peeking)
        prior = stats(X[other]); base = logits(X[n]); tb, _ = tiers(base)
        print(f'--- rec_{n}: baseline per-utterance tiers {tb}')
        for n0 in (100, 300):
            f = online_feats(LM[n], prior, n0); L = run(f); t, _ = tiers(L)
            m = min(len(L), len(base)); ag = (L[:m].argmax(1) == base[:m].argmax(1)).mean()
            print(f'  online n0={n0}: full-run tiers {t} same={t==tb} argmax-agree-vs-baseline={ag:.3f}')
            for ctx_s, step_s in ((3, .5), (5, .5)):          # sliding windows over the same online features
                cache = None; T = len(f)
                for e in np.arange(step_s, T / 100 + 1e-9, step_s):
                    end = int(e * 100); end = min(end, T)
                    start = max(0, (end - int((ctx_s + step_s) * 100)) // 4 * 4)
                    L2 = run(f[start:end]); f0 = start // 4
                    keep = f0 + int(1.0 * 25) if f0 else 0
                    cache = L2 if cache is None or not f0 else np.vstack([cache[:min(keep, len(cache))], L2[min(keep, len(cache)) - f0:]])
                tw, _ = tiers(cache); ag2 = (cache[:len(L)].argmax(1) == L[:len(cache)].argmax(1)).mean()
                print(f'     windows ctx={ctx_s}s step={step_s}s: tiers {tw} same-as-online-full={tw==t} same-as-baseline={tw==tb} argmax-agree-vs-online-full={ag2:.3f}')
