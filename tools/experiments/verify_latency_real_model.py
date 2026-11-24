"""How long after a word ends does the continuous full-context worker flag it? Real model + a cost model:
a pass over t seconds of audio takes factor*0.07*t seconds (measured: ~70 ms per audio second on a 2-thread x86 CPU)."""
import sys; sys.path.insert(0, __import__('os').path.dirname(__file__))
from noise_gain_robustness import *
from segment_judging_real_model import word_frames
exp_, wmap, _ = S.build_expected(words)
def run(n, factor, early=True, blank=10):
    x = load(n); LM = F.log_mel(x, mel, win); dur = len(x) / 16000; full = logits(x); ft, _ = tiers(full); wf = word_frames(full)
    t = 0.5; shown = {}; passes = []
    while t < dur + 0.01:
        a = min(t, dur); total = min(int(a * 100) - 3, len(LM))
        L = sess.run(None, {'input_features': F.finish(LM[:total]).astype(np.float32)})[0][0].astype(np.float64)
        cost = factor * 0.07 * a; done = a + cost; passes.append((a, cost))
        toks, spans = S.greedy_decode(S.log_softmax(L)); end = S.prefix_end(exp_, toks); res, _ = S.edit_align(exp_[:end], toks)
        last = next((wmap[p] for p in range(end - 1, -1, -1) if res[p][0] != 'del'), -1); com = max(last, 0)
        if early and last >= 0 and toks:
            lastp = max(p for p in range(len(exp_)) if wmap[p] == last)           # last expected token of the last word
            done_word = lastp < end and res[lastp][0] != 'del'
            trailing = L.shape[0] - spans[-1][1]
            if done_word and trailing >= blank: com = last + 1
        if com:
            lt = next((res[p][1] for p in range(end - 1, -1, -1) if wmap[p] == com - 1 and res[p][1] is not None), -1)
            crop = min(spans[lt][1] + 8, L.shape[0]) if lt >= 0 else L.shape[0]
            j = S.judge_ayah(L[:crop], words[:com])
            if not j.get('error'):
                for i, w in enumerate(j['words']):
                    if i not in shown and w['tier'] != 'ok': shown[i] = done
        t = max(done, a + 0.3)                              # next pass starts when this one ends (latest audio)
    falsepos = {i: ft[i] for i in shown if False}
    lat = {i: round(shown[i] - wf[i][1] / 25, 1) for i in shown}
    wrong = {i: 'flagged-but-full-says-' + ft[i] for i in shown if ft[i] == 'o'}
    return ft, lat, np.mean([c for _, c in passes]), dur, wrong
for factor in (1.0, 2.5):
    for n, early in (('b', False), ('b', True), ('a', False), ('a', True)):
        ft, lat, mc, dur, wrong = run(n, factor, early)
        print(f'rec_{n} early-commit={early} ({dur:.1f}s) phone-factor {factor}: full tiers {ft}; mean pass {mc:.2f}s; FALSE FLAGS: {wrong or "none"}')
        print('   seconds from the END of each flagged word until it is flagged:', lat)
