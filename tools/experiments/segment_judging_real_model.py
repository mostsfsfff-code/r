"""Can SHORT SEGMENTS (a few words + pre/post roll) be judged on their own with the same verdicts as the whole ayah?
If yes, live cost per step is constant (independent of ayah length). Real model, 2 recordings."""
import sys; sys.path.insert(0, __import__('os').path.dirname(__file__))
from noise_gain_robustness import *
HOP = 640
def word_frames(full):
    exp_, wmap, _ = S.build_expected(words)
    sp = S.viterbi_spans(S.log_softmax(full), exp_)
    out = []
    for i in range(len(words)):
        ps = [p for p in range(len(exp_)) if wmap[p] == i]
        out.append((sp[ps[0]][0], sp[ps[-1]][1]))
    return out
def seg_tiers(x, wf, n, pre, post):
    res = []; T = int(len(x) // HOP)
    for a in range(0, len(words), n):
        b = min(a + n, len(words))
        f0 = max(0, int(wf[a][0] - pre * 25)); f1 = min(T, int(wf[b - 1][1] + post * 25) + 1)
        L = logits(x[f0 * HOP: f1 * HOP])
        r = S.judge_ayah(L, words[a:b])
        res.append(''.join('?' if r.get('error') else w['tier'][0] for w in r['words']) if not r.get('error') else '?' * (b - a))
    return ''.join(res)
if __name__ == '__main__':
    for nme in 'ab':
        x = load(nme); full = logits(x); tf, _ = tiers(full); wf = word_frames(full)
        print(f'--- rec_{nme} {len(x)/16000:.1f}s words={len(words)} FULL {tf}')
        for n, pre, post in [(1, .4, .4), (2, .4, .4), (2, .6, .6), (3, .4, .4), (3, .6, .6), (4, .6, .6), (6, .6, .6)]:
            t = seg_tiers(x, wf, n, pre, post)
            avg = np.mean([(wf[min(a + n, len(words)) - 1][1] - wf[a][0]) / 25 + pre + post for a in range(0, len(words), n)])
            print(f'seg={n}w pre={pre} post={post}: {t}  same={t==tf}  mean-window={avg:.1f}s')
