"""Live windowing contract (mirrored by muaalem_engine.dart `_Worker.inferWindow`).

Every pass runs the model on the LAST WIN_FBANK fbank frames only (constant cost, independent of the ayah length) and
stitches the new logits onto the cache: frames older than the window's first MARGIN model frames keep their earlier value.
A model frame = 4 fbank frames (40 ms), so a window must start on a multiple of 4 fbank frames.
"""
import numpy as np

WIN_FBANK = 400      # 4.0 s of audio per live pass
MARGIN = 25          # model frames (1.0 s) at the left edge of a window are never trusted over the cache
GROUP = 4            # fbank frames per model frame


def window_start(total_fbank: int) -> int:
    """First fbank frame of the live window (0 while the audio is shorter than the window)."""
    return max(0, (total_fbank - WIN_FBANK) // GROUP * GROUP)


def stitch(cache: np.ndarray, window_logits: np.ndarray, fbank_start: int) -> np.ndarray:
    """Merge `window_logits` (model frames of a window starting at fbank_start) into `cache` ([frames, classes])."""
    f0 = fbank_start // GROUP
    if f0 == 0 or cache.shape[0] == 0:
        return window_logits.copy()
    if f0 > cache.shape[0]:
        raise ValueError("gap between the cache and the window (the caller must restart from frame 0)")
    keep = min(f0 + MARGIN, cache.shape[0])
    return np.concatenate([cache[:keep], window_logits[keep - f0:]], axis=0)
