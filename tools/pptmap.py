# Map slide label text ("FMT n VxLy ...") -> picture indices, via OfficeArt pib -> BStore FBSE -> Pictures offset
import olefile, struct, sys, json, re
def recs(b, off, end):
    while off + 8 <= end:
        vi, typ, ln = struct.unpack_from('<HHI', b, off)
        yield vi, typ, off+8, ln
        off += 8 + ln
src = sys.argv[1]
o = olefile.OleFileIO(src)
doc = o.openstream('PowerPoint Document').read()
pics = o.openstream('Pictures').read()
# picture offsets in Pictures stream -> ordinal
picoff = {}; n=0
for vi,t,s,ln in recs(pics,0,len(pics)):
    n+=1; picoff[s-8]=n
# find BStore: FBSE records (0xF007) in order; foDelay at offset 36-? FBSE: btWin32(1) btMacOS(1) rgbUid(16) tag(2) size(4) cRef(4) foDelay(4)
fbse=[]
def find_bstore(off,end):
    for vi,t,s,ln in recs(doc,off,end):
        if t==0xF007:
            fo=struct.unpack_from('<I',doc,s+28)[0]; fbse.append(picoff.get(fo))
        elif vi&0xF==0xF: find_bstore(s,s+ln)
find_bstore(0,len(doc))
slides=[]
def walk_slide(off,end,acc):
    for vi,t,s,ln in recs(doc,off,end):
        if t==0xF00B or t==0xF121 or t==0xF122:  # OfficeArtFOPT / secondary / tertiary
            nprops=vi>>4
            for i in range(nprops):
                pid,val=struct.unpack_from('<HI',doc,s+6*i)
                if pid&0x3FFF==0x0104: acc['pics'].append(fbse[val-1] if 0<val<=len(fbse) else None)
        elif t==0x0FA0: acc['text'].append(doc[s:s+ln].decode('utf-16le'))
        elif t==0x0FA8: acc['text'].append(doc[s:s+ln].decode('latin-1'))
        elif vi&0xF==0xF: walk_slide(s,s+ln,acc)
def find_slides(off,end):
    for vi,t,s,ln in recs(doc,off,end):
        if t==0x03EE:
            acc={'text':[],'pics':[]}; walk_slide(s,s+ln,acc); slides.append(acc)
        elif vi&0xF==0xF and t not in (0x03EE,): find_slides(s,s+ln)
find_slides(0,len(doc))
out=[]
for sl in slides:
    lab=[x for x in sl['text'] if x.startswith('FMT')]
    out.append({'label':lab[0] if lab else ' / '.join(sl['text'])[:60],'pics':sl['pics']})
print(json.dumps(out))
