import sys; sys.path.insert(0,__import__('os').path.dirname(__file__))
from noise_gain_robustness import *
exp_,wmap,_=S.build_expected(words)
for n in 'ab':
    x=load(n); out=[]
    full=tiers(logits(x))[0]
    for sec in np.arange(2,len(x)/16000+0.01,1.0):
        L=logits(x[:int(sec*16000)])
        if L.shape[0]<40: continue
        toks,spans=S.greedy_decode(S.log_softmax(L)); end=S.prefix_end(exp_,toks); res,_=S.edit_align(exp_[:end],toks)
        last=next((wmap[p] for p in range(end-1,-1,-1) if res[p][0]!='del'),-1); com=max(last,0)
        if com==0: out.append(f'{sec:.0f}s:{last}:-'); continue
        lt=next((res[p][1] for p in range(end-1,-1,-1) if wmap[p]==com-1 and res[p][1] is not None),-1)
        crop=min(spans[lt][1]+8,L.shape[0]) if lt>=0 else L.shape[0]
        j=S.judge_ayah(L[:crop],words[:com]); out.append(f"{sec:.0f}s:{last}:"+(''.join(w['tier'][0] for w in j['words']) if not j.get('error') else 'ERR'))
    print(n,'FINAL',full); print(' ',' '.join(out))
