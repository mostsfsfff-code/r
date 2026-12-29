#!/usr/bin/env python3
"""Runs the packaged model once on the ONNX Runtime version the app ships (pin it in CI: pip install onnxruntime==1.23.2).
Fails on any NOT_IMPLEMENTED / shape error before an APK is built (the ConvInteger crash was only visible on a phone)."""
import sys
import numpy as np
import onnxruntime as ort

path = sys.argv[1] if len(sys.argv) > 1 else "assets/models/muaalem_q8.onnx"
s = ort.InferenceSession(path, providers=["CPUExecutionProvider"])
assert [i.name for i in s.get_inputs()] == ["mel"], [i.name for i in s.get_inputs()]
names = [o.name for o in s.get_outputs()]
assert names in (["logprobs"], ["logprobs", "tafkheem"]), names
for frames in (250, 400, 1000):
    res = s.run(None, {"mel": np.zeros((1, 80, frames), np.float32)})
    out = res[0]
    assert out.shape == (1, frames // 2, 43), out.shape
    assert abs(np.exp(out).sum(-1) - 1).max() < 1e-3, "not log-softmax"
    if len(res) > 1:
        # 4 tafkheem classes (log-softmax) + 1 thickening score (0.9.16, not a probability); the app reads 5 (kTafkheemClasses)
        assert res[1].shape == (1, frames // 2, 5), res[1].shape
        assert abs(np.exp(res[1][..., :4]).sum(-1) - 1).max() < 1e-3, "tafkheem head is not log-softmax"
        assert np.isfinite(res[1][..., 4]).all(), "thickening score is not finite"
print("OK onnxruntime", ort.__version__, path)
