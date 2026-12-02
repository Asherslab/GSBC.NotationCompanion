"""Stacks each carol's verse-1 line images into OMR pages of at most N lines, because Audiveris
rejects images over 20 MP (a 3150x990 line is 3.1 MP, so 6 lines max). Only carols over the limit.
usage: python3 tools/split_pages.py <carol-lines dir> <out dir> [max_lines]"""
import sys, glob, os, math
from PIL import Image
src, out = sys.argv[1], sys.argv[2]
cap = int(sys.argv[3]) if len(sys.argv) > 3 else 6
os.makedirs(out, exist_ok=True)
for d in sorted(glob.glob(f'{src}/*/')):
    name = os.path.basename(d.rstrip('/'))
    lines = sorted(glob.glob(f'{d}V1L*.png'), key=lambda p: int(p.rsplit('L', 1)[1][:-4]))
    ims = [Image.open(p).convert('RGB') for p in lines]
    if not ims or sum(i.width * i.height for i in ims) <= 20_000_000: continue
    pages = math.ceil(len(ims) / cap); per = math.ceil(len(ims) / pages)
    for k in range(pages):
        chunk = ims[k * per:(k + 1) * per]
        page = Image.new('RGB', (max(i.width for i in chunk), sum(i.height for i in chunk)), 'white'); y = 0
        for i in chunk: page.paste(i, (0, y)); y += i.height
        page.save(f'{out}/{name}--p{k + 1}.png')
        print(f'{name}--p{k + 1}.png  lines {k * per + 1}-{k * per + len(chunk)}')
