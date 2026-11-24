"""Token-error-rate (decode vs reference) as a function of mel-stretch factor, for fast (hadr) recordings.
Usage: python3 tools/scoring_ref/bench_speed_ter.py clip.wav SURAH N_AYAT [--basmala]   (needs the ORT bench helpers in /home/claude/bench)
A recording whose TER stays > ~25% at every stretch factor is beyond what the model can transcribe: no scoring rule can fix that,
the model needs fine-tuning on fast speech (speed perturbation 0.5-2x + real hadr data)."""
import sys
sys.path.insert(0, '/home/claude/bench')
from common import *  # noqa
import numpy as np


def stretch_mel(raw, f):
    n = raw.shape[0]; m = int(round(n / f)); t = np.linspace(0, n - 1, m)
    i0 = np.floor(t).astype(int); i1 = np.minimum(i0 + 1, n - 1); w = (t - i0)[:, None]
    return raw[i0] * (1 - w) + raw[i1] * w


def ter(lp, ws):
    exp, _, _ = S.build_expected(ws); dec, _ = S.greedy_decode(S.log_softmax(lp, 1.0))
    n, m = len(exp), len(dec); D = np.arange(m + 1)
    for i in range(1, n + 1):
        P = D.copy(); D = np.zeros(m + 1); D[0] = i
        for j in range(1, m + 1): D[j] = min(P[j] + 1, D[j - 1] + 1, P[j - 1] + (exp[i - 1] != dec[j - 1]))
    return D[m] / n


if __name__ == '__main__':
    wav, sn, n = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
    ws = ([dict(w) for w in ayah(1, 1)['words']] if '--basmala' in sys.argv else []) + [dict(w) for a in range(1, n + 1) for w in ayah(sn, a)['words']]
    sess = session(2); x = load(wav); raw0 = raw_fast(x)
    exp, _, _ = S.build_expected(ws); print('sounds/s', round(len(exp) / (len(x) / 16000), 1))
    for f in (1.0, 0.8, 0.6, 0.5, 0.4):
        raw = stretch_mel(raw0, f) if f != 1 else raw0
        if raw.shape[0] > 2950: print(f, 'too long for the 30 s window'); continue
        lp25, _ = run(sess, raw); print(f, 'TER %.3f' % ter(lp25, ws))
