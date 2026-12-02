"""Builds an MEI score (treble + bass, hymnal layout) from a compact hand transcription, for carols
whose OMR draft is too broken to patch.

usage: python3 tools/build_mei.py <score.txt> <out.mei>

  title Joy to the World
  key D                  # C G D A E B F# / F Bb Eb Ab Db (major) — or Am etc. by signature: 'key 3s', 'key 2f'
  meter 2/4
  line                   # starts a display line (one per slide line)
  | F#4+D5/4 [A4+C#5/8. G4+B4/16] // D3+A3/4 [D3+B3/8. D3+C#4/16]
  | (A3/4 [A3/8 G3/8]) & A3/4 A2/4      <- '&' separates layers (voices) in a staff

Tokens: pitches joined by '+' (C4, F#4, Bb3, En4), 'r' rest, 's' invisible space; '/dur' then dots
(4 = quarter, 8. = dotted eighth). '[' ']' beam, '(' ')' slur, '~' ties into the next event of that voice.
A plain letter means whatever accidental is in force (key signature or earlier in the bar); write an
accidental only where the music shows one ('n' for natural).
"""
import sys, os, re
sys.path.insert(0, os.path.dirname(__file__))
from meilib import *
import xml.etree.ElementTree as ET

KEYS = {'C': '0', 'G': '1s', 'D': '2s', 'A': '3s', 'E': '4s', 'B': '5s', 'F#': '6s',
        'F': '1f', 'Bb': '2f', 'Eb': '3f', 'Ab': '4f', 'Db': '5f', 'Gb': '6f'}
SHARPS, FLATS = 'fcgdaeb', 'beadgcf'

src, out = sys.argv[1], sys.argv[2]
title, key, meter = 'Untitled', '0', ('4', '4')
lines = []   # list of display lines, each a list of bars, each [staff1 layers, staff2 layers]
for n, raw in enumerate(open(src, encoding='utf-8'), 1):
    s = raw.split('#', 1)[0].strip() if not raw.strip().startswith('|') else raw.split(' #', 1)[0].strip()
    if not s: continue
    if s.startswith('title '): title = s[6:].strip(); continue
    if s.startswith('key '):
        k = s[4:].strip(); key = KEYS.get(k, k); continue
    if s.startswith('meter '): meter = tuple(s[6:].strip().split('/')); continue
    if s == 'line': lines.append([]); continue
    if s.startswith('|'):
        if not lines: lines.append([])
        staves = [st.strip() for st in s[1:].split('//')]
        lines[-1].append(([ly.split() for ly in staves[0].split('&')], [ly.split() for ly in staves[1].split('&')] if len(staves) > 1 else [[]], n))
        continue
    raise SystemExit(f'line {n}: cannot read: {s}')

nkey = int(key[:-1]) if key != '0' else 0
keyacc = {}
if key.endswith('s'): keyacc = {c: 's' for c in SHARPS[:nkey]}
if key.endswith('f'): keyacc = {c: 'f' for c in FLATS[:nkey]}
ACCS = {'#': 's', 'b': 'f', 'n': 'n', 'x': 'x', 'bb': 'ff'}

mei = ET.Element(M + 'mei'); mei.set('meiversion', '5.0')
head = ET.SubElement(mei, M + 'meiHead'); fd = ET.SubElement(head, M + 'fileDesc')
ts = ET.SubElement(fd, M + 'titleStmt'); ET.SubElement(ts, M + 'title').text = title
ET.SubElement(fd, M + 'pubStmt')
music = ET.SubElement(mei, M + 'music'); body = ET.SubElement(music, M + 'body')
mdiv = ET.SubElement(body, M + 'mdiv'); score = ET.SubElement(mdiv, M + 'score')
sd = el('scoreDef', **{'meter.count': meter[0], 'meter.unit': meter[1]}); score.append(sd)
sd.set('key.sig', key)
grp = el('staffGrp', symbol='brace', **{'bar.thru': 'true'}); sd.append(grp)
for i, (cl, ln) in enumerate((('G', '2'), ('F', '4')), 1):
    grp.append(el('staffDef', n=i, lines=5, **{'clef.shape': cl, 'clef.line': ln, 'key.sig': key}))
section = el('section'); score.append(section)

