"""Tajweed events of a QPS token sequence and their competing hypotheses (what a teacher would listen for).

QPS symbols: harakat َُِ ; madd = runs of ا ۦ ۥ ; ں = ghunna/ikhfa noon ; ۾ = iqlab / ikhfa-shafawi meem ; ڇ = qalqala ;
a doubled letter = shadda/idgham ; runs of ن م = ghunna on a shadda. Tafkhim/tarqiq has NO symbol in QPS (cannot be judged).
"""
import os, sys
sys.path[:0] = [os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'scoring_ref')]
import scoring as S

HARAKAT = 'َُِ'
MADD = set('اۦۥ')
NASAL = set('نم')


def runs(seq):
    """Maximal runs of identical symbols: [(start, end_inclusive)]"""
    out, p = [], 0
    while p < len(seq):
        q = p
        while q + 1 < len(seq) and seq[q + 1] == seq[p]:
            q += 1
        out.append((p, q)); p = q + 1
    return out


def event_kind(seq, p, q):
    ch = seq[p]; n = q - p + 1
    if ch in HARAKAT: return 'vowel'
    if ch in MADD: return 'madd'
    if ch == 'ڇ': return 'qalqala'
    if ch == 'ں': return 'ghunna_ikhfa'
    if ch == '۾': return 'iqlab_shafawi'
    if ch in NASAL and n >= 3: return 'ghunna_shadda'
    if n >= 2: return 'shadda_idgham'
    if ch in NASAL: return 'nasal_plain'
    return 'consonant'


def alternatives_for(seq, p, q):
    """List of (name, replacement_symbols) for the run seq[p..q] (replacement is a list of symbols, [] = deleted)."""
    ch = seq[p]; n = q - p + 1; kind = event_kind(seq, p, q); alts = []
    if kind == 'vowel':
        alts += [(f'->{h}', [h]) for h in HARAKAT if h != ch] + [('delete', [])]
    elif kind == 'madd':
        for m in sorted({max(1, n - 4), max(1, n - 2), max(1, n - 1), n + 1, n + 2, n + 4}):
            if m != n: alts.append((f'len{m}', [ch] * m))
    elif kind == 'qalqala':
        alts += [('delete', [])]
    elif kind == 'ghunna_ikhfa':
        alts += [('izhar_n', ['ن']), ('delete', []), (f'len{max(1, n - 1)}', ['ں'] * max(1, n - 1)), (f'len{n + 1}', ['ں'] * (n + 1))]
    elif kind == 'iqlab_shafawi':
        alts += [('izhar_n', ['ن']), ('izhar_m', ['م']), ('ikhfa_n', ['ں'] * 3), ('delete', [])]
    elif kind == 'ghunna_shadda':
        alts += [(f'len{max(1, n - 2)}', [ch] * max(1, n - 2)), (f'len{max(1, n - 1)}', [ch] * max(1, n - 1)), (f'len{n + 1}', [ch] * (n + 1))]
    elif kind == 'shadda_idgham':
        alts += [('single', [ch]), (f'len{n + 1}', [ch] * (n + 1))]
    elif kind == 'nasal_plain':
        alts += [('ikhfa_ghunna', ['ں'] * 3), ('doubled', [ch, ch])]
    else:  # consonant
        for g in S.CONFUSABLE:
            if ch in g:
                alts += [(f'->{c}', [c]) for c in g if c != ch and c in S.CID]
    return kind, alts


def apply(seq, p, q, rep):
    return seq[:p] + list(rep) + seq[q + 1:]
