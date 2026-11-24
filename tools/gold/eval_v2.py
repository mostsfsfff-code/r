"""End-to-end recall of the v2 judge: make the REFERENCE wrong at one event (audio unchanged) and check that the word is flagged.
Also reports false alarms on the original references (certified correct)."""
import sys, collections, copy, json; sys.path.insert(0, '.')
from gold import *
from events import *
from gold_perturb import flat
def run():
    res = collections.defaultdict(lambda: [0, 0, 0])   # kind -> [n, error, flagged(error|doubt)]
    fp = []
    for s, a, path in gold_items():
        x = load(path); L = logits(x); A = ayah(s, a); words = A['words']
        base = S.judge_ayah(L, words)
        fp += [(f'{s}:{a}', w['uthmani'], w['tier']) for w in base['words'] if w['tier'] != 'ok']
        sy, wm = flat(words)
        for (p, q) in runs(sy):
            kind, alts = alternatives_for(sy, p, q)
            if kind == 'madd':
                n = q - p + 1; lo_hi = None
                alts = [(f'len{m}', [sy[p]] * m) for m in sorted({1, n + 4}) if m != n]
            for nm, rep in alts:
                sy2 = apply(sy, p, q, rep)
                if not sy2 or (not rep and kind not in ('vowel', 'qalqala', 'ghunna_ikhfa')): continue
                w2 = copy.deepcopy(words); i = wm[p]
                # rebuild that word's wasl from the perturbed flat sequence
                start = sum(len(w['wasl']) for w in words[:i]); end = start + len(words[i]['wasl'])
                new = ''.join(sy2[start:end + (len(rep) - (q - p + 1))])
                w2[i]['wasl'] = new
                w2[i]['intervals'] = [] if kind == 'madd' else words[i].get('intervals')
                try: r = S.judge_ayah(L, w2)
                except Exception: continue
                if 'words' not in r or not r['words']: continue
                t = r['words'][i]['tier']
                k = res[kind]; k[0] += 1; k[1] += t == 'error'; k[2] += t != 'ok'
    print('FALSE ALARMS on certified-correct references:', fp)
    for kind, (n, e, f) in sorted(res.items()):
        print(f'{kind:15} n={n:4} error-recall={e/n:.2f} flagged-recall(error+doubt)={f/n:.2f}')
    return res, fp
if __name__ == '__main__': run()
