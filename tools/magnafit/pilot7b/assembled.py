"""blender -b -P assembled.py -- <legacy glb> <albedo> <new part glb> <part> <out_prefix>
Assembled comparison: whole legacy Eclipse with the original part, with the part swapped for the reconstruction, and with only that part hidden (the hole it fills)."""
import sys, os
sys.path.insert(0, os.path.dirname(__file__))
import bpy
from mathutils import Vector
import pview as P
leg, albedo, newglb, part, pre = sys.argv[sys.argv.index("--") + 1:][:5]
bpy.ops.wm.read_factory_settings(use_empty=True)
objs = P.load(leg, albedo); by = {o.name.split(".")[0]: o for o in objs}; o = by[part]
new = P.load(newglb, albedo)[0]
a, b = P.bbox([o]); c, d = P.bbox([new]); print("BBOX_OLD", tuple(round(x, 3) for x in (a + b) / 2), "BBOX_NEW", tuple(round(x, 3) for x in (c + d) / 2))
if ((a + b) / 2 - (c + d) / 2).length > 0.02: new.matrix_world = o.matrix_world
lo, hi = P.bbox(objs); mc = (lo + hi) / 2; sc = P.setup(560, 'TEXTURE')
pc = (P.bbox([o])[0] + P.bbox([o])[1]) / 2
def shot(name, show_old, show_new):
    for x in objs: x.hide_render = False
    o.hide_render = not show_old; new.hide_render = not show_new
    d = (pc - mc); d.z *= 0.2; d = (d.normalized() * 1.0 + Vector((0, 0, 0.25))).normalized()
    cam = sc.camera; cam.location = pc + d * 6; cam.rotation_euler = (-d).to_track_quat('-Z', 'Z').to_euler(); cam.data.ortho_scale = 1.9
    sc.render.filepath = os.path.abspath(f"{pre}_{name}.png"); bpy.ops.render.render(write_still=True)
shot("asm_orig", True, False); shot("asm_new", False, True); shot("asm_hole", False, False)
print("ASM done")
