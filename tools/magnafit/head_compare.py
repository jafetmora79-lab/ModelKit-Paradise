"""Identical-camera head comparison. 
orig:  blender -b -P head_compare.py -- orig lion <recipe> <outdir> <tag>
asm:   blender -b <pilot.blend> -P head_compare.py -- asm - <recipe> <outdir> <tag>
Renders textured: forehead close-up, elevated 3/4, underside (assembled) + isolated head from 2 sides."""
import sys, os, json, math
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import mlib as M, bpy, numpy as np
mode, master, recipe, out, tag = sys.argv[sys.argv.index("--")+1:][:5]
R = json.load(open(recipe)); part = os.environ.get("PART", "head_C_1"); shells = R["components"][part]["shells"]
dd = os.path.join(out, "cmp"); os.makedirs(dd, exist_ok=True)

if mode == "orig":
    o = M.load_master(master); isl = M.welded_islands(o)
    faces = sorted(fi for s in shells for fi in isl[s]); iso = M.extract(o, faces, "iso_part"); o.hide_render = False
    full = o
else:
    iso = bpy.data.objects[part]; full = None
    comps = [bpy.data.objects[n] for n in R["components"]]
    for _o in bpy.data.objects:
        if _o.type == 'MESH' and _o not in comps: _o.hide_render = True
sc = bpy.context.scene
sc.render.engine = 'BLENDER_WORKBENCH'; sc.display.shading.light = 'STUDIO'; sc.display.shading.color_type = 'TEXTURE'; sc.display.shading.show_cavity = False
sc.world = bpy.data.worlds.new("w"); sc.world.color = (0.17, 0.18, 0.21); sc.render.resolution_x = sc.render.resolution_y = 520
co = np.array([(iso.matrix_world @ v.co)[:] for v in iso.data.vertices]); ctr = (co.max(0) + co.min(0)) / 2; size = float(np.linalg.norm(co.max(0) - co.min(0)))
fh = [float(x) for x in os.environ.get("FOCUS", "-0.36,0.0,0.09").split(",")]
def show(only_iso):
    if mode == "orig":
        full.hide_render = only_iso; iso.hide_render = not only_iso
    else:
        for c in comps: c.hide_render = only_iso and c is not iso
def shot(name, c, s, az, el):
    M.cam_view(c, s, math.radians(az + 180), math.radians(el)); sc.render.filepath = os.path.join(dd, "%s_%s.png" % (tag, name)); bpy.ops.render.render(write_still=True)
show(False)
shot("forehead", fh, 0.13, 0, 20); shot("elev34", fh, 0.34, 30, 55); shot("under", fh, 0.34, 60, -35)
show(True)
shot("iso_a", ctr, size * 0.8, 140, 25); shot("iso_b", ctr, size * 0.8, -40, 50)
print("CMP DONE", tag)
