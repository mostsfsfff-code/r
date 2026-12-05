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


SHORT_VOWELS = "َُِ"
CLASS_CODE = {1: "M", 2: "R", 3: "L"}      # head class id -> code (inferred from the first probe: 1 heavy, 2 light, 3 'low heavy')


def spikes(m):
    """Greedy CTC: [(frame, class_id)] of the non-blank emissions."""
    a = m.argmax(1)
    prev, res = -1, []
    for t, c in enumerate(a):
        if c != prev and c != 0:
            res.append((t, int(c)))
        prev = c
    return res


def head_units(lp, tf, vocab):
    """The head's own sequence: [(letter, class_id)] -- every tafkheem spike paired with the NEAREST consonant/madd spike of the phoneme head."""
    ph = [(t, vocab[c]) for t, c in spikes(lp) if vocab[c] not in SHORT_VOWELS]
    res = []
    for t, cl in spikes(tf):
        if ph:
            res.append((min(ph, key=lambda p: abs(p[0] - t))[1], cl))
    return res


def align(exp, got):
    """Needleman-Wunsch on letters (match 0, substitution 1, gap 1) -> [(i, j)] of the pairs with EQUAL letters."""
    n, m = len(exp), len(got)
    d = [[0] * (m + 1) for _ in range(n + 1)]
    for i in range(n + 1):
        d[i][0] = i
    for j in range(m + 1):
        d[0][j] = j
    for i in range(1, n + 1):
        for j in range(1, m + 1):
            d[i][j] = min(d[i - 1][j - 1] + (exp[i - 1] != got[j - 1]), d[i - 1][j] + 1, d[i][j - 1] + 1)
    i, j, pairs = n, m, []
    while i and j:
        if d[i][j] == d[i - 1][j - 1] + (exp[i - 1] != got[j - 1]):
            if exp[i - 1] == got[j - 1]:
                pairs.append((i - 1, j - 1))
            i, j = i - 1, j - 1
        elif d[i][j] == d[i - 1][j] + 1:
            i -= 1
        else:
            j -= 1
    return pairs[::-1]


def clip_outputs(sess, path, W, filt):
    w = wave.open(path)
    x = np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).astype(np.float32) / 32768
    f = W.finish_window(W.raw_frames(x, 0, W.frame_count(len(x)), filt))
    lp, tf = sess.run(None, {"mel": f[None]})
    return len(x) / 16000, lp[0][W.LEAD_FRAMES // 2:], tf[0][W.LEAD_FRAMES // 2:]


def report_clips(onnx_path, wavs, out, units_for=None):
    """Per-letter distribution of the head's class; and, when `units_for(path) -> [(unit, code)]` is given, the agreement with the phonetizer's labels."""
    import onnxruntime as ort
    import whisper_stream as W
    import scoring as S
    filt = np.fromfile(os.path.join(ROOT, "assets/frontend/whisper_mel_filters_201x80.f32"), dtype=np.float32).reshape(201, 80)
    sess = ort.InferenceSession(onnx_path, providers=["CPUExecutionProvider"])
    assert [o.name for o in sess.get_outputs()] == ["logprobs", "tafkheem"]
    vocab = S.VOCAB
    table = collections.defaultdict(collections.Counter)                   # letter -> Counter of head class ids
    conf = collections.Counter()                                           # (expected code, head code)
    per_letter = collections.defaultdict(collections.Counter)              # letter -> Counter of (expected, head)
    bad = []
    n_units = n_spikes = n_pairs = 0
    for path in wavs:
        secs, lp, tf = clip_outputs(sess, path, W, filt)
        hu = head_units(lp, tf, vocab)
        for letter, cl in hu:
            table[letter][cl] += 1
        log(out, f"### {os.path.basename(path)}  ({secs:.1f}s, head units {len(hu)})")
        log(out, " ".join(f"{l}{c}" for l, c in hu))
        if units_for is not None:
            try:
                exp = units_for(path)
            except Exception as e:
                log(out, f"   expected labels unavailable: {type(e).__name__}: {e}")
                continue
            pairs = align([u[0][0] for u in exp], [l for l, _ in hu])
            n_units += len(exp)
            n_spikes += len(hu)
            n_pairs += len(pairs)
            for i, j in pairs:
                e, h = exp[i][1], CLASS_CODE.get(hu[j][1], "?")
                conf[(e, h)] += 1
                per_letter[exp[i][0][0]][(e, h)] += 1
                if e != h:
                    bad.append((os.path.basename(path)[:16], i, exp[i][0], e, h))
    log(out)
    log(out, "## head class (id:count) per phoneme letter -- ids: 1 heavy, 2 light, 3 low-heavy (inferred)")
    for grp, title in ((HEAVY, "always heavy"), (VARIABLE, "context dependent"), ("بتكسفمنهود", "ordinary (reference)")):
        log(out, f"### {title}")
        for ch in grp:
            if ch in table:
                log(out, f"  {ch}: " + ", ".join(f"{i}:{n}" for i, n in table[ch].most_common()))
    if units_for is not None:
        log(out)
        log(out, f"## agreement with the phonetizer: units {n_units}, head spikes {n_spikes}, letter-matched pairs {n_pairs}")
        for e in "MRL":
            log(out, f"  expected {e}: " + ", ".join(f"head {h}={conf[(e, h)]}" for h in "MRL?"))
        tot = sum(conf.values())
        log(out, f"  overall agreement: {sum(v for (e, h), v in conf.items() if e == h)}/{tot}")
        log(out, "### by letter (expected->head: count)")
        for ch in HEAVY + VARIABLE:
            if ch in per_letter:
                log(out, f"  {ch}: " + ", ".join(f"{e}->{h}:{n}" for (e, h), n in per_letter[ch].most_common()))
        log(out, "### disagreements (clip, unit index, unit, expected, head)")
        for b in bad[:60]:
            log(out, "  " + " ".join(map(str, b)))
    return table


def phonetizer_units_for(path):
    """[(unit, code)] of the ayah the clip is named after (owner clips 'S_A.wav', feedback clips 'S008A003W01_...')."""
    import re
    base = os.path.basename(path)
    m = re.match(r"^(\d+)_(\d+)\.wav$", base) or re.match(r"^S(\d{3})A(\d{3})", base)
    s, a = int(m.group(1)), int(m.group(2))
    from quran_transcript import Aya, quran_phonetizer
    import build_qps_reference as B
    import tafkheem_labels as L
    o = quran_phonetizer(Aya(s, a).get().uthmani, B.MIN, remove_spaces=False)
    return L.units(o)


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
    try:
        import quran_transcript  # noqa: F401
        units_for = phonetizer_units_for
    except Exception as e:
        log(out, f"(phonetizer unavailable, agreement not measured: {e})")
        units_for = None
    report_clips(onnx_with, wavs, out, units_for)
    open(os.path.join(a.work, "report.md"), "w", encoding="utf-8").write("\n".join(out))


if __name__ == "__main__":
    main()
