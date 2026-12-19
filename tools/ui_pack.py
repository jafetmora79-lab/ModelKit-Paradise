"""Pick sprites out of work/ui/raw (tools/ui_extract.py output) and write game-scale PNGs to assets/ui/sprites.
Run: python tools/ui_pack.py   (needs the three supplied UI sheets extracted as sheetA/B/C)"""
from PIL import Image
import os
RAW = "work/ui/raw"; OUT = "assets/ui/sprites"
os.makedirs(OUT, exist_ok=True)
# name: (sheet, index, scale)
PICK = {
    "btn": ("sheetB", 1, 0.5), "btn_hover": ("sheetC", 3, 0.5), "btn_primary": ("sheetB", 0, 0.5), "btn_amber": ("sheetB", 2, 0.5),
    "btn_disabled": ("sheetB", 3, 0.5), "btn_danger": ("sheetA", 9, 0.5),
    "panel": ("sheetC", 15, 0.5), "panel_blue": ("sheetC", 7, 0.5), "panel_gold": ("sheetC", 6, 0.5), "panel_grid": ("sheetB", 5, 0.5),
    "panel_frame": ("sheetA", 0, 0.5), "panel_frame_cyan": ("sheetA", 1, 0.5), "panel_frame_amber": ("sheetA", 2, 0.5),
    "bar_bg": ("sheetB", 8, 0.5), "bar_cyan": ("sheetB", 9, 0.5), "bar_amber": ("sheetB", 10, 0.5),
    "tab_on": ("sheetB", 16, 0.5), "tab_off": ("sheetB", 17, 0.5), "chip": ("sheetB", 19, 0.5), "tooltip": ("sheetC", 19, 0.5),
    "grade_s": ("sheetB", 12, 0.55), "grade_a": ("sheetB", 13, 0.55), "grade_b": ("sheetB", 14, 0.55), "grade_c": ("sheetB", 15, 0.55),
    "toggle_off": ("sheetC", 11, 0.4), "toggle_on": ("sheetC", 12, 0.4), "divider": ("sheetA", 15, 0.5), "ribbon": ("sheetA", 13, 0.5),
}
ICONS = {"home": ("sheetA", 16), "kitmarket": ("sheetA", 17), "paint": ("sheetA", 18), "photo": ("sheetA", 19), "collection": ("sheetA", 20),
         "commissions": ("sheetA", 21), "settings": ("sheetA", 22), "tools": ("sheetA", 23), "sanding": ("sheetA", 24), "heart": ("sheetA", 25),
         "comment": ("sheetA", 26), "trophy": ("sheetA", 27), "brush": ("sheetB", 21), "cabinet": ("sheetB", 22)}
# compact buttons (HobbyOS lists, chips): same art at 0.34 scale
for k, v in list(PICK.items()):
    if k in ("btn", "btn_hover", "btn_primary", "btn_amber", "btn_disabled", "btn_danger"):
        PICK[k + "_s"] = (v[0], v[1], 0.34)
for name, (sh, i, sc) in PICK.items():
    im = Image.open("%s/%s_%02d.png" % (RAW, sh, i))
    im = im.resize((max(1, round(im.width * sc)), max(1, round(im.height * sc))), Image.LANCZOS)
    if name.endswith("_s"):
        im = im.resize((96, 35), Image.LANCZOS)
    elif name.startswith("btn") and name != "btn_danger":
        im = im.resize((142, 52), Image.LANCZOS)         # all button states share one size, so one nine-patch margin fits all
    if name.startswith("bar_"):
        im = im.resize((143, 30), Image.LANCZOS)
    im.save("%s/%s.png" % (OUT, name)); print(name, im.size)
for name, (sh, i) in ICONS.items():
    im = Image.open("%s/%s_%02d.png" % (RAW, sh, i))
    im = im.resize((96, 96), Image.LANCZOS)
    im.save("%s/icon_%s.png" % (OUT, name))
print("icons", len(ICONS))
