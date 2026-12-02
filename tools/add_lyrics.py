"""Replaces a score's lyrics with the verses in a text file, one text line per display line.

usage: python3 tools/add_lyrics.py <score.mei> <lyrics.txt> [-o out.mei] [--staff 1] [--layer 1]

Lyrics file: verses separated by blank lines ('#' lines are comments). Syllables are separated by
spaces; a trailing '-' joins to the next syllable ("man- ger"). '_' holds the previous syllable over a
note (melisma); '*' leaves a note without a syllable in this verse. Tied-into notes and rests are skipped.
A line starting 'S>' or 'S.L>' (e.g. '2>' or '2.2>') holds words sung by another staff/voice under the
previous line (the basses' echo in Joy to the World); default voice is staff 1 layer 1.
"""
import sys, os, re
sys.path.insert(0, os.path.dirname(__file__))
from meilib import *

src, lyr = sys.argv[1], sys.argv[2]
out = sys.argv[sys.argv.index('-o') + 1] if '-o' in sys.argv else src
staff = sys.argv[sys.argv.index('--staff') + 1] if '--staff' in sys.argv else '1'
layer = sys.argv[sys.argv.index('--layer') + 1] if '--layer' in sys.argv else '1'
tree = load(src); root = tree.getroot()

verses, cur = [], []
for raw in open(lyr, encoding='utf-8'):
    s = raw.rstrip('\n')
    if s.strip().startswith('#'): continue
    if not s.strip():
        if cur: verses.append(cur); cur = []
        continue
    toks = s.split()
    m = re.match(r'^(\d)(?:\.(\d))?>$', toks[0])
    if m:
        cur.append(((m.group(1), m.group(2) or '1'), toks[1:], 'extra'))
    else:
        cur.append(((staff, layer), toks, 'main'))
if cur: verses.append(cur)

# Remove existing lyrics.
for p in list(root.iter()):
    for c in list(p):
        if tag(c) in ('verse', 'refrain'): p.remove(c)

# Onset events per display line in the chosen voice.
tied_into = set()
for t in root.iter(M + 'tie'):
    if t.get('endid'): tied_into.add(t.get('endid').lstrip('#'))
def onsets(staff, layer):
    lines = {}
    for m, ln in measures(root):
        for st in m.findall(M + 'staff'):
            if st.get('n') != staff: continue
            for ly in st.findall(M + 'layer'):
                if ly.get('n') != layer: continue
                for e in events(ly):
                    if tag(e) not in ('note', 'chord'): continue
                    ns = notes_of(e)
                    if any(n.get('tie') in ('m', 't') for n in ns) or any(n.get(XID) in tied_into for n in ns) or e.get(XID) in tied_into: continue
                    if e.get('grace') or (ns and ns[0].get('grace')): continue
                    lines.setdefault(ln, []).append(e)
    return lines
cache = {}
def line_events(voice, li):
    if voice not in cache: cache[voice] = onsets(*voice)
    return cache[voice].get(li, [])
n_lines = len(onsets(staff, layer))

problems = 0
for vi, verse in enumerate(verses, 1):
    li = 0
    for voice, toks, kind in verse:
        if kind == 'main': li += 1
        evs = line_events(voice, li)
        if len(toks) != len(evs):
            print(f'verse {vi} line {li} voice {".".join(voice)}: {len(toks)} syllables for {len(evs)} notes: {" ".join(toks)}'); problems += 1
        prev = None
        for e, tok in zip(evs, toks):
            if tok == '*': prev = None; continue
            if tok == '_':
                # a held syllable mid-word keeps its hyphen; a word's last syllable gets an extender line
                if prev is not None and prev.get('con') != 'd': prev.set('con', 'u')
                continue
            target = notes_of(e)[0]
            v = el('verse', n=vi)
            text = tok[:-1] if tok.endswith('-') and len(tok) > 1 else tok
            syl = el('syl'); syl.text = text
            cont_prev = prev is not None and prev.get('con') == 'd'
            if tok.endswith('-') and len(tok) > 1:
                syl.set('con', 'd'); syl.set('wordpos', 'm' if cont_prev else 'i')
            elif cont_prev:
                syl.set('wordpos', 't')
            v.append(syl); target.append(v); prev = syl
    if li > n_lines:
        print(f'verse {vi}: {li} lines but the score has {n_lines}'); problems += 1
print(f'{len(verses)} verse(s) written' + (f', {problems} problem(s)' if problems else ''))
save(tree, out)
sys.exit(1 if problems else 0)
