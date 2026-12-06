"""Tooling for the tafkheem/tarqeeq head (0.7.4): fetch ONE head from a safetensors file by HTTP Range, refuse a mismatching revision, add the head to our ONNX
as a second output, and spread the phonetizer's sifat over the phonemes.  Everything is tested offline: a local HTTP server with Range support stands in
for huggingface.co, and the real shipped model runs on onnxruntime."""
import http.server, json, os, struct, sys, tempfile, threading, unittest
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "scripts"))
import tafkheem_head as T
import tafkheem_labels as L

MODEL = os.path.join(ROOT, "models_src", "tajweed_v2_hafs_int8.onnx")


def make_safetensors(tensors):
    """tensors: {name: (dtype, np.ndarray)} -> bytes in the safetensors layout."""
    header, blobs, off = {}, [], 0
    for name, (dt, arr) in tensors.items():
        if dt == "F32":
            raw = arr.astype("<f4").tobytes()
        elif dt == "F16":
            raw = arr.astype("<f2").tobytes()
        else:  # BF16: top 16 bits of the float32
            raw = (arr.astype("<f4").view("<u4") >> 16).astype("<u2").tobytes()
        header[name] = {"dtype": dt, "shape": list(arr.shape), "data_offsets": [off, off + len(raw)]}
        blobs.append(raw)
        off += len(raw)
    h = json.dumps({"__metadata__": {"format": "pt"}, **header}).encode()
    return struct.pack("<Q", len(h)) + h + b"".join(blobs)


class RangeHandler(http.server.BaseHTTPRequestHandler):
    files = {}

    def log_message(self, *a):
        pass

    def do_GET(self):
        data = self.files.get(self.path)
        if data is None:
            self.send_response(404); self.end_headers(); return
        rng = self.headers.get("Range")
        if rng:
            a, b = rng.split("=")[1].split("-")
            a, b = int(a), int(b)
            part = data[a:b + 1]
            self.send_response(206)
            self.send_header("Content-Range", f"bytes {a}-{b}/{len(data)}")
        else:
            part = data
            self.send_response(200)
        self.send_header("Content-Length", str(len(part)))
        self.end_headers()
        self.wfile.write(part)


class Server:
    def __enter__(self):
        self.srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), RangeHandler)
        threading.Thread(target=self.srv.serve_forever, daemon=True).start()
        return f"http://127.0.0.1:{self.srv.server_address[1]}"

    def __exit__(self, *a):
        self.srv.shutdown()


class Safetensors(unittest.TestCase):
    def test_dtypes_round_trip(self):
        rng = np.random.default_rng(0)
        base = rng.normal(size=(4, 8)).astype("float32")
        raw = make_safetensors({"a": ("F32", base), "b": ("F16", base), "c": ("BF16", base)})
        rd = lambda s, e: raw[s:e]
        t = T.read_tensors(rd, ["a", "b", "c"])
        self.assertTrue(np.array_equal(t["a"], base))
        self.assertLess(float(np.abs(t["b"] - base).max()), 2e-3)
        self.assertLess(float(np.abs(t["c"] - base).max()), 3e-2)

    def test_head_discovery_is_strict(self):
        ok = {"m.heads.tafkheem_or_taqeeq.weight": {"shape": [4, 512]}, "m.heads.tafkheem_or_taqeeq.bias": {"shape": [4]}, "m.heads.phonemes.weight": {"shape": [43, 512]}}
        self.assertEqual(T.find_head(ok), ("m.heads.tafkheem_or_taqeeq.weight", "m.heads.tafkheem_or_taqeeq.bias"))
        with self.assertRaises(ValueError):
            T.find_head({"x.weight": {"shape": [4, 512]}})                                  # no tafkheem head at all
        two = dict(ok)
        two["m.heads.tafkhim2.weight"] = {"shape": [3, 512]}
        two["m.heads.tafkhim2.bias"] = {"shape": [3]}
        with self.assertRaises(ValueError):
            T.find_head(two)                                                                # ambiguous: refuse to guess
        with self.assertRaises(ValueError):
            T.find_head({"h.tafkheem.weight": {"shape": [4, 512, 2]}, "h.tafkheem.bias": {"shape": [4]}})  # not a plain linear layer

    def test_fetch_downloads_only_the_head_by_range(self):
        rng = np.random.default_rng(1)
        big = rng.normal(size=(2000, 512)).astype("float32")                               # ~4 MB that must NOT be downloaded
        raw = make_safetensors({"m.enc.big.weight": ("F32", big),
                                "m.heads.phonemes.weight": ("F32", rng.normal(size=(43, 512)).astype("float32")),
                                "m.heads.phonemes.bias": ("F32", rng.normal(size=43).astype("float32")),
                                "m.heads.tafkheem_or_taqeeq.weight": ("BF16", rng.normal(size=(4, 512)).astype("float32")),
                                "m.heads.tafkheem_or_taqeeq.bias": ("BF16", rng.normal(size=4).astype("float32"))})
        served = []
        orig = RangeHandler.do_GET

        def spy(self):
            served.append(self.headers.get("Range"))
            orig(self)
        RangeHandler.do_GET = spy
        try:
            with Server() as url, tempfile.TemporaryDirectory() as out:
                RangeHandler.files = {"/r/m/resolve/rev1/model.safetensors": raw, "/r/m/resolve/rev1/config.json": b'{"heads": ["x"]}'}
                T.HF = url
                args = type("A", (), {"out": out, "repo": "r/m", "revision": "rev1"})
                T.cmd_fetch(args)
                z = np.load(os.path.join(out, "tafkheem_head.npz"))
                self.assertEqual(z["weight"].shape, (4, 512))
                self.assertEqual(z["phonemes_weight"].shape, (43, 512))
                meta = json.load(open(os.path.join(out, "tafkheem_head.json")))
                self.assertEqual(meta["head_shape"], [4, 512])
                self.assertTrue(os.path.exists(os.path.join(out, "tajweed_v2_config.json")))
        finally:
            RangeHandler.do_GET = orig
            T.HF = "https://huggingface.co"
        self.assertTrue(all(r is not None for r in served if r), served)
        self.assertLess(len(raw), 10 ** 7)
        # every request was a small ranged one: the 4 MB encoder tensor was never transferred
        sizes = [int(r.split("=")[1].split("-")[1]) - int(r.split("=")[1].split("-")[0]) + 1 for r in served if r]
        self.assertLess(max(sizes), 200_000, sizes)


