"""Half-size copies of the kit textures for models that are only looked at in the display cabinet (Low preset).
Run after changing a kit's albedo:  python -I tools/display_textures.py"""
import glob
from PIL import Image

for path in sorted(glob.glob("assets/kits/*/*_albedo.png")):
    im = Image.open(path)
    im.resize((im.width // 2, im.height // 2), Image.LANCZOS).save(path.replace("_albedo.png", "_display.png"), optimize=True)
    print(path)
