#!/usr/bin/env python3
"""Builds the Madinah mushaf (1441 H) assets from the King Fahd Complex QCF4 page fonts, ONE source for layout and shapes:
  assets/mushaf_lines.json  which words sit on each printed line
  assets/qcf_glyphs.json    the printed glyph of every word / ayah mark / hizb mark / basmala, and its advance width
  assets/fonts/qcf/         the 47 page fonts
Source: https://github.com/MohamadHajjRabee/quran-qcf4 (clone it, then:  python3 tools/build_mushaf_lines.py /path/to/quran-qcf4)
Needs fontTools.  Then run tools/gen_mushaf_pages.py (page starts).  Stops on any word-count disagreement with the app's text.
"""
import json, os, shutil, sys
from fontTools.ttLib import TTFont

SRC = sys.argv[1]
UPM = 2500
SAJDA = '#1969'  # the sajdah sign is its own glyph in the font; it stays with the word before it

app = json.load(open('assets/madina_text.json', encoding='utf8'))['ayahs']
surahs = json.load(open('assets/quran_text.json', encoding='utf8'))['surahs']
first, k = {}, 0
for s in surahs:
    first[s['id']] = k
    k += len(s['ayahs'])

fonts = {}


def adv(font, code):
    if font not in fonts:
        t = TTFont(f'{SRC}/fonts/{font}_W.ttf')
        assert t['head'].unitsPerEm == UPM
        fonts[font] = (t.getBestCmap(), t['hmtx'])
    cmap, hmtx = fonts[font]
    return hmtx[cmap[code]][0]


ayahs = {}  # ayahId -> [fontNo, [code], [adv], endCode, endAdv, quarterCode, quarterAdv]
pages = []
for p in range(1, 605):
    data = json.load(open(f'{SRC}/pages/{p:03d}.json', encoding='utf8'))
    lines = []
    for line in data['lines']:
        words = line['words']
        kind = words[0]['type']
        if kind == 'surah_header':
            lines.append(['h', 0])
            continue
        if kind == 'bismillah':
            font = words[0].get('font', data['font'])
            lines.append(['b', int(font[-2:]), chr(words[0]['code']), adv(font, words[0]['code'])])
            continue
        segments, quarter = [], None
        for w in words:
            font = w.get('font', data['font'])
            glyph, width = chr(w['code']), adv(font, w['code'])
            if w['type'] == 'quarter':
                quarter = (glyph, width)
                continue
            s, a = map(int, w['verse_key'].split(':'))
            aid = s * 1000 + a
            g = ayahs.setdefault(aid, [int(font[-2:]), [], [], '', 0, '', 0])
            assert g[0] == int(font[-2:]), aid
            if quarter:
                g[5], g[6] = quarter
                quarter = None
            if w['type'] == 'end':
                g[3], g[4] = glyph, width
                if not segments or segments[-1][0] != aid:
                    segments.append([aid, len(g[1]), len(g[1])])  # only the ayah mark is on this line
            elif w.get('text') == SAJDA:
                g[1][-1] += glyph
                g[2][-1] += width
            else:
                if not segments or segments[-1][0] != aid:
                    segments.append([aid, len(g[1]), len(g[1])])
                g[1].append(glyph)
                g[2].append(width)
                segments[-1][2] = len(g[1])
        assert quarter is None, ('hizb mark at the end of a line', p)
        lines.append(['t', segments])
    pages.append(lines)

for s in surahs:
    for n in range(1, len(s['ayahs']) + 1):
        aid = s['id'] * 1000 + n
        mine, theirs = len(ayahs[aid][1]), len(app[first[s['id']] + n - 1])
        if mine != theirs or not ayahs[aid][3]:
            raise SystemExit(f'ayah {aid}: font {mine} words, app {theirs}')

flat = [line for pg in pages for line in pg]
for i, line in enumerate(flat):
    if line[0] == 'h':
        line[1] = next(x for x in flat[i + 1:] if x[0] == 't')[1][0][0] // 1000
assert [x[1] for x in flat if x[0] == 'h'] == list(range(1, 115))

def dump(name, obj):
    json.dump(obj, open(name, 'w', encoding='utf8'), ensure_ascii=False, separators=(',', ':'))

source = 'King Fahd Glorious Quran Printing Complex, QCF4 Hafs (Madinah mushaf 1441H)'
dump('assets/mushaf_lines.json', {'source': source, 'pages': pages})
dump('assets/qcf_glyphs.json', {'source': source, 'unitsPerEm': UPM, 'ayahs': ayahs})
os.makedirs('assets/fonts/qcf', exist_ok=True)
for name in sorted(fonts):
    shutil.copy(f'{SRC}/fonts/{name}_W.ttf', f'assets/fonts/qcf/{name}_W.ttf')
print('pages', len(pages), 'ayahs', len(ayahs), 'fonts', len(fonts), 'pages without 15 lines', [i + 1 for i, pg in enumerate(pages) if len(pg) != 15])
