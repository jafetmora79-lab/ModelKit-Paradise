"""12-direction assembled visibility diagnostic.
asm:    blender -b pilot.blend -P diag_views.py -- asm <recipe> <outdir>      (grey clay, caps magenta; also flat render for pixel counts)
master: blender -b -P diag_views.py -- master <masterName> <outdir>          (grey clay, same cameras)"""
import sys, os, json, math
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import mlib as M, bpy, numpy as np
mode, a1, out = sys.argv[sys.argv.index("--")+1:][:3]
dd = os.path.join(out, "diag"); os.makedirs(dd, exist_ok=True)
# 12 directions: ring of 6 at +20, ring of 3 at +60, ring of 2 underside, one straight down
VIEWS = [(a, 20) for a in range(0, 360, 60)] + [(a, 60) for a in (30, 150, 270)] + [(a, -30) for a in (60, 240)] + [(0, -80)]
RES = 340
if mode in ("asm", "attrib"):
    R = json.load(open(a1)); comps = [bpy.data.objects[n] for n in R["components"]]
    co = np.vstack([np.array([(o.matrix_world @ v.co)[:] for v in o.data.vertices]) for o in comps])
    C = (co.max(0) + co.min(0)) / 2; S = float(np.linalg.norm(co.max(0) - co.min(0))) * 0.62
    json.dump(dict(C=[float(x) for x in C], S=S), open(os.path.join(dd, "cam.json"), "w"))
    for o in bpy.data.objects:
        if o.type == 'MESH': o.hide_render = o not in comps
else:
    cj = json.load(open(os.path.join(dd, "cam.json"))); C = np.array(cj["C"]); S = cj["S"]
    o = M.load_master(a1)
sc = bpy.context.scene
sc.render.engine = 'BLENDER_WORKBENCH'; sc.display.shading.color_type = 'TEXTURE' if os.environ.get('TEX') else 'MATERIAL'; sc.display.shading.show_cavity = False
sc.world = bpy.data.worlds.new("w"); sc.world.color = (0.17, 0.18, 0.21); sc.render.resolution_x = sc.render.resolution_y = RES
TEX = bool(os.environ.get('TEX'))
if os.environ.get('INT_SCALE'):
    for m in bpy.data.materials:
        if m.name.startswith('INT_'): m.diffuse_color = tuple(x * float(os.environ['INT_SCALE']) for x in m.diffuse_color[:3]) + (1,)
GREY = (0.62, 0.62, 0.64, 1); MAG = (1.0, 0.0, 0.85, 1)
objs = [x for x in bpy.data.objects if x.type == 'MESH' and not x.hide_render]
for ob in ([] if TEX else objs):
    for i, m in enumerate(ob.data.materials):
        m.diffuse_color = MAG if (mode == "asm" and i == 1) else GREY
sc.display.shading.light = 'STUDIO'
if mode == "attrib":
    ad = os.path.join(dd, "attrib"); os.makedirs(ad, exist_ok=True); sc.render.resolution_x = sc.render.resolution_y = 240
    sc.display.shading.light = 'STUDIO'
    for ob in comps:
        for o2 in comps:
            for i, m in enumerate(o2.data.materials): m.diffuse_color = MAG if (o2 is ob and i == 1) else GREY
        for k, (az, el) in enumerate(VIEWS):
            M.cam_view(C, S, math.radians(az + 180), math.radians(el))
            sc.render.filepath = os.path.join(ad, "%s__%02d.png" % (ob.name, k)); bpy.ops.render.render(write_still=True)
    print("DIAG DONE attrib"); sys.exit(0)
for k, (az, el) in enumerate(VIEWS):
    M.cam_view(C, S, math.radians(az + 180), math.radians(el))
    for light in ["STUDIO"]:
        sc.display.shading.light = light
        sc.render.filepath = os.path.join(dd, "%s_%s%s_%02d.png" % (mode, light.lower(), "_tex" if TEX else "", k)); bpy.ops.render.render(write_still=True)
print("DIAG DONE", mode)
