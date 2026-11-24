import sys,wave,json,gzip,time,numpy as np,onnxruntime as ort
sys.path.insert(0,'/home/claude/rafiq/tools/frontend_ref'); sys.path.insert(0,'/home/claude/rafiq/tools/scoring_ref')
import fbank_numpy as F, scoring as S
mel,win=F.load_constants('/home/claude/rafiq/assets/frontend')[:2]
sess=ort.InferenceSession('/home/claude/scratch_pack/muaalem_q8.onnx',providers=['CPUExecutionProvider'])
q=json.load(gzip.open('/home/claude/rafiq/assets/qps_reference.bin','rt'))['ayat']
words=next(a for a in q if (a['s'],a['a'])==(103,3))['words']
def logits(x):
    f=F.finish(F.log_mel(x,mel,win)) if hasattr(F,'finish') else None
    return sess.run(None,{'input_features':f.astype(np.float32)})[0][0].astype(np.float64)
def load(n):
    w=wave.open(f'/home/claude/scratch_audio/{n}.wav'); return np.frombuffer(w.readframes(w.getnframes()),dtype=np.int16).astype(np.float32)/32768
def tiers(L,level='balanced'):
    r=S.judge_ayah(L,words,S.Cfg(level=level)); return ''.join(w['tier'][0] for w in r['words']), r
if __name__=='__main__':
    rng=np.random.default_rng(1)
    for n in 'ab':
        x=load(n)
        for name,y in [('clean',x),('gain0.25',x*0.25),('gain3clip',np.clip(x*3,-1,1)),('noise.002',x+rng.normal(0,.002,len(x))),('noise.005',x+rng.normal(0,.005,len(x))),('noise.01',x+rng.normal(0,.01,len(x))),('noise.02',x+rng.normal(0,.02,len(x))),('noise.05',x+rng.normal(0,.05,len(x)))]:
            y=y.astype(np.float32); e=F.log_mel(y,mel,win).mean(1)
            snr=4.343*(np.percentile(e,90)-np.percentile(e,10))
            t0=time.time(); t,r=tiers(logits(y))
            print(n,name.ljust(10),'snr~%4.1f'%snr,t, 'dec',r['decoded'][:40],'%.1fs'%(time.time()-t0))
