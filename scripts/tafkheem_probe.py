#!/usr/bin/env python3
"""CI probe for the tafkheem/tarqeeq head: fetch it, check it belongs to OUR encoder, add it to the ONNX, run it on the recordings in the repo, and print what
the head really says per phoneme.  Everything the offline tooling could not know (tensor names, number and order of classes, whether the revision matches,
whether the head separates heavy from light on real audio) comes out of this report.

Usage: tafkheem_probe.py --onnx models_src/tajweed_v2_hafs_int8.onnx --work build/tafkheem [--no-network]
Exit code is 0 even when the head is refused (the report says why); it only fails on programming errors.
"""
import argparse, collections, glob, json, os, sys, wave

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path[:0] = [HERE, os.path.join(ROOT, "tools/frontend_ref"), os.path.join(ROOT, "tools/scoring_ref")]
import tafkheem_head as T

HEAVY = "صضطظقخغ"            # the seven istila letters: heavy in every context
VARIABLE = "رلا"             # context dependent: ra, lam (of Allah), alif


def log(out, line=""):
    out.append(line)
    print(line)


def fetch_and_pick(onnx_path, work, out):
    """Try the pinned revision first, then main; keep the first whose phoneme head matches our ONNX."""
    onnx_bytes = open(onnx_path, "rb").read()
    ours = T.onnx_phoneme_weight(onnx_bytes)
    for rev in (T.REV_PINNED, "main"):
        d = os.path.join(work, rev[:8])
        try:
            T.cmd_fetch(type("A", (), {"out": d, "repo": T.REPO, "revision": rev}))
            z = np.load(os.path.join(d, "tafkheem_head.npz"))
            c = T.cosine(ours, z["phonemes_weight"].T)
            log(out, f"revision {rev[:8]}: head {z['weight'].shape}, phoneme-head cosine with our ONNX = {c:.5f}")
            if c >= 0.99:
                return d, z
        except Exception as e:                                             # network, naming, shapes: report, try the next
            log(out, f"revision {rev[:8]}: FAILED: {type(e).__name__}: {e}")
    return None, None


def decode(lp, vocab):
    """Greedy CTC: [(frame, class_index)] of the emitted symbols."""
    a = lp.argmax(1)
    prev, res = -1, []
    for t, c in enumerate(a):
        if c != prev and c != 0:
            res.append((t, int(c)))
        prev = c
    return res


def report_clips(onnx_path, wavs, out):
    import onnxruntime as ort
    import whisper_stream as W
    import scoring as S
    filt = np.fromfile(os.path.join(ROOT, "assets/frontend/whisper_mel_filters_201x80.f32"), dtype=np.float32).reshape(201, 80)
    sess = ort.InferenceSession(onnx_path, providers=["CPUExecutionProvider"])
    names = [o.name for o in sess.get_outputs()]
    assert names == ["logprobs", "tafkheem"], names
    vocab = S.VOCAB
    table = collections.defaultdict(collections.Counter)                   # phoneme symbol -> Counter of tafkheem class ids
    for path in wavs:
        w = wave.open(path)
        x = np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).astype(np.float32) / 32768
        f = W.finish_window(W.raw_frames(x, 0, W.frame_count(len(x)), filt))
        lp, tf = sess.run(None, {"mel": f[None]})
        lp, tf = lp[0][W.LEAD_FRAMES // 2:], tf[0][W.LEAD_FRAMES // 2:]
        ph = decode(lp, vocab)
        tcls = tf.argmax(1)
        k = tf.shape[1]
        line = []
        for t, c in ph:
            lo, hi = max(0, t - 1), min(len(tf), t + 2)
            win = tf[lo:hi]
            cid = int(win.max(0).argmax()) if k else -1                    # strongest class around the spike (any class, blank included)
            sym = vocab[c]
            table[sym][cid] += 1
            line.append(f"{sym}{cid}")
        log(out, f"### {os.path.basename(path)}  ({len(x) / 16000:.1f}s, {len(ph)} phonemes, tafkheem classes {k}, distinct argmax ids {sorted(set(tcls.tolist()))})")
        log(out, " ".join(line[:90]))
    log(out)
    log(out, "## per-phoneme distribution of the tafkheem class (id: count) over all clips")
    for grp, title in ((HEAVY, "always heavy"), (VARIABLE, "context dependent"), ("بتكسفمنهود", "ordinary consonants (reference)")):
        log(out, f"### {title}")
        for ch in grp:
            if ch in table:
                log(out, f"  {ch}: " + ", ".join(f"{i}:{n}" for i, n in table[ch].most_common()))
    return table


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--onnx", required=True)
    ap.add_argument("--work", required=True)
    ap.add_argument("--no-network", action="store_true", help="use an already-added ONNX (--onnx must have the head)")
    a = ap.parse_args()
    os.makedirs(a.work, exist_ok=True)
    out = []
    log(out, "# tafkheem head probe")
    onnx_with = a.onnx
    if not a.no_network:
        d, z = fetch_and_pick(a.onnx, a.work, out)
        if z is None:
            log(out, "RESULT: no revision with a matching encoder was found; nothing added.")
            open(os.path.join(a.work, "report.md"), "w", encoding="utf-8").write("\n".join(out))
            return
        onnx_with = os.path.join(a.work, "model_tafkheem.onnx")
        T.cmd_add(type("A", (), {"onnx": a.onnx, "head": os.path.join(d, "tafkheem_head.npz"), "out": onnx_with}))
        cfg = os.path.join(d, "tajweed_v2_config.json")
        if os.path.exists(cfg):
            log(out, "## config.json (head related keys)")
            try:
                c = json.load(open(cfg, encoding="utf-8"))
                for key, val in c.items():
                    if any(w in key.lower() for w in ("head", "sifa", "sifat", "level", "vocab", "label", "tafkh")):
                        log(out, f"  {key}: {json.dumps(val, ensure_ascii=False)[:600]}")
            except Exception as e:
                log(out, f"  (config not parsed: {e})")
    wavs = sorted(glob.glob(os.path.join(ROOT, "test/fixtures/owner/*.wav")) + glob.glob(os.path.join(ROOT, "test/fixtures/feedback/*.wav")))
    report_clips(onnx_with, wavs, out)
    open(os.path.join(a.work, "report.md"), "w", encoding="utf-8").write("\n".join(out))


if __name__ == "__main__":
    main()
