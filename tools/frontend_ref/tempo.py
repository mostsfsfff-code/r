"""Mirror of the speaking-rate normalisation in muaalem_engine.dart (0.7.2): mel-domain time stretch + tempo choice."""
import numpy as np

LEAD = 40
RATE_TARGET, RATE_HIGH, TEMPO_MIN = 11.0, 13.0, 0.55


def stretch(raw: np.ndarray, tempo: float, lead: int = LEAD) -> np.ndarray:
    """raw [frames,80] -> frames [0,lead) copied, the rest linearly resampled; tempo < 1 = slower (more frames)."""
    if tempo == 1.0:
        return raw
    out = [raw[i] for i in range(lead)]
    n = len(raw)
    while True:
        pos = lead + (len(out) - lead) * tempo
        i0 = int(np.floor(pos))
        if i0 + 1 > n - 1:
            break
        w = pos - i0
        out.append(raw[i0] * (1 - w) + raw[i0 + 1] * w)
    return np.array(out)


def choose_tempo(rate: float, current: float = 1.0) -> float:
    """rate = expected sounds reached per second of REAL speech. Returns the new tempo (or `current` inside the 0.1 hysteresis)."""
    f = RATE_TARGET / rate if rate > RATE_HIGH else 1.0
    f = round(min(1.0, max(TEMPO_MIN, f)) * 20) / 20
    return f if abs(f - current) >= 0.1 else current
