"""Lists each bar's events per staff/layer with xml:ids, pitches and durations, for writing fix lists.
usage: python3 tools/mei_dump.py <score.mei> [first_bar last_bar]"""
import sys, xml.etree.ElementTree as ET
NS = '{http://www.music-encoding.org/ns/mei}'; XID = '{http://www.w3.org/XML/1998/namespace}id'
import os; sys.path.insert(0, os.path.dirname(__file__))
from meilib import events
root = ET.parse(sys.argv[1]).getroot()
lo, hi = (int(sys.argv[2]), int(sys.argv[3])) if len(sys.argv) > 3 else (1, 10**6)
def pitch(n):
    acc = n.get('accid') or ''
    for a in n.findall(NS + 'accid'): acc = a.get('accid') or acc
    return f"{n.get('pname','?').upper()}{ {'s':'#','f':'b','n':'n'}.get(acc,'') }{n.get('oct','?')}"
def d(e): return (e.get('dur') or '?') + '.' * int(e.get('dots', 0))
measures, line = [], 1
def collect(x):
    global line
    for c in x:
        t = c.tag.replace(NS, '')
        if t == 'measure': measures.append((c, line))
        elif t in ('sb', 'pb') and measures: line += 1
        elif t in ('section', 'ending', 'body', 'mdiv', 'score', 'music'): collect(c)
collect(root)
for i, (m, ln) in enumerate(measures, 1):
    if not lo <= i <= hi: continue
    print(f"bar {i} (line {ln})")
    for st in m.findall(NS + 'staff'):
        for ly in st.findall(NS + 'layer'):
            ev = []
            for k, e in enumerate(events(ly), 1):
                t = e.tag.replace(NS, '')
                if t == 'chord': body = '+'.join(pitch(n) for n in e.findall(NS+'note'))
                elif t == 'note': body = pitch(e)
                else: body = t
                syl = ''.join(s.text or '' for s in e.iter(NS+'syl'))
                ev.append(f"{k}:{body}/{d(e)}" + (f'"{syl}"' if syl else ''))
            print(f"  {i}.{st.get('n')}.{ly.get('n')}  " + "  ".join(ev))
    extras = [c.tag.replace(NS,'') for c in m if c.tag.replace(NS,'') not in ('staff',)]
    if extras: print("  control:", " ".join(extras))
