"""0.9.13 — a PAUSE between two words is a STOP on the first one (qalqala, no final vowel, ...).  Owner's record 2:49 «ٱلْعَذَابِ»: stopped on the baa without the echo, judged connected (kasra forgiven)."""
import copy, gzip, json, os, sys, unittest, wave
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path[:0] = [os.path.join(ROOT, "scripts"), os.path.join(ROOT, "tools/frontend_ref"), os.path.join(ROOT, "tools/scoring_ref")]
import scoring as S, whisper_stream as W, tafkheem_head as T

MODEL = os.path.join(ROOT, "models_src", "tajweed_v2_hafs_int8.onnx")
HEAD = os.path.join(ROOT, "models_src", "sifat", "tafkheem_head.npz")
FX = os.path.join(ROOT, "test", "fixtures", "feedback")
DART = open(os.path.join(ROOT, "lib/core/audio_engine/scoring/scoring_engine.dart"), encoding="utf-8").read()


def reference():
    with gzip.open(os.path.join(ROOT, "assets/qps_reference.bin"), "rt", encoding="utf-8") as f:
        return {(a["s"], a["a"]): a for a in json.load(f)["ayat"]}


class Forms(unittest.TestCase):
    def test_the_stop_form_replaces_only_the_tail(self):
        ay = reference()
        w = ay[(2, 49)]["words"][7]                                   # «ٱلْعَذَابِ»
        self.assertEqual((w["wasl"], w["stop"]), ("لعَذَاابِ", "لعَذَاابڇ"))                # the connected kasra becomes the qalqala echo; no hamzat-wasl «ءَ» (that is the stand-alone form)
        self.assertEqual(S.stop_form(w), "لعَذَاابڇ")

    def test_every_stop_form_differs_from_the_connected_one_only_in_the_last_few_sounds(self):
        n = 0
        for a in reference().values():
            for w in a["words"]:
                if "stop" not in w:
                    continue
                n += 1
                k = S.stop_keep(w)
                self.assertLessEqual(len(w["wasl"]) - k, 5, (a["s"], a["a"], w["wasl"], w["stop"]))
                self.assertLessEqual(len(w["stop"]) - k, 5, (a["s"], a["a"], w["wasl"], w["stop"]))
                self.assertNotEqual(w["stop"], w["wasl"])
        self.assertGreater(n, 40000)

    def test_a_pause_is_a_gap_of_15_frames_or_more_between_two_words(self):
        words = [{"wasl": "اب"}, {"wasl": "جد"}, {"wasl": "هو"}]
        wmap = [0, 0, 1, 1, 2, 2]
        spans = [[0, 3], [3, 6], [8, 10], [10, 12], [12, 14], [14, 16]]
        self.assertEqual(S.pause_stops(words, wmap, spans), [])
        spans[2:] = [[22, 24], [24, 26], [26, 28], [28, 30]]            # 16 frames between word 0 and word 1
        self.assertEqual(S.pause_stops(words, wmap, spans), [0])

    def test_a_pause_alone_is_not_a_stop_the_connecting_vowel_must_be_lost(self):
        ay = reference()
        words = ay[(2, 49)]["words"][7:9]
        wmap = [0] * len(words[0]["wasl"]) + [1] * len(words[1]["wasl"])
        spans = [[2 * i, 2 * i + 1] for i in range(len(words[0]["wasl"]))] + [[100 + 2 * i, 101 + 2 * i] for i in range(len(words[1]["wasl"]))]
        keep = S.stop_keep(words[0])
        ok = [("match", i) for i in range(len(wmap))]
        self.assertEqual(S.stopped_words(words, wmap, spans, ok), [])           # a breath: the kasra was pronounced
        lost = list(ok)
        lost[keep] = ("del", None)
        self.assertEqual(S.stopped_words(words, wmap, spans, lost), [0])         # the kasra is gone: a stop
        applied = S.apply_stops(words, [0])
        self.assertEqual(applied[0]["wasl"], "لعَذَاابڇ")
        self.assertTrue(applied[0]["stopped"])
        self.assertEqual(applied[1], words[1])


@unittest.skipUnless(os.path.exists(MODEL) and os.path.exists(HEAD), "model or head weights missing")
class OwnerRecord(unittest.TestCase):
    def test_a_stop_without_the_echo_is_an_error(self):
        import onnxruntime as ort
        z = np.load(HEAD)
        with open(MODEL, "rb") as f:
            sess = ort.InferenceSession(T.add_head(f.read(), z["weight"], z["bias"]), providers=["CPUExecutionProvider"])
        filt = np.fromfile(os.path.join(ROOT, "assets/frontend/whisper_mel_filters_201x80.f32"), dtype=np.float32).reshape(201, 80)
        w = wave.open(os.path.join(FX, "r1213_S002A049W08_missed.wav"))
        x = np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).astype(np.float32) / 32768
        f = W.finish_window(W.raw_frames(x, 0, W.frame_count(len(x)), filt))
        lp, tf = sess.run(None, {"mel": f[None]})
        lp50 = lp[0][W.LEAD_FRAMES // 2:].astype(np.float64)
        words = copy.deepcopy(reference()[(2, 49)]["words"])
        r = S.judge_ayah(W.to_25fps(lp50), words, S.Cfg(), lp50=lp50, ayah_end=True, decisive=True)
        word = r["words"][7]
        self.assertEqual(word["tier"], "error")
        q = [t for t in word["tokens"] if (t.get("event") or {}).get("kind") == "qalqala"]
        self.assertEqual([(t["sym"], t["event"]["alt"]) for t in q], [("ڇ", "absent")])
        # the same audio judged WITHOUT the pause rule: the missing echo was never looked for (the old verdict)
        old = S.PAUSE_FRAMES
        S.PAUSE_FRAMES = 10 ** 9
        try:
            r0 = S.judge_ayah(W.to_25fps(lp50), copy.deepcopy(words), S.Cfg(), lp50=lp50, ayah_end=True, decisive=True)
        finally:
            S.PAUSE_FRAMES = old
        self.assertNotEqual(r0["words"][7]["tier"], "error")


class DartMirror(unittest.TestCase):
    def test_the_dart_judge_does_the_same(self):
        for needle in ("const int _pauseFrames = 15; // 0.6 s at 25 fps", "spans[next.first][0] - spans[cur.last][1] < _pauseFrames",
                       "if (sf != words[k].wasl && keep < cur.length && align.status[cur[keep]] != 'match') {",
                       "final List<int> stops = _stoppedWords(words, wmap, sp0, editAlign(exp, greedyDecode(lpC, v, frames).tokens));",
                       "words = _applyStops(words, stops);", "wasl: w.stop ?? w.wasl,", "intervals: <List<int>>[for (final List<int> iv in w.intervals) if (iv[0] < keep) iv],",
                       "const ExpectedWord({required this.uthmani, required this.wasl, required this.intervals, this.tafkheem, this.stop});"):
            self.assertIn(needle, DART)
        self.assertIn("stop: w['stop'] as String?,", open(os.path.join(ROOT, "lib/core/audio_engine/scoring/qps_reference.dart"), encoding="utf-8").read())
        py = open(os.path.join(ROOT, "tools/scoring_ref/scoring.py"), encoding="utf-8").read()
        for needle in ("PAUSE_FRAMES = 15", "spans[first[k + 1]][0] - spans[last[k]][1] >= PAUSE_FRAMES", 'if stop_form(words[k]) != words[k]["wasl"] and tail and align[tail[0]][0] != "match":'):
            self.assertIn(needle, py)


if __name__ == "__main__":
    unittest.main()
