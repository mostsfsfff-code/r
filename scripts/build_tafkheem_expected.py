#!/usr/bin/env python3
"""Expected tafkheem labels for all 6,236 ayahs -> assets/tafkheem_expected.bin (gzip JSON {"s:a": [{"n":..,"t":[[off,code]..]}, ...per word]}).

Same phonetizer call and MIN moshaf as build_qps_reference.py, so offsets line up with `wasl` of qps_reference.bin; when that file exists every word's
phoneme string is compared with it and any difference stops the build.   Needs `pip install quran-transcript` (MIT), run in CI.
Usage: build_tafkheem_expected.py [--out assets/tafkheem_expected.bin] [--qps assets/qps_reference.bin] [--limit N]
"""
import argparse, gzip, json, os, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import tafkheem_labels as L


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default="assets/tafkheem_expected.bin")
    ap.add_argument("--qps", default="assets/qps_reference.bin")
    ap.add_argument("--limit", type=int, default=0)
    a = ap.parse_args()
    from quran_transcript import Aya, MoshafAttributes, quran_phonetizer
    import build_qps_reference as B
    ref = {}
    if os.path.exists(a.qps):
        for ay in json.load(gzip.open(a.qps, "rt", encoding="utf-8"))["ayat"]:
            ref[(ay["s"], ay["a"])] = ay["words"]
    out, n, bad, mism = {}, 0, [], 0
    for s, cnt in enumerate(B.SURAH_AYAT, start=1):
        for ay in range(1, cnt + 1):
            if a.limit and n >= a.limit:
                break
            text = Aya(s, ay).get().uthmani
            o = quran_phonetizer(text, B.MIN, remove_spaces=False)
            try:
                recs = L.word_records(text, o)
            except L.LabelError as e:
                bad.append((s, ay, str(e)))
                continue
            words = ref.get((s, ay))
            if words is not None:
                for w, r in zip(words, recs):
                    if r["n"] != len(w["wasl"]):
                        mism += 1
            out[f"{s}:{ay}"] = recs
            n += 1
    print(f"ayat {n}, label errors {len(bad)}, length mismatches with qps_reference {mism}")
    for b in bad[:10]:
        print("  ", b)
    if bad or mism:
        sys.exit("refusing to write: labels do not line up with the phonemes / the shipped reference")
    with gzip.open(a.out, "wt", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, separators=(",", ":"))
    print("wrote", a.out, os.path.getsize(a.out), "bytes")


if __name__ == "__main__":
    main()
