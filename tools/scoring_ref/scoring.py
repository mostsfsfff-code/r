"""Python reference of the Rafiq 0.7.0 decision engine (pure numpy; the Dart port must mirror it 1:1).

Input per ayah: logits[T,43] (25 fps, id 0 = blank) + expected reference (words from assets/qps_reference.bin).
Steps (spec §5): free greedy decode + edit alignment -> forced Viterbi spans -> substitution-aware
alignment-free CTC-GOP (local window) -> segment posterior mass -> per-class temperature -> tiers.
No language model. No heuristic escalates a word. Final tokens of words are judged like any other.

Thresholds in DEFAULT_CALIBRATION are UNCALIBRATED placeholders until tools/scoring_ref/calibrate.py is run on
self-test data (spec §7); every report must say so (see `calibration_status`).
"""
from __future__ import annotations
import json, math, os, zlib
from dataclasses import dataclass, field
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
VOCAB = json.load(open(os.path.join(HERE, "phoneme_vocab.json")))["id_to_char"]
CID = {c: i for i, c in enumerate(VOCAB)}
BLANK = 0
HARAKAT = "َُِ"
MADD_SYMS = set("اۦۥ")  # QPS madd symbols; plain و/ي are consonants or leen and are NOT madd
NEG = -1e30

# Confusable consonant groups (spec §5.2). To be extended by the model's own confusion matrix on validation data.
CONFUSABLE = ["صس", "ضدظ", "طت", "قكء", "حه", "عء", "غخ", "ذزظ", "ثس", "تث", "دذ", "شس", "جش"]

DEFAULT_CALIBRATION = {
    "version": 1,
    "calibration_status": "GOLD5_V2",
    "temperature": {"vowel": 1.0, "consonant": 1.0, "madd": 1.0, "ghunna": 1.0},
    "window_frames": 10,
    "context_tokens": 2,
    # GOP (nats) = min over alternatives of (L_alt - L_canon): small/negative => alternative fits as well/better.
    # per class: [tauHard, tauSoft]. PROVISIONAL: tuned by hand on the owner's two 103:3 recordings
    # (rec_a fully correct, rec_b deliberate errors) -- see AUDIT/ENGINE docs. Replace with calibrate.py output.
    # error = free-decode disagrees AND gop < tauHard; doubt = gop < tauSoft.
    "tau": {
        "vowel_sub": [-14.5, -13.0], "vowel_del": [-28.0, -17.9], "consonant_sub": [-11.0, -4.7],
    },
    "no_gop_sentinel": 99.0,
    "madd_beats_error": 2, "madd_beats_doubt": 1,
}
LEVELS = {  # named sensitivity levels (spec §5.7): additive shifts in nats ('strict' = fewest flags, 'maximum' = most)
    "strict": {"soft_shift": -1.0, "hard_shift": -1.0, "beat_doubt": False},
    "balanced": {"soft_shift": 0.0, "hard_shift": 0.0, "beat_doubt": False},
    "maximum": {"soft_shift": 2.0, "hard_shift": 1.0, "beat_doubt": True},
}


def log_softmax(x: np.ndarray, temperature: float = 1.0) -> np.ndarray:
    z = x / temperature
    z = z - z.max(axis=-1, keepdims=True)
    return z - np.log(np.exp(z).sum(axis=-1, keepdims=True))


def lse(a):
    if len(a) == 0:  # mirrors lseColumn in ctc_math.dart (empty span -> NEG)
        return NEG
    m = np.max(a)
    return m + math.log(np.sum(np.exp(a - m))) if m > NEG / 2 else NEG


def ctc_nll(lp: np.ndarray, seq: list[int]) -> float:
    """-log P(seq | lp) summed over ALL CTC alignments (forward algorithm). lp: [T,V] log-probs."""
    T = lp.shape[0]
    if not seq:
        return float(-lp[:, BLANK].sum())
    ext = [BLANK]
    for s in seq:
        ext += [s, BLANK]
    S = len(ext)
    e = np.array(ext)
    skip = np.zeros(S, dtype=bool)
    for i in range(2, S):
        skip[i] = ext[i] != BLANK and ext[i] != ext[i - 2]
    a = np.full(S, NEG)
    a[0] = lp[0, BLANK]
    if S > 1:
        a[1] = lp[0, ext[1]]
    for t in range(1, T):
        p1 = np.concatenate(([NEG], a[:-1]))
        p2 = np.concatenate(([NEG, NEG], a[:-2]))
        p2 = np.where(skip, p2, NEG)
        a = np.logaddexp(np.logaddexp(a, p1), p2) + lp[t, e]
    tot = np.logaddexp(a[-1], a[-2]) if S > 1 else a[-1]
    return float(-tot)


def ctc_prefix_nlls(lp: np.ndarray, seq: list[int]) -> np.ndarray:
    """-log P(seq | lp[:t]) for EVERY prefix length t = 1..T, from ONE forward pass (the same recursion as ctc_nll)."""
    T = lp.shape[0]
    if not seq:
        return -np.cumsum(lp[:, BLANK])
    ext = [BLANK]
    for q in seq:
        ext += [q, BLANK]
    S = len(ext)
    e = np.array(ext)
    skip = np.zeros(S, dtype=bool)
    for i in range(2, S):
        skip[i] = ext[i] != BLANK and ext[i] != ext[i - 2]
    a = np.full(S, NEG)
    a[0] = lp[0, BLANK]
    if S > 1:
        a[1] = lp[0, ext[1]]
    out = np.empty(T)
    out[0] = -(np.logaddexp(a[-1], a[-2]) if S > 1 else a[-1])
    for t in range(1, T):
        p1 = np.concatenate(([NEG], a[:-1]))
        p2 = np.concatenate(([NEG, NEG], a[:-2]))
        p2 = np.where(skip, p2, NEG)
        a = np.logaddexp(np.logaddexp(a, p1), p2) + lp[t, e]
        out[t] = -(np.logaddexp(a[-1], a[-2]) if S > 1 else a[-1])
    return out


# 0.9.8 — the audio handed to the final judge is the whole stash of the ayah, and the reciter very often goes ON into the next one («الرحيمِ مالكِ ...»). The CTC forced
# alignment must explain every frame, so it stretched the last letters of THIS ayah over the sounds of the NEXT one: the meem of «الرحيم» was pinned on the meem of «مالك»,
# and the fatha of that meem was judged as the vowel the reciter gave the last letter (1:3: kasra read, fatha judged, the reader objected).  The cost of the expected
# sequence over the first t frames is minimal where the ayah ends and stays flat through the pause, then jumps with every foreign sound (1:3: 10.8 at 74 frames, 45.5 at 76,
# 232 at the end).  So the audio is cut at the LAST frame whose cost is within TAIL_TOL of the minimum: all the silence / the lengthened last letter stays, the next ayah goes.
TAIL_TOL = 2.0
TAIL_VOWEL_GAIN = 3.0         # the last letter's own vowel may carry the plateau only where exp + harakah beats exp alone by this much, and only before the next consonant the greedy decode hears
TAIL_DROP = 3.0              # a step that lowers the cost of the expected sequence by this much explains one of its sounds
TAIL_VOWEL_SPAN = 8         # frames behind the plateau in which that vowel is looked for
TAIL_MIN_TRIM = 4            # frames: less than that is only silence


def ayah_tail_cut(lp: np.ndarray, exp: list[int]) -> int:
    """Number of frames of `lp` that belong to the ayah `exp` (== len(lp) when nothing foreign follows it).
    The cost of exp over the first t frames only FALLS where a sound of exp is explained; after the last sound it is flat through the pause and then only RISES with every foreign
    sound.  So the ayah ends at the plateau that follows the LAST drop.  (The earlier version took the global minimum: wrong when the audio STARTS with the previous ayah, as in
    109:2, where the minimum is an early, squeezed alignment.)  The vowel of the last letter is part of the ayah: the cost of a prefix is the cheapest of exp and exp + one harakah."""
    T = lp.shape[0]
    if T < 2 or not exp:
        return T
    nl0 = ctc_prefix_nlls(lp, exp)
    nl = nl0
    if VOCAB[exp[-1]] not in HARAKAT:
        for h in HARAKAT:
            nl = np.minimum(nl, ctc_prefix_nlls(lp, exp + [CID[h]]))
    if float(nl0.min()) > 1e6:
        return T
    drops = np.nonzero(nl0[1:] <= nl0[:-1] - TAIL_DROP)[0]            # the DROPS are read on exp alone: a harakah appended to exp can "explain" the vowel of the NEXT word (8:3 «أُولٰئك»)
    if not len(drops):
        return T
    t0 = int(drops[-1]) + 1
    dec, dsp = greedy_decode(lp)
    wall = T                                                           # the first OTHER consonant heard after the last letter began: its vowel is not ours (8:3 «ء ُ», 1:3 «مَ»)
    for tk_, sp in zip(dec, dsp):
        if sp[0] >= t0 + 3 and tk_ != exp[-1] and token_class(VOCAB[tk_]) == "consonant":
            wall = sp[0]
            break
    t = t0
    while t + 1 < T and nl0[t + 1] <= nl0[t0] + TAIL_TOL:             # the plateau of exp alone (silence, a lengthened last letter)
        t += 1
    end = t
    for u in range(t + 1, min(T, wall, t + 1 + TAIL_VOWEL_SPAN)):      # ... and the last letter's own vowel just behind it (its first frame is the weakest: no contiguity needed)
        if nl[u] <= nl0[t0] + TAIL_TOL and nl0[u] - nl[u] >= TAIL_VOWEL_GAIN:
            end = u
    return end + 1 if T - (end + 1) >= TAIL_MIN_TRIM else T


def viterbi_spans(lp: np.ndarray, seq: list[int]):
    """Forced alignment of seq to frames. Returns list of (start,end_exclusive) per token, or None if impossible."""
    T = lp.shape[0]
    ext = [BLANK]
    for s in seq:
        ext += [s, BLANK]
    S = len(ext)
    if T < len(seq):
        return None
    e = np.array(ext)
    skip = np.array([i >= 2 and ext[i] != BLANK and ext[i] != ext[i - 2] for i in range(S)])
    d = np.full(S, NEG)
    d[0] = lp[0, BLANK]
    d[1] = lp[0, ext[1]]
    bp = np.zeros((T, S), dtype=np.int8)  # 0 stay, 1 from s-1, 2 from s-2
    for t in range(1, T):
        c0 = d
        c1 = np.concatenate(([NEG], d[:-1]))
        c2 = np.where(skip, np.concatenate(([NEG, NEG], d[:-2])), NEG)
        st = np.stack([c0, c1, c2])
        k = st.argmax(0)
        d = st.max(0) + lp[t, e]
        bp[t] = k
    s = S - 1 if d[S - 1] >= d[S - 2] else S - 2
    path = [0] * T
    for t in range(T - 1, -1, -1):
        path[t] = s
        s -= int(bp[t, s])
    spans: list[list[int]] = [[-1, -1] for _ in seq]
    for t, st_ in enumerate(path):
        if st_ % 2 == 1:
            k = st_ // 2
            if spans[k][0] < 0:
                spans[k][0] = t
            spans[k][1] = t + 1
    return [tuple(x) for x in spans]


