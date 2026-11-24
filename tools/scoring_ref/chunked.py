"""Bounded-cost chunk-commit inference (mirrored by muaalem_engine.dart `_Worker.inferChunked`).

The verify worker no longer re-runs the model over the whole ayah.  Audio is cut into chunks of C seconds; each chunk is decoded
ONCE from a window that has L seconds of left context and R seconds of right context, and only the chunk's own model frames are
committed (never overwritten).  Cost per audio second = (L+C+R)/C passes -- constant, independent of the ayah length.
A model frame = 4 fbank frames (40 ms); a window must start on a multiple of 4 fbank frames.

Measured on the owner's 36 clips with the tajweed-v2 student (full pipeline, audio arriving in 0.3 s steps): 0 false errors on 328 correct words and 8-9 of 16 deliberate errors found at every level.
Levels trade accuracy for speed; the worker picks one from a device benchmark and moves down/up while running (`next_level`).
"""
import numpy as np

GROUP = 4
FPS = 25                      # model frames per second
LEVELS = [                    # (L, C, R) seconds, lowest latency first (the student is ~10x cheaper than the old 24-layer model)
    (4.0, 1.0, 0.8),
    (3.0, 2.0, 0.8),
    (2.0, 2.0, 0.6),
    (1.0, 3.0, 0.6),
    (1.0, 4.0, 0.6),
]
MAX_COMMIT_S = 6.0            # a worker that fell behind catches up in steps of at most this much audio
TARGET_LOAD = 0.75            # chosen level must need <= 75% of one worker's time
BEHIND_DOWN_S = 2.0           # chunk work waiting for the worker beyond one chunk's worth -> use a cheaper level
AHEAD_UP_S = 0.7              # ... and this little excess for AHEAD_STREAK passes -> try a more accurate level
AHEAD_STREAK = 4
AHEAD_COOLDOWN = 16           # after degrading, this many passes must be comfortable before going back up (no flapping)


def out_frames(total_fbank: int) -> int:
    """25 fps frames produced for `total_fbank` mel frames by the Whisper-encoder student: an odd last mel frame is dropped,
    2 mel frames -> 1 frame at 50 fps, 2 frames at 50 fps -> 1 frame at 25 fps (rounding up)."""
    return ((total_fbank // 2) + 1) // 2


def plan(total_fbank: int, committed: int, level: int, final: bool):
    """Next pass or None.  Returns (fbank_start, fbank_end, commit_to): run the model on fbank[fbank_start:fbank_end] and commit
    its frames [committed, commit_to) (global model-frame indices)."""
    L, C, R = LEVELS[level]
    lf, cf, rf = round(L * FPS), round(C * FPS), round(R * FPS)
    avail = out_frames(total_fbank)
    limit = avail if final else avail - rf
    if limit - committed < (1 if final else cf):
        return None
    commit_to = min(limit, committed + round(MAX_COMMIT_S * FPS))
    fs = max(0, committed - lf) * GROUP
    fe = min(total_fbank, (commit_to + rf) * GROUP)
    return fs, fe, commit_to


def commit(cache: np.ndarray, window_logits: np.ndarray, fbank_start: int, committed: int, commit_to: int) -> np.ndarray:
    """Append the window's frames [committed, commit_to) to the cache ([committed, classes])."""
    f0 = fbank_start // GROUP
    if f0 > committed:
        raise ValueError("window starts after the committed frames (gap)")
    rows = window_logits[committed - f0:commit_to - f0]
    if len(rows) != commit_to - committed:
        raise ValueError("window too short for the planned commit")
    return np.concatenate([cache[:committed], rows], axis=0)


def choose_level(rho: float) -> int:
    """rho = seconds of compute per audio second for ONE plain pass on this device (benchmark).  First level whose load fits."""
    for i, (L, C, R) in enumerate(LEVELS):
        if rho * (L + C + R) / C <= TARGET_LOAD:
            return i
    return len(LEVELS) - 1


def next_level(level: int, excess_s: float, streak: int):
    """Adaptive controller.  excess_s = (audio waiting to be committed at the start of a pass) - C, in seconds.
    Returns (level, streak)."""
    if excess_s > BEHIND_DOWN_S and level < len(LEVELS) - 1:
        return level + 1, -AHEAD_COOLDOWN
    if excess_s < AHEAD_UP_S:
        streak += 1
        if streak >= AHEAD_STREAK and level > 0:
            return level - 1, -AHEAD_COOLDOWN // 2
        return level, streak
    return level, 0
