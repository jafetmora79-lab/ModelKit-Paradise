"""blender -b -P render_views.py -- <glb> <albedo> <outdir> <label> <part> <ref_glb> [ref_part]
Renders one part: ext (textured), clay, int (looking into the opening), graze (low angle), sect (cross-section).  ref_glb/ref_part give the model frame for 'outward'."""
import sys, os
sys.path.insert(0, os.path.dirname(__file__))
import bpy
from mathutils import Vector
import pview as P
glb, albedo, outdir, label, part, ref = sys.argv[sys.argv.index("--") + 1:][:6]
bpy.ops.wm.read_factory_settings(use_empty=True)
robjs = P.load(ref, albedo)
for o in robjs: o.hide_render = True
objs = P.load(glb, albedo); by = {o.name.split(".")[0]: o for o in objs}; o = by[part]
d = P.outward(o, robjs)
for ob in robjs: bpy.data.objects.remove(ob)
P.render(o, d, f"{outdir}/{label}_ext.png"); P.render(o, d, f"{outdir}/{label}_clay.png", clay=True)
P.render(o, -d, f"{outdir}/{label}_int.png", clay=label.startswith("leg"))
g = Vector((d.y, -d.x, 0.15)).normalized() if abs(d.z) < 0.9 else Vector((1, 0, 0.1))
P.render(o, (d * 0.18 + g).normalized(), f"{outdir}/{label}_graze.png", clay=True)
nrm = d.cross(Vector((0, 0, 1))); nrm = nrm if nrm.length > 0.2 else Vector((1, 0, 0)); nrm.normalize()
s = P.section_copy(o, nrm); o.hide_render = True; P.render(s, nrm, f"{outdir}/{label}_sect.png", clay=label.startswith("leg"))
print("VIEWS", label)
