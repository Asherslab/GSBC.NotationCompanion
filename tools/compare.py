import verovio, cairosvg, io, sys, json
from PIL import Image
S = sys.argv[1]
M = {  # carol -> (hymnary id, slide key)
 'Angels-from-the-Realms-of-Glory':(123,'Bb'),'While-Shepherds-Watched-Their-Flocks':(41,'D'),'Joy-to-the-World':(23,'D'),
 'Who-Is-He-in-Yonder-Stall':(1512,'Bb'),'Infant-Holy-Infant-Lowly':(205,'G'),'Go-Tell-it-on-the-Mountain':(149,'F'),
 'Thou-Didst-Leave-Thy-Throne':(296,'D'),'Silent-Night-Holy-Night':(42,'Bb'),'O-Little-Town-of-Bethlehem':(39,'F'),
 'Hark-the-Herald-Angels-Sing':(54,'F'),'O-Come-All-Ye-Faithful':(62,'Ab'),'The-Birthday-of-a-King':(371,'Ab'),
 'Angels-We-Have-Heard-on-High':(132,'F'),'What-Child-Is-This':(60,'G'),'Away-in-a-Manger':(21,'F'),
 'The-First-Noel':(217,'D'),'O-Holy-Night':(483,'C'),'It-Came-Upon-the-Midnight-Clear':(164,'Bb')}
only = sys.argv[2:] or M
for name in only:
    hid, key = M[name]
    tk = verovio.toolkit()
    tk.setOptions({'pageWidth': 2200, 'pageHeight': 60000, 'adjustPageHeight': True, 'scale': 45,
                   'transpose': key, 'breaks': 'auto', 'footer': 'none', 'header': 'none'})
    if not tk.loadFile(f'{S}/xml/{hid}.xml'): print(name, 'LOAD FAIL'); continue
    png = cairosvg.svg2png(bytestring=tk.renderToSVG(1).encode(), background_color='white', output_width=1500)
    hy = Image.open(io.BytesIO(png)).convert('L')
    sl = Image.open(f'{S}/omr/pages/{name}.png').convert('L'); sl = sl.resize((1500, round(sl.height*1500/sl.width)))
    out = Image.new('L', (3020, max(hy.height, sl.height)), 160); out.paste(sl, (0, 0)); out.paste(hy, (1520, 0))
    out.save(f'{S}/cmp/{name}.png'); print(name, out.size, 'pages', tk.getPageCount())
