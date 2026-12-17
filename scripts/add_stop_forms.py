#!/usr/bin/env python3
"""Adds `stop` to every word of assets/qps_reference.bin: the word's STOP form with the context of the previous word kept (idgham at its head) and only the TAIL replaced by the stop treatment
(no final vowel, qalqala «ڇ», tanween alif, ta marbuta as ha, silah dropped ...).  The reference's own `waqf` is the stand-alone form (it also starts with the hamzat wasl prefix «ءَ»), which is
wrong for a word reached by connected speech and stopped on.  Used when the reciter PAUSES between two words (scoring.py `pause_stops`).  Only written when it differs from `wasl`.
    python3 scripts/add_stop_forms.py [assets/qps_reference.bin]"""
import difflib, gzip, json, sys

PATH = sys.argv[1] if len(sys.argv) > 1 else "assets/qps_reference.bin"


def stop_only(wasl, waqf):
    if not waqf or waqf == wasl:
        return None
    blocks = [b for b in difflib.SequenceMatcher(None, wasl, waqf, autojunk=False).get_matching_blocks() if b.size > 0]
    if not blocks:
        return None
    b = blocks[-1]
    s = wasl[:b.a + b.size] + waqf[b.b + b.size:]
    return None if s == wasl else s


ref = json.load(gzip.open(PATH, "rt", encoding="utf-8"))
n = 0
for a in ref["ayat"]:
    for w in a["words"]:
        w.pop("stop", None)
        s = stop_only(w["wasl"], w.get("waqf"))
        if s is not None:
            w["stop"] = s
            n += 1
with gzip.open(PATH, "wt", encoding="utf-8") as f:
    json.dump(ref, f, ensure_ascii=False, separators=(",", ":"))
print("words with a stop form different from the wasl form:", n)
