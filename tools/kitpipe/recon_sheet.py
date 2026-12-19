"""Compose the comparison sheet from recon_part.py renders. python -I recon_sheet.py <render dir> <out png>"""
import sys
from PIL import Image, ImageDraw
d, out = sys.argv[1], sys.argv[2]; N = ["Hind_Leg_L_Block_01", "Hind_Leg_R_Block_01"]; T = 300; H = 22
cols = [("A", "original, assembled"), ("B", "current (tex)"), ("C", "current (gray)"), ("D", "rebuilt (tex)"), ("E", "rebuilt (gray)"), ("F", "current underside"), ("G", "rebuilt underside")]
sh = Image.new("RGB", (7 * T, 2 * (T + H) + 2 * (420 + H)), (236, 236, 242)); dr = ImageDraw.Draw(sh)
for r, n in enumerate(N):
    y = r * (T + H)
    for c, (k, lab) in enumerate(cols):
        dr.text((c * T + 4, y + 4), f"{n}: {lab}" if c == 0 else lab, fill=(10, 10, 10)); sh.paste(Image.open(f"{d}/{n}_{k}_" + {"A": "assembled", "B": "cur_tex", "C": "cur_gray", "D": "new_tex", "E": "new_gray", "F": "cur_under", "G": "new_under"}[k] + ".png").convert("RGB").resize((T, T)), (c * T, y + H))
y0 = 2 * (T + H)
for r, s in enumerate("LR"):
    y = y0 + r * (420 + H); dr.text((4, y + 4), f"leg {s}: exploded (rebuilt block in place)", fill=(10, 10, 10)); dr.text((430, y + 4), f"leg {s}: reassembled with rebuilt block", fill=(10, 10, 10))
    sh.paste(Image.open(f"{d}/leg{s}_I_exploded.png").convert("RGB"), (0, y + H)); sh.paste(Image.open(f"{d}/leg{s}_H_reassembled.png").convert("RGB"), (430, y + H))
sh.save(out); print(out, sh.size)