def prefix_end(exp: list[int], dec: list[int], eps10: int = 4) -> int:
    """Where in `exp` the decoded tokens END: argmin over i of 10*Levenshtein(exp[:i], dec) + eps10*(n-i)
    (integer arithmetic so Dart gives the same tie-breaks; ties -> the smaller i). Lets a partial recitation be
    aligned to the START of the ayah instead of being scattered by a global alignment."""
    n, m = len(exp), len(dec)
    col = [10 * i for i in range(n + 1)]          # distances for dec[:0]
    for j in range(1, m + 1):
        new = [10 * j] + [0] * n
        for i in range(1, n + 1):
            new[i] = min(col[i] + 10, new[i - 1] + 10, col[i - 1] + (0 if exp[i - 1] == dec[j - 1] else 10))
        col = new
    best, bi = None, 0
    for i in range(n + 1):
        c = col[i] + eps10 * (n - i)
        if best is None or c < best:
            best, bi = c, i
    return bi


def greedy_decode(lp: np.ndarray):
    """CTC greedy decode -> (tokens, spans) with frame spans per emitted token."""
    ids = lp.argmax(-1)
    toks, spans, prev = [], [], -1
    for t, i in enumerate(ids):
        if i != BLANK and i != prev:
            toks.append(int(i)); spans.append([t, t + 1])
        elif i != BLANK and i == prev:
            spans[-1][1] = t + 1
        prev = i
    return toks, [tuple(s) for s in spans]


def edit_align(exp: list[int], dec: list[int]):
    """Levenshtein alignment. Returns per-expected-token: ('match'|'sub'|'del', decoded_index|None) and
    insertions: dict expected_index_after -> list of decoded indices inserted after that expected token (-1 = before first)."""
    n, m = len(exp), len(dec)
    D = np.zeros((n + 1, m + 1))
    D[:, 0] = np.arange(n + 1) * 1.0
    D[0, :] = np.arange(m + 1) * 1.0
    for i in range(1, n + 1):
        for j in range(1, m + 1):
            D[i, j] = min(D[i - 1, j] + 1, D[i, j - 1] + 1, D[i - 1, j - 1] + (0 if exp[i - 1] == dec[j - 1] else 1))
    i, j = n, m
    res = [None] * n
    ins: dict[int, list[int]] = {}
    while i > 0 or j > 0:
        if i > 0 and j > 0 and D[i, j] == D[i - 1, j - 1] + (0 if exp[i - 1] == dec[j - 1] else 1):
            res[i - 1] = ("match" if exp[i - 1] == dec[j - 1] else "sub", j - 1)
            i -= 1; j -= 1
        elif i > 0 and D[i, j] == D[i - 1, j] + 1:
            res[i - 1] = ("del", None)
            i -= 1
        else:
            ins.setdefault(i - 1, []).append(j - 1)
            j -= 1
    return res, ins


def token_class(ch: str) -> str:
    if ch in HARAKAT:
        return "vowel"
    if ch in MADD_SYMS:
        return "madd"
    if ch in "نںمۜ":
        return "ghunna"
    return "consonant"


def alternatives(ch: str):
    """Perturbations for GOP (spec §5.2): returns list of replacement ids (None = deletion)."""
    if ch in HARAKAT:
        return [CID[h] for h in HARAKAT if h != ch] + [None]
    out = []
    for g in CONFUSABLE:
        if ch in g:
            out += [CID[c] for c in g if c != ch and c in CID]
    return sorted(set(out))


@dataclass
class Cfg:
    cal: dict = field(default_factory=lambda: json.loads(json.dumps(DEFAULT_CALIBRATION)))
    level: str = "balanced"

    def tau(self, cls: str):
        hard, soft = self.cal["tau"][cls]
        lv = LEVELS[self.level]
        return hard + lv["hard_shift"], soft + lv["soft_shift"]


def local_gop(lp: np.ndarray, seq: list[int], p: int, span, cfg: Cfg):
    """GOP at token p with a local window (spec §5.2). Returns (gop, best_alt_id, l_canon, l_alt)."""
    W, K = cfg.cal["window_frames"], cfg.cal["context_tokens"]
    lo, hi = max(0, span[0] - W), min(lp.shape[0], span[1] + W)
    a, b = max(0, p - K), min(len(seq), p + K + 1)
    sub = seq[a:b]
    q = p - a
    seg = lp[lo:hi]
    lc = ctc_nll(seg, sub)
    best, bid, bl = math.inf, None, None
    if not alternatives(VOCAB[seq[p]]):
        return cfg.cal["no_gop_sentinel"], None, lc, None
    for alt in alternatives(VOCAB[seq[p]]):
        s2 = sub[:q] + ([] if alt is None else [alt]) + sub[q + 1:]
        la = ctc_nll(seg, s2)
        if la - lc < best:
            best, bid, bl = la - lc, alt, la
    return best, bid, lc, bl


def segment_mass(lp: np.ndarray, span, sibling_ids: list[int]):
    """log-sum-exp posterior of each sibling over the aligned segment plus one adjacent frame each side."""
    lo, hi = max(0, span[0] - 1), min(lp.shape[0], span[1] + 1)
    return {VOCAB[s]: float(lse(lp[lo:hi, s])) for s in sibling_ids}


def build_expected(words: list[dict], final_stop: bool = True):
    """Concatenate per-word wasl forms (waqf form for the last word of the ayah if final_stop).
    Returns ids, word index per token, intervals {token_index: (lo, hi)} for free-length madd runs."""
    ids, wmap, iv = [], [], {}
    for i, w in enumerate(words):
        s = w["wasl"]
        base = len(ids)
        pos_map = []                       # char position inside wasl -> token offset (letter names are separated by spaces)
        for k, ch in enumerate(s):
            pos_map.append(len(ids) - base)
            if ch == " ":                  # 2:1, 3:1, 19:1, 20:1, 26:1, 36:1, 40:1 ...: a separator, not a sound
                continue
            ids.append(CID[ch]); wmap.append(i)
        for pos, lo, hi in (w.get("intervals") or []):
            iv[base + pos_map[pos]] = (lo, hi)
    return ids, wmap, iv



# ---------------------------------------------------------------------------------------------------------------------
# v2 tajweed events (Hafs 'an 'Asim as written in QPS). Every event is judged by a local likelihood-ratio test
# (margin = min over competing pronunciations of NLL(alt) - NLL(reference) on a local window); the thresholds
# come from 5 certified-correct recordings plus reference perturbations (tools/gold). Small sample: see docs.
# Madd length is judged by TIMING (CTC spikes make likelihood useless for long madd), relative to the clip's own tempo.
# ---------------------------------------------------------------------------------------------------------------------
NASAL_SYMS = set("نم")
# kind -> (hard, soft). margin < hard => error ; margin < soft => doubt. None = never an error (weak evidence).
EVENT_TAU = {   # tajweed-v2 student: hard = below the worst correct margin (23 correct clips incl. 3 owner recordings, 5 chunk levels); soft = 10th percentile of correct margins
    "nasal_plain": (-16.0, -1.4), "ghunna_ikhfa": (-16.0, 1.0), "iqlab_shafawi": (-13.0, 0.0),
    "ghunna_shadda": (-26.0, -7.7), "shadda_idgham": (-16.0, -2.1), "qalqala": (-11.0, 0.0),
    "sukun": (-32.0, -6.4),
}
EVENT_MESSAGE = {
    "nasal_plain": "غُنّة/إخفاء في موضع إظهار", "ghunna_ikhfa": "الإخفاء أو الغُنّة غير مسموعة كما ينبغي",
    "iqlab_shafawi": "الإقلاب أو الإخفاء الشفوي غير مسموع", "ghunna_shadda": "غُنّة النون/الميم المشدّدة ناقصة",
    "shadda_idgham": "التشديد أو الإدغام غير مسموع", "qalqala": "القلقلة غير مسموعة",
    "sukun": "حرف ساكن نُطق متحرّكًا", "repeat": "كلمة مكرَّرة", "word_missing": "كلمة محذوفة",
}
MADD_TEMPO_MIN_SAMPLES = 2


def _event_kind(seq: list[str], p: int, q: int) -> str:
    ch, n = seq[p], q - p + 1
    if ch in HARAKAT: return "vowel"
    if ch in MADD_SYMS: return "madd"
    if ch == "ڇ": return "qalqala"
    if ch == "ں": return "ghunna_ikhfa"
    if ch == "۾": return "iqlab_shafawi"
    if ch in NASAL_SYMS and n >= 3: return "ghunna_shadda"
    if n >= 2: return "shadda_idgham"
    if ch in NASAL_SYMS: return "nasal_plain"
    return "consonant"


def _event_alts(seq: list[str], p: int, q: int, kind: str):
    ch, n = seq[p], q - p + 1
    if kind == "qalqala": return [("delete", [])]
    if kind == "ghunna_ikhfa":
        return [("izhar_n", ["ن"]), ("delete", []), ("short", ["ں"] * max(1, n - 1)), ("long", ["ں"] * (n + 1))]
    if kind == "iqlab_shafawi":
        return [("izhar_n", ["ن"]), ("izhar_m", ["م"]), ("ikhfa_n", ["ں"] * 3), ("delete", [])]
    if kind == "ghunna_shadda":
        return [("short2", [ch] * max(1, n - 2)), ("short1", [ch] * max(1, n - 1)), ("long", [ch] * (n + 1))]
    if kind == "shadda_idgham": return [("single", [ch]), ("long", [ch] * (n + 1))]
    if kind == "nasal_plain": return [("ikhfa_ghunna", ["ں"] * 3), ("doubled", [ch, ch])]
    if kind == "sukun": return [(f"+{h}", [ch, h]) for h in HARAKAT]
    return []


