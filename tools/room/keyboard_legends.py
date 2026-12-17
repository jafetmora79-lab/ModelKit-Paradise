# draws the keycap legend atlas: python -I tools/room/keyboard_legends.py <out.png>
import os, sys
from PIL import Image, ImageDraw, ImageFont
exec(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "keyboard_layout.py")).read())
FONT = "C:/Windows/Fonts/arialbd.ttf"
img = Image.new("RGB", (ATLAS, ATLAS), TONES["d"])
d = ImageDraw.Draw(img)


def arrow(cx, cy, r, way, ink):
    dx, dy = {"<UP>": (0, -1), "<DOWN>": (0, 1), "<LEFT>": (-1, 0), "<RIGHT>": (1, 0)}[way]
    tip = (cx + dx * r, cy + dy * r)
    d.line([(cx - dx * r, cy - dy * r), tip], fill=ink, width=4)
    for side in (1, -1):
        d.line([tip, (tip[0] - dx * r * 0.7 + dy * r * 0.6 * side, tip[1] - dy * r * 0.7 + dx * r * 0.6 * side)], fill=ink, width=4)


for key, (x, y, w, h) in zip(KEYS, packed()):
    label, tone = key[0], key[5]
    d.rectangle([x - 1, y - 1, x + w + 1, y + h + 1], fill=TONES[tone])
    ink = (246, 248, 250) if tone != "l" else (60, 62, 68)
    lines = label.split("\n") if label else []
    size = 34 if len(label) <= 3 else 19
    if len(lines) == 2:
        size = 26 if max(len(s) for s in lines if not s.startswith("<")) <= 1 else 18
    for i, line in enumerate(lines):
        cy = y + h / 2 + (i - (len(lines) - 1) / 2) * 27
        if line == "<BKSP>":
            arrow(x + w / 2, cy, 26, "<LEFT>", ink)
        elif line.startswith("<") and len(line) > 1:
            arrow(x + w / 2, cy, 15, line, ink)
        else:
            d.text((x + w / 2, cy), line, font=ImageFont.truetype(FONT, size), fill=ink, anchor="mm")
os.makedirs(os.path.dirname(sys.argv[1]), exist_ok=True)
img.save(sys.argv[1])
print("keys", len(KEYS))
