"""Shared MEI helpers for the OMR clean-up tools. Events are addressed as bar.staff.layer.event (1-based),
which stays stable across re-imports (xml:ids don't)."""
import xml.etree.ElementTree as ET, random, string
NS = 'http://www.music-encoding.org/ns/mei'
M = '{' + NS + '}'
XID = '{http://www.w3.org/XML/1998/namespace}id'
ET.register_namespace('', NS)
ET.register_namespace('xlink', 'http://www.w3.org/1999/xlink')

def tag(e): return e.tag.replace(M, '')
def new_id(prefix='c'): return prefix + ''.join(random.choices(string.ascii_lowercase + string.digits, k=7))
def el(name, **attrs):
    e = ET.Element(M + name); e.set(XID, new_id(name[0]))
    for k, v in attrs.items():
        if v is not None: e.set(k.replace('_', '.'), str(v))
    return e

def load(path):
    return ET.parse(path)

def measures(root):
    """[(measure, line_no)] in score order, with display lines split at <sb/>/<pb/>."""
    out, line = [], [1]
    def walk(x):
        for c in x:
            t = tag(c)
            if t == 'measure': out.append((c, line[0]))
            elif t in ('sb', 'pb') and out: line[0] += 1
            elif t in ('section', 'ending', 'body', 'mdiv', 'score', 'music', 'expansion'): walk(c)
    walk(root)
    return out

def events(layer):
    """Timed events of a layer in order: chords, lone notes, rests, spaces."""
    out = []
    def walk(x):
        for c in x:
            t = tag(c)
            if t in ('chord', 'note', 'rest', 'space', 'mRest', 'mSpace'): out.append(c)
            elif t in ('beam', 'tuplet', 'graceGrp', 'bTrem', 'fTrem'): walk(c)
    walk(layer)
    return out

def parent_map(root): return {c: p for p in root.iter() for c in p}

def layer_of(root, bar, staff, layer):
    m = measures(root)[bar - 1][0]
    for st in m.findall(M + 'staff'):
        if st.get('n') == str(staff):
            for ly in st.findall(M + 'layer'):
                if ly.get('n') == str(layer): return m, st, ly
    raise SystemExit(f'no layer {bar}.{staff}.{layer}')

def event(root, addr):
    bar, staff, layer, ev = (int(x) for x in addr.split('.'))
    _, _, ly = layer_of(root, bar, staff, layer)
    evs = events(ly)
    if not 1 <= ev <= len(evs): raise SystemExit(f'{addr}: layer has {len(evs)} events')
    return evs[ev - 1]

ACC = {'#': 's', 'b': 'f', 'n': 'n', 'x': 'x', 'bb': 'ff'}
def parse_pitch(s):
    """'C4', 'Bb3' (b written as accidental), 'F#4'. Returns (pname, oct, accid or None)."""
    p = s[0].lower(); o = s[-1]; a = s[1:-1]
    return p, o, (ACC[a] if a else None)
def pitch_str(n):
    a = n.get('accid') or ''
    for x in n.findall(M + 'accid'): a = x.get('accid') or a
    return f"{n.get('pname','?').upper()}{ {'s':'#','f':'b','n':'n'}.get(a,'') }{n.get('oct','?')}"

def notes_of(e): return [e] if tag(e) == 'note' else e.findall(M + 'note')

def save(tree, path):
    tree.write(path, encoding='UTF-8', xml_declaration=True)
