import sys
from PIL import Image
pre, out = sys.argv[1:3]; im = [Image.open("%s_%d.png" % (pre, k)).convert("RGB") for k in range(4)]; w, h = im[0].size
s = Image.new("RGB", (w * 4, h)); [s.paste(x, (i * w, 0)) for i, x in enumerate(im)]; s.save(out, quality=80)
