#!/usr/bin/env python3
"""Builds assets/mushaf_lines.json: the exact line breaks of the Madinah mushaf (604 pages, 15 lines each).

Source: github.com/zonetecde/mushaf-layout (one JSON per page; Hafs). We keep ONLY the geometry (which words of which ayah
sit on which printed line) and render the app's own text, so the words stay identical to the engine's words.
Usage: python3 tools/build_mushaf_lines.py /path/to/mushaf-layout/mushaf
Line encoding (header/basmala lines are rebuilt from the surah starts, see below):  ["h", surahId]            surah banner
                ["b"]                     basmala line
                ["t", [[ayahId, from, to], ...]]   words [from, to) of that ayah (0-based); ayahId = surah*1000+ayah
"""
import json, sys, re

SRC = sys.argv[1] if len(sys.argv) > 1 else '/tmp/mushaf-layout-main/mushaf'
def is_base(c):
    o = ord(c)
    return 0x0621 <= o <= 0x063A or 0x0641 <= o <= 0x064A or o == 0x0671
def letters(w):
    return sum(1 for c in w if is_base(c))
def split_words(text):
    out = []
    for tok in text.split():
        if not any(is_base(c) for c in tok) and out:
            out[-1] += tok
        else:
            out.append(tok)
    return out

quran = json.load(open('assets/quran_text.json', encoding='utf8'))['surahs']
app = {(s['id'], i): split_words(a) for s in quran for i, a in enumerate(s['ayahs'], 1)}
DIGITS = set('٠١٢٣٤٥٦٧٨٩')
def strip_num(w):
    parts = w.split(' ')
    if len(parts) > 1 and all(c in DIGITS for c in parts[-1]):
        parts = parts[:-1]
    return ' '.join(parts)

pages = []
used = {}
for p in range(1, 605):
    d = json.load(open(f'{SRC}/page-{p:03d}.json', encoding='utf8'))
    lines = []
    for l in d['lines']:
        # Header/basmala lines are kept where the dataset puts them (a surah banner may close the previous page, and the basmala
        # open the next one: that is what keeps both pages at 15 lines). Their surah numbers are NOT trusted (the generator
        # guesses them); they are re-derived below from the ayah that follows.
        if l['type'] == 'surah-header':
            lines.append(['h', 0])
        elif l['type'] == 'basmala':
            lines.append(['b'])
        else:
            segs = []
            for w in l['words']:
                s, a, i = map(int, w['location'].split(':'))
                n = letters(strip_num(w['word']))
                key = (s, a)
                words = app[key]
                cur = used.get(key, 0)
                # consume app words until their base-letter count equals this layout word's
                got, j = 0, cur
                while j < len(words) and got < n:
                    got += letters(words[j]); j += 1
                if got != n or j == cur:
                    raise SystemExit(f'MISMATCH page {p} {w["location"]} layout={n} app={got} {w["word"]!r}')
                used[key] = j
                aid = s * 1000 + a
                if segs and segs[-1][0] == aid and segs[-1][2] == cur:
                    segs[-1][2] = j
                else:
                    segs.append([aid, cur, j])
            lines.append(['t', segs])
    pages.append(lines)

for k, words in app.items():
    if used.get(k, 0) != len(words):
        raise SystemExit(f'UNCOVERED {k}: {used.get(k,0)}/{len(words)}')
# 1) label every banner with the surah of the next ayah line (looking into the next page when the banner closes a page)
flat = [(pi, li) for pi, pg in enumerate(pages) for li in range(len(pg))]
for idx, (pi, li) in enumerate(flat):
    if pages[pi][li][0] == 'h':
        for pj, lj in flat[idx + 1:]:
            if pages[pj][lj][0] == 't':
                pages[pi][li][1] = pages[pj][lj][1][0][0] // 1000
                break
# 1b) the generator also adds a banner at the top of a page of at-Tawba that merely continues the surah (p.207): not a surah start
for pi, pg in enumerate(pages):
    keep = []
    for li, line in enumerate(pg):
        if line[0] == 'h':
            nxt = None
            for pj in range(pi, 604):
                for l2 in pages[pj][(li + 1 if pj == pi else 0):]:
                    if l2[0] == 't':
                        nxt = l2[1][0]
                        break
                if nxt:
                    break
            if not (nxt and nxt[0] % 1000 == 1 and nxt[1] == 0):
                continue
        keep.append(line)
    pages[pi] = keep
# 2) a surah start the dataset left without banner/basmala (at-Takwir p.586, al-Buruj p.590) gets them. Work on the reading-order
#    sequence of lines (a banner may close the previous page), then regroup by page.
seq = [(pi, line) for pi, pg in enumerate(pages) for line in pg]
res = []
for pi, line in seq:
    if line[0] == 't':
        seg = line[1][0]
        if seg[0] % 1000 == 1 and seg[1] == 0:
            surah = seg[0] // 1000
            kinds = ''.join(x[1][0] for x in res[-2:])
            want = 'h' if surah in (1, 9) else 'hb'
            if not kinds.endswith(want):
                if want == 'hb' and kinds.endswith('b') and not kinds.endswith('hb'):
                    # Banner missing, basmala there. When the basmala opens a page whose predecessor has a free line, the banner
                    # closes that previous page (the mushaf's own habit: both pages then have exactly 15 lines); else it goes before it.
                    bp = res[-1][0]
                    first_on_page = len(res) < 2 or res[-2][0] != bp
                    room = sum(1 for x in res if x[0] == bp - 1) < 15
                    res.insert(len(res) - 1, (bp - 1 if first_on_page and room and bp > 0 else bp, ['h', surah]))
                elif kinds[-1:] not in ('h', 'b'):
                    res.append((pi, ['h', surah]))
                    if want == 'hb':
                        res.append((pi, ['b']))
                else:
                    raise SystemExit(f'unexpected banner/basmala before surah {surah} (page {pi + 1}): {kinds!r}')
    res.append((pi, line))
pages = [[] for _ in range(604)]
for pi, line in res:
    pages[pi].append(line)
headers = [l[1] for pg in pages for l in pg if l[0] == 'h']
if headers != list(range(1, 115)):
    raise SystemExit(f'banner sequence wrong: {headers}')
out = {'source': 'zonetecde/mushaf-layout (Madinah mushaf, Hafs): geometry only', 'pages': pages}
json.dump(out, open('assets/mushaf_lines.json', 'w', encoding='utf8'), ensure_ascii=False, separators=(',', ':'))
print('ok pages', len(pages), 'ayat', len(app), 'lines', sum(len(p) for p in pages))
