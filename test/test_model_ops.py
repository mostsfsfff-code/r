"""The shipped ONNX must not contain operators the app's ONNX Runtime (onnxruntime_v2 1.23.x, Android CPU) cannot run:
the first student build crashed on a phone with 'NOT_IMPLEMENTED ... ConvInteger(10) /conv1/Conv_quant'."""
import hashlib, os, re, unittest
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MODEL = os.path.join(ROOT, "models_src/tajweed_v2_hafs_int8.onnx")
PREP = open(os.path.join(ROOT, "scripts/prepare_tajweed_model.py"), encoding="utf-8").read()


class ModelOps(unittest.TestCase):
    def test_no_convinteger(self):
        self.assertNotIn(b"ConvInteger", open(MODEL, "rb").read())

    def test_hash_matches_prepare_script(self):
        data = open(MODEL, "rb").read()
        self.assertIn(hashlib.sha256(data).hexdigest(), PREP)
        self.assertIn(str(len(data)), PREP)

    def test_ci_smokes_the_model_on_the_pinned_runtime(self):
        wf = open(os.path.join(ROOT, ".github/workflows/main.yml"), encoding="utf-8").read()
        self.assertIn("onnxruntime==1.23.2", wf)
        self.assertIn("scripts/smoke_model.py", wf)


if __name__ == "__main__":
    unittest.main()
