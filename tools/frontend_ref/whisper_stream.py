"""Streaming Whisper front-end for the tajweed-v2 student (literal spec of lib/core/audio_engine/frontend/whisper_mel.dart).

Model timeline = audio timeline + 0.4 s of silence (the model was trained on clips that start/end with silence).
Mel frame t (10 ms hop) is centred at audio sample 160*t - LEAD_SAMPLES; its 400-sample Hann window reads audio samples
[160t-LEAD-200, 160t-LEAD+200), zeros outside [0, n).  Raw frames are cached as ln(mel power); each model pass normalises
its own slice (log10, clamp to max-8, (x+4)/4) and drops an odd last frame.  Model output = 50 fps log-probs; the engine
converts pairs of frames to 25 fps (max of non-blank probs, min of blank) so that the judge keeps its 25 fps contract."""
import numpy as np

N_FFT, HOP, N_MELS = 400, 160, 80
LEAD_SAMPLES = 6400
LEAD_FRAMES = LEAD_SAMPLES // HOP          # 40 mel frames = 10 frames at 25 fps
_WIN = 0.5 - 0.5 * np.cos(2 * np.pi * np.arange(N_FFT) / N_FFT)
_LN10 = np.log(10.0)


def frame_count(n_samples: int) -> int:
    """Frames whose whole window lies inside the audio heard so far."""
    m = n_samples + LEAD_SAMPLES - N_FFT // 2
    return 0 if m < 0 else m // HOP + 1


def raw_frames(x: np.ndarray, start: int, stop: int, filters: np.ndarray) -> np.ndarray:
    """ln(mel power) of frames [start, stop) -> [stop-start, 80]."""
    n = len(x)
    out = np.empty((stop - start, N_MELS))
    for k, t in enumerate(range(start, stop)):
        s0 = HOP * t - LEAD_SAMPLES - N_FFT // 2
        seg = np.zeros(N_FFT)
        a, b = max(s0, 0), min(s0 + N_FFT, n)
        if b > a:
            seg[a - s0:b - s0] = x[a:b]
        p = np.abs(np.fft.rfft(seg * _WIN)) ** 2
        out[k] = np.log(np.maximum(filters.T @ p, 1e-10))
    return out


def finish_window(raw: np.ndarray):
    """raw [frames, 80] (ln) -> [80, frames_even] float32 (Whisper normalisation over this slice)."""
    f = raw.shape[0] // 2 * 2
    lg = raw[:f].T / _LN10
    lg = np.maximum(lg, lg.max() - 8.0)
    return ((lg + 4.0) / 4.0).astype(np.float32)


def to_25fps(lp50: np.ndarray) -> np.ndarray:
    """[F,43] log-probs at 50 fps -> [ceil(F/2),43] at 25 fps; spikes survive (max over non-blank), blank = min."""
    p = np.exp(lp50)
    n = len(p) // 2 * 2
    a, b = p[0:n:2], p[1:n:2]
    q = np.maximum(a, b)
    q[:, 0] = np.minimum(a[:, 0], b[:, 0])
    q /= q.sum(1, keepdims=True)
    if len(p) > n:
        last = p[-1:] / p[-1:].sum()
        q = np.vstack([q, last])
    return np.log(q + 1e-12)
