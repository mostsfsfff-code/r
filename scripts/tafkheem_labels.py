"""Expected tafkheem/tarqeeq label of every phoneme, from the phonetizer's own sifat (pure functions, no `quran_transcript` import: testable).

The phonetizer (`quran_phonetizer(...)`) returns `.phonemes` (the QPS string), `.mappings` (char -> phoneme span) and `.sifat`: one entry per UNIT (a
letter together with its vowel, e.g. 'صِ') with `.phonemes` and `.tafkheem_or_taqeeq` (mofakham / moraqaq / low_mofakham).  The labels are spread over the phoneme characters and
CHECKED against the phoneme string: if the groups do not concatenate to exactly the phonemes (ignoring spaces) nothing is guessed, we stop.

Output per word: {"h": crc32 of the word's phoneme string, "n": its length, "t": [[offset, code], ...]} for the NON-moraqaq phonemes only
(code M = mofakham, L = low_mofakham; every other phoneme is moraqaq).  The crc lets the app use a word's labels ONLY when its phoneme string (`wasl` in
qps_reference.bin) is byte-identical to the one the labels were made from: if the two files come from different library versions, such a word is simply
not judged instead of being judged against shifted labels.
"""
import zlib

CODES = {"mofakham": "M", "moraqaq": "R", "low_mofakham": "L"}


class LabelError(Exception):
    pass


def _value(x):
    return str(getattr(x, "value", x)).split(".")[-1].strip().lower()


def char_codes(o):
    """One code per NON-space character of `o.phonemes`."""
    sifat = getattr(o, "sifat", None)
    if not sifat:
        raise LabelError("the phonetizer output has no .sifat (library too old or API changed)")
    codes, joined = [], []
    for s in sifat:
        group = getattr(s, "phonemes", None)                   # the real field (a letter WITH its vowel, e.g. 'صِ'); older name below
        if group is None:
            group = getattr(s, "phonemes_group", None)
        raw = getattr(s, "tafkheem_or_taqeeq", None)
        if group is None or raw is None:
            raise LabelError(f"sifa entry without phonemes/tafkheem_or_taqeeq: {s!r}")
        val = _value(raw)
        if val not in CODES:
            raise LabelError(f"unknown tafkheem value {val!r}")
        chars = [c for c in str(group) if not c.isspace()]
        codes += [CODES[val]] * len(chars)
        joined += chars
    plain = [c for c in o.phonemes if not c.isspace()]
    if joined != plain:
        raise LabelError(f"sifat groups do not concatenate to the phonemes ({len(joined)} vs {len(plain)} chars)")
    return codes


def spread(o):
    """Codes aligned with `o.phonemes` itself (' ' where the phoneme string has a space)."""
    it = iter(char_codes(o))
    return [" " if c.isspace() else next(it) for c in o.phonemes]


def word_records(text, o):
    """[{"n":..,"t":[[off,code],..]}] for the words of `text` (split on single spaces, as build_qps_reference.word_slices does)."""
    per = spread(o)
    out, pos = [], 0
    for w in text.split(" "):
        a, b = pos, pos + len(w)
        spans = [m.pos for m in o.mappings[a:b]]
        lo = min((p[0] for p in spans), default=0)
        hi = max((p[1] for p in spans), default=0)
        raw = o.phonemes[lo:hi]
        lead = len(raw) - len(raw.lstrip())
        word = raw.strip()
        t = [[i, per[lo + lead + i]] for i in range(len(word)) if per[lo + lead + i] not in ("R", " ")]
        out.append({"h": zlib.crc32(word.encode("utf-8")), "n": len(word), "t": t})
        pos = b + 1
    return out


def units(o):
    """[(unit string, code)] in order: what the sifat CTC heads are trained to emit, one label per unit."""
    return [(str(getattr(s, "phonemes", None) or getattr(s, "phonemes_group", "")), CODES[_value(s.tafkheem_or_taqeeq)]) for s in o.sifat]
