#!/usr/bin/env python3
"""Builds assets/madina_text.json: the Quran text as the Madinah mushaf PRINTS it, for DISPLAY only.

Source: the npm package @quran.ws/text 0.1.0 (CC-BY-4.0 for its data; `data/hafs.json` = the King Fahd Complex's own text UthmanicHafs-v-3.0, `data/UthmanicHafs-v-3.0.ttf` = the
font made for exactly this encoding; the font's SHA-256 5c47602425fb4190327ab9e1a2e8ed2f53dceaf595d8ccc29ac32b8b209ad398 is the one the package records for the publisher's zip).
    npm pack @quran.ws/text@0.1.0 && tar xzf quran.ws-text-0.1.0.tgz && python3 tools/build_madina_text.py package/data/hafs.json

Why a second text: the font does NOT draw the Tanzil text correctly (the sukun is U+06E1 there and U+0652 in Tanzil, the rounded zero U+06DF / the small low meem U+06ED / ... are drawn as dotted
circles, the tanween that is assimilated is an Arabic Extended-B "open tanween").  So the text the screens draw is this one; the text the engine judges, searches and analyses stays
`assets/quran_text.json` (Tanzil = the QPS reference).  Word i of an ayah here is word i there (the only ayah whose word count differs, 15:7 «لَّوْمَا», is split after the waw).
The waqf signs the mushaf prints are attached to their word (the `after` ones); the rub' al-hizb ۞ and the sajdah marks are drawn by the app itself and are left out."""
import json, re, sys, collections

DATA = sys.argv[1] if len(sys.argv) > 1 else "package/data/hafs.json"
APP = "assets/quran_text.json"
OUT = "assets/madina_text.json"
BASE = re.compile("[\u0621-\u063A\u0641-\u064A\u0671]")


def app_words(text):                        # = splitAyahWords in lib/core/tajweed/arabic_text.dart
    out = []
    for tok in re.split(r"\s+", text):
        if not tok:
            continue
        if not BASE.search(tok) and out:
            out[-1] += tok
        else:
            out.append(tok)
    return out


d = json.load(open(DATA, encoding="utf-8"))
words, starts = d["words"], d["ayah_starts"] + [len(d["words"])]
after = collections.defaultdict(str)
for pos, t in d["marks"]:
    mt = d["mark_types"][t]
    if mt["kind"] == "waqf" and mt["side"] == "after":
        after[pos] += mt["sign"]
disp = [w + after.get(i, "") for i, w in enumerate(words)]

app = json.load(open(APP, encoding="utf-8"))["surahs"]
ayahs, k = [], 0
for s in app:
    for a, text in enumerate(s["ayahs"], 1):
        qw = disp[starts[k]:starts[k + 1]]
        aw = app_words(text)
        if len(qw) == len(aw) - 1:           # 15:7 «لَّوْ مَا» is one printed word «لَّوۡمَا»: split it after its sukun (the waw does not join the next letter, so nothing changes visually but a space)
            letters = lambda x: "".join(BASE.findall(x))
            j = next(j for j in range(len(qw)) if letters(qw[j]) == letters(aw[j]) + letters(aw[j + 1]))
            cut = qw[j].index("\u06e1") + 1
            qw = qw[:j] + [qw[j][:cut], qw[j][cut:]] + qw[j + 1:]
        assert len(qw) == len(aw), (s["id"], a, len(qw), len(aw))
        ayahs.append(qw)
        k += 1
assert k == 6236

# the same Tanzil text must always be displayed the same way (the app looks the display words up by the ayah text)
by_text, conflicts = {}, []
k = 0
for s in app:
    for a, text in enumerate(s["ayahs"], 1):
        if text in by_text and by_text[text] != ayahs[k]:
            conflicts.append((s["id"], a))
        by_text.setdefault(text, ayahs[k])
        k += 1
# word dictionary (mark-less display form of a Tanzil word) for the places that only know a word: the commonest display form wins
cnt = collections.defaultdict(collections.Counter)
k = 0
for s in app:
    for a, text in enumerate(s["ayahs"], 1):
        for tw, dw in zip(app_words(text), ayahs[k]):
            cnt[tw][dw.rstrip("".join(set(x["sign"] for x in d["mark_types"] if x["kind"] == "waqf")))] += 1
        k += 1
wd = {tw: c.most_common(1)[0][0] for tw, c in cnt.items()}
json.dump({"source": "KFGQPC UthmanicHafs-v-3.0 text via @quran.ws/text 0.1.0 (CC-BY-4.0); display only - built by tools/build_madina_text.py",
           "conflicts": conflicts, "ayahs": ayahs, "words": wd}, open(OUT, "w", encoding="utf-8"), ensure_ascii=False, separators=(",", ":"))
print("ayahs", len(ayahs), "| display words", sum(map(len, ayahs)), "| same-text ayahs displayed differently:", len(conflicts), conflicts[:5], "| word dictionary", len(wd))