def _event_margin(lp, seq_syms, spans, p, q, alts, K=3, W=10):
    a, b = max(0, p - K), min(len(seq_syms), q + 1 + K)
    lo = max(0, spans[a][0] - W); hi = min(lp.shape[0], spans[b - 1][1] + W)
    seg = lp[lo:hi]
    canon = ctc_nll(seg, [CID[c] for c in seq_syms[a:b]])
    best, name = math.inf, None
    for nm, rep in alts:
        local = seq_syms[a:p] + list(rep) + seq_syms[q + 1:b]
        v = ctc_nll(seg, [CID[c] for c in local]) if local else ctc_nll(seg, [])
        if v - canon < best: best, name = v - canon, nm
    return best, name


_RANK = {"ok": 0, "doubt": 1, "error": 2}


def _raise(rec: dict, tier: str):
    if _RANK[tier] > _RANK[rec["tier"]]: rec["tier"] = tier


def madd_ratio_scale(spans, exp_syms, runs_, ivs):
    """Tempo = median frames from the first symbol of a fixed 2-count madd to the next token; ratio 2.0 == 2 counts."""
    ds = []
    for (p, q) in runs_:
        if exp_syms[p] in MADD_SYMS and q - p + 1 == 2 and ivs.get(p, (2, 2)) == (2, 2) and q + 1 < len(exp_syms):
            ds.append(spans[q + 1][0] - spans[p][0])
    return float(np.median(ds)) if len(ds) >= MADD_TEMPO_MIN_SAMPLES else None


def judge_madd_ratio(r: float, lo: int, hi: int, level: str):
    """Tier for a madd whose timing ratio (2.0 == two counts) is r and whose legal count range is [lo, hi].
    Timing between CTC spikes is noisy (gold: natural 2-count = 1.1..4.4), so only gross violations are errors."""
    if lo >= 4:                       # madd lazim / long: must be clearly longer than a natural madd
        if r < 3.3: return "error"
        if r < 4.5: return "doubt"
        return "ok"
    if r < 1.2: return "doubt"        # possibly shortened (never an error: spike timing is too noisy)
    if hi <= 2:                       # fixed 2 counts: clearly stretched
        if r > 12.0: return "error"   # word-final madd before a pause inflates r (correct Husary: up to 10.6)
        if r > 7.0: return "doubt"
    return "ok"


# --- evidence read straight from the student's 50 fps output ------------------------------------------------------------
# The tajweed-v2 student writes every madd count as its own spike and the qalqala / ghunna / mim-ikhfa sounds as their own
# symbols.  On 23 certified-correct clips (328+ words): natural 2-count madds decode as exactly 2 symbols in 95.5% of cases,
# every expected qalqala (n=32), ghunna run (n=19) and ikhfa-shafawi mim (n=8) has a peak posterior >= 0.547 (median 1.0), while the
# deliberate errors score 0.004-0.013 and a lazim madd cut to 2 counts decodes as 2.  Counting beats timing between CTC spikes.
PRESENCE_KINDS = {"ڇ": "qalqala", "۾": "iqlab_shafawi", "ں": "ghunna_ikhfa"}
PRESENCE_ERROR = 0.03        # peak posterior of the expected sound below this -> the sound is missing (correct min 0.085 at one level; errors 0.004-0.013)
PRESENCE_DOUBT = 0.45        # (lowest correct value seen: 0.547)
# Izhar halqi (0.7.3, from an owner objection on "فَإِنْ أَصَابَهُ"): a SUKUN noon (not tanween) followed by a throat letter must be heard plainly; the
# reader who hides it (ikhfa) leaves a weak noon, while the owner's correct readings of such a noon peak at >= 0.999 (24 cases, 4 reciters; the
# hidden one: 0.27). Tanween is left out: a certified owner reading drops the tanween noon before a hamza (peak 0.0), so it is not judged here.
IZHAR_HALQ = frozenset("ءهعحغخ")
IZHAR_PRESENCE = 0.5         # peak posterior of the noon below this -> error "not shown (hidden / missing)"
# Vowels (fatha/damma/kasra) are read from the same 50 fps output: the student separates them almost perfectly.  On 23 correct clips
# (5230 vowel-token instances, 5 chunk levels) a competing vowel with peak >= 0.8 while the expected one is <= 0.15 happened once
# (0.03%); at word-final positions a competing vowel above 0.3 happened in 0.25% of cases.  The deliberate vowel errors the old
# GOP margin missed (word-final fatha->damma / kasra->fatha ...) all score expected 0.00 vs competitor 1.00.
VOWEL_SUB_C, VOWEL_SUB_E = 0.60, 0.08   # competing vowel dominates -> error (correct hadr "هُوَ" reached 0.13)
VOWEL_SUB_CONFIRM = 0.15                # a decoded vowel substitution needs the expected vowel to be (almost) absent too
VOWEL_DOUBT_C = 0.30                    # a competing vowel is clearly present (tilted / mixed vowel) -> doubt
VOWEL_DEL_E, VOWEL_DEL_C = 0.05, 0.20   # no vowel at all -> doubt (not at the stop after the ayah's last word)
MADD_ZERO_LOG: list = []
MADD_ZERO_ERROR = True
MADD_ZERO_MAX_RATE = 14.0   # real speech rate (sounds/s) above which a vanished alif is normal: owners' errors 5-12; the sheikh's mushaf-al-hadr 28-38 (alifs dissolve, 9-20 false errors per surah)
MADD_ZERO_PEAK = 0.05   # peak posterior of the madd alif in its window: owner "ما"->"مَ" 0.000; a correct tartil "إلّا" 0.301 (never an error)
MADD_PAUSE_GAP = 24          # 50 fps frames (0.48 s) of silence after the madd: a stop, where 4-6 counts are legal


def _emissions50(lp50: np.ndarray):
    path = lp50.argmax(1)
    out, prev = [], 0
    for t, c in enumerate(path):
        c = int(c)
        if c != prev and c != 0: out.append((t, c))
        prev = c
    return out


def judge_madd_count(n: int, lo: int, hi: int, pausal: bool, alif: bool = True):
    """Tier for a madd decoded as n symbols (one per count) whose legal range is [lo, hi]; pausal = the reciter stops after it."""
    if lo >= 4:                           # lazim / muttasil: cut to 1-2 counts is wrong (correct clips never below 3)
        if n <= 2: return "error"
        if n == 3 and lo >= 6: return "doubt"
        return "ok"
    if n <= 1: return "doubt"             # shortened
    if hi <= 2:                           # fixed 2 counts
        if pausal: return "doubt" if n > 6 else "ok"
        if n >= 4: return "error" if alif else "doubt"         # 2 counts stretched to 4+ (owner recording 1:2: decoded 4); a correct clip reached 4 once in ~200 madds (a-level)
    return "ok"


def _tajweed_events(lp, exp, spans, ivs, toks, cfg, lp50=None, rate=0.0, rules=True, written_shadda=frozenset(), tanween_words=frozenset()):
    """rules=False keeps only what is tashkeel / letters: a vowel on a sukun letter, a madd letter that vanished completely, and the
    doubling of a letter that carries a WRITTEN shadda; the madd lengths, ghunna, ikhfa / idgham / iqlab and qalqala are skipped."""
    syms = [VOCAB[i] for i in exp]
    p = 0; runs_ = []
    while p < len(syms):
        q = p
        while q + 1 < len(syms) and syms[q + 1] == syms[p]: q += 1
        runs_.append((p, q)); p = q + 1
    tempo = madd_ratio_scale(spans, syms, runs_, ivs)
    shift = LEVELS[cfg.level]
    em50 = _emissions50(lp50) if lp50 is not None else None
    for (p, q) in runs_:
        kind = _event_kind(syms, p, q)
        rec = toks[p]
        if kind == "madd" and lp50 is not None:
            lo, hi = ivs.get(p, (q - p + 1, q - p + 1))
            a_ = max(0, 2 * spans[p][0] - 6)
            b_ = (2 * spans[q + 1][0] + 2) if q + 1 < len(syms) else len(lp50) - 1
            mine = [t for t, c in em50 if a_ <= t <= b_ and c == exp[p]]
            if not mine:
                # no madd symbol at all in this madd's window: a madd that was cut to nothing (the owner's "ما" read as "مَ")
                if lo <= 2 and hi <= 2 and q + 1 < len(syms) and syms[p] == "ا":   # silah waw/ya (ۥ ۦ) are legitimately dropped in hadr
                    rec["event"] = {"kind": "madd", "ratio": 0.0, "legal": [lo, hi], "tooShort": True, "pausal": False}
                    zpk = float(np.exp(lp50[a_:b_ + 1, exp[p]]).max())
                    rec["event"]["peak"] = round(zpk, 3)
                    MADD_ZERO_LOG.append((rec["sym"], round(zpk, 3)))
                    if MADD_ZERO_ERROR and zpk < MADD_ZERO_PEAK and rate <= MADD_ZERO_MAX_RATE: _raise(rec, "error")
                continue
            if not rules: continue          # only the length of the madd is a rule
            later = [t for t, _ in em50 if t > mine[-1]]
            gap = (later[0] - mine[-1]) if later else 999
            pausal = q + 1 >= len(syms) or gap >= MADD_PAUSE_GAP
            n = len(mine)
            tier = judge_madd_count(n, lo, hi, pausal, syms[p] == "ا")
            rec["madd_len"] = {"ratio": float(n), "legal": [lo, hi], "frames": b_ - a_}
            rec["event"] = {"kind": "madd", "ratio": float(n), "legal": [lo, hi], "tooShort": n < lo, "pausal": pausal}
            _raise(rec, tier)
            continue
        if kind == "madd":
            if not rules or tempo is None or q + 1 >= len(syms): continue
            d = spans[q + 1][0] - spans[p][0]
            r = d / tempo * 2.0
            lo, hi = ivs.get(p, (q - p + 1, q - p + 1))
            tier = judge_madd_ratio(r, lo, hi, cfg.level)
            rec["madd_len"] = {"ratio": round(r, 2), "legal": [lo, hi], "frames": d}
            rec["event"] = {"kind": "madd", "ratio": round(r, 2), "legal": [lo, hi], "tooShort": r < (4.5 if lo >= 4 else 1.2)}
            _raise(rec, tier)
            continue
        if kind in ("consonant", "nasal_plain") and q == p and (p + 1 >= len(syms) or (syms[p + 1] not in HARAKAT and syms[p + 1] not in MADD_SYMS)) \
                and syms[p] in CID and p + 1 < len(syms):
            # sukun: a letter with no vowel in the reference must not be pronounced with one
            m, name = _event_margin(lp, syms, spans, p, q, _event_alts(syms, p, q, "sukun"))
            hard, soft = EVENT_TAU["sukun"]
            tier = "error" if m < hard + shift["hard_shift"] else ("doubt" if m < soft + shift["soft_shift"] else "ok")
            rec["sukun"] = {"margin": round(m, 3), "alt": name}
            _raise(rec, tier)
        if rules and lp50 is not None and kind == "nasal_plain" and syms[p] == "ن" and q == p and p + 1 < len(syms) \
                and syms[p + 1] in IZHAR_HALQ and rec["w"] not in tanween_words:
            a_ = max(0, 2 * spans[p][0] - 6)
            b_ = min(len(lp50) - 1, 2 * spans[q][1] + 6)
            peak = float(np.exp(lp50[a_:b_ + 1, exp[p]]).max())
            if peak < IZHAR_PRESENCE:
                rec["event"] = {"kind": "nasal_plain", "margin": round(peak, 3), "alt": "absent", "presence": True}
                _raise(rec, "error")
                continue                                  # presence replaces the margin test when the noon is not there
        if rules and lp50 is not None and syms[p] in PRESENCE_KINDS:
            a_ = max(0, 2 * spans[p][0] - 6)
            b_ = min(len(lp50) - 1, 2 * spans[q][1] + 6)
            peak = float(np.exp(lp50[a_:b_ + 1, exp[p]]).max())
            tier = "error" if peak < PRESENCE_ERROR else ("doubt" if peak < PRESENCE_DOUBT else "ok")
            rec["presence"] = {"sym": syms[p], "peak": round(peak, 3)}
            if tier != "ok" or syms[p] in ("ڇ", "۾"):
                rec["event"] = {"kind": PRESENCE_KINDS[syms[p]], "margin": round(peak, 3), "alt": "absent", "presence": True}
            _raise(rec, tier)
            if syms[p] in ("ڇ", "۾"): continue         # presence replaces the margin test for these two sounds
        if kind in EVENT_TAU and (rules or (kind in ("shadda_idgham", "ghunna_shadda") and rec["w"] in written_shadda)):
            alts = _event_alts(syms, p, q, kind)
            m, name = _event_margin(lp, syms, spans, p, q, alts)
            hard, soft = EVENT_TAU[kind]
            tier = "ok"
            if hard is not None and m < hard + shift["hard_shift"]: tier = "error"
            elif m < soft + shift["soft_shift"]: tier = "doubt"
            rec["event"] = {"kind": kind, "margin": round(m, 3), "alt": name}
            _raise(rec, tier)
        if rules and kind == "ghunna_shadda" and tempo is not None and q + 1 < len(syms):
            r = (spans[q + 1][0] - spans[p][0]) / max(tempo, GHUNNA_TEMPO_FLOOR) * 2.0
            rec["ghunna_len"] = round(r, 2)
            if r > GHUNNA_ERROR_RATIO:
                rec["event"] = {"kind": "ghunna_shadda", "margin": round(r, 2), "alt": "long", "ratio": round(r, 2)}
                _raise(rec, "error")
            elif r > GHUNNA_DOUBT_RATIO:
                _raise(rec, "doubt")


