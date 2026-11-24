import sys, os
import numpy as np
sys.path.insert(0, os.path.join(os.path.dirname(__file__), '..', 'tools', 'frontend_ref'))
import tempo as T


def test_identity_and_length():
    raw = np.random.RandomState(0).randn(240, 80)
    assert T.stretch(raw, 1.0) is raw
    out = T.stretch(raw, 0.5)
    assert np.allclose(out[:40], raw[:40])
    assert abs(len(out) - (40 + (240 - 41) / 0.5 + 1)) <= 2          # ~2x the audio frames
    assert np.allclose(out[40], raw[40]) and np.allclose(out[42], raw[41])  # half-step interpolation lands on source frames


def test_constant_signal_unchanged():
    raw = np.ones((200, 80)) * 3.0
    assert np.allclose(T.stretch(raw, 0.7), 3.0)


def test_choose_tempo():
    assert T.choose_tempo(10.0) == 1.0
    assert T.choose_tempo(13.0) == 1.0
    assert T.choose_tempo(18.3) == 0.6
    assert T.choose_tempo(40.0) == T.TEMPO_MIN
    assert T.choose_tempo(14.0, current=0.8) == 0.8       # 0.8 -> 0.8: inside hysteresis
    assert T.choose_tempo(12.0, current=0.6) == 1.0       # slowed reader returns to normal
