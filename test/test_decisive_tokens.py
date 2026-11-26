"""0.9.2 decisive policy at TOKEN level + the carrier letter of vowel tokens (mirror: resolveDoubts / _carrierOf in scoring_engine.dart)."""
import sys, json, copy, gzip, numpy as np
sys.path[:0] = ['tools/scoring_ref']
import scoring as S

Q = json.load(gzip.open('assets/qps_reference.bin', 'rt'))['ayat']
IDX = {(a['s'], a['a']): a for a in Q}
Z = np.load('tools/gold/new_gold_logits.npz')
M = json.load(open('tools/gold/new_gold_meta.json'))


def _words(mm):
    return [x for a in range(mm['a0'], mm['a1'] + 1) for x in copy.deepcopy(IDX[(mm['s'], a)]['words'])]


def _judge(k, lv, **kw):
    return S.judge_ayah(Z[f'{lv}_{k}'].astype(np.float64), _words(M['correct'][k]), lp50=Z[f'{lv}50_{k}'].astype(np.float64), **kw)


def test_no_doubt_token_survives_and_errors_are_untouched():
    for k in M['correct']:
        for lv in 'ab':
            a, b = _judge(k, lv), _judge(k, lv, decisive=True)
            for wa, wb in zip(a['words'], b['words']):
                assert all(t['tier'] != 'doubt' for t in wb['tokens'])
                assert wb['tier'] in ('ok', 'error')
                assert [t['tier'] == 'error' for t in wa['tokens']] == [t['tier'] == 'error' for t in wb['tokens']]


def test_every_resolved_doubt_is_recorded():
    n = 0
    for k in M['correct']:
        a, b = _judge(k, 'b'), _judge(k, 'b', decisive=True)
        was = sum(t['tier'] == 'doubt' for w in a['words'] for t in w['tokens'])
        got = sum(t.get('resolved') == 'doubt' for w in b['words'] for t in w['tokens'])
        assert was == got
        n += was
    assert n > 0  # the gold set really contains doubts to resolve


def test_vowel_tokens_carry_their_letter():
    r = _judge('c07', 'b')
    vs = [t for w in r['words'] for t in w['tokens'] if t['class'] == 'vowel']
    assert vs and all(t['carrier'] is not None for t in vs)
    assert vs[0]['carrier'] == 'ء'   # إِذَا: the first kasra sits on the hamza
    assert all(S.token_class(t['carrier']) in ('consonant', 'ghunna') for t in vs)


def test_carrier_never_crosses_a_word_boundary():
    r = _judge('c07', 'b')
    exp = [S.CID[t['sym']] for w in r['words'] for t in w['tokens']]
    wmap = [t['w'] for w in r['words'] for t in w['tokens']]
    for p, t in enumerate([t for w in r['words'] for t in w['tokens']]):
        if t['class'] != 'vowel':
            continue
        c = S._carrier(exp, wmap, p)
        if c is not None:
            j = max(j for j in range(p) if S.VOCAB[exp[j]] == c)
            assert wmap[j] == wmap[p]