def _vowel_presence(rec, lp50, exp, spans, p, wmap, n_words, align50, dec50):
    """Vowel verdict from the 50 fps output, timing-free where it matters.
    1) the greedy 50 fps decode is edit-aligned to the expected sequence: a vowel decoded as ANOTHER vowel is an error (1 in 5230 correct
       vowels), a vowel replaced by a non-vowel symbol or missing inside a word is a doubt; a missing WORD-FINAL vowel is accepted (3.6% of
       correct word-final vowels are dropped in hadr and at stops);
    2) peaks of the expected / competing vowels around the token: a competing vowel that is clearly present (tilted or mixed vowel) is a doubt,
       and one that dominates (>=0.6 vs expected <=0.08) is an error."""
    ch = rec["sym"]
    # the vowel(s) decoded right after the nearest aligned expected token before this vowel (before any consonant / madd letter)
    dprev = -1
    for j in range(p - 1, -1, -1):
        if align50[j][1] is not None:
            dprev = align50[j][1]
            break
    gv = []
    k = dprev + 1
    while k < len(dec50) and VOCAB[dec50[k]] in HARAKAT:
        gv.append(VOCAB[dec50[k]])
        k += 1
    status = "match" if ch in gv else ("sub" if gv else "del")
    dsym = next((h for h in gv if h != ch), None)
    a_ = max(0, 2 * spans[p][0] - 4)
    b_ = min(len(lp50) - 1, 2 * spans[p][1] + 4)
    pk = {h: float(np.exp(lp50[a_:b_ + 1, CID[h]]).max()) for h in HARAKAT}
    e = pk[ch]
    comp = max((h for h in HARAKAT if h != ch), key=lambda h: pk[h])
    c = pk[comp]
    word_final = all(wmap[j] != wmap[p] or VOCAB[exp[j]] in "اۦۥـ" for j in range(p + 1, len(exp)))
    tier, alt = "ok", "∅"
    if status == "sub":
        # decoded as another vowel; if the expected vowel is clearly present around the token the two signals disagree (semivowel
        # confusions such as fatha+waw-sukun heard as damma+waw, alignment shifted by a madd-count mismatch) -> only a doubt
        tier, alt = ("error" if e <= VOWEL_SUB_CONFIRM else "doubt"), dsym
    elif status == "del" and not word_final:
        tier = "doubt"
    if c >= VOWEL_SUB_C and e <= VOWEL_SUB_E:
        # The peaks are read in a window placed by the forced alignment. When a sound before this vowel was not heard (a clipped start,
        # a swallowed letter) the alignment slips and the window lands on the NEIGHBOUR's vowel (feedback S008A003W01: ذِ judged
        # 'heard fatha' while the greedy decode read the kasra, and the fatha was the next letter's). So a dominating competitor is an
        # error only when the greedy decode itself read another vowel here ('sub'); if it read the expected vowel or nothing, it is a doubt.
        tier, alt = ("error" if status == "sub" else "doubt"), comp
    elif c >= VOWEL_DOUBT_C and tier == "ok": tier, alt = "doubt", comp
    rec["v50"] = {"status": status, "dec": dsym, "comp": comp, "e": round(e, 3), "c": round(c, 3)}
    rec["vowel_peaks"] = {k: round(v, 3) for k, v in pk.items()}
    rec["gop"] = round(float(np.log(e + 1e-4) - np.log(c + 1e-4)), 4)
    rec["alt"] = alt
    rec["free"] = "sub" if alt != "∅" else ("del" if status == "del" else "match")
    rec["tier"] = tier


# Waqf: the last word of the ayah is read with a stop (sukun), so a harakah pronounced after its last letter is an error.
# The reference carries no final vowel there, so before this check an extra damma/fatha/kasra was silently ignored.
# Test = (a) greedy decode emitted a vowel after the last expected token, or (b) the model prefers "reference + vowel" over
# "reference" (margin = NLL(ref) - NLL(ref+vowel) > 0). On 46 certified-correct clips (23 x 2 chunk levels) the margin never
# exceeded -4.3 and (a) never fired; the owner recording 103:3 rec_b reaches -2.92. So: error only when margin > 0 (a >=2.9-nat gap
# from the worst certified-correct case) and NO doubt tier (a weak trailing-vowel hint must not create "غير حاسم").
# No real positive recording yet.
WAQF_VOWEL_HARD = 0.0


def _waqf_vowel(lp_v, exp, dec, ins, toks):
    last = len(exp) - 1
    if last < 0 or VOCAB[exp[last]] in HARAKAT:
        return
    heard = [VOCAB[dec[j]] for j in ins.get(last, []) if VOCAB[dec[j]] in HARAKAT]
    base = ctc_nll(lp_v, exp)
    margin, alt = max((base - ctc_nll(lp_v, exp + [CID[h]]), h) for h in HARAKAT)
    if not (heard or margin > WAQF_VOWEL_HARD):
        return
    rec = toks[last]
    if _RANK["error"] >= _RANK[rec["tier"]]:
        rec["event"] = {"kind": "waqf_vowel", "margin": round(margin, 3), "alt": heard[0] if heard else alt}
    _raise(rec, "error")


# Repeated word: the reciter says a word twice. The greedy decode then holds a complete extra copy of that word that the alignment
# has to treat as an insertion (insertions were never judged before). Test = an inserted run whose consonants (repeats collapsed)
# equal the consonants of the word right before or right after the insertion point, at least 2 of them. Full-word equality is
# very specific; measured false positives on the 23 correct clips: see test_repeat.py.
REPEAT_MIN_CONS = 2


def _collapse(seq):
    out = []
    for c in seq:
        if not out or out[-1] != c: out.append(c)
    return out


def _skel(syms):
    return _collapse([("ن" if c in "ںۜ" else c) for c in syms if token_class(c) in ("consonant", "ghunna")])


def _repeated_words(exp, wmap, dec, ins, toks):
    """Greedy-decode consonant skeleton contains a word's consonant skeleton twice in a row (W W, or W[:-1]+W when the boundary
    consonants merge) while the reference has no such repeat. Alignment is useless here (it absorbs the copy as substitutions)."""
    nw = (max(wmap) + 1) if wmap else 0
    dsk = _skel([VOCAB[t] for t in dec])
    refsk = _skel([VOCAB[t] for t in exp])
    ref_words = [_skel([VOCAB[exp[j]] for j in range(len(exp)) if wmap[j] == w]) for w in range(nw)]
    for w, W in enumerate(ref_words):
        if len(W) < REPEAT_MIN_CONS: continue
        if (w + 1 < nw and ref_words[w + 1] == W) or (w > 0 and ref_words[w - 1] == W): continue   # the text itself repeats the word
        if len(W) == 2 and (W[0] in "من" or W[1] in "من"): continue   # "من"/"ما"-like 2-letter nasal words: decode noise at the early chunk level made false repeats
        forms = [W + W, W + ["ء"] + W] + ([W[:-1] + W] if W[-1] == W[0] else [])
        n = len(dsk)
        def has(seq, f): return any(seq[k:k + len(f)] == f for k in range(len(seq) - len(f) + 1))
        if any(has(refsk, f) for f in forms): continue   # the pattern arises from the text itself (e.g. "الله ... إله")
        hit = any(has(dsk, f) for f in forms)
        if hit:
            first = next(j for j in range(len(exp)) if wmap[j] == w)
            rec = toks[first]
            rec["event"] = {"kind": "repeat", "alt": "".join(W)}
            _raise(rec, "error")


