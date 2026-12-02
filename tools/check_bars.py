"""Flags bars whose voices don't add up to the time signature (the commonest OMR error).
usage: python3 tools/check_bars.py <score.mei>"""
import sys, xml.etree.ElementTree as ET
from fractions import Fraction as F
NS = '{http://www.music-encoding.org/ns/mei}'
XID = '{http://www.w3.org/XML/1998/namespace}id'

def dur(e):
    d = e.get('dur')
    if d is None: return None
    v = F(1, int(d)) if d.isdigit() else F(0)
    dots = int(e.get('dots', 0)); add = v
    for _ in range(dots): add /= 2; v += add
    return v

def layer_len(layer):
    total = F(0)
    def walk(x, in_chord=False):
        nonlocal total
        for c in x:
            tag = c.tag.replace(NS, '')
            if tag in ('note', 'rest', 'space', 'chord'):
                if tag == 'note' and in_chord: continue
                if c.get('grace'): continue
                d = dur(c)
                if d is None and tag == 'note' and x.tag.replace(NS, '') == 'chord': continue
                total += d or 0
                if tag == 'chord': continue
            elif tag == 'mRest': return 'mRest'
            elif tag in ('beam', 'tuplet', 'bTrem', 'fTrem'):
                if tag == 'tuplet':
                    num, numbase = int(c.get('num', 3)), int(c.get('numbase', 2))
                    sub = F(0)
                    for n in c.iter():
                        t = n.tag.replace(NS, '')
                        if t in ('note', 'chord', 'rest') and not (t == 'note' and n in [m for ch in c.iter(NS+'chord') for m in ch]):
                            sub += dur(n) or 0
                    total += sub * numbase / num
                else: walk(c)
    walk(layer)
    return total

root = ET.parse(sys.argv[1]).getroot()
meter = None
for ms in root.iter(NS + 'meterSig'):
    meter = F(int(ms.get('count')), int(ms.get('unit'))); break
for sd in root.iter(NS + 'scoreDef'):
    if sd.get('meter.count'): meter = F(int(sd.get('meter.count')), int(sd.get('meter.unit')))
# Measures in order, noting which start a new display line (<sb/>).
measures, line_start = [], set()
def collect(x):
    for c in x:
        t = c.tag.replace(NS, '')
        if t == 'measure': measures.append(c)
        elif t in ('sb', 'pb') and measures: line_start.add(len(measures))
        elif t in ('section', 'ending', 'body', 'mdiv', 'score', 'music'): collect(c)
collect(root)

def lengths(m):
    out = {}
    for st in m.findall(NS + 'staff'):
        for ly in st.findall(NS + 'layer'):
            out[(st.get('n'), ly.get('n'))] = layer_len(ly)
    return out

lens = [lengths(m) for m in measures]
bad = 0
for i, m in enumerate(measures):
    for key, L in lens[i].items():
        if L == 'mRest' or L == meter: continue
        # A bar split across a line break: this line's last bar + the next line's first bar = one full bar.
        # (a voice missing on the other side of the break is compared with that staff's first voice)
        def other(j):
            v = lens[j].get(key, lens[j].get((key[0], '1')))
            return None if v in (None, 'mRest') else v
        if i + 1 in line_start and i + 1 < len(measures) and other(i + 1) is not None and L + other(i + 1) == meter: continue
        if i in line_start and i > 0 and other(i - 1) is not None and L + other(i - 1) == meter: continue
        edge = 'pickup' if i == 0 else ('final' if i == len(measures) - 1 else '')
        if edge and L < meter:
            note = f' ({edge} bar, short is expected)'
        else:
            note = '  <-- CHECK'; bad += 1
        line = sum(1 for s in line_start if s <= i) + 1
        print(f"line {line} bar {i+1:>3} staff {key[0]} layer {key[1]}: {L} of {meter}{note}")
print(f"{len(measures)} bars in {len(line_start) + 1} lines, meter {meter}: {bad} suspect voice(s)")
