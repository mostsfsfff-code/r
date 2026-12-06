"""Tafkheem/tarqeeq NOTES in the reference scorer (0.7.4): the head's class is compared with the phonetizer's label of each unit and the disagreement is
written on the token ("tk"), never on a tier.  The labels of the four target words are written by hand from the Hafs rules (the CI builds the real ones);
the audio is the owner's four deliberate-error recordings, the head the real weights."""
import copy, gzip, json, os, sys, unittest, zlib, wave
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path[:0] = [os.path.join(ROOT, "scripts"), os.path.join(ROOT, "tools/frontend_ref"), os.path.join(ROOT, "tools/scoring_ref")]
import scoring as S, whisper_stream as W, tafkheem_head as T

MODEL = os.path.join(ROOT, "models_src", "tajweed_v2_hafs_int8.onnx")
HEAD = os.path.join(ROOT, "models_src", "sifat", "tafkheem_head.npz")
FX = os.path.join(ROOT, "test", "fixtures", "feedback")
AYAT = None


def ayat():
    global AYAT
    if AYAT is None:
        AYAT = {(a["s"], a["a"]): a for a in json.load(gzip.open(os.path.join(ROOT, "assets/qps_reference.bin"), "rt"))["ayat"]}
    return AYAT


def with_labels(key, word_index, heavy_offsets):
    words = copy.deepcopy(ayat()[key]["words"])
    w = words[word_index]
    w["tk"] = {"h": zlib.crc32(w["wasl"].encode("utf-8")), "n": len(w["wasl"]), "t": [[o, "M"] for o in heavy_offsets]}
    return words


@unittest.skipUnless(os.path.exists(MODEL) and os.path.exists(HEAD), "model or head weights missing")
class Notes(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        import onnxruntime as ort
        z = np.load(HEAD)
        cls.sess = ort.InferenceSession(T.add_head(open(MODEL, "rb").read(), z["weight"], z["bias"]), providers=["CPUExecutionProvider"])
        cls.filt = np.fromfile(os.path.join(ROOT, "assets/frontend/whisper_mel_filters_201x80.f32"), dtype=np.float32).reshape(201, 80)

    def judge(self, name, key, words, with_head=True):
        w = wave.open(os.path.join(FX, f"{name}_missed.wav"))
        x = np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).astype(np.float32) / 32768
        f = W.finish_window(W.raw_frames(x, 0, W.frame_count(len(x)), self.filt))
        lp, tf = self.sess.run(None, {"mel": f[None]})
        lp50 = lp[0][W.LEAD_FRAMES // 2:].astype(np.float64)
        tk50 = tf[0][W.LEAD_FRAMES // 2:].astype(np.float64)
        return S.judge_ayah(W.to_25fps(lp50), words, S.Cfg(), lp50=lp50, ayah_end=True, tk50=tk50 if with_head else None)

    def notes(self, r, word):
        return [(t["sym"], t["tk"]) for t in r["words"][word]["tokens"] if "tk" in t]

    def test_a_heavy_ra_where_a_light_one_is_required(self):
        r = self.judge("S002A049W05", (2, 49), with_labels((2, 49), 4, []))
        n = self.notes(r, 4)
        self.assertTrue(any(s == "ر" and tk["exp"] == "R" and tk["heard"] == "M" and tk["conf"] >= 0.9 for s, tk in n), n)

    def test_a_light_alif_after_the_lam_of_allah(self):
        r = self.judge("S112A001W03", (112, 1), with_labels((112, 1), 2, range(0, 5)))
        n = self.notes(r, 2)
        self.assertTrue(any(s == "ا" and tk["exp"] == "M" and tk["heard"] == "R" for s, tk in n), n)

    def test_a_light_sad_or_alif_in_alsirat(self):
        r = self.judge("S001A006W02", (1, 6), with_labels((1, 6), 1, range(0, 9)))
        n = self.notes(r, 1)
        self.assertTrue(any(tk["exp"] == "M" and tk["heard"] == "R" for s, tk in n), n)

    def test_a_note_never_changes_a_tier_and_a_word_without_labels_gets_none(self):
        words = with_labels((2, 49), 4, [])
        a, b = self.judge("S002A049W05", (2, 49), words), self.judge("S002A049W05", (2, 49), words, with_head=False)
        self.assertEqual([w["tier"] for w in a["words"]], [w["tier"] for w in b["words"]])
        self.assertEqual([[t["tier"] for t in w["tokens"]] for w in a["words"]], [[t["tier"] for t in w["tokens"]] for w in b["words"]])
        self.assertEqual(sum(1 for w in a["words"] for t in w["tokens"] if "tk" in t and w["word"] != 4), 0)   # only the labelled word is judged
        self.assertEqual(sum(1 for w in b["words"] for t in w["tokens"] if "tk" in t), 0)                          # no head -> no notes

    def test_labels_of_another_phoneme_string_are_ignored(self):
        words = with_labels((2, 49), 4, [])
        words[4]["tk"]["h"] ^= 1                                                    # crc of a different string (library drift)
        r = self.judge("S002A049W05", (2, 49), words)
        self.assertEqual(self.notes(r, 4), [])


class Merge(unittest.TestCase):
    def test_labels_are_attached_only_when_the_crc_matches(self):
        sys.path.insert(0, os.path.join(ROOT, "scripts"))
        import merge_tafkheem as M
        ref = {"ayat": [{"s": 1, "a": 1, "words": [{"wasl": "صَ"}, {"wasl": "بَ"}, {"wasl": "تَ"}]}]}
        labels = {"1:1": [{"h": zlib.crc32("صَ".encode()), "n": 2, "t": [[0, "M"], [1, "M"]]},
                          {"h": zlib.crc32("غير".encode()), "n": 2, "t": []},         # another phoneme string: skipped
                          {"h": zlib.crc32("تَ".encode()), "n": 2, "t": []}]}
        added, total = M.merge(ref, labels)
        self.assertEqual((added, total), (2, 3))
        self.assertIn("tk", ref["ayat"][0]["words"][0])
        self.assertNotIn("tk", ref["ayat"][0]["words"][1])
        self.assertEqual(ref["ayat"][0]["words"][2]["tk"]["t"], [])
        M.merge(ref, {})                                                              # idempotent: a second merge starts clean
        self.assertTrue(all("tk" not in w for w in ref["ayat"][0]["words"]))


if __name__ == "__main__":
    unittest.main()
