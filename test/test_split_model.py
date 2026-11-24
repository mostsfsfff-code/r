import hashlib, importlib.util, json, os, tempfile, unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("split_model", ROOT / "scripts" / "split_model.py")
sm = importlib.util.module_from_spec(spec); spec.loader.exec_module(sm)


class SplitModelTest(unittest.TestCase):
    def test_roundtrip(self):
        with tempfile.TemporaryDirectory() as d:
            data = os.urandom(2500)
            p = os.path.join(d, "muaalem_q8.onnx")
            open(p, "wb").write(data)
            pack = sm.split(p, d, chunk=1000)
            self.assertEqual([c["bytes"] for c in pack["chunks"]], [1000, 1000, 500])
            self.assertFalse(os.path.exists(p))
            joined = b"".join(open(os.path.join(d, c["name"]), "rb").read() for c in pack["chunks"])
            self.assertEqual(joined, data)
            self.assertEqual(pack["sha256"], hashlib.sha256(data).hexdigest())
            self.assertEqual(json.load(open(os.path.join(d, "model_pack.json")))["bytes"], 2500)


if __name__ == "__main__":
    unittest.main()