# Wasl (the reciter goes on into the next ayah): the ayah-final word is read with its harakah, so none of the vowels is an error
# EXCEPT a different one than the Quranic text has. Error only if a wrong vowel is preferred over BOTH "none" and the right one
# (margin > 0). On the 90 ayah boundaries of two continuous correct recordings (sheikh r55, fast reciter r65) the margin never
# exceeded -4.35, so threshold 0 leaves >4 nats of room. No real recording of the mistake yet.
WASL_VOWEL_HARD = 0.0
_FINAL_VOWEL = {"ً": "َ", "ٌ": "ُ", "ٍ": "ِ", "َ": "َ", "ُ": "ُ", "ِ": "ِ", "ٞ": "َ", "ٗ": "ُ", "ٖ": "ِ"}


def final_vowel(uthmani: str):
    """The harakah the LAST letter of an Uthmani word carries when the reader goes on (tanween -> its short vowel); None if it has none."""
    cur, seat = None, False                       # seat: a fathatan was just written, its alif is only a seat (not a letter that is read)
    for ch in uthmani:
        if ch in _FINAL_VOWEL:
            cur = _FINAL_VOWEL[ch]
            seat = ch in "ًٞ"
        elif ch == "ا" and seat:
            seat = False
        elif "ء" <= ch <= "ي" or ch in "ٱۥۦ":   # a new letter: marks seen so far belonged to the previous one
            cur, seat = None, False
        elif ch in "ْۡ۟":                              # sukun / silent-letter marks
            cur, seat = None, False
    return cur


def _last_letter(uthmani: str) -> str:
    last = ""
    for ch in uthmani:
        if "ء" <= ch <= "ي" or ch in "ٱ":
            last = ch
    return last


def continue_form(words: list[dict]) -> list[dict]:
    """Expected words when the reciter goes on into the next ayah. The reference gives the ayah-final word in its STOP form; the stop-form
    sounds that do not exist in wasl are
      * the tanween-fathatan alif ("عَلِيمًا": stop ...مَاا, wasl ...مَن): dropped with its madd interval (the nasal that follows depends
        on the next ayah's first letter, so it is not required);
      * the ta marbuta read as ha ("ٱلْآخِرَةُ": stop ...رَه, wasl ...رَت): ha -> ta.
    Other stop/wasl differences at an ayah end (silah of a final ha, reduced madd) stay as they are: extra sounds are insertions and are not judged."""
    last = words[-1]
    u, wasl = last["uthmani"], last["wasl"]
    if any(ch in u for ch in "ًٞ") and wasl.endswith("اا"):
        w = dict(last)
        w["wasl"] = wasl[:-2]
        w["intervals"] = [iv for iv in (last.get("intervals") or []) if iv[0] < len(w["wasl"])]
        return words[:-1] + [w]
    if _last_letter(u) == "ة" and wasl.endswith("ه"):
        w = dict(last)
        w["wasl"] = wasl[:-1] + "ت"
        return words[:-1] + [w]
    return words


def _wasl_vowel(lp_v, exp, uthmani, toks):
    want = final_vowel(uthmani)
    last = len(exp) - 1
    if want is None or last < 0 or VOCAB[exp[last]] in HARAKAT:
        return
    base = ctc_nll(lp_v, exp)
    right = ctc_nll(lp_v, exp + [CID[want]])
    margin, alt = max((min(base, right) - ctc_nll(lp_v, exp + [CID[h]]), h) for h in HARAKAT if h != want)
    if margin <= WASL_VOWEL_HARD:
        return
    rec = toks[last]
    if _RANK["error"] >= _RANK[rec["tier"]]:
        rec["event"] = {"kind": "wasl_vowel", "margin": round(margin, 3), "alt": alt, "want": want}
    _raise(rec, "error")


def speech_rate(exp, spans, tempo=1.0, fps=25.0):
    """Real speaking rate in expected sounds per second of REAL speech (tempo = mel stretch factor, 1 = none). inf when degenerate."""
    sec = (spans[-1][1] - spans[0][0]) / fps / max(tempo, 1e-6)
    return len(exp) / sec if sec > 0 else math.inf


def _carrier(exp: list[int], wmap: list[int], p: int):
    """The letter that carries the vowel at token p (nearest earlier consonant/ghunna token of the SAME word), for the reciter-facing message."""
    for j in range(p - 1, -1, -1):
        if wmap[j] != wmap[p]: return None
        if token_class(VOCAB[exp[j]]) in ("consonant", "ghunna"): return VOCAB[exp[j]]
    return None


def resolve_doubts(toks: list[dict]):
    """Decisive policy (0.9.2): a doubt is never shown. Measured on the gold set (tools/gold, 23 certified-correct runs, 19 deliberately wrong clips):
    every kind of doubt token had precision <= 40% (vowel doubts: 1 true of 51; see HADR/REPORT_0_9_2), so a doubt is resolved to 'ok' while every
    certain error stays an error. The original tier is kept in rec['resolved'] for diagnostics."""
    for rec in toks:
        if rec["tier"] == "doubt":
            rec["resolved"] = "doubt"
            rec["tier"] = "ok"


# ---------------------------------------------------------------------------------------------------------------------
# Tafkheem / tarqeeq NOTES (0.7.4).  The student's tafkheem head (class 0 blank, 1 mofakham, 2 moraqaq, 3 low_mofakham; one spike per UNIT = a letter with
# its vowel, 50 fps) is compared with the phonetizer's label of each unit (`words[i]["tk"]`, merged into qps_reference.bin by scripts/merge_tafkheem.py, used
# only when the crc of the word's phonemes matches).  The result is ADVISORY: it is written on the token ("tk"), never changes a tier, and shows in the word
# sheet.  Evidence so far: agreement with the phonetizer 150/152 on correct readings; the head reacted to all four deliberate errors of the owner.
# ---------------------------------------------------------------------------------------------------------------------
TK_NOTE_CONF = 0.4           # the head is at least this sure of the WRONG class somewhere in the unit's window ...
TK_NOTE_GAP = 0.2            # ... and the expected class is weaker by at least this much
# 0.7.6: a CLEAR case is a verdict, not a hint. The head is >= TK_ERR_CONF sure of the wrong class AND the expected class is all but absent
# (<= TK_ERR_OTHER) in the unit's whole window -> tier "error" with event kind "tafkheem" (a tajweed error, shown with the others).  Evidence: the owner's
# deliberate errors score 1.00 vs 0.00 (ض read as د, a heavy ra in «فِرْعَوْنَ»); in correct readings the only confident disagreement at the very start of a
# clip is the first frame of the recording (p = 1.00 at t = 0), so no unit that begins within TK_SKIP_FRAMES (0.24 s) of the start can be an error.
TK_ERR_CONF = 0.60           # 0.7.8 (was 0.95 / 0.10): on 10 deliberate-error recordings and 9 clean ones a full-context pass finds 10/10 at 0.60/0.30 with no false error
TK_ERR_OTHER = 0.30
TK_SKIP_FRAMES = 12
# 0.7.7: THE RULE NO LONGER NEEDS THE LABEL FILE FOR THE COMMON MISTAKES.  The seven istila letters are heavy in every context, so with or without the
# phonetizer's labels a unit of one of them is expected heavy ('M'), and its alif/madd right after it too; every other consonant except ra and lam (whose
# heaviness depends on the context and needs the labels) is expected light ('R').  Both directions are judged: heavy where light is required (د read as ض, ت as ط,
# س as ص, ذ as ظ ...) and light where heavy is required (ص as س, ض as د ...).  Labels, when the word has usable ones, replace the rule.
TK_HEAVY_LETTERS = frozenset("صضطظخغق")
TK_CONTEXT_LETTERS = frozenset("رل")        # heavy or light by the context: judged only with labels
# Only plain letters are judged: the special symbols (the qalqala echo ڇ, the nasal marks ں ۾ ...) have no heaviness of their own.
TK_PLAIN_LETTERS = frozenset("ءبتثجحخدذرزسشصضطظعغفقكلمنهويا")
# A unit is judged only if the phoneme head heard, inside the unit's window, the unit's own letter or a letter it is CONFUSED with (TK_FAMILY: the emphatic
# pairs ص/س ض/د ط/ت ظ/ذ and their neighbours in the mouth).  A window with no sound, or with a letter that has nothing to do with this one (فَ, مَ, ه in the window
# of a خ), is a slipped alignment and says nothing about this unit.  Measured on the owner's recordings: every genuine substitution is a family member
# (س for ص, د for ض, ط for ت, ض for د ...), every false verdict of the earlier rules had an empty window or an unrelated letter.
TK_FAMILY = {"ص": "سزش", "س": "صشز", "ض": "دظذ", "د": "ضتذ", "ط": "تد", "ت": "طدث", "ظ": "ذزض", "ذ": "ظزد", "خ": "حك", "ح": "خه", "غ": "عق", "ع": "غء",
             "ق": "كءغ", "ك": "قخ", "ر": "ل", "ل": "ر"}
# A LIGHT expectation is judged only for the letters whose heavy reading is a real mistake: the light partners of the istila letters (س د ت ذ ك ح) and, with
# labels, ra / lam / alif.  Other letters (the pharyngeals ع ه, و ج ف ن ...) take colour from a heavy neighbour and would only raise false alarms.
# every plain light letter can be read heavy (the head spikes M for any unit: 985 light units on 41 recordings, 3 with M >= 0.45, all >= 0.98 - ع ف ن)
TK_LIGHT_CHECKED = frozenset("بتثجحدذزسشعفكمنه") | frozenset("رلا")
TK_LIGHT_CORE = frozenset("سدتذكح") | frozenset("رلا")   # the letters judged for thickening before 0.9.8; the others need a stronger proof (114:1 «الناس»: ن M 0.78 / R 0.66 on a correct reading)
TK_STRONG_EXT = 0.70           # 0.9.15: was 0.90; 2:17 «نارًا» (thick noon, M 0.75, nothing against it) was missed
TK_EXT_RIGHT_OK = 0.30          # ... but any spike of the REQUIRED class >= 0.30 in the same unit blocks it (114:1 «الناس»: M 0.78 with R 0.66 on a correct reading)
TK_CODE = {1: "M", 2: "R", 3: "L"}


def _tk_labels_ok(word: dict) -> bool:
    tk = word.get("tk")
    if not tk:
        return False
    s = word["wasl"]
    return tk.get("n") == len(s) and (tk.get("h") is None or tk["h"] == zlib.crc32(s.encode("utf-8")))


TK_ACTIVE_PAD = 2            # frames added either side of the speaking span (first .. last non-blank frame of the phoneme head)


