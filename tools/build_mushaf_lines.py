#!/usr/bin/env python3
"""Builds assets/mushaf_lines.json: the line breaks of the Madinah mushaf, 1441 H print (604 pages, 15 lines).

Words on each line: `data/hafs.json` of npm @quran.ws/text 0.1.1 (KFGQPC UthmanicHafs v3.0, CC-BY-4.0: page_starts + line_starts),
the same release the display text comes from.  Position of the surah banners and basmalas, and an independent cross-check of
every text line: npm quran-madina-html 2.2.2, assets/db/v2/Madina-1441H.  Geometry only is kept.
Usage: python3 tools/build_mushaf_lines.py /path/to/@quran.ws/text /path/to/quran-madina-html
Line encoding:  ["h", surahId]  |  ["b"]  |  ["t", [[ayahId, from, to], ...]]  words [from, to) of the app's split; ayahId = surah*1000+ayah
"""
import bisect, json, sys

WS, HTML = sys.argv[1], sys.argv[2]
d = json.load(open(f'{WS}/data/hafs.json', encoding='utf8'))
app = json.load(open('assets/madina_text.json', encoding='utf8'))['ayahs']
starts = d['ayah_starts'] + [len(d['words'])]
line_starts = d['line_starts'] + [len(d['words'])]
page_starts = d['page_starts'] + [len(d['words'])]
ids = [s['number'] * 1000 + a for s in d['surahs'] for a in range(1, s['ayah_count'] + 1)]
# Ayahs the app splits into more words than the release does: ayahId -> index of the release word that is two app words.
SPLIT = {15007: 0}                                   # لَّوۡمَا  is  لَّوۡ + مَا  in the app
for k, aid in enumerate(ids):
    if starts[k + 1] - starts[k] + (aid in SPLIT) != len(app[k]):
        raise SystemExit(f'word count differs at {aid}')


def segments(x, y):
    out = []
    while x < y:
        k = bisect.bisect_right(d['ayah_starts'], x) - 1
        end = min(y, starts[k + 1])
        a, b, at = x - starts[k], end - starts[k], SPLIT.get(ids[k])
        if at is not None:
            a, b = a + (a > at), b + (b > at)
        out.append([ids[k], a, b])
        x = end
    return out


other = {}
for j in range(1, 31):
    for s, a, p, parts in json.load(open(f'{HTML}/assets/db/v2/Madina-1441H/juz-{j:02d}.json', encoding='utf8'))['d']:
        for part in parts:
            other.setdefault(p, {}).setdefault(part['l'], []).append((s + 1, a, part['t']))

pages, differ = [], []
for p in range(1, 605):
    text = [segments(line_starts[i], line_starts[i + 1]) for i in range(len(line_starts) - 1)
            if page_starts[p - 1] <= line_starts[i] < page_starts[p]]
    lines, n = [], 0
    if p <= 2:  # the two opening pages: same words in both sources, but the cross-check numbers their lines differently
        lines = [['h', 0]] + ([['b']] if p == 2 else []) + [['t', t] for t in text]
        n = len(text)
    for number, entries in ([] if p <= 2 else sorted(other[p].items())):
        s, a, t = entries[0]
        if a == 0 and t.startswith('سُورَةُ'):              # the cross-check counts: 0 banner, 1 basmala, ayah n at n + 1
            lines.append(['h', 0])
        elif a == 1 and s not in (1, 9) and t.startswith('بِسْمِ'):
            lines.append(['b'])
        else:
            if n >= len(text):
                raise SystemExit(f'page {p}: the two sources disagree on the number of lines')
            if [s_ * 1000 + a_ - (s_ != 1) for s_, a_, _ in entries] != [seg[0] for seg in text[n]]:
                differ.append((p, number))
            lines.append(['t', text[n]])
            n += 1
    if n != len(text):
        raise SystemExit(f'page {p}: {len(text)} lines here, {n} in the cross-check')
    pages.append(lines)

# a banner is labelled with the surah of the next text line
flat = [line for pg in pages for line in pg]
for i, line in enumerate(flat):
    if line[0] == 'h':
        line[1] = next(x for x in flat[i + 1:] if x[0] == 't')[1][0][0] // 1000
if [x[1] for x in flat if x[0] == 'h'] != list(range(1, 115)):
    raise SystemExit('banner sequence wrong')
json.dump({'source': 'KFGQPC Madinah mushaf 1441H via @quran.ws/text (CC-BY-4.0): geometry only', 'pages': pages},
          open('assets/mushaf_lines.json', 'w', encoding='utf8'), ensure_ascii=False, separators=(',', ':'))
print('ok pages', len(pages), 'lines', len(flat), 'lines where the sources differ', len(differ), differ[:15])
print('pages without 15 lines', [(i + 1, len(pg)) for i, pg in enumerate(pages) if len(pg) != 15])

# then run tools/gen_mushaf_pages.py: the page starts (jump to ayah / surah / search result) are taken from this file
