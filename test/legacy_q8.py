"""Calibration of the previous model (hifzguide-muaalem-mini q8, 40 ms frames).  Fixtures recorded with that model
(regression_103_3_logits, live-prefix fixtures) keep guarding the ENGINE logic under these thresholds; the shipped model
(tajweed-v2 student) uses scoring.DEFAULT_CALIBRATION / EVENT_TAU."""
import contextlib, os, sys
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools/scoring_ref"))
import scoring as S

_TAU = {"vowel_sub": [-1.7, 1.0], "vowel_del": [-8.5, -3.0], "consonant_sub": [-5.0, 0.0]}
_EVENT = {"nasal_plain": (-2.5, 2.0), "ghunna_ikhfa": (-16.0, 1.0), "iqlab_shafawi": (-22.0, 0.0), "ghunna_shadda": (-11.0, 2.0),
          "shadda_idgham": (None, 0.5), "qalqala": (-2.0, 3.0), "sukun": (-5.0, 2.5)}


@contextlib.contextmanager
def legacy_q8():
    old_tau = {k: list(S.DEFAULT_CALIBRATION["tau"][k]) for k in _TAU}
    old_ev = dict(S.EVENT_TAU)
    old_pg = S.TK_PARTNER_GOP
    S.TK_PARTNER_GOP = -1e9            # the partner rule (0.9.10) is calibrated on the shipped tajweed-v2 student, not on this old model
    for k, v in _TAU.items(): S.DEFAULT_CALIBRATION["tau"][k] = list(v)
    S.EVENT_TAU.clear(); S.EVENT_TAU.update(_EVENT)
    try:
        yield
    finally:
        for k, v in old_tau.items(): S.DEFAULT_CALIBRATION["tau"][k] = v
        S.EVENT_TAU.clear(); S.EVENT_TAU.update(old_ev)
        S.TK_PARTNER_GOP = old_pg
