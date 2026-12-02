import olefile, struct, sys, os
def records(buf, off=0, end=None):
    end = len(buf) if end is None else end
    while off + 8 <= end:
        vi, typ, ln = struct.unpack_from('<HHI', buf, off)
        yield vi, typ, off+8, ln
        off += 8 + ln
src, out = sys.argv[1], sys.argv[2]
os.makedirs(out, exist_ok=True)
o = olefile.OleFileIO(src)
pics = o.openstream('Pictures').read()
n=0
ext={0xF01A:'emf',0xF01B:'wmf',0xF01C:'pict',0xF01D:'jpg',0xF02A:'jpg',0xF01E:'png',0xF01F:'dib',0xF029:'tiff'}
for vi,typ,start,ln in records(pics):
    inst = vi>>4
    data = pics[start:start+ln]
    e = ext.get(typ,'bin')
    # find payload by signature
    sigs={'png':b'\x89PNG','jpg':b'\xff\xd8\xff'}
    if e in sigs:
        i=data.find(sigs[e]); data=data[i:]
    n+=1
    open(f'{out}/pic{n:02d}.{e}','wb').write(data)
print('pictures', n)
doc = o.openstream('PowerPoint Document').read()
texts=[]
def walk(off,end):
    for vi,typ,s,ln in records(doc,off,end):
        if vi & 0xF == 0xF: walk(s,s+ln)
        elif typ==0x0FA0: texts.append(doc[s:s+ln].decode('utf-16le'))
        elif typ==0x0FA8: texts.append(doc[s:s+ln].decode('latin-1'))
walk(0,len(doc))
print('text atoms', len(texts))
for t in texts: print(repr(t[:200]))
