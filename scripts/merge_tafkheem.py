#!/usr/bin/env python3
"""Merge the expected tafkheem labels (build_tafkheem_expected.py) into qps_reference.bin as an optional `tk` of every word.

A word gets `tk` = {"h": crc32 of its `wasl`, "n": len(wasl), "t": [[offset, 'M'|'L'], ...]} ONLY when the crc recorded with the labels equals the crc of the
word's `wasl` in THIS reference; any other word stays without `tk` and is simply not judged for tafkheem.  The app (Dart) and the reference scorer (Python)
read `tk` when it is there and ignore it when it is not, so the merge is optional and safe to skip.
Usage: merge_tafkheem.py --qps assets/qps_reference.bin --labels build/tafkheem/tafkheem_expected.bin [--out assets/qps_reference.bin] [--min-fraction 0.5]
"""
import argparse, gzip, json, sys, zlib


def merge(ref, labels):
    added = total = 0
    for ay in ref["ayat"]:
        recs = labels.get(f"{ay['s']}:{ay['a']}")
        for i, w in enumerate(ay["words"]):
            total += 1
            w.pop("tk", None)                                              # idempotent: a second merge starts clean
            if not recs or i >= len(recs):
                continue
            r, s = recs[i], w["wasl"]
            if r["h"] == zlib.crc32(s.encode("utf-8")) and r["n"] == len(s):
                w["tk"] = {"h": r["h"], "n": r["n"], "t": r["t"]}
                added += 1
    return added, total


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--qps", required=True)
    ap.add_argument("--labels")
    ap.add_argument("--out")
    ap.add_argument("--min-fraction", type=float, default=0.5)
    ap.add_argument("--check", action="store_true", help="exit 0 when the reference already carries labels, 1 otherwise (no writing)")
    a = ap.parse_args()
    ref = json.load(gzip.open(a.qps, "rt", encoding="utf-8"))
    if a.check:
        sys.exit(0 if any("tk" in w for ay in ref["ayat"] for w in ay["words"]) else 1)
    if not a.labels:
        sys.exit("--labels is required")
    labels = json.load(gzip.open(a.labels, "rt", encoding="utf-8"))
    added, total = merge(ref, labels)
    print(f"words with tafkheem labels: {added}/{total} ({100 * added / max(total, 1):.1f}%)")
    if added / max(total, 1) < a.min_fraction:
        sys.exit("refusing to write: too few words match, the two files come from very different phonetizers")
    out = a.out or a.qps
    with gzip.open(out, "wt", encoding="utf-8") as f:
        json.dump(ref, f, ensure_ascii=False, separators=(",", ":"))
    print("wrote", out)


if __name__ == "__main__":
    main()
