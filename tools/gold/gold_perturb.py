"""Reference-perturbation test on the gold (100% correct) recitations.
Positive case: the ORIGINAL reference. Negative case: the reference made wrong at ONE event (the audio is unchanged, so
the audio now disagrees with the reference exactly as a student's mistake would). For every event kind we measure how well
the local CTC likelihood margin separates the two."""
import sys, math, json, collections; sys.path.insert(0, __import__('os').path.dirname(__file__))
from gold import *
from events import *
K, W = 3, 10

def flat(words):
    sy, wm = [], []
    for i, w in enumerate(words):
        for ch in w['wasl']: sy.append(ch); wm.append(i)
    return sy, wm

def ids(sy): return [S.CID[c] for c in sy]

def margin(lp, sy, p, q, alts, spans):
    """min over alts of NLL(alt) - NLL(canon) on a local window (>0: canon fits better). Also the best alt name."""
    a, b = max(0, p - K), min(len(sy), q + 1 + K)
    lo = max(0, spans[a][0] - W); hi = min(lp.shape[0], spans[b - 1][1] + W)
    seg = lp[lo:hi]
    canon = S.ctc_nll(seg, ids(sy[a:b]))
    best, name = math.inf, None
    for nm, rep in alts:
        local = sy[a:p] + list(rep) + sy[q + 1:b]
        v = S.ctc_nll(seg, ids(local)) if local else S.ctc_nll(seg, [])
        if v - canon < best: best, name = v - canon, nm
    return best, name

def collect(max_per_kind=None):
    pos = collections.defaultdict(list); neg = collections.defaultdict(list)
    for s, a, path in gold_items():
        x = load(path); L = logits(x); lp = S.log_softmax(L, 1.0); A = ayah(s, a)
        sy, wm = flat(A['words'])
        spans = S.viterbi_spans(lp, ids(sy))
        for (p, q) in runs(sy):
            kind, alts = event_kind(sy, p, q), None
            kind, alts = alternatives_for(sy, p, q)
            if not alts: continue
            m, nm = margin(lp, sy, p, q, alts, spans)
            pos[kind].append((m, f'{s}:{a}', p, nm))
            # one negative per alternative: the reference is made wrong, the audio stays
            for nm2, rep in alts:
                sy2 = apply(sy, p, q, rep)
                sp2 = S.viterbi_spans(lp, ids(sy2))
                if sp2 is None: continue
                p2, q2 = p, p + len(rep) - 1
                if not rep:  # deletion: judge the neighbourhood (the event vanished from the reference)
                    continue
                kind2, alts2 = alternatives_for(sy2, p2, q2)
                if not alts2: continue
                m2, _ = margin(lp, sy2, p2, q2, alts2, sp2)
                neg[kind2].append((m2, f'{s}:{a}', p, f'{kind}->{nm2}'))
        # student OMITS qalqala: the reference demands it after a qalqala letter that the audio pronounced plainly
        for i in range(len(sy) - 1):
            if sy[i] in 'قطبجد' and sy[i + 1] in HARAKAT:
                sy2 = sy[:i + 1] + ['ڇ'] + sy[i + 1:]
                sp2 = S.viterbi_spans(lp, ids(sy2))
                if sp2 is None: continue
                kind2, alts2 = alternatives_for(sy2, i + 1, i + 1)
                m2, _ = margin(lp, sy2, i + 1, i + 1, alts2, sp2)
                neg['qalqala'].append((m2, f'{s}:{a}', i, 'omitted'))
    return pos, neg

def auc(pv, nv):
    if not pv or not nv: return float('nan')
    return sum((p > n) + 0.5 * (p == n) for p in pv for n in nv) / (len(pv) * len(nv))

if __name__ == '__main__':
    pos, neg = collect()
    print(f"{'kind':16}{'#ok':>5}{'#wrong':>8}{'AUC':>7}   margin(ok) median / p5      margin(wrong) median / p95")
    for k in sorted(set(pos) | set(neg)):
        pv = [m for m, *_ in pos[k]]; nv = [m for m, *_ in neg[k]]
        import numpy as np
        print(f"{k:16}{len(pv):>5}{len(nv):>8}{auc(pv, nv):>7.2f}   {np.median(pv) if pv else float('nan'):7.1f} / {np.percentile(pv,5) if pv else float('nan'):7.1f}        {np.median(nv) if nv else float('nan'):7.1f} / {np.percentile(nv,95) if nv else float('nan'):7.1f}")
    json.dump({'pos': {k: v for k, v in pos.items()}, 'neg': {k: v for k, v in neg.items()}}, open('/tmp/gold_margins.json', 'w'), ensure_ascii=False)
