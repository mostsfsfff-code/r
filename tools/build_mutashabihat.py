"""Builds assets/mutashabihat.json: for every ayah, the ayat of the Quran whose WORDING is the same or very close.

Computed from the Quran text itself (assets/quran_text.json), not copied from a scholarly list: words are compared without
diacritics (alef / ya / ta-marbuta variants unified), pairs are found through shared 3-word runs and scored by the share of
words they have in common (difflib on the word lists).

  exact   : the two ayat have exactly the same words (e.g. 54:17 / 54:22 / 54:32 / 54:40; 55:13 and its 30 repeats)
  similar : same run of >= 3 words and enough of the ayah in common (see _accept); the percentage is 2*common/(len a + len b)

Run:  python tools/build_mutashabihat.py        (deterministic; the test compares the asset with this output)
"""
import collections
import difflib
import json
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parents[1]
MARKS = re.compile("[\u064b-\u065f\u0670\u06d6-\u06ed\u08f0-\u08f2\u0640]")
LETTERS = str.maketrans({"ٱ": "ا", "أ": "ا", "إ": "ا", "آ": "ا", "ى": "ي", "ة": "ه", "ؤ": "و", "ئ": "ي"})
MAX_SIMILAR = 12      # best matches kept per ayah (a pair is kept when it is in the top of EITHER ayah, so both list each other)
SHINGLE = 3


def norm(word):
    return MARKS.sub("", word).translate(LETTERS)


def _accept(ratio, matched, longest):
    return (matched >= 3 and longest >= 3 and ratio >= 0.5) or (matched >= 4 and longest >= 3 and ratio >= 0.42) or (matched >= 5 and longest >= 4 and ratio >= 0.36)


def build():
    surahs = json.loads((ROOT / "assets/quran_text.json").read_text(encoding="utf-8"))["surahs"]
    ayat = []  # (id, normalised words)
    for s in surahs:
        for i, t in enumerate(s["ayahs"], 1):
            words = [norm(w) for w in re.split(r"\s+", t) if w and re.search("[\u0621-\u064a\u0671]", w)]
            ayat.append((s["id"] * 1000 + i, words))
    n = len(ayat)
    shingles = collections.defaultdict(set)
    for k, (_, w) in enumerate(ayat):
        for i in range(len(w) - SHINGLE + 1):
            shingles[tuple(w[i:i + SHINGLE])].add(k)
    cand = set()
    for v in shingles.values():
        if len(v) <= 80:  # a run that opens 80+ ayat ("ya ayyuha alladhina amanu ...") says nothing about two of them
            v = sorted(v)
            for a in range(len(v)):
                for b in range(a + 1, len(v)):
                    cand.add((v[a], v[b]))
    exact = collections.defaultdict(list)
    for k, (_, w) in enumerate(ayat):
        exact[tuple(w)].append(k)
    pairs = {}
    for i, j in sorted(cand):
        a, b = ayat[i][1], ayat[j][1]
        if a == b:
            continue
        blocks = difflib.SequenceMatcher(None, a, b, autojunk=False).get_matching_blocks()
        matched = sum(x.size for x in blocks)
        longest = max(x.size for x in blocks)
        ratio = 2 * matched / (len(a) + len(b))
        if _accept(ratio, matched, longest):
            pairs[(i, j)] = (round(ratio * 100), matched)
    per = collections.defaultdict(list)
    for (i, j), (pct, m) in pairs.items():
        per[i].append((-pct, -m, j))
        per[j].append((-pct, -m, i))
    keep = set()
    for k, lst in per.items():
        for _, _, o in sorted(lst)[:MAX_SIMILAR]:
            keep.add((min(k, o), max(k, o)))
    out = collections.defaultdict(list)
    for grp in exact.values():
        if len(grp) > 1:
            for k in grp:
                out[ayat[k][0]] += [[ayat[o][0], 100, 1] for o in grp if o != k]
    for i, j in keep:
        pct = pairs[(i, j)][0]
        out[ayat[i][0]].append([ayat[j][0], pct, 0])
        out[ayat[j][0]].append([ayat[i][0], pct, 0])
    result = {}
    for aid in sorted(out):
        result[str(aid)] = sorted(out[aid], key=lambda e: (-e[2], -e[1], e[0]))
    return {
        "source": "computed from assets/quran_text.json by tools/build_mutashabihat.py (word-level wording similarity, not a scholarly list)",
        "ayat": result,
    }


if __name__ == "__main__":
    data = build()
    (ROOT / "assets/mutashabihat.json").write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    ex = sum(1 for v in data["ayat"].values() if any(e[2] for e in v))
    print(len(data["ayat"]), "ayat with entries;", ex, "with exact repeats")
