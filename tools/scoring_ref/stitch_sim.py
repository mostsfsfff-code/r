"""Simulation of what the verify worker commits: the audio arrives progressively, every call decodes ONE chunk from a window with left/right context and the
chunk is committed (never decoded again); the final call drains the rest.  Returns the 25 fps and 50 fps phoneme streams and the 50 fps tafkheem stream exactly as
`inferChunked` stitches them (lead dropped).  Used to measure what the app really sees, which is not what a single pass over the whole clip shows."""
import numpy as np
import chunked as C
import whisper_stream as W


def stitched_heads(x, filt, run, level=1, step=0.3):
    """x float32 mono 16 kHz; run(mel[1,80,T]) -> (lp[1,T/2,43], tk[1,T/2,4]).  Returns (lp25, lp50, tk50)."""
    raw = W.raw_frames(x, 0, W.frame_count(len(x)), filt)
    n_full = W.frame_count(len(x))
    st25, st50, sttk = [], [], []
    stitched = 0

    def loop(total, final):
        nonlocal stitched
        while True:
            p = C.plan(total, stitched, level, final)
            if p is None:
                break
            fs, fe, to = p
            lp, tk = run(W.finish_window(raw[fs:fe])[None])
            lp, tk = lp[0].astype(float), tk[0].astype(float)
            f0 = fs // C.GROUP
            a50, b50 = 2 * stitched - 2 * f0, min(2 * to - 2 * f0, len(lp))
            l25 = W.to_25fps(lp)
            src = stitched - f0
            st25.append(l25[src:src + (to - stitched)])
            st50.append(lp[a50:b50])
            sttk.append(tk[a50:b50])
            stitched = to
            if not final:
                break

    for t in np.arange(step, len(x) / 16000, step):
        loop(W.frame_count(int(t * 16000)), False)
    loop(n_full, True)
    lead = W.LEAD_FRAMES // 2
    return np.concatenate(st25)[W.LEAD_FRAMES // 4:], np.concatenate(st50)[lead:], np.concatenate(sttk)[lead:]
