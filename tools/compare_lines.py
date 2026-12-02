"""Stacks each source line image above the rendered OMR line for visual proofing.
usage: python3 tools/compare_lines.py <source line dir> <proof dir> <out.png> [verse]"""
import sys, glob, os
from PIL import Image
src, proof, out = sys.argv[1:4]
verse = sys.argv[4] if len(sys.argv) > 4 else '1'
only = [int(x) for x in sys.argv[5].split(',')] if len(sys.argv) > 5 else None
rows = []
n = 1
while os.path.exists(f'{src}/V{verse}L{n}.png') and os.path.exists(f'{proof}/V{verse}L{n}.png'):
    if only and n not in only: n += 1; continue
    a = Image.open(f'{src}/V{verse}L{n}.png').convert('RGB')
    b = Image.open(f'{proof}/V{verse}L{n}.png').convert('RGBA')
    bg = Image.new('RGBA', b.size, 'white'); bg.alpha_composite(b); b = bg.convert('RGB')
    W = 1500
    a = a.resize((W, round(a.height * W / a.width))); b = b.resize((W, round(b.height * W / b.width)))
    rows += [a, b, Image.new('RGB', (W, 14), (200, 60, 60))]
    n += 1
H = sum(r.height for r in rows)
sheet = Image.new('RGB', (1500, H), 'white'); y = 0
for r in rows: sheet.paste(r, (0, y)); y += r.height
sheet.save(out); print(out, sheet.size, n - 1, 'lines')
