#!/usr/bin/env python3
"""Add the tafkheem/tarqeeq head of HisnLabs/tajweed-v2 to the shipped ONNX (no retraining, no `onnx` package).

Why: the student was distilled with ten sifat heads next to the phoneme head, but the shipped `model-int8.onnx` exports the phoneme head only.
All heads are plain linear layers on the SAME encoder output (`/layer_norm/LayerNormalization_output_0`, [1, T/2, 512]), so the tafkheem head is
a MatMul [512,K] + Add + LogSoftmax appended after the encoder: ~8 KB of weights, a few microseconds of compute.

Three safeguards, because a head fitted to a different encoder would silently give garbage:
  1. only the needed tensors are fetched (HTTP Range on the 83 MB safetensors file, never the whole file);
  2. `verify` compares the phoneme head of that safetensors revision with the phoneme head INSIDE our ONNX (dequantised); cosine must be >= 0.99,
     otherwise the revisions differ and the tafkheem head is refused;
  3. the ONNX is edited at the protobuf level (new nodes are appended AFTER the existing ones, so the graph stays topologically sorted) and the
     original `logprobs` output is untouched.

Usage (needs network, run in CI):
  tafkheem_head.py fetch  --out models_src/sifat [--repo Hisnlabs/tajweed-v2] [--revision main]
  tafkheem_head.py verify --onnx models_src/tajweed_v2_hafs_int8.onnx --head models_src/sifat/tafkheem_head.npz
  tafkheem_head.py add    --onnx models_src/tajweed_v2_hafs_int8.onnx --head models_src/sifat/tafkheem_head.npz --out build/model_tafkheem.onnx
"""
import argparse
import json
import os
import struct
import sys
import urllib.request

import numpy as np

HF = "https://huggingface.co"
REPO = "Hisnlabs/tajweed-v2"
# the revision the community int8 quantisation of this model states it was made from (quran-program/practice-listener-models)
REV_PINNED = "b3b0503d32b4d9a8a0447880b4564fd3e9d69c15"
HEAD_KEYWORDS = ("tafkheem", "tafkhim", "tafkeem")
ENCODER_OUT = "/layer_norm/LayerNormalization_output_0"
MAX_RANGE_BYTES = 64 * 1024 * 1024


# --------------------------------------------------------------------------------------------------------------------- safetensors
def parse_header(read_range):
    """read_range(start, end_exclusive) -> bytes.  Returns (header dict, data start offset)."""
    n = struct.unpack("<Q", read_range(0, 8))[0]
    if n <= 0 or n > 32 * 1024 * 1024:
        raise ValueError(f"implausible safetensors header length {n}")
    header = json.loads(read_range(8, 8 + n).decode("utf-8"))
    header.pop("__metadata__", None)
    return header, 8 + n


def decode_tensor(dtype, shape, raw):
    if dtype == "F32":
        a = np.frombuffer(raw, dtype="<f4")
    elif dtype == "F16":
        a = np.frombuffer(raw, dtype="<f2").astype(np.float32)
    elif dtype == "BF16":
        a = (np.frombuffer(raw, dtype="<u2").astype(np.uint32) << 16).view(np.float32)
    elif dtype == "F64":
        a = np.frombuffer(raw, dtype="<f8").astype(np.float32)
    else:
        raise ValueError(f"unsupported dtype {dtype}")
    return a.astype(np.float32).reshape(shape)


def read_tensors(read_range, names, header=None, data_start=None):
    if header is None:
        header, data_start = parse_header(read_range)
    out = {}
    for name in names:
        meta = header[name]
        a, b = meta["data_offsets"]
        out[name] = decode_tensor(meta["dtype"], meta["shape"], read_range(data_start + a, data_start + b))
    return out


