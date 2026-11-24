"""Simulates the shipped live path on the real model: 4 s windows stitched (stitch.py), quick path may only say 'ok'.
Reports when each word first turns green, and any word shown green that the full-context verdict says is NOT ok."""
import sys; sys.path.insert(0, __import__('os').path.dirname(__file__))
from noise_gain_robustness import *
import stitch as ST
exp_, wmap, _ = S.build_expected(words)
def simulate(n, step_s=0.5):
    x = load(n); LM = F.log_mel(x, mel, win); T = len(LM)
    full_t, _ = tiers(logits(x)); cache = np.zeros((0, 43)); green = {}; wrong = []
    t_events = []
    for e in np.arange(step_s, len(x) / 16000 + 1e-9, step_s):
        total = min(int(e * 100) - 3, T); fs = ST.window_start(total)
        if total < 40: continue
        L = sess.run(None, {'input_features': F.finish(LM[fs:total]).astype(np.float32)})[0][0].astype(np.float64)
        cache = ST.stitch(cache, L, fs)
        toks, spans = S.greedy_decode(S.log_softmax(cache)); end = S.prefix_end(exp_, toks); res, _ = S.edit_align(exp_[:end], toks)
        last = next((wmap[p] for p in range(end - 1, -1, -1) if res[p][0] != 'del'), -1); com = max(last, 0)
        if com == 0: continue
        lt = next((res[p][1] for p in range(end - 1, -1, -1) if wmap[p] == com - 1 and res[p][1] is not None), -1)
        crop = min(spans[lt][1] + 8, cache.shape[0]) if lt >= 0 else cache.shape[0]
        j = S.judge_ayah(cache[:crop], words[:com])
        if j.get('error'): continue
        for i, w in enumerate(j['words']):
            if w['tier'] == 'ok' and i not in green:
                green[i] = round(e, 1)
                if full_t[i] != 'o': wrong.append((i, full_t[i]))
    return full_t, green, wrong, len(x) / 16000
for n in 'ab':
    ft, g, wrong, dur = simulate(n)
    print(f'rec_{n} ({dur:.1f}s) full-context tiers: {ft}')
    print('  first-green time per word (s of audio):', {i: g.get(i) for i in range(len(words))})
    print('  WORDS SHOWN GREEN THAT THE FULL VERDICT DOES NOT CALL OK:', wrong or 'none')
