"""Numbers on the ortho renders written by segment.py:  python -I tools/mecha/annotate.py <outdir> <name>"""
import sys, json
from PIL import Image, ImageDraw
out, name = sys.argv[1], sys.argv[2]
rep = json.load(open(f"{out}/{name}_parts.json"))
H = rep["height"]
for vn in ("front", "back", "side"):
    img = Image.open(f"{out}/{name}_{vn}_raw.png").convert("RGB")
    d = ImageDraw.Draw(img)
    W, Hh = img.size
    s = Hh / (H * 1.08)
    zmid = None
    zs = [r["centroid"][2] for r in rep["parts"]]
    zmid = (rep.get("zmin", 0) + rep.get("zmax", 0)) / 2 if "zmin" in rep else None
    for r in rep["parts"]:
        cx, cy, cz = r["centroid"]
        if (vn == "front" and cy > 0.02) or (vn == "back" and cy < -0.02) or (vn == "side" and cx < -0.02):
            continue
        px = {"front": cx, "back": -cx, "side": cy}[vn]
        X = W / 2 + px * s
        Y = Hh / 2 - (cz - rep["zmid"]) * s
        d.ellipse((X - 11, Y - 11, X + 11, Y + 11), fill=(255, 255, 255), outline=(0, 0, 0))
        d.text((X - (7 if r["n"] > 9 else 3), Y - 6), str(r["n"]), fill=(0, 0, 0))
    img.save(f"{out}/{name}_{vn}.png")
