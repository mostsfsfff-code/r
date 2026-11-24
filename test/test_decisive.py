"""decisive=True: no doubt tier at word level; hard errors untouched."""
import sys, json, copy, numpy as np, pathlib
sys.path[:0] = ['tools/gold', 'tools/scoring_ref']
import scoring as S
from gold import ayah

def test_decisive_removes_doubt_keeps_error():
    z = np.load('tools/gold/new_gold_logits.npz'); m = json.load(open('tools/gold/new_gold_meta.json'))
    nd = ne_a = ne_b = 0
    for k, mm in m['correct'].items():
        ws = [x for a in range(mm['a0'], mm['a1'] + 1) for x in copy.deepcopy(ayah(mm['s'], a)['words'])]
        a = S.judge_ayah(z[f'b_{k}'].astype(np.float64), ws, lp50=z[f'b50_{k}'].astype(np.float64))
        b = S.judge_ayah(z[f'b_{k}'].astype(np.float64), copy.deepcopy(ws), lp50=z[f'b50_{k}'].astype(np.float64), decisive=True)
        nd += sum(w['tier'] == 'doubt' for w in b['words'])
        ne_a += sum(w['tier'] == 'error' for w in a['words']); ne_b += sum(w['tier'] == 'error' for w in b['words'])
    assert nd == 0 and ne_a == ne_b
