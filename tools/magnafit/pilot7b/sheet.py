"""python -I sheet.py <out.jpg> <cols> <size> file1 file2 ... (label = file stem)"""
import sys
from PIL import Image, ImageDraw
out, cols, size, *files = sys.argv[1:]; cols = int(cols); size = int(size)
rows = (len(files) + cols - 1) // cols; m = Image.new("RGB", (cols * size, rows * (size + 18)), (235, 235, 238)); d = ImageDraw.Draw(m)
for i, f in enumerate(files):
    im = Image.open(f).convert("RGB").resize((size, size)); x = (i % cols) * size; y = (i // cols) * (size + 18)
    m.paste(im, (x, y + 18)); d.text((x + 4, y + 3), f.replace("\\", "/").split("/")[-1][:-4], fill=(10, 10, 10))
m.save(out, quality=88)