def parse_pitch_tok(p, state, ln):
    m = re.fullmatch(r'([A-Ga-g])(#|bb|b|n|x)?(\d)', p)
    if not m: raise SystemExit(f'line {ln}: bad pitch {p}')
    letter, acc, octv = m.group(1).lower(), m.group(2), m.group(3)
    n = el('note', pname=letter, oct=octv)
    cur = state.get((letter, octv), keyacc.get(letter, 'n'))
    if acc is None:
        if cur != 'n': n.set('accid.ges', cur)
    else:
        a = ACCS[acc]
        if a == cur:
            if a != 'n': n.set('accid.ges', a)
        else:
            n.set('accid', a); state[(letter, octv)] = a
    return n

bar_no = 0
open_ties = {}    # id(layer element) -> notes tying into the next bar
open_slurs = {}   # (staff, layer) -> (start event, its measure)
for li, bars in enumerate(lines):
    if li > 0: section.append(el('sb'))
    for s1, s2, ln in bars:
        bar_no += 1
        meas = el('measure', n=bar_no); section.append(meas)
        for sn, layers in ((1, s1), (2, s2)):
            staff = el('staff', n=sn); meas.append(staff)
            for lnum, toks in enumerate(layers, 1):
                layer = el('layer', n=lnum); staff.append(layer)
                state = {}; container = layer; tie_from = []
                for tok in toks:
                    pre = re.match(r'^[\[(]*', tok).group(0); suf = re.search(r'[\])~]*$', tok).group(0)
                    body_ = tok[len(pre):len(tok) - len(suf)] if suf else tok[len(pre):]
                    if '[' in pre:
                        b = el('beam'); layer.append(b); container = b
                    what, _, dur = body_.partition('/')
                    if not dur: raise SystemExit(f'line {ln}: no duration in {tok}')
                    dots = len(dur) - len(dur.rstrip('.')); d = dur.rstrip('.')
                    if what == 'r': ev = el('rest', dur=d, dots=dots or None)
                    elif what == 's': ev = el('space', dur=d, dots=dots or None)
                    else:
                        notes = [parse_pitch_tok(p, state, ln) for p in what.split('+')]
                        if len(notes) == 1:
                            ev = notes[0]; ev.set('dur', d)
                            if dots: ev.set('dots', str(dots))
                        else:
                            ev = el('chord', dur=d, dots=dots or None)
                            for x in notes: ev.append(x)
                        # ties: end ties from the previous event onto matching pitches
                        for prev in tie_from:
                            for x in notes:
                                if (x.get('pname'), x.get('oct')) == (prev.get('pname'), prev.get('oct')):
                                    x.set('tie', 't'); prev.set('tie', 'm' if prev.get('tie') == 't' else 'i')
                        tie_from = notes if '~' in suf else []
                    container.append(ev)
                    if '(' in pre: open_slurs[(sn, lnum)] = (ev, meas)
                    if ')' in suf and (sn, lnum) in open_slurs:
                        a, am = open_slurs.pop((sn, lnum))
                        am.append(el('slur', staff=sn, startid='#' + a.get(XID), endid='#' + ev.get(XID)))
                    if ']' in suf: container = layer
                # ties carried across the barline are resolved by the next bar's first event
                open_ties[id(layer)] = tie_from

# Cross-barline ties: pass the open tie of each voice into the next measure's same voice.
ms = [m for m in section.findall(M + 'measure')]
for m1, m2 in zip(ms, ms[1:]):
    for st in m1.findall(M + 'staff'):
        for ly in st.findall(M + 'layer'):
            src_notes = open_ties.get(id(ly), [])
            if not src_notes: continue
            st2 = [s for s in m2.findall(M + 'staff') if s.get('n') == st.get('n')][0]
            ly2 = [l for l in st2.findall(M + 'layer') if l.get('n') == ly.get('n')]
            if not ly2: continue
            first = events(ly2[0])[0]
            for x in notes_of(first):
                for prev in src_notes:
                    if (x.get('pname'), x.get('oct')) == (prev.get('pname'), prev.get('oct')):
                        x.set('tie', 'm' if x.get('tie') == 'i' else 't'); prev.set('tie', 'm' if prev.get('tie') == 't' else 'i')
                        x.attrib.pop('accid', None)
ET.ElementTree(mei).write(out, encoding='UTF-8', xml_declaration=True)
print(f'{title}: {bar_no} bars in {len(lines)} lines -> {out}')