def find_head(header, keywords=HEAD_KEYWORDS):
    """The weight/bias pair of the head whose tensor name mentions one of the keywords."""
    cands = [k for k in header if any(w in k.lower() for w in keywords)]
    weights = [k for k in cands if k.endswith("weight")]
    biases = [k for k in cands if k.endswith("bias")]
    if len(weights) != 1 or len(biases) != 1 or len(cands) != 2:
        raise ValueError(f"expected exactly one weight+bias for the head, found {cands}")
    w, b = header[weights[0]], header[biases[0]]
    if len(w["shape"]) != 2 or len(b["shape"]) != 1 or w["shape"][0] != b["shape"][0]:
        raise ValueError(f"not a plain linear head: weight {w['shape']} bias {b['shape']}")
    return weights[0], biases[0]


def find_phoneme_head(header):
    ws = [k for k in header if "phonemes" in k.lower() and k.endswith("weight")]
    bs = [k for k in header if "phonemes" in k.lower() and k.endswith("bias")]
    if len(ws) != 1 or len(bs) != 1:
        raise ValueError(f"expected one phoneme head, found {ws} {bs}")
    return ws[0], bs[0]


def http_reader(url):
    def read_range(start, end):
        if end - start > MAX_RANGE_BYTES:
            raise ValueError(f"refusing to fetch {end - start} bytes")
        req = urllib.request.Request(url, headers={"Range": f"bytes={start}-{end - 1}", "User-Agent": "rafiq-ci"})
        with urllib.request.urlopen(req, timeout=60) as r:
            data = r.read(MAX_RANGE_BYTES + 1)
            if r.status == 200 and len(data) > end - start:
                raise ValueError("server ignored the Range header (would need the whole file)")
        if len(data) != end - start:
            raise ValueError(f"asked {end - start} bytes, got {len(data)}")
        return data
    return read_range


def http_text(url):
    with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "rafiq-ci"}), timeout=60) as r:
        return r.read().decode("utf-8")


# --------------------------------------------------------------------------------------------------------------------- minimal protobuf
def _varint(v):
    v &= (1 << 64) - 1 if v < 0 else v
    out = bytearray()
    while True:
        b = v & 0x7F
        v >>= 7
        if v:
            out.append(b | 0x80)
        else:
            out.append(b)
            return bytes(out)


def _rv(b, i):
    r = s = 0
    while True:
        c = b[i]
        i += 1
        r |= (c & 0x7F) << s
        s += 7
        if not c & 0x80:
            return r, i


def parse_fields(b):
    """[(field, wiretype, value)] with value an int (varint), bytes (len-delimited / fixed)."""
    i, out = 0, []
    while i < len(b):
        k, i = _rv(b, i)
        f, w = k >> 3, k & 7
        if w == 0:
            v, i = _rv(b, i)
        elif w == 2:
            n, i = _rv(b, i)
            v, i = b[i:i + n], i + n
        elif w == 1:
            v, i = b[i:i + 8], i + 8
        elif w == 5:
            v, i = b[i:i + 4], i + 4
        else:
            raise ValueError(f"unsupported wire type {w}")
        out.append((f, w, v))
    return out


def emit(fields):
    out = bytearray()
    for f, w, v in fields:
        out += _varint((f << 3) | w)
        if w == 0:
            out += _varint(v)
        elif w == 2:
            out += _varint(len(v)) + v
        else:
            out += v
    return bytes(out)


def _s(f, text):
    return (f, 2, text.encode("utf-8"))


def tensor_proto(name, arr):
    arr = np.ascontiguousarray(arr, dtype="<f4")
    fields = [(1, 0, int(d)) for d in arr.shape] + [(2, 0, 1), _s(8, name), (9, 2, arr.tobytes())]
    return emit(fields)


def node_proto(op, name, inputs, outputs, attrs=()):
    fields = [_s(1, i) for i in inputs] + [_s(2, o) for o in outputs] + [_s(3, name), _s(4, op)]
    for aname, aval in attrs:                                          # INT attributes only
        fields.append((5, 2, emit([_s(1, aname), (3, 0, aval & ((1 << 64) - 1)), (20, 0, 2)])))
    return emit(fields)