# ---------------------------------------------------------------------------------------------------------------------
# 0.9.7 — tafkheem / tarqeeq decided by ORDER, not by window maxima.   (root causes found on the owner's six objection records, 2026-12-10)
#   1. A unit's evidence used to be the max of the head's probabilities over a +-4 frame window, and the OPPOSITE class counted as "the expected class is
#      present" even when that spike belonged to the NEXT unit («مُسْتَقِيم»: M for the sin at 3.24 s, R of the ta 2 frames later -> the sin was never flagged).
#      Now the head's spikes (greedy CTC peaks) are ASSIGNED to the expected units in order (one spike serves one unit, edit-distance DP over time distance),
#      and a unit is judged by the spike it owns.
#   2. A heavy letter read light is very often heard by the PHONEME head as its light partner (ط->ت, ص->س, ض->د, ظ->ذ, ق->ك) while the tafkheem head emits NO spike
#      for it (7:1 «صراط»: ت heard, no spike).  That is now evidence of its own (TK_PARTNER): partner heard and own letter not heard = tarqeeq, error.
#   3. Two levels of proof: STRONG (the owned spike is >= TK_STRONG sure of the wrong class) or CORROBORATED (>= TK_CORR and the phoneme head heard the
#      partner letter).  Weaker evidence (>= TK_NOTE_CONF) makes the token a DOUBT: in a quick (live-window) pass that keeps the word from being finalised, so it
#      waits for the full-context pass (which resolves doubts: `resolve_doubts`); in the full-context pass a doubt becomes "ok".
# ---------------------------------------------------------------------------------------------------------------------
TK_CARRIER_OK = 0.80          # an alif/madd after a heavy letter: if THAT letter's own spike is M >= this, the alif's lone «light» spike is a contradiction, not a verdict (2:17 «أضاءت»: reader said both heavy)
TK_STRONG = 0.80             # a HEAVY letter read light: the head is least sure of the ghain / kha / qaf (it said light 0.55 for a correct ghain), so the bar is high
TK_STRONG_LIGHT = 0.60       # a LIGHT letter read heavy: 700 judged units on 41 recordings are bimodal (525 below .35, 75 above .9), the few in between were thickened letters
TK_CORR = 0.50
TK_HOLD = 0.35               # weaker than that is no evidence at all; between TK_HOLD and the proof levels the token is a DOUBT (held for the full-context pass)
TK_SPIKE_MIN = 0.30          # a head peak weaker than this is not a spike
TK_PAD = 4                   # frames (50 fps) of slack either side of a unit's span when pairing it with a spike
TK_MAX_GAP = 20              # a spike farther than this from a unit's padded span cannot belong to it (0.40 s); the head bunches its spikes after a long madd
TK_ERR_GAP = 0               # ... but only a spike INSIDE the unit's padded span can convict it; a farther one leaves a doubt
TK_SURE_OWN = 0.90           # a heavy letter whose own spike (inside its span) says light with this much is an error even if the phoneme head heard another letter there (خ->ف)
TK_C_MISS = 0.5              # DP: a unit without a spike
TK_C_EXTRA = 0.5             # DP: a spike without a unit
TK_RIGHT_OK = 0.80           # a spike of the REQUIRED class this sure inside the same unit outweighs a wrong one beside it
TK_C_CLASS = 0.25            # DP: a spike whose class is not the unit's expected one (a tie-breaker only: a sure spike still keeps its unit when the alternative is a far one)
TK_PARTNER = {"ص": "س", "ض": "د", "ط": "ت", "ظ": "ذ", "ق": "ك", "س": "ص", "د": "ض", "ت": "ط", "ذ": "ظ", "ك": "ق"}


def _tk_spikes(P, am):
    """Greedy-CTC peaks of the tafkheem head: [(frame, class, prob)] one per run of the same non-blank argmax (frame = the run's most confident one)."""
    out, f, F = [], 0, len(P)
    while f < F:
        c = int(am[f])
        if c == 0:
            f += 1
            continue
        g, best = f, f
        while g < F and int(am[g]) == c:
            if P[g, c] > P[best, c]:
                best = g
            g += 1
        out.append((best, c, float(P[best, c])))
        f = g
    return out


def _tk_gap(u, f):
    lo, hi = u["lo"] - TK_PAD, u["hi"] + TK_PAD
    return 0 if lo <= f <= hi else (lo - f if f < lo else f - hi)


def _tk_assign(units, spikes):
    """Order-preserving assignment of spikes to units (edit-distance DP). Returns [spike index or None] per unit."""
    n, m = len(units), len(spikes)
    INF = 1e18
    dp = [[INF] * (m + 1) for _ in range(n + 1)]
    bt = [[0] * (m + 1) for _ in range(n + 1)]
    dp[0][0] = 0.0
    for i in range(n + 1):
        for j in range(m + 1):
            if i == 0 and j == 0:
                continue
            best, b = INF, 0
            if i > 0 and dp[i - 1][j] + TK_C_MISS < best:
                best, b = dp[i - 1][j] + TK_C_MISS, 1
            if j > 0 and dp[i][j - 1] + TK_C_EXTRA < best:
                best, b = dp[i][j - 1] + TK_C_EXTRA, 2
            if i > 0 and j > 0:
                g = _tk_gap(units[i - 1], spikes[j - 1][0])
                if g <= TK_MAX_GAP:
                    code = units[i - 1]["code"]
                    miss = code is not None and (spikes[j - 1][1] == 2) == (code in ("M", "L"))
                    c = dp[i - 1][j - 1] + 0.9 * g / TK_MAX_GAP + (TK_C_CLASS if miss else 0.0)
                    if c < best:
                        best, b = c, 3
            dp[i][j], bt[i][j] = best, b
    own: list = [None] * n
    i, j = n, m
    while i > 0 or j > 0:
        b = bt[i][j]
        if b == 3:
            own[i - 1] = j - 1
            i, j = i - 1, j - 1
        elif b == 1:
            i -= 1
        else:
            j -= 1
    return own


def _tk_units(toks, exp, spans, wmap, words):
    """Every UNIT of the expected phonemes (what the head emits one spike for): a letter with its vowel, a doubled letter run, a madd run.
    [{p, e, w, sym, cls, code (M/L/R, or None = not judged), lo, hi (50 fps)}]"""
    byw: dict[int, list[int]] = {}
    for p, w in enumerate(wmap):
        byw.setdefault(w, []).append(p)
    units = []
    for i in sorted(byw):
        idx = byw[i]
        if i >= len(words):
            continue
        s = words[i]["wasl"]
        pos = [k for k, ch in enumerate(s) if ch != " "]
        aligned = len(pos) == len(idx)
        labelled = aligned and _tk_labels_ok(words[i])
        codes = {off: c for off, c in words[i]["tk"]["t"]} if labelled else {}
        prev_consonant = None
        j = 0
        while j < len(idx):
            p = idx[j]
            cls = toks[p]["class"]
            sym = VOCAB[exp[p]]
            if cls == "vowel":
                j += 1
                continue
            k = j
            if cls == "madd":
                while k + 1 < len(idx) and toks[idx[k + 1]]["class"] == "madd":
                    k += 1
                e = idx[k]
            else:
                while k + 1 < len(idx) and toks[idx[k + 1]]["class"] in ("consonant", "ghunna") and exp[idx[k + 1]] == exp[p]:
                    k += 1                                             # a doubled letter (shadda) is ONE unit
                if k + 1 < len(idx) and toks[idx[k + 1]]["class"] == "vowel":
                    k += 1
                e = idx[k]
            code = None
            if aligned:
                if labelled:
                    code = codes.get(pos[j], "R")
                    if cls == "madd" and sym != "ا":
                        code = None
                elif cls == "madd":
                    code = "M" if (sym == "ا" and prev_consonant in TK_HEAVY_LETTERS) else None
                elif sym in TK_HEAVY_LETTERS:
                    code = "M"
                elif sym in TK_CONTEXT_LETTERS:
                    code = None
                else:
                    code = "R"
            if cls != "madd":
                prev_consonant = sym
            units.append({"p": p, "e": e, "w": i, "sym": sym, "cls": cls, "code": code, "lo": 2 * spans[p][0], "hi": 2 * spans[e][1]})
            j = k + 1
    return units


