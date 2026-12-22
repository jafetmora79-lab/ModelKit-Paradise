"""Rewrite booklet/<kit>/pages.zip with lossless WebP pages (NN.webp). Every page is decoded again and compared pixel by
pixel with the PNG before the archive is replaced. Run after adding or regenerating a booklet:  python -I tools/booklets/to_webp.py"""
import glob, io, os, sys, zipfile
from concurrent.futures import ThreadPoolExecutor
from PIL import Image


def page(data):
    im = Image.open(io.BytesIO(data))
    im.load()
    out = io.BytesIO()
    im.save(out, "WEBP", lossless=True, quality=100, method=4, exact=True)
    back = Image.open(io.BytesIO(out.getvalue())).convert("RGBA")
    assert back.size == im.size and back.tobytes() == im.convert("RGBA").tobytes(), "pixels differ"
    return out.getvalue()


before = after = pages = 0
with ThreadPoolExecutor(os.cpu_count()) as pool:
    for path in sorted(glob.glob(sys.argv[1] if len(sys.argv) > 1 else "booklet/*/pages.zip")):
        src = zipfile.ZipFile(path)
        names = [n for n in src.namelist() if n.endswith(".png")]
        if not names:
            continue
        data = list(pool.map(page, [src.read(n) for n in names]))
        src.close()
        before += os.path.getsize(path)
        with zipfile.ZipFile(path + ".tmp", "w", zipfile.ZIP_STORED) as z:
            for n, d in zip(names, data):
                z.writestr(n[:-4] + ".webp", d)
        os.replace(path + ".tmp", path)
        after += os.path.getsize(path)
        pages += len(names)
        print(path, len(names), flush=True)
print("pages", pages, "MiB", before >> 20, "->", after >> 20, "all pixel-identical")
