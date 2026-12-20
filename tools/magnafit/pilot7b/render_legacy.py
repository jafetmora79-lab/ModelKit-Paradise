import sys, os
sys.path.insert(0, os.path.dirname(__file__))
import bpy, json
from mathutils import Vector
import pview as P
glb, albedo, outdir, *names = sys.argv[sys.argv.index("--") + 1:]
bpy.ops.wm.read_factory_settings(use_empty=True)
objs = P.load(glb, albedo)
by = {o.name.split(".")[0]: o for o in objs}
for n in names:
    o = by[n]; d = P.outward(o, objs)
    P.render(o, d, f"{outdir}/{n}_ext.png"); P.render(o, d, f"{outdir}/{n}_clay.png", clay=True); P.render(o, -d, f"{outdir}/{n}_int.png", clay=True)
print("RENDERED")
