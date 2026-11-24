#!/usr/bin/env python3
"""Splits assets/models/muaalem_q8.onnx into ~16 MB asset chunks + model_pack.json (names, sizes, SHA-256).

The app extracts the chunks on first launch and verifies the joined SHA-256, so no import step exists for the user.
The big .onnx is then removed from assets/models so it is not bundled twice."""
import argparse, hashlib, json, os, sys

CHUNK = 16 * 1024 * 1024


def split(model_path: str, out_dir: str, chunk: int = CHUNK, keep: bool = False) -> dict:
    h = hashlib.sha256()
    names = []
    total = 0
    with open(model_path, "rb") as f:
        i = 0
        while True:
            data = f.read(chunk)
            if not data:
                break
            name = "muaalem_q8.part%03d" % i
            with open(os.path.join(out_dir, name), "wb") as o:
                o.write(data)
            h.update(data)
            total += len(data)
            names.append({"name": name, "bytes": len(data)})
            i += 1
    pack = {"file": "muaalem_q8.onnx", "bytes": total, "sha256": h.hexdigest(), "chunks": names}
    with open(os.path.join(out_dir, "model_pack.json"), "w") as o:
        json.dump(pack, o, indent=1)
    if not keep:
        os.remove(model_path)
    return pack


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--dir", default="assets/models")
    ap.add_argument("--keep", action="store_true")
    a = ap.parse_args()
    src = os.path.join(a.dir, "muaalem_q8.onnx")
    if not os.path.exists(src):
        print("FATAL: %s missing (run fetch_muaalem.py first)" % src, file=sys.stderr)
        return 1
    p = split(src, a.dir, keep=a.keep)
    print("OK %d chunks, %d bytes, sha256 %s" % (len(p["chunks"]), p["bytes"], p["sha256"]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
