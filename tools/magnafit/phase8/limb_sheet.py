"""blender -b <limb>.blend -P limb_sheet.py -- <outdir> : assembled views + each piece exterior/interior (upright, limb axis vertical)"""
import sys, os
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import bpy, p8lib as L
out = sys.argv[sys.argv.index("--") + 1]; os.makedirs(out, exist_ok=True)
sc = L.setup(int(os.environ.get("RES", "520")))
ob = [o for o in bpy.data.objects if o.type == 'MESH' and not o.name.startswith("ORIGINAL")]
for v in ("front", "outer", "back"): L.shoot(ob, f"{out}/A_{v}.png", L.VIEWS[v])
for o in ob:
    L.shoot([o], f"{out}/P_{o.name}_ext.png", L.VIEWS["front"]); L.shoot([o], f"{out}/P_{o.name}_int.png", L.VIEWS["back"])
print("LIMBSHEET", len(ob))
