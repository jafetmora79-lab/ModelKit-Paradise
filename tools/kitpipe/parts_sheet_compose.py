"""system python: compose tiles from parts_sheet.py. python parts_sheet_compose.py <tmp dir> <out.png>"""
import sys, json, math
from PIL import Image, ImageDraw
tmp, out = sys.argv[1:3]; names = json.load(open(tmp + "/names.json")); cols = 8; W = 240; per = cols // 2; rows = math.ceil(len(names) / per)
sheet = Image.new("RGB", (cols * W, rows * (W + 16)), (240, 240, 245)); d = ImageDraw.Draw(sheet)
for i, n in enumerate(names):
    x = (i % per) * 2 * W; y = (i // per) * (W + 16)
    for k in range(2): sheet.paste(Image.open(f"{tmp}/{i * 2 + k:03d}.png").convert("RGB"), (x + k * W, y + 16))
    d.text((x + 4, y + 2), n, fill=(20, 20, 20))
sheet.save(out); print("SHEET", out, len(names))
