"""Zoomed diag renders. asm: blender -b pilot.blend -P zoom_diag.py -- asm <recipe> <outdir> <tag> cx,cy,cz size az:el,az:el
master: blender -b -P zoom_diag.py -- master lion <outdir> <tag> cx,cy,cz size az:el,..   (caps magenta only in asm; tex=1 env for textured)"""
import sys, os, json, math
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import mlib as M, bpy, numpy as np
mode, a1, out, tag, ctr, size, views = sys.argv[sys.argv.index("--")+1:][:7]
ctr = [float(x) for x in ctr.split(",")]; size = float(size); views = [tuple(float(y) for y in v.split(":")) for v in views.split(",")]
dd = os.path.join(out, "zoom"); os.makedirs(dd, exist_ok=True)
if mode == "asm":
    R = json.load(open(a1)); comps = [bpy.data.objects[n] for n in R["components"]]
    for o in bpy.data.objects:
        if o.type == 'MESH': o.hide_render = o not in comps
else: M.load_master(a1)
sc = bpy.context.scene; sc.render.engine = 'BLENDER_WORKBENCH'; sc.display.shading.light = 'STUDIO'; sc.display.shading.show_cavity = False
tex = bool(os.environ.get("TEX")); sc.display.shading.color_type = 'TEXTURE' if tex else 'MATERIAL'
sc.world = bpy.data.worlds.new("w"); sc.world.color = (0.17, 0.18, 0.21); sc.render.resolution_x = sc.render.resolution_y = int(os.environ.get("RES", 600))
if not tex:
    for ob in bpy.data.objects:
        if ob.type == 'MESH':
            for i, m in enumerate(ob.data.materials): m.diffuse_color = (1.0, 0.0, 0.85, 1) if (mode == "asm" and i == 1) else (0.62, 0.62, 0.64, 1)
for k, (az, el) in enumerate(views):
    M.cam_view(ctr, size, math.radians(az + 180), math.radians(el)); sc.render.filepath = os.path.join(dd, "%s_%s_%d.png" % (tag, mode, k)); bpy.ops.render.render(write_still=True)
print("ZOOM DONE")