def value_info_proto(name, last_dim):
    dims = emit([(1, 2, emit([_s(2, "b")])), (1, 2, emit([_s(2, "f")])), (1, 2, emit([(1, 0, int(last_dim))]))])
    tensor = emit([(1, 0, 1), (2, 2, dims)])
    return emit([_s(1, name), (2, 2, emit([(1, 2, tensor)]))])


# --------------------------------------------------------------------------------------------------------------------- ONNX helpers
def load_graph(onnx_bytes):
    model = parse_fields(onnx_bytes)
    gi = [i for i, (f, _, _) in enumerate(model) if f == 7]
    if len(gi) != 1:
        raise ValueError("no single graph in the model")
    return model, gi[0], parse_fields(model[gi[0]][2])


def graph_nodes(graph):
    nodes = []
    for f, _, v in graph:
        if f == 1:
            n = {"in": [], "out": [], "name": "", "op": ""}
            for ff, _, vv in parse_fields(v):
                if ff == 1:
                    n["in"].append(vv.decode())
                elif ff == 2:
                    n["out"].append(vv.decode())
                elif ff == 3:
                    n["name"] = vv.decode()
                elif ff == 4:
                    n["op"] = vv.decode()
            nodes.append(n)
    return nodes


def graph_initializer(graph, name):
    for f, _, v in graph:
        if f == 5:
            d = parse_fields(v)
            if any(ff == 8 and vv.decode() == name for ff, _, vv in d):
                dims = [vv for ff, _, vv in d if ff == 1]
                dtype = next(vv for ff, _, vv in d if ff == 2)
                raw = next((vv for ff, _, vv in d if ff == 9), b"")
                if not raw and dtype == 1:                             # float scalars may be stored as float_data (field 4, packed little-endian)
                    fl = next((vv for ff, ww, vv in d if ff == 4 and ww == 2), None)
                    singles_f = [vv for ff, ww, vv in d if ff == 4 and ww == 5]
                    raw = fl if fl else b"".join(singles_f)
                if not raw:                                            # small int tensors may be stored as typed values (int32_data = field 5)
                    packed = next((vv for ff, ww, vv in d if ff == 5 and ww == 2), None)
                    singles = [vv for ff, ww, vv in d if ff == 5 and ww == 0]
                    vals = []
                    if packed:
                        i = 0
                        while i < len(packed):
                            x, i = _rv(packed, i)
                            vals.append(x)
                    vals += singles
                    if vals:
                        raw = np.array([(x - (1 << 64)) if x >= (1 << 63) else x for x in vals], dtype=np.int64).astype({2: np.uint8, 3: np.int8}.get(dtype, np.int32)).tobytes()
                return dims, dtype, raw
    raise KeyError(name)


def onnx_phoneme_weight(onnx_bytes):
    """The phoneme head of our int8 ONNX, dequantised to float32 [512, 43]."""
    _, _, graph = load_graph(onnx_bytes)
    nodes = {n["name"]: n for n in graph_nodes(graph)}
    mm = nodes["/phonemes/MatMul_quant"]                               # MatMulInteger(x_q, w_q, x_zp, w_zp)
    scale_mul = nodes["/phonemes/MatMul_quant_scales_mul"]             # Mul(x_scale, w_scale)
    wq_dims, wq_t, wq_raw = graph_initializer(graph, mm["in"][1])
    _, sc_t, sc_raw = graph_initializer(graph, scale_mul["in"][1])
    try:
        _, _, zp_raw = graph_initializer(graph, mm["in"][3])
    except KeyError:
        zp_raw = b""
    if not zp_raw:
        zp_raw = b"\x00"                                               # a scalar zero point stored as the default (0)
    dt = {2: np.uint8, 3: np.int8}[wq_t]
    wq = np.frombuffer(wq_raw, dtype=dt).reshape(wq_dims).astype(np.float32)
    zp = np.frombuffer(zp_raw, dtype=dt).astype(np.float32)
    scale = np.frombuffer(sc_raw, dtype="<f4")
    return (wq - (zp if zp.size == 1 else zp.reshape(1, -1))) * (scale if scale.size == 1 else scale.reshape(1, -1))


