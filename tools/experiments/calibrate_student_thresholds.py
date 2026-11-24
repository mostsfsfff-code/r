import pickle,copy,collections,numpy as np,json
from hisn_pipe import *
import hisn_eval as HE
files=dict(HE.files); words_of=HE.words_of
LVN=['4_1_0.8','3_2_0.8','2_2_0.6','1_3_0.6','1_4_0.6']; LVT=[(4.0,1.0,0.8),(3.0,2.0,0.8),(2.0,2.0,0.6),(1.0,3.0,0.6),(1.0,4.0,0.6)]
P={n:pickle.load(open(f'pipe_{n}.pkl','rb')) for n in LVN}; OWN=pickle.load(open('own_levels.pkl','rb'))
for n,t in zip(LVN,LVT): P[n]['own1']=OWN[t]
files['own1']=('c',None); own_words=words_for(79,42,46,'x'); W=lambda f: own_words if f=='own1' else words_of(f)
def collect():
    cfg=S.Cfg(); cfg.cal=copy.deepcopy(cfg.cal)
    cfg.cal['tau'].update({'vowel_sub':[3.0,3.0],'vowel_del':[3.0,3.0],'consonant_sub':[3.0,3.0]})
    old=dict(S.EVENT_TAU); S.EVENT_TAU.update({k:(8.0,8.0) for k,v in old.items() if v[1] is not None})
    cor=collections.defaultdict(list)
    for n in LVN:
        for f in files:
            if files[f][0]!='c': continue
            for w in S.judge_ayah(P[n][f],W(f),cfg)['words']:
                for t in w['tokens']:
                    if t['tier']=='error' and metric(t) is not None: cor[kindof(t)].append(metric(t))
    S.EVENT_TAU.clear(); S.EVENT_TAU.update(old); return cor
HARD_TAU={'vowel_sub':-14.5,'vowel_del':-21.0,'consonant_sub':-11.0}
HARD_EV={'nasal_plain':-2.5,'ghunna_ikhfa':-16.0,'iqlab_shafawi':-13.0,'ghunna_shadda':-26.0,'qalqala':-11.0,'sukun':-32.0}
CUR={'vowel_sub':1.0,'vowel_del':-3.0,'consonant_sub':0.0,'nasal_plain':2.0,'ghunna_ikhfa':1.0,'iqlab_shafawi':0.0,'ghunna_shadda':2.0,'shadda_idgham':0.5,'qalqala':3.0,'sukun':2.5}
cor=collect(); SOFT={}
for k,v in cor.items(): SOFT[k]=round(min(CUR[k],float(np.percentile(v,10))),1)
for k in HARD_TAU: SOFT[k]=round(max(SOFT.get(k,CUR[k]),HARD_TAU[k]+1.0),1)
for k in HARD_EV: SOFT[k]=round(max(SOFT.get(k,CUR[k]),HARD_EV[k]+1.0),1)
if __name__=='__main__':
    print('SOFT',SOFT)
    json.dump({'hard_tau':HARD_TAU,'hard_ev':HARD_EV,'soft':SOFT},open('final_thr.json','w'))
