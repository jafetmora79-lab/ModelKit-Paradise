"""Builds booklet/wolf/ (pages.zip, links.json, manifest.json) from the approved Wolf-Booklet.pdf, in the same layout as the other kits.

  python -I tools/booklets/make_wolf.py <Wolf-Booklet.pdf> <export dir with wolf/manifest.json from tools/manuals/export_kit.gd> <repo root>

Needs PyMuPDF. Page ids and module parts come from the game's own export, the page layout from the approved PDF.
"""
import fitz, json, sys, zipfile, hashlib, io
from pathlib import Path

pdf, exp, root = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
doc = fitz.open(pdf)
game = json.load(open(exp / "wolf" / "manifest.json"))
num = {n: p["number"] for n, p in game["parts"].items()}
out = root / "booklet" / "wolf"
out.mkdir(parents=True, exist_ok=True)
with zipfile.ZipFile(out / "pages.zip", "w", zipfile.ZIP_STORED) as z:
    for i, p in enumerate(doc):
        z.writestr("%02d.png" % (i + 1), p.get_pixmap(matrix=fitz.Matrix(1.75, 1.75)).tobytes("png"))
links = {}
for i, p in enumerate(doc):
    W, H = p.rect.width, p.rect.height
    for l in p.get_links():
        r = l["from"]
        words = p.get_text("words", clip=r)
        ident = next((w[4] for w in words if len(w[4]) == 3 and w[4][0].isalpha() and w[4][1:].isdigit()), "")
        links.setdefault(str(i + 1), []).append([ident, r.x0 / W, r.y0 / H, r.width / W, r.height / H, l["page"] + 1])
json.dump(links, open(out / "links.json", "w"))
step_pages = [i + 1 for i, p in enumerate(doc) if i > 0 and "STEP" in p.get_text() and " / FIT" not in p.get_text() and p.get_text().count("RUNNER") >= 1]
steps = game["steps"]
assert len(step_pages) == len(steps), (step_pages, len(steps))
mods = [{"name": s["module"], "page": pg, "parts": sorted(num[x] for x in s["parts"]), "joins": []} for s, pg in zip(steps, step_pages)]
glb = root / "assets/kits/wolf/wolf_blockout.glb"
manifest = {"title": "Wolf Mech", "parts": len(num), "pages": len(doc), "modules": mods, "ids": num,
            "hashes": {"wolf.glb": hashlib.sha256(glb.read_bytes()).hexdigest()}}
json.dump(manifest, open(out / "manifest.json", "w"))
cat = json.load(open(root / "booklet/catalog.json"))
cat["wolf"] = {"title": "Wolf Mech", "pages": len(doc), "parts": len(num)}
json.dump(dict(sorted(cat.items())), open(root / "booklet/catalog.json", "w"), indent=2)
print("wolf", len(doc), "pages", sum(len(v) for v in links.values()), "links", step_pages)
