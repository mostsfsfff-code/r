#!/usr/bin/env python3
"""Prepares the shipped model pack from the committed student model (no network).

Model: HisnLabs/tajweed-v2 `onnx/model-int8.onnx` (Whisper-base encoder student, 20.6M params, int8, Apache-2.0 per its card),
with the `riwaya` input folded into a constant (Hafs) so the app feeds a single `mel` tensor, and the two int8 stem convolutions
(`ConvInteger`, which has no kernel for int8 weights in onnxruntime<=1.23 on Android: "NOT_IMPLEMENTED ... ConvInteger(10)")
replaced by float `Conv` with dequantised weights (scripts/fix_convinteger.py).  The distilled teacher is
obadx/muaalem-model-v3_2.  The file is committed at models_src/tajweed_v2_hafs_int8.onnx and verified by SHA-256 here.

Writes assets/models/muaalem_q8.onnx (the internal asset name the installer/split step already use), model_manifest.json,
phoneme_vocab.json, preprocessor_config.json and NOTICE.md.  Fails loudly on any mismatch.  No fallback to another model."""
import argparse, hashlib, json, os, shutil, sys

SRC = "models_src/tajweed_v2_hafs_int8.onnx"
SHA256 = "d5bba368a284c41a48e656f56abc55030e5298944920492bd8e4654d62bdd990"
BYTES = 25899821
# 0.7.4: the tafkheem/tarqeeq head of the SAME student (tajweed-v2 revision b3b0503d, cosine 0.99996 with this encoder) is appended as a second output
# `tafkheem` [1, T/2, 4] (blank, mofakham, moraqaq, low_mofakham).  models_src/sifat/tafkheem_head.npz holds its 4x512 weights; the result is deterministic
# and pinned here, and the phoneme output `logprobs` stays bit-identical (tested).  Without the .npz the original model is shipped unchanged.
HEAD_NPZ = "models_src/sifat/tafkheem_head.npz"
SHA256_WITH_HEAD = "70e5df806f69e67f2d53dde29a4c7c44fe841fe62f6b794d9c302e332b94375b"
BYTES_WITH_HEAD = 25910862
PHONEMES = list("ءبتثجحخدذرزسشصضطظعغفقكلمنهوياۦۥ") + ["َ", "ُ", "ِ", "۪", "ـ", "ٲ", "ڇ", "ں", "۾", "ۜ", "ؙ"]
NOTICE = """# Model notice

The shipped phoneme model is **HisnLabs/tajweed-v2** (`onnx/model-int8.onnx`): a Whisper-base-encoder student (6 layers, d=512,
20.6M parameters, int8) distilled from **obadx/muaalem-model-v3_2** and initialised from **tarteel-ai/whisper-base-ar-quran**.
The model card states the Apache-2.0 licence for the tajweed-v2 weights; check the upstream cards for the base model and teacher.
Local changes: the `riwaya` input is folded into a constant (Hafs), and the two stem convolutions are stored as float (dequantised from the
shipped int8 values) because ONNX Runtime on Android has no int8-weight ConvInteger kernel. No weights were retrained.

Input `mel` float32 [1, 80, T] (Whisper log-mel, 100 frames/s, even T) -> `logprobs` [1, T/2, 43] (50 frames/s, blank = 0)
and, when models_src/sifat/tafkheem_head.npz is present, `tafkheem` [1, T/2, 4] (the same student's tafkheem/tarqeeq head, appended without retraining).
SHA-256 of the original file: %s
""" % SHA256


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default="assets/models")
    a = ap.parse_args()
    if not os.path.exists(SRC):
        print("FATAL: %s missing" % SRC, file=sys.stderr)
        return 1
    data = open(SRC, "rb").read()
    if b"ConvInteger" in data:
        print("FATAL: the model contains ConvInteger (no int8 kernel on the app's ONNX Runtime)", file=sys.stderr)
        return 1
    if len(data) != BYTES or hashlib.sha256(data).hexdigest() != SHA256:
        print("FATAL: %s failed size/SHA-256 check" % SRC, file=sys.stderr)
        return 1
    os.makedirs(a.out, exist_ok=True)
    shipped, shipped_sha, shipped_bytes, with_head = data, SHA256, BYTES, False
    if os.path.exists(HEAD_NPZ):
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        import numpy as np
        import tafkheem_head as T
        z = np.load(HEAD_NPZ)
        shipped = T.add_head(data, z["weight"], z["bias"])
        e = np.load("models_src/sifat/emph_head.npz")          # 0.9.16: the thickening score, fifth column (scripts/train_emph_head.py)
        shipped = T.add_emph(shipped, "tafkheem", e["weight"], float(e["bias"]))
        shipped_sha, shipped_bytes, with_head = hashlib.sha256(shipped).hexdigest(), len(shipped), True
        if shipped_bytes != BYTES_WITH_HEAD or shipped_sha != SHA256_WITH_HEAD:
            print("FATAL: the model with the tafkheem head failed its size/SHA-256 check (%d bytes, %s)" % (shipped_bytes, shipped_sha), file=sys.stderr)
            return 1
    with open(os.path.join(a.out, "muaalem_q8.onnx"), "wb") as f:
        f.write(shipped)
    json.dump({"model": "HisnLabs/tajweed-v2 (Whisper-base encoder student, Hafs)", "file": "muaalem_q8.onnx", "bytes": shipped_bytes,
               "sha256": shipped_sha, "base_sha256": SHA256, "tafkheem_head": with_head, "license": "Apache-2.0 (per model card); see NOTICE.md"},
              open(os.path.join(a.out, "model_manifest.json"), "w"), indent=1)
    json.dump({"blank": 0, "phonemes": PHONEMES}, open(os.path.join(a.out, "phoneme_vocab.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    json.dump({"feature_extractor": "whisper-log-mel", "n_mels": 80, "n_fft": 400, "hop": 160, "sampling_rate": 16000,
               "lead_silence_s": 0.4, "output_fps": 50}, open(os.path.join(a.out, "preprocessor_config.json"), "w"), indent=1)
    open(os.path.join(a.out, "NOTICE.md"), "w", encoding="utf-8").write(NOTICE)
    print("OK", shipped_sha, "(+ tafkheem head)" if with_head else "")
    return 0


if __name__ == "__main__":
    sys.exit(main())
