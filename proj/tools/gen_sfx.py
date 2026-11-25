"""Generates the three interface sounds of Rafiq (original synthesis, no third-party audio, so no licence applies).

mic_on  : two short rising notes   (the microphone is now listening)
mic_off : two short falling notes  (the microphone stopped)
error   : low soft "bu-bum" thud   (a word was read wrongly; tajweed mistakes are silent by design)

Run: python3 tools/gen_sfx.py   ->  assets/sfx/*.wav  (mono, 16-bit, 44.1 kHz; short and quiet so they do not disturb recognition)
"""
import os
import struct
import wave

import numpy as np

SR = 44100
OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "sfx")


def note(freq, ms, harmonics=((1, 1.0), (2, 0.28), (3, 0.08)), attack=6, release=40):
    n = int(SR * ms / 1000)
    t = np.arange(n) / SR
    y = sum(a * np.sin(2 * np.pi * freq * h * t) for h, a in harmonics)
    env = np.ones(n)
    a, r = int(SR * attack / 1000), int(SR * release / 1000)
    env[:a] = np.linspace(0, 1, a)
    env[-r:] = np.minimum(env[-r:], np.linspace(1, 0, r))
    env *= np.exp(-t * 7.0)  # gentle decay: a soft "tick", not a beep
    return y * env


def gap(ms):
    return np.zeros(int(SR * ms / 1000))


def save(name, y, peak):
    y = y / np.max(np.abs(y)) * peak
    pcm = (y * 32767).astype("<i2")
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())
    print(name, round(len(y) / SR * 1000), "ms")


os.makedirs(OUT, exist_ok=True)
save("mic_on", np.concatenate([note(784, 80), gap(8), note(1175, 120)]), 0.55)
save("mic_off", np.concatenate([note(1175, 80), gap(8), note(784, 120)]), 0.5)
# error: two low descending notes with a touch of odd harmonics (a dull "bu-bum"), clearly unlike the bright mic chirps
dull = ((1, 1.0), (3, 0.35), (5, 0.12))
save("error", np.concatenate([note(262, 90, dull, release=30), gap(6), note(196, 150, dull, release=60)]), 0.6)
