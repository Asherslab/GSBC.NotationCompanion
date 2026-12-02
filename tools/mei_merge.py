"""Joins MEI scores (OMR of consecutive page chunks) into one, a line break between each.
usage: python3 tools/mei_merge.py out.mei part1.mei part2.mei ..."""
import sys, os, copy
sys.path.insert(0, os.path.dirname(__file__))
from meilib import *
out, parts = sys.argv[1], sys.argv[2:]
tree = load(parts[0]); root = tree.getroot()
sections = list(root.iter(M + 'section'))
target = sections[-1]
for p in parts[1:]:
    r = load(p).getroot()
    target.append(el('sb'))
    for m, _ in measures(r):
        target.append(copy.deepcopy(m))
    # control events live inside measures, so ties/slurs come along; their ids are already unique per part
    # except by chance, which verovio tolerates.
for i, (m, _) in enumerate(measures(root)):
    m.set('n', str(i if measures(root)[0][0].get('n') == '0' else i + 1))
save(tree, out)
print(f'merged {len(parts)} part(s): {len(measures(root))} bars -> {out}')