def _tafkheem_notes(toks, exp, spans, wmap, words, tk50, lp50=None):   # lp50: the phoneme stream OF THE SAME PASS as tk50
    """tk50 [F,4] log-probs of the tafkheem head at 50 fps (lead dropped, same time axis as lp50).
    The head holds its "light" class with p = 1.00 over the silence before and after the reading (114:1: frames 0..41 before the first sound), so only the
    frames of the SPEAKING span count as evidence: from the first to the last frame where the phoneme head is not blank (+ TK_ACTIVE_PAD)."""
    P = np.exp(np.asarray(tk50, dtype=np.float64))
    F = len(P)
    active = np.ones(F, dtype=bool)
    am50 = np.asarray(lp50)[:F].argmax(1) if lp50 is not None and len(lp50) >= F else None
    if am50 is not None:
        nb = np.nonzero(am50 != 0)[0]
        active[:] = False
        if len(nb):
            active[max(0, nb[0] - TK_ACTIVE_PAD):nb[-1] + TK_ACTIVE_PAD + 1] = True
    P = np.where(active[:, None], P, np.array([1.0, 0.0, 0.0, 0.0]))     # outside the speaking span: blank, no evidence
    spikes = [sp for sp in _tk_spikes(P, P.argmax(1)) if sp[2] >= TK_SPIKE_MIN]
    units = _tk_units(toks, exp, spans, wmap, words)
    own = _tk_assign(units, spikes)
    taken = {k for k in own if k is not None}
    for ui, u in enumerate(units):
        code, sym, p = u["code"], u["sym"], u["p"]
        if code is None or sym not in TK_PLAIN_LETTERS:
            continue
        heavy_expected = code in ("M", "L")
        if not heavy_expected and sym not in TK_LIGHT_CHECKED:
            continue
        lo, hi = max(0, u["lo"] - 4), min(F, u["hi"] + 4)
        if hi <= lo:
            continue
        heard = set()
        if am50 is not None:
            heard = {VOCAB[c] for c in am50[lo:hi] if c != 0 and VOCAB[c] in TK_PLAIN_LETTERS}
            if not (sym in heard or (heard & set(TK_FAMILY.get(sym, "")))):
                # nothing in this window is this letter or its confusion: the alignment may have slipped - unless the head's own spike for a heavy letter
                # sits inside the unit and is sure it is light (kha heard as fa: both heads agree there is no kha)
                k0 = own[ui]
                if not (heavy_expected and k0 is not None and _tk_gap(u, spikes[k0][0]) <= TK_ERR_GAP and float(P[spikes[k0][0]][2]) >= TK_SURE_OWN):
                    continue
        partner = TK_PARTNER.get(sym)
        corroborated = partner is not None and partner in heard and (sym not in heard if heavy_expected else True)
        # the evidence of a unit: the spike it owns, plus the SURPLUS spikes (owned by no unit) that fall inside its own padded span - the head sometimes emits
        # two or three for one letter (the old «الصِّرَٰطَ» take: light 0.99, light 0.61, heavy 0.66 inside the sad). A convicting spike counts unless a sure
        # spike of the REQUIRED class stands beside it.
        k = own[ui]
        cands = ([k] if k is not None else []) + [j for j in range(len(spikes)) if j not in taken and _tk_gap(u, spikes[j][0]) <= TK_ERR_GAP]
        wrong = right = 0.0
        heard_code = None
        inside = False
        for j in cands:
            row = P[spikes[j][0]]
            if heavy_expected:
                w_, r_, hc = float(row[2]), float(row[1] + row[3]), "R"
            else:
                w_, r_, hc = float(row[1] + row[3]), float(row[2]), ("M" if row[1] >= row[3] else "L")
            if _tk_gap(u, spikes[j][0]) <= TK_ERR_GAP:
                inside = True
            if w_ > wrong:
                wrong, heard_code = w_, hc
            right = max(right, r_)
        bar = TK_STRONG if heavy_expected else (TK_STRONG_LIGHT if sym in TK_LIGHT_CORE else TK_STRONG_EXT)
        sure_right = right >= (TK_RIGHT_OK if heavy_expected or sym in TK_LIGHT_CORE else TK_EXT_RIGHT_OK)
        strong = inside and wrong >= bar and not sure_right
        corr = inside and wrong >= TK_CORR and corroborated and not sure_right
        # no spike of its own, but the phoneme head heard the light partner of a heavy letter and not the letter itself (ط->ت): tarqeeq, as the ear hears it
        silent = not cands and heavy_expected and corroborated
        if (strong or corr) and u["cls"] == "madd" and heavy_expected and ui > 0 and units[ui - 1]["w"] == u["w"]:
            kc = own[ui - 1]
            if kc is not None and spikes[kc][1] == 1 and spikes[kc][2] >= TK_CARRIER_OK:
                strong = corr = False                                  # the carrier letter sounds heavy: the alif is a doubt (held), not an accusation
                sure_right = True
        if strong or corr or silent:
            toks[p]["tk"] = {"exp": code, "heard": "R" if silent else heard_code, "conf": round(wrong, 3), "other": round(right, 3)}
            if u["lo"] >= TK_SKIP_FRAMES and toks[p]["tier"] in ("ok", "doubt"):
                toks[p]["event"] = {"kind": "tafkheem", "margin": round(wrong, 3), "alt": code + toks[p]["tk"]["heard"]}
                _raise(toks[p], "error")
        elif wrong >= TK_HOLD or (not cands and heavy_expected and partner is not None and partner in heard) or (cands and wrong >= bar and (sure_right or not inside)):
            toks[p]["tk"] = {"exp": code, "heard": heard_code or "R", "conf": round(wrong, 3), "other": round(right, 3)}
            _raise(toks[p], "doubt")                                   # held for the full-context pass; a full-context (decisive) pass resolves it to ok


# 0.9.10 — the PARTNER rule.  The owner's observation (record 1:6 «المستقيم», 2026-12-12): the letter that should be flagged is the one the log shows as the least
# confident - the sin 6.1 against its emphatic partner «ص» (every other consonant 10..99).  The phoneme head's own likelihood-ratio test of a letter against its emphatic /
# plain partner (س/ص ت/ط د/ض ذ/ظ ك/ق) needs no tafkheem head at all and works in the quick window too.  Measured on the owner's records: a gop <= 7.5 against the PARTNER
# catches 21 of 26 error units (every thick sin of «المستقيم»: 4.8 / 5.2 / 7.1), and flags 4 of 86 partner units on 20 correct Husary / Shuraym clips (0.2 per clip).
# The owner asked for this strictness: TK_PARTNER_GOP is the only knob (lower = fewer accusations).
TK_PARTNER_GOP = 7.5
# ك/ق are left out: 3 of the 12 false flags on expert clips and not one of the owner's error units (his thick kaf of «كفروا» scores 15.5)
TK_PARTNER_RULE = {a: b for a, b in TK_PARTNER.items() if a not in "كق"}


def _partner_confusion(toks, exp, spans, wmap):
    for p, t in enumerate(toks):
        if t["class"] != "consonant" or t.get("gop") is None or t["tier"] not in ("ok", "doubt"):
            continue
        sym = VOCAB[exp[p]]
        partner = TK_PARTNER_RULE.get(sym)
        if partner is None or t.get("alt") != partner or t["gop"] > TK_PARTNER_GOP:
            continue
        if p > 0 and wmap[p - 1] == wmap[p] and exp[p - 1] == exp[p] and toks[p - 1]["class"] == "consonant":
            continue                                                  # the second letter of a doubled one: the first one carries the verdict
        if 2 * spans[p][0] < TK_SKIP_FRAMES:
            continue
        heavy = sym in TK_HEAVY_LETTERS
        code, heard = ("M", "R") if heavy else ("R", "M")
        conf = round(min(1.0, 0.5 + (TK_PARTNER_GOP - t["gop"]) / (2 * TK_PARTNER_GOP)), 3)
        t["tk"] = {"exp": code, "heard": heard, "conf": conf, "other": 0.0}
        t["event"] = {"kind": "tafkheem", "margin": round(t["gop"], 3), "alt": code + heard}
        _raise(t, "error")


# 0.9.12 — a letter the phoneme head HEARS AS its voicing / emphasis neighbour (ذ heard as ث, ث / ز heard as ذ): the head's own free decode, as the ear takes it.
# (2:51 «ٱتَّخَذْتُمُ»: dhal read as tha - free decode «sub ث», gop 2.1 - was resolved to ok with the other doubts.)  On the 20 expert clips (40 runs) not one such substitution occurs.
TK_LETTER_CONFUSION = {"ذ": "ثز", "ث": "ذ", "ز": "ذ"}
TK_LETTER_CONFUSION_GOP = 10.0


def _letter_confusion(toks, exp):
    for p, t in enumerate(toks):
        if t["class"] != "consonant" or t.get("free") != "sub" or t["tier"] not in ("ok", "doubt"):
            continue
        heard = t.get("decoded")
        if heard is None or heard not in TK_LETTER_CONFUSION.get(VOCAB[exp[p]], ""):
            continue
        if t.get("gop") is not None and t["gop"] > TK_LETTER_CONFUSION_GOP:
            continue
        _raise(t, "error")


# 0.9.13 — a PAUSE between two words is a STOP (waqf) on the first one, and a stop has its own rules: no final vowel, qalqala, tanween alif, ta marbuta as ha ...
# (2:49 «ٱلْعَذَابِ»: the reader stopped on the baa and did not echo it; the judge expected the connected form «ـبِ» and forgave the missing kasra, so the missing qalqala was never looked for.)
# The pause is read from the forced alignment itself: the gap between the last sound of word k and the first of word k+1.  On the owner's 2:49 recording the pause is 27 frames (1.08 s) and every
# other word gap is <= 6 frames (0.24 s).  The word is then judged in its STOP form (`stop` in the reference: the connected form with only its tail replaced, see scripts/add_stop_forms.py).
PAUSE_FRAMES = 15            # 0.6 s at 25 fps


def stop_form(word: dict) -> str:
    return word.get("stop") or word["wasl"]


def pause_stops(words, wmap, spans) -> list[int]:
    first, last = {}, {}
    for p, w in enumerate(wmap):
        first.setdefault(w, p)
        last[w] = p
    out = []
    for k in range(len(words) - 1):
        if k in last and k + 1 in first and spans[first[k + 1]][0] - spans[last[k]][1] >= PAUSE_FRAMES:
            out.append(k)
    return out


def stop_keep(word: dict) -> int:
    """How many leading characters the stop form shares with the connected form (the rest is the TAIL the stop replaces)."""
    sf, wl = stop_form(word), word["wasl"]
    k = 0
    while k < min(len(sf), len(wl)) and sf[k] == wl[k]:
        k += 1
    return k


def stopped_words(words, wmap, spans, align) -> list[int]:
    """The words the reciter STOPPED on: a pause of PAUSE_FRAMES after the word AND the FIRST sound of the tail of its connected form (the connecting vowel) was not pronounced (the free decode
    lost or changed it).  A reciter who pauses but goes on pronouncing the connecting vowel (a breath, a sakta: Husary on 111:1 «لَهَبٍ وَتَبَّ» says «بِو» and then waits) is still judged in the connected form:
    the stop form fits such a reading worse by +6 .. +45 nats, so the pause alone is not enough, and neither is a lost second sound of the tail (that wrongly stopped him)."""
    idx = {}
    for p, w in enumerate(wmap):
        idx.setdefault(w, []).append(p)
    out = []
    for k in pause_stops(words, wmap, spans):
        keep = stop_keep(words[k])
        tail = idx[k][keep:]
        if stop_form(words[k]) != words[k]["wasl"] and tail and align[tail[0]][0] != "match":
            out.append(k)
    return out


def apply_stops(words, stops):
    out = list(words)
    for k in stops:
        sf = stop_form(words[k])
        if sf != words[k]["wasl"]:
            keep = stop_keep(words[k])
            w = dict(words[k])
            w["wasl"] = sf
            w["intervals"] = [iv for iv in (words[k].get("intervals") or []) if iv[0] < keep]
            w["stopped"] = True
            out[k] = w
    return out


# 0.9.15 — a ghunna (noon / meem with shadda) held far longer than its two counts.  The model counts SYMBOLS and emitted its usual four for a ghunna sustained 2.4 s (2:21 «ٱلنَّاسُ»), so the
# likelihood test (`ghunna_shadda`) saw nothing; the TIME from the run's start to the next sound, in this reader's own unit (the madd tempo), does: expert clips reach 8.8 (2 counts = 2.0).
GHUNNA_TEMPO_FLOOR = 5.0     # frames per two counts: a tempo estimate below this is noise (22:11 gave 3.0)
GHUNNA_DOUBT_RATIO = 9.0
GHUNNA_ERROR_RATIO = 12.0


# 0.9.16 - THICKENING head (scripts/train_emph_head.py; fifth column of the tafkheem output). Used for the light letters where the tafkheem head is deaf: lam (outside «الله»), meem, noon, fa.
EMPH_LETTERS = "لمنف"
EMPH_ERROR = 4.097
EMPH_DOUBT = 3.132
EMPH_MEDIAN = {"ل": -4.917, "م": -4.893, "ن": -4.726, "ف": -4.764}


