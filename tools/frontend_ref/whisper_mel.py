"""Whisper 80-bin log-mel (the front-end of the small Whisper-base-encoder students, e.g. HisnLabs/tajweed-v2).
Reference for a future Dart port.  Matches transformers.WhisperFeatureExtractor (numpy path) for unpadded audio:
n_fft=400 (periodic Hann), hop=160, centre reflect-padding, power spectrum, Slaney mel filters (201x80, asset `whisper_mel_filters.bin`),
log10(max(.,1e-10)), clamp to (max-8), (x+4)/4, last frame dropped, then trimmed to an even frame count (the ONNX wants an even length)."""
import numpy as np

N_FFT, HOP, N_MELS = 400, 160, 80


def log_mel(x: np.ndarray, filters: np.ndarray) -> np.ndarray:
    """x: float32 mono 16 kHz in [-1,1]; filters: [201, 80].  Returns [80, frames] float32."""
    x = np.asarray(x, dtype=np.float64)
    pad = N_FFT // 2
    xp = np.pad(x, (pad, pad), mode="reflect")
    n = 1 + (len(xp) - N_FFT) // HOP
    win = 0.5 - 0.5 * np.cos(2 * np.pi * np.arange(N_FFT) / N_FFT)          # periodic Hann
    idx = np.arange(N_FFT)[None, :] + HOP * np.arange(n)[:, None]
    spec = np.abs(np.fft.rfft(xp[idx] * win, axis=1)) ** 2                  # [n, 201]
    mel = filters.T @ spec.T                                                # [80, n]
    log = np.log10(np.maximum(mel, 1e-10))[:, :-1]
    log = np.maximum(log, log.max() - 8.0)
    log = (log + 4.0) / 4.0
    if log.shape[1] % 2:
        log = log[:, :-1]
    return log.astype(np.float32)
