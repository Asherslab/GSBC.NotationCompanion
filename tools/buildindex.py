import json, sys, os, re, glob, shutil, subprocess
S, src_dir, out = sys.argv[1], sys.argv[2], sys.argv[3]
os.makedirs(out, exist_ok=True)
index = {}
for f in sorted(glob.glob(src_dir+'/*.ppt')):
    base = os.path.basename(f)
    name = re.split(r'-majhym', base)[0].replace('_','-')
    key = (re.search(r'-([A-G][b#]?m?)-dsah', base) or [None,None])[1]
    slides = json.loads(subprocess.check_output([S+'/venv/bin/python','-I',S+'/tools/pptmap.py',f]))
    # labels come from SlideListWithText order (pptdump prints them first)
    txt = subprocess.check_output([S+'/venv/bin/python','-I',S+'/tools/pptdump.py',f,S+'/out/'+name]).decode()
    labels = [eval(l) for l in txt.splitlines()[2:] if l.startswith("'FMT")]
    content = [s for s in slides if s["pics"]]; labels = labels[:len(content)]
    lines = {}
    for lab, s in zip(labels, content):
        m = re.fullmatch(r'FMT 8 (V\d+L\d+)', lab)
        if m: lines[m[1]] = s['pics'][0]
    d = os.path.join(out, name); os.makedirs(d, exist_ok=True)
    for vl, p in lines.items():
        shutil.copy(f'{S}/out/{name}/pic{p:02d}.png', f'{d}/{vl}.png')
    index[name] = {'file': base, 'key': key, 'lines': lines, 'unique_images': len(set(lines.values()))}
    print(f"{name:40} key={key!s:4} lines={len(lines):3} unique={len(set(lines.values()))} labels={len(labels)} slides={len(content)}")
json.dump(index, open(out+'/index.json','w'), indent=1)
