#!/usr/bin/env python3
"""Width, in em of the Madinah-mushaf font (KFGQPC UthmanicHafs v3.0, drawing the DISPLAY text of assets/madina_text.json), of every printed line of the 604 mushaf pages (what `MushafPageLayout` measures with TextPainter), to choose and to check
`_pageEm` in lib/features/mushaf/mushaf_page_layout.dart.  Needs Pillow with raqm (Arabic shaping).

  python3 tools/mushaf_line_widths.py            # prints the distribution and the size every page would get
Items per line as in the app: words (+ 0.16 em gaps) and the ayah-end medallion (1.3 em, 1.9 em for 3-digit ayah numbers); the rub' al-hizb marks are left out (<1%).
"""
import json, os, re, statistics as st
from PIL import ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GAP, MARK, MARK_WIDE = 0.16, 1.3, 1.9
_BASES = {chr(c) for c in range(0x0621, 0x064B)} | {chr(0x0671)}


def _font():
    return ImageFont.truetype(os.path.join(ROOT, "assets/fonts/UthmanicHafs-v3.0.ttf"), 100, layout_engine=ImageFont.Layout.RAQM)


def split_words(text):
    """splitAyahWords of lib/core/tajweed/arabic_text.dart: a token without a base letter joins the previous word."""
    out = []
    for tok in re.split(r"\s+", text):
        if not tok:
            continue
        if not any(c in _BASES for c in tok) and out:
            out[-1] += tok
        else:
            out.append(tok)
    return out


def page_line_ems():
    """[[em of each text line of page 1], [... page 2], ...]"""
    font, cache = _font(), {}

    def em(t):
        if t not in cache:
            cache[t] = font.getlength(t, direction="rtl", language="ar") / 100
        return cache[t]

    quran = json.load(open(os.path.join(ROOT, "assets/quran_text.json"), encoding="utf-8"))["surahs"]
    madina = json.load(open(os.path.join(ROOT, "assets/madina_text.json"), encoding="utf-8"))["ayahs"]
    first = {}
    k = 0
    for s_ in quran:
        first[s_["id"]] = k
        k += len(s_["ayahs"])
    pages = json.load(open(os.path.join(ROOT, "assets/mushaf_lines.json"), encoding="utf-8"))["pages"]

    def words(aid):
        s, a = divmod(aid, 1000)
        return madina[first[s] + a - 1]          # the words the screens draw (display text), same count as splitAyahWords of the Tanzil text

    out = []
    for page in pages:
        ems = []
        for line in page:
            if line[0] != "t":
                continue
            n, tot = 0, 0.0
            for aid, fr, to in line[1]:
                ws = words(aid)
                for i in range(fr, min(to, len(ws))):
                    tot += em(ws[i])
                    n += 1
                if to >= len(ws):
                    tot += MARK_WIDE if aid % 1000 > 99 else MARK
                    n += 1
            if n:
                ems.append(tot + (n - 1) * GAP)
        out.append(ems)
    return out


SQUEEZE = 1.08          # _maxPrintedSqueeze in lib/features/mushaf/mushaf_page_layout.dart


def page_em():
    """The em width the page size is fitted to (0.9.12): wide enough that 99% of the printed lines fit within the squeeze, so a page shows its 15 printed lines at the default size."""
    import math
    lines = sorted(e for p in page_line_ems() for e in p)
    return math.ceil(lines[min(len(lines) - 1, int(.99 * len(lines)))] / SQUEEZE * 10) / 10


def old_page_em(ems):
    """The width the PREVIOUS per-page rule fitted the page to: the widest line, capped at 1.06 x the median line."""
    s = sorted(ems)
    w = max(s)
    if len(s) >= 4 and w > s[len(s) // 2] * 1.06:
        w = s[len(s) // 2] * 1.06
    return w


if __name__ == "__main__":
    P = page_line_ems()
    lines = sorted(e for p in P for e in p)
    n = len(lines)
    pc = lambda q: lines[min(n - 1, int(q * n))]
    print(f"{n} printed text lines; width in em: p1 {pc(.01):.1f}  p5 {pc(.05):.1f}  median {pc(.5):.1f}  p95 {pc(.95):.1f}  p99 {pc(.99):.1f}")
    fit = [(380 - 1) / old_page_em(e) for e in P]
    print(f"the old per-page size at 392 dp: {min(fit):.1f} .. {max(fit):.1f} dp (page 109: {fit[108]:.1f}, 110: {fit[109]:.1f}, 111: {fit[110]:.1f})")
    print(f"page 109 was fitted to {old_page_em(P[108]):.2f} em  (the 0.9.11 first cut: with it 68% of the printed lines were wider than the page and the owner had to set the text to 70%)")
    print(f"_pageEm = {page_em():.1f}: the printed line the page is fitted to is the 99th percentile / the squeeze, so 99% of the Madinah mushaf's lines stay as printed (15 per page)")
