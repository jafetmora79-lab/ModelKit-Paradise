"""python -I rebuild_sheet.py <render dir> <out png> <part,part,...>"""
import sys
from PIL import Image, ImageDraw
d, out, names = sys.argv[1], sys.argv[2], sys.argv[3].split(","); T = 300; H = 20; tags = ["1cur_tex", "2cur_gray", "3new_tex", "4new_gray"]; labs = ["current (tex)", "current (gray)", "rebuilt (tex)", "rebuilt (gray)"]
sh = Image.new("RGB", (4 * T, len(names) * (T + H)), (236, 236, 242)); dr = ImageDraw.Draw(sh)
for r, n in enumerate(names):
    for c, (t, l) in enumerate(zip(tags, labs)): dr.text((c * T + 4, r * (T + H) + 4), f"{n}: {l}" if c == 0 else l, fill=(10, 10, 10)); sh.paste(Image.open(f"{d}/{n}_{t}.png").convert("RGB").resize((T, T)), (c * T, r * (T + H) + H))
sh.save(out); print(out, sh.size)