def cosine(a, b):
    a, b = a.ravel().astype(np.float64), b.ravel().astype(np.float64)
    return float(a @ b / (np.linalg.norm(a) * np.linalg.norm(b) + 1e-12))


def expose_encoder(onnx_bytes):
    """The same model with the encoder output (512 per frame) as a second graph output - for training the thickening head only, never shipped."""
    model, gi, graph = load_graph(onnx_bytes)
    graph = list(graph)
    graph.append((12, 2, value_info_proto(ENCODER_OUT, 512)))
    model[gi] = (7, 2, emit(graph))
    return emit(model)


def add_emph(onnx_bytes, out_name, weight, bias):
    """Appends the THICKENING score (scripts/train_emph_head.py) as a fifth column of the tafkheem output: [log-probs(4) | score]."""
    model, gi, graph = load_graph(onnx_bytes)
    w = np.asarray(weight, np.float32).reshape(512, 1)
    b = np.asarray([bias], np.float32).reshape(1)
    inner = "/tafkheem/probs4"
    out = []
    done = False
    for f, wt, v in graph:
        if f == 1 and wt == 2:                                        # a node: rename the output of the one that produced `out_name`
            node = parse_fields(v)
            if any(nf == 2 and nv == out_name.encode() for nf, _nw, nv in node):
                node = [(nf, nw, inner.encode() if nf == 2 and nv == out_name.encode() else nv) for nf, nw, nv in node]
                v, done = emit(node), True
        elif f == 12 and wt == 2 and any(nf == 1 and nv == out_name.encode() for nf, _nw, nv in parse_fields(v)):
            continue                                                   # the old output declaration (re-declared with 5 columns below)
        out.append((f, wt, v))
    assert done, out_name
    out.append((5, 2, tensor_proto("tafkheem.emph.weight", w)))
    out.append((5, 2, tensor_proto("tafkheem.emph.bias", b)))
    out.append((1, 2, node_proto("MatMul", "/emph/MatMul", [ENCODER_OUT, "tafkheem.emph.weight"], ["/emph/MatMul"])))
    out.append((1, 2, node_proto("Add", "/emph/Add", ["/emph/MatMul", "tafkheem.emph.bias"], ["/emph/score"])))
    out.append((1, 2, node_proto("Concat", "/emph/Concat", [inner, "/emph/score"], [out_name], (("axis", -1),))))
    out.append((12, 2, value_info_proto(out_name, 5)))
    model[gi] = (7, 2, emit(out))
    return emit(model)


def add_head(onnx_bytes, weight, bias, out_name="tafkheem", head_name="tafkheem_or_taqeeq"):
    """weight [K,512] (PyTorch Linear layout), bias [K].  Returns the new ONNX bytes (outputs: logprobs, tafkheem)."""
    k, d = weight.shape
    if d != 512 or bias.shape != (k,):
        raise ValueError(f"head must be [K,512]+[K], got {weight.shape} {bias.shape}")
    model, gi, graph = load_graph(onnx_bytes)
    names = {n["name"] for n in graph_nodes(graph)}
    if any(n.startswith("/tafkheem/") for n in names):
        raise ValueError("the model already has a tafkheem head")
    if not any(ENCODER_OUT in n["out"] for n in graph_nodes(graph)):
        raise ValueError(f"encoder output {ENCODER_OUT} not found: this is not the expected model")
    w_name, b_name = f"m.heads.{head_name}.weight_T", f"m.heads.{head_name}.bias"
    mm_out, add_out = "/tafkheem/MatMul_output_0", "/tafkheem/Add_output_0"
    graph = list(graph)
    graph.append((5, 2, tensor_proto(w_name, weight.T)))
    graph.append((5, 2, tensor_proto(b_name, bias)))
    graph.append((1, 2, node_proto("MatMul", "/tafkheem/MatMul", [ENCODER_OUT, w_name], [mm_out])))
    graph.append((1, 2, node_proto("Add", "/tafkheem/Add", [b_name, mm_out], [add_out])))
    graph.append((1, 2, node_proto("LogSoftmax", "/tafkheem/LogSoftmax", [add_out], [out_name], attrs=[("axis", -1)])))
    graph.append((12, 2, value_info_proto(out_name, k)))
    model[gi] = (7, 2, emit(graph))
    return emit(model)