def emph_units(exp, wmap, letters, words):
    """[(first token, harakah token (or the letter), word index, letter)]; a doubled letter once; the lam of Allah is legitimately heavy and skipped."""
    out = []
    for p in range(len(exp)):
        sym = VOCAB[exp[p]]
        if sym not in letters or (p > 0 and exp[p - 1] == exp[p] and wmap[p - 1] == wmap[p]):
            continue
        if sym == "ل":
            u = "".join(c for c in words[wmap[p]].get("uthmani", "") if "\u0621" <= c <= "\u064a" or c == "\u0671").replace("\u0671", "ا")
            if "لله" in u:
                continue
        q = p
        while q + 1 < len(exp) and exp[q + 1] == exp[p] and wmap[q + 1] == wmap[p]:
            q += 1
        v = q + 1 if q + 1 < len(exp) and token_class(VOCAB[exp[q + 1]]) == "vowel" else p
        out.append((p, v, wmap[p], sym))
    return out


def emph_relative(scores, lets, medians, groups=None):
    """A score minus the median of the reader's OTHER units of the same letter (2 or more), else minus that letter's usual score."""
    out = []
    for i in range(len(scores)):
        others = sorted(scores[j] for j in range(len(scores)) if j != i and lets[j] == lets[i] and (groups is None or groups[j] == groups[i]))
        if len(others) >= 2:
            h = len(others) // 2
            m = others[h] if len(others) % 2 else (others[h - 1] + others[h]) / 2
        else:
            m = medians[lets[i]]
        out.append(scores[i] - m)
    return out


def _emph_notes(toks, exp, spans, wmap, words, emph):
    units, scores = [], []
    for p, v, _wi, sym in emph_units(exp, wmap, EMPH_LETTERS, words):
        a, b = max(0, 2 * spans[v][0] - 1), min(len(emph), 2 * spans[v][1] + 2)
        x = [float(z) for z in emph[a:b] if z > -100.0]                       # -100 and below = no score (silence / a model without the column)
        if x:
            units.append((p, sym))
            scores.append(sum(x) / len(x))
    for (p, sym), r in zip(units, emph_relative(scores, [s for _, s in units], EMPH_MEDIAN)):
        if r <= EMPH_DOUBT or toks[p]["tier"] not in ("ok", "doubt") or 2 * spans[p][0] < TK_SKIP_FRAMES:
            continue
        toks[p]["tk"] = {"exp": "R", "heard": "M", "conf": round(min(1.0, 0.7 + max(0.0, r - EMPH_DOUBT) / 10), 3), "other": 0.0}
        if r > EMPH_ERROR:
            toks[p]["event"] = {"kind": "tafkheem", "margin": round(r, 3), "alt": "RM"}
            _raise(toks[p], "error")
        else:
            _raise(toks[p], "doubt")


def judge_ayah(logits: np.ndarray, words: list[dict], cfg: Cfg | None = None, rate_sps: float | None = None, lp50: np.ndarray | None = None,
                ayah_end: bool = True, continues: bool = False, tajweed: bool = True, decisive: bool = False, tempo: float = 1.0,
                tk50: np.ndarray | None = None, tk_lp50: np.ndarray | None = None):
    """Full-ayah (final-pass) judgement. Returns per-word dicts with tier and per-token evidence.
    ayah_end  : the last word of `words` is the last word of the ayah (False for live prefixes of an unfinished ayah).
    continues : the reciter went on into the next ayah (wasl): the last letter keeps its harakah, a stop is not expected.
    decisive  : True = no doubt tier (token or word): a doubt token is resolved to ok (`resolve_doubts`); only certain errors remain - the app's no-limbo policy.
    tajweed   : False = the RULES of tajweed are not judged (madd lengths, ghunna, ikhfa / idgham / iqlab, qalqala, nasal rules). Everything about
                the reading itself stays judged exactly as when True: every letter, every harakah, the shadda that is WRITTEN, a vowel on a sukun letter,
                a madd letter that vanished, the final vowel at a stop / when going on, repeated words - the user's checkbox."""
    cfg = cfg or Cfg()
    if ayah_end and continues and words:
        words = continue_form(words)
    T_ = cfg.cal["temperature"]
    # per-class temperature: apply group temperature on the token's own logit row at scoring time; the shared
    # matrix uses the vowel temperature for GOP of vowels and consonant temperature otherwise.
    lp_v = log_softmax(logits, T_["vowel"])
    lp_c = log_softmax(logits, T_["consonant"])
    emph = None
    if tk50 is not None and np.asarray(tk50).shape[1] > 4:
        tk50 = np.asarray(tk50)
        emph, tk50 = tk50[:, 4], tk50[:, :4]
    exp, wmap, ivs = build_expected(words)
    lp_c_full = lp_c
    if ayah_end:
        cut = ayah_tail_cut(lp_c, exp)
        if cut < len(lp_c):                                          # the next ayah's sounds (or anything else after this one) are not judged with it
            lp_v, lp_c, logits = lp_v[:cut], lp_c[:cut], logits[:cut]
            if lp50 is not None:
                lp50 = lp50[:2 * cut]
            if tk50 is not None:
                tk50 = tk50[:2 * cut]
            if tk_lp50 is not None:
                tk_lp50 = tk_lp50[:2 * cut]
    if tajweed and len(words) > 1:
        sp0 = viterbi_spans(lp_c, exp)
        stops = []
        if sp0:
            dec0, _ds0 = greedy_decode(lp_c)
            al0, _ins0 = edit_align(exp, dec0)
            stops = stopped_words(words, wmap, sp0, al0)
        if stops:
            words = apply_stops(words, stops)
            exp, wmap, ivs = build_expected(words)
    dec, dspans = greedy_decode(lp_c)
    spans = viterbi_spans(lp_c, exp)
    if spans is None:
        return {"error": "audio too short for the expected sequence", "words": []}
    align, ins = edit_align(exp, dec)
    toks = []
    lp50n = log_softmax(lp50, 1.0) if lp50 is not None else None
    dec50, align50 = [], None
    if lp50n is not None:
        dec50 = [c for _, c in _emissions50(lp50n)]
        align50, _ = edit_align(exp, dec50)
    for p, tid in enumerate(exp):
        ch = VOCAB[tid]
        cls = token_class(ch)
        status, dj = align[p]
        rec = {"p": p, "w": wmap[p], "sym": ch, "class": cls, "span": spans[p], "free": status,
               "decoded": VOCAB[dec[dj]] if dj is not None else None, "tier": "ok"}
        if cls in ("vowel", "consonant"):
            lp = lp_v if cls == "vowel" else lp_c
            gop, alt, lc, la = local_gop(lp, exp, p, spans[p], cfg)
            if gop >= cfg.cal["no_gop_sentinel"]:
                gop = cfg.cal["no_gop_sentinel"]
            sibs = [CID[h] for h in HARAKAT] if cls == "vowel" else alternatives(ch)
            rec.update({"gop": round(gop, 4), "alt": VOCAB[alt] if alt is not None else "∅", "L_canon": round(lc, 4),
                        "L_alt": round(la, 4) if la is not None else None, "mass": {k: round(v, 3) for k, v in segment_mass(lp, spans[p], sibs).items()}})
            key = "vowel_sub" if cls == "vowel" else "consonant_sub"
            if cls == "vowel" and rec["alt"] == "∅":
                key = "vowel_del"
            hard, soft = cfg.tau(key)
            disagree = status != "match"
            geminate_tail = p > 0 and exp[p - 1] == exp[p]  # 2nd letter of a doubled run: judged as run length below
            if geminate_tail:
                rec["gop"] = None; rec["tier"] = "ok"
            elif disagree and gop < hard:
                rec["tier"] = "error"
            elif gop < soft:
                rec["tier"] = "doubt"
            if cls == "vowel" and lp50 is not None and not geminate_tail:
                _vowel_presence(rec, lp50n, exp, spans, p, wmap, len(words), align50, dec50)
        if cls == "vowel": rec["carrier"] = _carrier(exp, wmap, p)
        toks.append(rec)
    if lp50 is not None: lp50 = log_softmax(lp50, 1.0)
    # tajweed=False drops only the RULES; the written shadda is tashkeel, so its words are passed on to be judged anyway
    written_shadda = {i for i, w in enumerate(words) if "\u0651" in w["uthmani"]}
    tanween_words = {i for i, w in enumerate(words) if any(ch in "\u064b\u064c\u064d" for ch in w["uthmani"])}
    _tajweed_events(lp_c, exp, spans, ivs, toks, cfg, lp50, speech_rate(exp, spans, tempo), rules=tajweed, written_shadda=written_shadda, tanween_words=tanween_words)
    if ayah_end:
        if continues:
            _wasl_vowel(lp_v, exp, words[-1]["uthmani"], toks)
        else:
            _waqf_vowel(lp_v, exp, dec, ins, toks)
    if lp_c_full is lp_c:
        _repeated_words(exp, wmap, dec, ins, toks)
    else:                                                            # a word said twice IS what follows the ayah's end: it is judged on the whole audio
        rep_dec, _rs = greedy_decode(lp_c_full)
        _repeated_words(exp, wmap, rep_dec, edit_align(exp, rep_dec)[1], toks)
    if tajweed:
        _partner_confusion(toks, exp, spans, wmap)
        _letter_confusion(toks, exp)
    if tk50 is not None:
        _tafkheem_notes(toks, exp, spans, wmap, words, tk50, tk_lp50 if tk_lp50 is not None else lp50)
    if tajweed and emph is not None:
        _emph_notes(toks, exp, spans, wmap, words, emph)
    if decisive: resolve_doubts(toks)
    order = {"ok": 0, "doubt": 1, "error": 2}
    out = []
    for i in range(len(words)):
        ts = [t for t in toks if t["w"] == i]
        worst = max((t["tier"] for t in ts), key=lambda x: order[x]) if ts else "ok"
        if decisive and worst == "doubt": worst = "ok"
        weakest = min((t for t in ts if t.get("gop") is not None), key=lambda t: t["gop"], default=None)
        out.append({"word": i, "uthmani": words[i]["uthmani"], "tier": worst, "weakest": weakest, "tokens": ts})
    return {"decoded": "".join(VOCAB[i] for i in dec), "expected": "".join(VOCAB[i] for i in exp),
            "calibration_status": cfg.cal["calibration_status"], "level": cfg.level, "words": out}
