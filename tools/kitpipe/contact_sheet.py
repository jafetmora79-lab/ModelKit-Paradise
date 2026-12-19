"""Contact sheet: per joint before | after (assembled) | exploded | peg close-up | socket close-up | key shape. python -I tools/kitpipe/contact_sheet.py <outdir>"""
import sys, json
from PIL import Image, ImageDraw, ImageFont
out = sys.argv[1]; R = out + "/renders/"; T = json.load(open(out + "/manual_steps.json"))["tiles"]; C = {c["id"]: c for c in json.load(open(out + "/connections.json"))["connections"]}
F = lambda s, b=False: ImageFont.truetype("C:/Windows/Fonts/arialbd.ttf" if b else "C:/Windows/Fonts/arial.ttf", s)
cols = [("before", "BEFORE (flush)"), ("after", "AFTER assembled"), ("exploded", "exploded"), ("peg", "peg + mounting boss"), ("socket", "socket (countersunk)"), ("orient", "key shape")]; cw, ch = 330, 270; LW = 190
rows = [k for k in ("C1", "C3", "H1", "B1") if k in T]; sh = Image.new("RGB", (LW + cw * len(cols), 40 + ch * len(rows)), (255, 255, 255)); d = ImageDraw.Draw(sh)
for j, (_, t) in enumerate(cols): d.text((LW + j * cw + 10, 8), t, font=F(20, True), fill=(30, 30, 30))
for i, rid in enumerate(rows):
    y = 40 + i * ch; c = C[rid]; d.text((10, y + 10), f"{rid}  {c['child_id']} -> {c['parent_id']}", font=F(22, True), fill=(30, 30, 30)); d.text((10, y + 42), {"dpeg": "keyed D peg", "dual": "dual peg", "axle": "axle"}[c["type"]], font=F(18), fill=(70, 70, 70))
    d.text((10, y + 70), "validation: " + ("PASS" if c["validation"]["pass"] else "FAIL"), font=F(18), fill=(30, 110, 40) if c["validation"]["pass"] else (190, 30, 30))
    for j, (k, _) in enumerate(cols):
        if k in T[rid]:
            im = Image.open(R + T[rid][k] + ".png").convert("RGB"); im.thumbnail((cw - 8, ch - 8)); sh.paste(im, (LW + j * cw + 4, y + 4))
sh.save(out + "/contact_sheet.png"); print("sheet", sh.size)
