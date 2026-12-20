import sys, os
sys.path.insert(0, os.path.dirname(__file__))
import bpy
from mathutils import Vector
import pview as P
glb, albedo, outdir, *names = sys.argv[sys.argv.index("--") + 1:]
bpy.ops.wm.read_factory_settings(use_empty=True); objs = P.load(glb, albedo); by = {o.name.split(".")[0]: o for o in objs}
for n in names:
    o = by[n]; d = P.outward(o, objs)
    nrm = d.cross(Vector((0, 0, 1))); nrm = nrm if nrm.length > 0.2 else Vector((1, 0, 0)); nrm.normalize()
    s = P.section_copy(o, nrm); o.hide_render = True
    P.render(s, nrm, f"{outdir}/{n}_sect.png", clay=True)
    bpy.data.objects.remove(s); o.hide_render = False
print("SECT")
