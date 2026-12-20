"""python -I montage.py <tmp dir with files.json> <out.jpg> <cols> <thumb px>  (system python, Pillow)"""
import sys, json, os, re
from PIL import Image, ImageDraw
tmp, out, cols, T = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4]); files = json.load(open(os.path.join(tmp, "files.json")))
rows = (len(files) + cols - 1) // cols; sh = Image.new("RGB", (cols * T, rows * T), (200, 200, 204)); d = ImageDraw.Draw(sh)
for i, (n, f) in enumerate(files):
    sh.paste(Image.open(f).convert("RGB").resize((T, T)), ((i % cols) * T, (i // cols) * T)); d.text(((i % cols) * T + 3, (i // cols) * T + 3), re.sub(r"\.\d+$", "", n)[:26], fill=(0, 0, 0)); os.remove(f)
sh.save(out, quality=85); print("SHEET", len(files), out)
