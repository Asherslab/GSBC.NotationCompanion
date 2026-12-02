"""Applies a fix list to an MEI score (OMR clean-up). Addresses are bar.staff.layer.event, 1-based,
as printed by tools/mei_dump.py.

usage: python3 tools/mei_fix.py <score.mei> <fixes.txt> [-o out.mei]

Fix lines ('#' comments):
  7.1.1.1 add B3            add a note to the event (a lone note becomes a chord)
  7.1.1.1 remove C4         remove a note from a chord
  7.1.1.1 pitch C4 D4       change one note's pitch (accidental: Bb3, F#4, Bn3; plain = key signature)
  7.1.1.1 dur 4             set duration (on the chord, or the note/rest)
  7.1.1.1 dots 1            set dots
  7.1.1.1 rest              replace the event with a rest of the same length
  7.1.1.1 replace 4. E3+G3  replace the event: duration (dots as '.'), then pitches joined by '+' or 'rest'
  7.1.1.1 insert-after 8 F3 insert a new event after it (repeat to insert several, in order)
  9.2.1 drop-layer          remove a whole layer (duplicate voices from OMR)
  drop breath               remove every control event of that kind (breath, fermata, dynam, ...)
  meter 3 4                 set the time signature everywhere
"""
import sys, os
sys.path.insert(0, os.path.dirname(__file__))
from meilib import *

src, fixes = sys.argv[1], sys.argv[2]
out = sys.argv[sys.argv.index('-o') + 1] if '-o' in sys.argv else src
tree = load(src); root = tree.getroot()

# Resolve every address before changing anything, so earlier fixes can't shift later addresses.
ops = []
for raw in open(fixes, encoding='utf-8'):
    line = raw.split('#', 1)[0].strip()
    if not line: continue
    w = line.split()
    if w[0] == 'drop': ops.append(('drop', None, w[1:])); continue
    if w[0] == 'meter': ops.append(('meter', None, w[1:])); continue
    if w[1] == 'drop-layer':
        ops.append(('drop-layer', layer_of(root, *(int(x) for x in w[0].split('.'))), [])); continue
    ops.append((w[1], event(root, w[0]), w[2:]))

pm = parent_map(root)
def make_event(d, what):
    dots = len(d) - len(d.rstrip('.')); d = d.rstrip('.')
    if what == 'rest': return el('rest', dur=d, dots=dots or None)
    ps = what.split('+')
    if len(ps) == 1:
        n = el('note', dur=d, dots=dots or None); set_pitch(n, ps[0]); return n
    ch = el('chord', dur=d, dots=dots or None)
    for x in ps:
        n = el('note'); set_pitch(n, x); ch.append(n)
    return ch
last_inserted = {}
def set_pitch(n, s):
    p, o, a = parse_pitch(s)
    n.set('pname', p); n.set('oct', o)
    for k in ('accid', 'accid.ges', 'pnum', 'loc'):
        n.attrib.pop(k, None)
    for x in n.findall(M + 'accid'): n.remove(x)
    if a: n.set('accid', a)

n_done = 0
for op, target, args in ops:
    if op == 'drop':
        for name in args:
            for p in list(root.iter()):
                for c in list(p):
                    if tag(c) == name: p.remove(c); n_done += 1
            if name == 'artic':
                for x in root.iter():
                    if x.get('artic'): x.attrib.pop('artic'); n_done += 1
        continue
    if op == 'meter':
        for ms in root.iter(M + 'meterSig'): ms.set('count', args[0]); ms.set('unit', args[1])
        for sd in root.iter(M + 'scoreDef'):
            if sd.get('meter.count'): sd.set('meter.count', args[0]); sd.set('meter.unit', args[1])
        n_done += 1; continue
    if op == 'drop-layer':
        _, st, ly = target; st.remove(ly); n_done += 1; continue
    e = target
    if op == 'add':
        if tag(e) == 'note':
            parent = pm[e]; i = list(parent).index(e)
            ch = el('chord', dur=e.get('dur'), dots=e.get('dots'))
            for k in ('dur', 'dots', 'dur.ppq', 'stem.dir'):
                if e.get(k) is not None: ch.set(k, e.get(k)); e.attrib.pop(k)
            parent.remove(e); parent.insert(i, ch); ch.append(e); pm[e] = ch; pm[ch] = parent
            # verses stay on the first note
            e = ch
        n = el('note'); set_pitch(n, args[0]); e.append(n)
    elif op == 'remove':
        hit = [n for n in notes_of(e) if pitch_str(n) == args[0] or pitch_str(n)[0] + pitch_str(n)[-1] == args[0]]
        if not hit: raise SystemExit(f'{op} {args}: not in {[pitch_str(n) for n in notes_of(e)]}')
        e.remove(hit[0])
    elif op == 'pitch':
        hit = [n for n in notes_of(e) if pitch_str(n) == args[0] or pitch_str(n)[0] + pitch_str(n)[-1] == args[0]]
        if not hit: raise SystemExit(f'{op} {args}: not in {[pitch_str(n) for n in notes_of(e)]}')
        set_pitch(hit[0], args[1])
    elif op == 'dur':
        e.set('dur', args[0]); e.attrib.pop('dur.ppq', None)
        for n in e.findall(M + 'note'): n.attrib.pop('dur', None); n.attrib.pop('dur.ppq', None)
    elif op == 'dots':
        if args[0] == '0': e.attrib.pop('dots', None)
        else: e.set('dots', args[0])
        e.attrib.pop('dur.ppq', None)
        for n in e.findall(M + 'note'): n.attrib.pop('dots', None); n.attrib.pop('dur.ppq', None)
    elif op == 'replace':
        parent = pm[e]; i = list(parent).index(e)
        new = make_event(args[0], args[1]); parent.remove(e); parent.insert(i, new); pm[new] = parent
        last_inserted[id(e)] = new
    elif op == 'insert-after':
        after = last_inserted.get(id(e), e)
        parent = pm[after]
        new = make_event(args[0], args[1])
        # a quarter or longer can't sit in a beam: put it after the beam, if `after` ends the beam
        while tag(parent) == 'beam' and new.get('dur') in ('1', '2', '4') and list(parent)[-1] is after:
            after, parent = parent, pm[parent]
        i = list(parent).index(after)
        parent.insert(i + 1, new); pm[new] = parent
        last_inserted[id(e)] = new
    elif op == 'rest':
        parent = pm[e]; i = list(parent).index(e)
        r = el('rest', dur=e.get('dur'), dots=e.get('dots'))
        parent.remove(e); parent.insert(i, r)
    else:
        raise SystemExit(f'unknown fix {op}')
    n_done += 1

save(tree, out)
print(f'applied {n_done} fix(es) -> {out}')
