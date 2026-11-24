"""Gold set: five recitations the owner certified 100% correct (file names are SSSAAA = surah/ayah).
Every verdict other than 'ok' on the ORIGINAL reference is a false alarm; the reference-perturbation tests in
gold_perturb.py then measure what the judge catches when the reference is made wrong on purpose."""
import sys, os, wave, json, gzip, numpy as np, onnxruntime as ort
HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.abspath(os.path.join(HERE, '..', '..'))
sys.path[:0] = [os.path.join(ROOT, 'tools/frontend_ref'), os.path.join(ROOT, 'tools/scoring_ref')]
import fbank_numpy as F, scoring as S
MODEL = os.environ.get('MUAALEM_ONNX', '/home/claude/scratch_pack/muaalem_q8.onnx')
GOLD_DIR = os.environ.get('GOLD_DIR', '/home/claude/gold')
mel, win = F.load_constants(os.path.join(ROOT, 'assets/frontend'))[:2]
_sess = None
def sess():
    global _sess
    if _sess is None:
        _sess = ort.InferenceSession(MODEL, providers=['CPUExecutionProvider'])
    return _sess
Q = json.load(gzip.open(os.path.join(ROOT, 'assets/qps_reference.bin'), 'rt'))['ayat']
INDEX = {(a['s'], a['a']): a for a in Q}
def ayah(s, a): return INDEX[(s, a)]
def load(path):
    w = wave.open(path); return np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).astype(np.float32) / 32768
def logits(x):
    f = F.finish(F.log_mel(x, mel, win)).astype(np.float32)
    return sess().run(None, {'input_features': f})[0][0].astype(np.float64)
GOLD = [(69, 18), (56, 19), (44, 49), (1, 1), (1, 7)]
def gold_items():
    for s, a in GOLD:
        yield s, a, os.path.join(GOLD_DIR, f'{s:03d}{a:03d}.wav')
