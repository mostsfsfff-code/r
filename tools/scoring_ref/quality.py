"""Input-quality gate (noise). Mirrors lib/core/audio_engine/scoring/quality.dart.

Evidence (real q8 model on the owner's two recordings, white noise added, see ENGINE_0_7_0_AR.md): the correct
recording stayed all-green at 45 dB but showed a false error at ~16 dB and many at <= 9 dB.
snr_proxy_db = 4.3429 * (P90 - P10) of the per-frame mean raw log-mel (natural log of mel power), integer-index
percentiles so Dart gives identical numbers. Thresholds are PROVISIONAL (not measured on real phone rooms)."""
import numpy as np

REFUSE_BELOW_DB = 8.0   # too noisy to judge at all
CAP_BELOW_DB = 18.0     # 'error' is capped to 'doubt'
MIN_FRAMES = 50


def snr_proxy_db(raw_logmel: np.ndarray) -> float:
    e = np.sort(raw_logmel.astype(np.float64).mean(axis=1))
    n = len(e)
    p10 = e[(n - 1) * 10 // 100]
    p90 = e[(n - 1) * 90 // 100]
    return 4.342944819032518 * float(p90 - p10)