# --------------------------------------------------------------------------------------------------------------------- commands
def cmd_fetch(a):
    os.makedirs(a.out, exist_ok=True)
    base = f"{HF}/{a.repo}/resolve/{a.revision}"
    st = f"{base}/model.safetensors"
    read = http_reader(st)
    header, start = parse_header(read)
    wn, bn = find_head(header)
    pw, pb = find_phoneme_head(header)
    t = read_tensors(read, [wn, bn, pw, pb], header, start)
    try:
        cfg_text = http_text(f"{base}/config.json")
        with open(os.path.join(a.out, "tajweed_v2_config.json"), "w", encoding="utf-8") as f:
            f.write(cfg_text)
    except Exception as e:                                             # the config is documentation, not a dependency
        cfg_text = ""
        print("config.json not fetched:", e, file=sys.stderr)
    np.savez(os.path.join(a.out, "tafkheem_head.npz"), weight=t[wn], bias=t[bn], phonemes_weight=t[pw], phonemes_bias=t[pb])
    meta = {"repo": a.repo, "revision": a.revision, "head_tensors": [wn, bn], "head_shape": list(t[wn].shape),
            "phoneme_tensors": [pw, pb], "phoneme_shape": list(t[pw].shape),
            "all_head_like_tensors": sorted(k for k in header if ".heads." in k or k.startswith("heads.")),
            "config_has_text": bool(cfg_text)}
    with open(os.path.join(a.out, "tafkheem_head.json"), "w", encoding="utf-8") as f:
        json.dump(meta, f, ensure_ascii=False, indent=2)
    print(json.dumps(meta, ensure_ascii=False, indent=2))


def cmd_verify(a):
    onnx_bytes = open(a.onnx, "rb").read()
    head = np.load(a.head)
    ours = onnx_phoneme_weight(onnx_bytes)                             # [512, 43]
    theirs = head["phonemes_weight"].T                                 # [43,512] -> [512,43]
    if ours.shape != theirs.shape:
        raise SystemExit(f"phoneme head shapes differ: ours {ours.shape} theirs {theirs.shape}")
    c = cosine(ours, theirs)
    print(f"phoneme-head cosine between our ONNX and the safetensors revision: {c:.5f}")
    if c < 0.99:
        raise SystemExit("REFUSED: the safetensors revision does not match the encoder inside our ONNX")
    return c


def cmd_add(a):
    head = np.load(a.head)
    out = add_head(open(a.onnx, "rb").read(), head["weight"], head["bias"])
    os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
    with open(a.out, "wb") as f:
        f.write(out)
    print(f"wrote {a.out} ({len(out)} bytes, head {head['weight'].shape})")


def main():
    p = argparse.ArgumentParser()
    sub = p.add_subparsers(dest="cmd", required=True)
    f = sub.add_parser("fetch")
    f.add_argument("--out", required=True)
    f.add_argument("--repo", default=REPO)
    f.add_argument("--revision", default="main")
    v = sub.add_parser("verify")
    v.add_argument("--onnx", required=True)
    v.add_argument("--head", required=True)
    d = sub.add_parser("add")
    d.add_argument("--onnx", required=True)
    d.add_argument("--head", required=True)
    d.add_argument("--out", required=True)
    a = p.parse_args()
    {"fetch": cmd_fetch, "verify": cmd_verify, "add": cmd_add}[a.cmd](a)


if __name__ == "__main__":
    main()
