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


def without_labels(words):
    """The reference now ships with the phonetizer's labels on (almost) every word; these guards are about the LETTER rule alone."""
    words = copy.deepcopy(words)
    for w in words:
        w.pop("tk", None)
    return words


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

    def judge_path(self, wav, words, decisive=True):
        w = wave.open(wav)
        x = np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).astype(np.float32) / 32768
        f = W.finish_window(W.raw_frames(x, 0, W.frame_count(len(x)), self.filt))
        lp, tf = self.sess.run(None, {"mel": f[None]})
        lp50 = lp[0][W.LEAD_FRAMES // 2:].astype(np.float64)
        tk50 = tf[0][W.LEAD_FRAMES // 2:].astype(np.float64)
        return S.judge_ayah(W.to_25fps(lp50), words, S.Cfg(), lp50=lp50, ayah_end=True, tk50=tk50, decisive=decisive)

    def errors(self, r, word):
        return [(t["sym"], t["event"]["alt"]) for t in r["words"][word]["tokens"] if t["tier"] == "error" and (t.get("event") or {}).get("kind") == "tafkheem"]

    # ---- CLEAR cases are verdicts (0.7.6) ------------------------------------------------------------------------------------
    def test_a_heavy_ra_where_a_light_one_is_required_is_an_error(self):
        r = self.judge("S002A049W05", (2, 49), with_labels((2, 49), 4, []))
        self.assertEqual(r["words"][4]["tier"], "error")
        self.assertIn(("ر", "RM"), self.errors(r, 4))

    def test_a_light_dad_read_as_dal_is_an_error(self):
        words = copy.deepcopy(ayat()[(1, 7)]["words"])
        w = words[8]                                                      # ٱلضَّآلِّينَ: heavy dad, its fatha and the alifs after it
        heavy = [i for i, ch in enumerate(w["wasl"]) if i < 3 or (ch == "ا" and i < 9)]
        w["tk"] = {"h": zlib.crc32(w["wasl"].encode("utf-8")), "n": len(w["wasl"]), "t": [[o, "M"] for o in heavy]}
        r = self.judge_path(os.path.join(FX, "S001A007W09_missed.wav"), words)
        self.assertEqual(r["words"][8]["tier"], "error")
        self.assertTrue(any(sym == "ض" and alt == "MR" for sym, alt in self.errors(r, 8)), self.errors(r, 8))

    def test_a_light_sad_is_an_error(self):
        r = self.judge("S001A006W02", (1, 6), with_labels((1, 6), 1, range(0, 9)))
        self.assertTrue(any(sym == "ص" and alt == "MR" for sym, alt in self.errors(r, 1)), self.errors(r, 1))

    def test_a_light_lam_or_alif_of_allah_is_an_error(self):
        r = self.judge("S112A001W03", (112, 1), with_labels((112, 1), 2, range(0, 5)))
        self.assertEqual(r["words"][2]["tier"], "error")
        self.assertTrue(any(alt == "MR" for sym, alt in self.errors(r, 2)), self.errors(r, 2))


    # ---- 0.7.7: no label file needed for the common mistakes (the seven istila letters are heavy; every other plain consonant but ra/lam is light) ----
    def judge_plain(self, name, key):
        """The recording judged WITHOUT any tafkheem labels on the words: only the letter rule applies."""
        return self.judge_path(os.path.join(FX, name), without_labels(ayat()[key]["words"]))

    def test_without_labels_a_light_sad_dad_and_dal_read_heavy_are_errors(self):
        cases = (("new_S001A006W02_missed.wav", (1, 6), 1, "ص", "MR"),        # ص read as س
                 ("new_S001A007W09_missed.wav", (1, 7), 8, "ض", "MR"),        # ض read as د
                 ("new_S002A009W06_missed.wav", (2, 9), 5, "د", "RM"),        # د read as ض
                 ("new_S002A011W07_missed.wav", (2, 11), 6, "ض", "MR"),       # ض read as د
                 ("new_S002A011W11_missed.wav", (2, 11), 10, "ص", "MR"))      # ص read as س
        for name, key, word, sym, alt in cases:
            r = self.judge_plain(name, key)
            self.assertIn((sym, alt), self.errors(r, word), (name, self.errors(r, word)))
            self.assertEqual(r["words"][word]["tier"], "error", name)

    def test_without_labels_a_correct_heavy_ra_qaf_or_light_letter_is_left_alone(self):
        for name, key, word in (("new_S002A050W02_missed.wav", (2, 50), 1), ("new_S002A049W09_false.wav", (2, 49), 8)):
            if not os.path.exists(os.path.join(FX, name)):
                continue
            self.assertEqual(self.errors(self.judge_plain(name, key), word), [], name)

    def test_the_owners_correct_readings_have_no_tafkheem_error_without_labels(self):
        for n in ("109_2", "112_4", "113_2", "114_1", "1_2", "2_5"):
            key = tuple(int(x) for x in n.split("_"))
            r = self.judge_path(os.path.join(ROOT, "test", "fixtures", "owner", f"{n}.wav"), without_labels(ayat()[key]["words"]))
            self.assertEqual([e for i in range(len(r["words"])) for e in self.errors(r, i)], [], n)

    def test_the_objections_that_were_false_have_no_tafkheem_error_either(self):
        for name, key in (("S008A003W01_false.wav", (8, 3)), ("S055A070W03_false.wav", (55, 70))):
            r = self.judge_plain(name, key)
            self.assertEqual([e for i in range(len(r["words"])) for e in self.errors(r, i)], [], name)


    # ---- 0.7.8: the verdict comes from ONE pass over all the audio; the committed chunks (what the app commits while you read) miss part of it ----
    def hybrid(self, name, key):
        return self.hybrid_words(name, without_labels(ayat()[key]["words"]))

    def hybrid_words(self, name, words):
        """Phoneme/other verdicts from the chunks the app commits, the tafkheem head from a single full-context pass (what _fullHeads gives the engine)."""
        import stitch_sim as SS
        wav = os.path.join(FX, name)
        w = wave.open(wav)
        x = np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).astype(np.float32) / 32768
        run = lambda mel: tuple(self.sess.run(None, {"mel": mel}))
        lp25, lp50, _ = SS.stitched_heads(x, self.filt, run)
        f = W.finish_window(W.raw_frames(x, 0, W.frame_count(len(x)), self.filt))
        lpF, tkF = self.sess.run(None, {"mel": f[None]})
        lpF, tkF = lpF[0][W.LEAD_FRAMES // 2:].astype(np.float64), tkF[0][W.LEAD_FRAMES // 2:].astype(np.float64)
        n = min(len(lp50), len(tkF))
        return S.judge_ayah(lp25, copy.deepcopy(words), S.Cfg(), lp50=lp50, ayah_end=True, tk50=tkF[:n], tk_lp50=lpF[:n], decisive=True)

    def test_the_full_context_pass_finds_the_dad_read_as_dal_and_the_ta_read_heavy(self):
        r = self.hybrid("new8_S001A007W09_missed.wav", (1, 7))            # ٱلضَّآلِّينَ: ض read as د
        self.assertTrue(any(sym == "ض" and alt == "MR" for sym, alt in self.errors(r, 8)), self.errors(r, 8))
        r = self.hybrid("new8_S002A041W03_missed.wav", (2, 41))           # أَنزَلْتُ: ت read as ط
        self.assertTrue(any(sym == "ت" and alt == "RM" for sym, alt in self.errors(r, 2)), self.errors(r, 2))

    def test_a_slipped_window_is_not_a_verdict(self):
        # the owner's izhar recording (22:11): the alignment slips after the hidden noon; the windows of the kha hold fa / mim / ha, nothing to do with kha.
        # (0.9.7: other units of this recording ARE judged now - a dal and an alif the head hears heavy / light with p = 1.00 and the phoneme head confirms - so
        # the guard is about the kha units: no verdict on them.)
        words = without_labels(ayat()[(22, 11)]["words"])
        r = self.hybrid_words("S022A011W08_missed.wav", words)
        kha = [(i, e) for i, w in enumerate(r["words"]) for e in self.errors(r, i) if "خ" in words[i]["uthmani"] and e[0] == "خ"]
        self.assertEqual(kha, [])

    # ---- what must NOT become an error ------------------------------------------------------------------------------------------
    def test_the_first_frame_of_a_recording_is_never_an_error(self):
        # 114:1, a correct reading: the head says "light, p = 1.00" at t = 0 for the heavy qaf of «قُلْ»
        words = with_labels((114, 1), 0, [0, 1])
        r = self.judge_path(os.path.join(ROOT, "test", "fixtures", "owner", "114_1.wav"), words)
        self.assertEqual(self.errors(r, 0), [])
        self.assertNotEqual(r["words"][0]["tier"], "error")

    def test_a_clip_where_the_head_hears_heavy_gets_no_tafkheem_finding(self):
        # the owner's second «صِرَٰطَ» (1:7): the head says heavy for sad, ra and alif, so there is nothing to find (limit, documented)
        words = with_labels((1, 7), 0, range(0, 8))
        r = self.judge_path(os.path.join(FX, "S001A007W01_missed.wav"), words)
        self.assertEqual(self.errors(r, 0), [])

    def test_without_the_head_or_with_other_labels_nothing_changes(self):
        words = with_labels((2, 49), 4, [])
        b = self.judge("S002A049W05", (2, 49), words, with_head=False)
        self.assertEqual(sum(1 for w in b["words"] for t in w["tokens"] if "tk" in t or (t.get("event") or {}).get("kind") == "tafkheem"), 0)
        a = self.judge("S002A049W05", (2, 49), words)
        # only the labelled word may change; every other word has the tier it has without the head
        self.assertEqual([w["tier"] for i, w in enumerate(a["words"]) if i != 4], [w["tier"] for i, w in enumerate(b["words"]) if i != 4])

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