@unittest.skipUnless(os.path.exists(MODEL), "model not present")
class OnnxHead(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.src = open(MODEL, "rb").read()

    def test_added_head_is_a_second_output_and_leaves_logprobs_untouched(self):
        import onnxruntime as ort
        rng = np.random.default_rng(2)
        new = T.add_head(self.src, rng.normal(0, .3, (4, 512)).astype("float32"), rng.normal(0, .1, 4).astype("float32"))
        s0 = ort.InferenceSession(self.src, providers=["CPUExecutionProvider"])
        s1 = ort.InferenceSession(new, providers=["CPUExecutionProvider"])
        self.assertEqual([o.name for o in s1.get_outputs()], ["logprobs", "tafkheem"])
        x = rng.normal(size=(1, 80, 400)).astype("float32")
        a = s0.run(None, {"mel": x})[0]
        lp, tf = s1.run(None, {"mel": x})
        self.assertTrue(np.array_equal(a, lp))                                            # the phoneme output is bit-identical
        self.assertEqual(tf.shape, (1, 200, 4))
        self.assertLess(float(np.abs(np.exp(tf).sum(-1) - 1).max()), 1e-5)              # a proper log-softmax
        self.assertLess(len(new) - len(self.src), 20_000)                                 # ~8 KB, not a second model

    def test_head_is_the_linear_layer_we_think_it_is(self):
        import onnxruntime as ort
        rng = np.random.default_rng(3)
        W = rng.normal(0, .3, (4, 512)).astype("float32")
        b = rng.normal(0, .1, 4).astype("float32")
        model, gi, graph = T.load_graph(T.add_head(self.src, W, b))
        graph = list(graph)
        graph.append((1, 2, T.node_proto("Identity", "/probe/Identity", [T.ENCODER_OUT], ["enc_probe"])))
        graph.append((12, 2, T.value_info_proto("enc_probe", 512)))
        model[gi] = (7, 2, T.emit(graph))
        s = ort.InferenceSession(T.emit(model), providers=["CPUExecutionProvider"])
        x = rng.normal(size=(1, 80, 300)).astype("float32")
        _, tf, enc = s.run(None, {"mel": x})
        z = enc[0] @ W.T + b
        z = z - z.max(-1, keepdims=True)
        ref = z - np.log(np.exp(z).sum(-1, keepdims=True))
        self.assertLess(float(np.abs(ref - tf[0]).max()), 1e-4)

    def test_refuses_to_add_twice_and_to_edit_a_different_model(self):
        W, b = np.zeros((4, 512), "float32"), np.zeros(4, "float32")
        once = T.add_head(self.src, W, b)
        with self.assertRaises(ValueError):
            T.add_head(once, W, b)
        with self.assertRaises(ValueError):
            T.add_head(self.src, np.zeros((4, 256), "float32"), b)

    def test_revision_check_accepts_our_own_head_and_rejects_another(self):
        ours = T.onnx_phoneme_weight(self.src)                                            # [512, 43]
        self.assertEqual(ours.shape, (512, 43))
        self.assertGreater(T.cosine(ours, ours + np.random.default_rng(4).normal(0, .003, ours.shape)), 0.99)
        self.assertLess(T.cosine(ours, np.random.default_rng(5).normal(size=ours.shape)), 0.5)
        with tempfile.TemporaryDirectory() as d:
            p = os.path.join(d, "h.npz")
            np.savez(p, weight=np.zeros((4, 512)), bias=np.zeros(4), phonemes_weight=ours.T, phonemes_bias=np.zeros(43))
            a = type("A", (), {"onnx": MODEL, "head": p})
            self.assertGreater(T.cmd_verify(a), 0.999)
            np.savez(p, weight=np.zeros((4, 512)), bias=np.zeros(4), phonemes_weight=np.random.default_rng(6).normal(size=(43, 512)), phonemes_bias=np.zeros(43))
            with self.assertRaises(SystemExit):
                T.cmd_verify(a)


class Sifa:
    def __init__(self, group, val):
        self.phonemes, self.tafkheem_or_taqeeq = group, val      # the real field name


class OldSifa:
    def __init__(self, group, val):
        self.phonemes_group, self.tafkheem_or_taqeeq = group, val


class Out:
    def __init__(self, phonemes, sifat, mappings=()):
        self.phonemes, self.sifat, self.mappings = phonemes, sifat, list(mappings)


class Map:
    def __init__(self, a, b):
        self.pos = (a, b)


class Labels(unittest.TestCase):
    def test_codes_follow_the_groups(self):
        o = Out("ءَ للَ", [Sifa("ء", "moraqaq"), Sifa("َ", "moraqaq"), Sifa("لل", "mofakham"), Sifa("َ", "low_mofakham")])
        self.assertEqual(L.char_codes(o), ["R", "R", "M", "M", "L"])
        self.assertEqual("".join(L.spread(o)), "RR MML")

    def test_units_are_a_letter_with_its_vowel_as_the_real_phonetizer_gives_them(self):
        o = Out("صِ مَ", [Sifa("صِ", "mofakham"), Sifa("مَ", "moraqaq")])
        self.assertEqual(L.units(o), [("صِ", "M"), ("مَ", "R")])
        self.assertEqual(L.char_codes(o), ["M", "M", "R", "R"])
        self.assertEqual(L.char_codes(Out("ءَ", [OldSifa("ءَ", "moraqaq")])), ["R", "R"])    # the older field name still works

    def test_values_may_be_enums_or_strings(self):
        class E:
            value = "mofakham"
        self.assertEqual(L.char_codes(Out("ص", [Sifa("ص", E())])), ["M"])

    def test_nothing_is_guessed_when_groups_do_not_match(self):
        with self.assertRaises(L.LabelError):
            L.char_codes(Out("ءَ", [Sifa("ء", "moraqaq")]))                               # a phoneme without a group
        with self.assertRaises(L.LabelError):
            L.char_codes(Out("ءَ", [Sifa("ء", "moraqaq"), Sifa("ب", "moraqaq")]))         # different characters
        with self.assertRaises(L.LabelError):
            L.char_codes(Out("ء", [Sifa("ء", "weird")]))                                  # unknown label
        with self.assertRaises(L.LabelError):
            L.char_codes(Out("ء", None))                                                  # library without .sifat

    def test_word_records_keep_offsets_relative_to_the_stripped_word(self):
        # text "ab cd": word 1 -> phonemes "ءَ", word 2 -> "صَ"; the phoneme string has a space between them
        o = Out("ءَ صَ", [Sifa("ء", "moraqaq"), Sifa("َ", "moraqaq"), Sifa("ص", "mofakham"), Sifa("َ", "mofakham")],
                mappings=[Map(0, 2), Map(0, 2), Map(2, 3), Map(3, 3), Map(3, 5), Map(3, 5)])
        # characters: a b ' ' c d  -> mappings index by character of the text
        o.mappings = [Map(0, 2), Map(0, 2), Map(2, 2), Map(3, 5), Map(3, 5)]
        recs = L.word_records("ab cd", o)
        import zlib
        self.assertEqual(recs[0], {"h": zlib.crc32("ءَ".encode()), "n": 2, "t": []})
        self.assertEqual(recs[1], {"h": zlib.crc32("صَ".encode()), "n": 2, "t": [[0, "M"], [1, "M"]]})


if __name__ == "__main__":
    unittest.main()
