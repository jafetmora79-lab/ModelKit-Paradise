"""blender -b arm_final.blend -P deliver.py -- <outdir>   renders deliverables A-H for the Eclipse left-arm pilot"""
import sys, os, math
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import bpy, numpy as np, p8lib as L
from mathutils import Vector
out = sys.argv[sys.argv.index("--") + 1]; os.makedirs(out, exist_ok=True); RES = int(os.environ.get("RES", 700))
sc = L.setup(RES); AXV = Vector(L.AX)
master = bpy.data.objects["ORIGINAL_MASTER_ARM"]; master.data.materials.clear(); master.data.materials.append(bpy.data.materials["kit"])
P = {o.name.replace("Arm_L_", ""): o for o in bpy.data.objects if o.type == 'MESH' and o is not master}
order = ["Shoulder_Assembly", "UpperArm_Core", "Elbow_Joint", "UPPER_PURPLE", "UPPER_GOLD", "Forearm_Core", "FOREARM_WHITE", "FOREARM_PURPLE", "CUFF", "Hand"]
armor = {"UPPER_PURPLE", "UPPER_GOLD", "FOREARM_WHITE", "FOREARM_PURPLE", "CUFF"}
for k in P: P[k].hide_viewport = False
def vis(pieces, ref=False):
    for o in bpy.data.objects:
        if o.type == 'MESH': o.hide_render = True
    for o in pieces: o.hide_render = False
    master.hide_render = not ref
if ref_only := False: pass
allp = list(P.values())
lo, hi = L.bbox(allp); CEN = (lo + hi) / 2
def shot(objs, name, view, extent=None, centre=None, ref=False, clay=False):
    vis(objs if not ref else [], ref); 
    if ref: objs_ = [master]
    else: objs_ = objs
    L.shoot(objs_, f"{out}/{name}.png", L.VIEWS[view] if isinstance(view, str) else view, centre=centre if centre is not None else CEN, extent=extent or 1.08, clay=clay)
    # shoot() hides everything not in objs_; restore requested visibility
for v in ("front", "outer", "back"):
    shot(allp, f"A_original_{v}", v, ref=True)
    shot(allp, f"G_assembled_{v}", v)
# B colour-coded
pal = {"Shoulder_Assembly": (.55, .55, .6), "UpperArm_Core": (.2, .75, .85), "Elbow_Joint": (.9, .5, .1), "UPPER_PURPLE": (.55, .2, .85), "UPPER_GOLD": (.95, .65, .1), "Forearm_Core": (.15, .55, .25), "FOREARM_WHITE": (.95, .95, .95), "FOREARM_PURPLE": (.7, .3, .9), "CUFF": (.9, .25, .25), "Hand": (.15, .15, .2)}
sc.display.shading.color_type = 'OBJECT'
for k, o in P.items(): o.color = (*pal[k], 1)
def shoot_obj_colour(objs, name, view, extent=1.08):
    for o in bpy.data.objects:
        if o.type == 'MESH': o.hide_render = o not in objs
    sc.display.shading.color_type = 'OBJECT'
    lo2, hi2 = L.bbox(objs); cam = sc.camera
    d = Vector(L.VIEWS[view]).normalized(); u = ((-AXV) - d * (-AXV).dot(d)).normalized(); xc = u.cross(d).normalized()
    from mathutils import Matrix
    cam.matrix_world = Matrix(((xc.x, u.x, d.x, 0), (xc.y, u.y, d.y, 0), (xc.z, u.z, d.z, 0), (0, 0, 0, 1))); cam.location = Vector(CEN) + d * 6; cam.data.ortho_scale = extent
    sc.render.filepath = f"{out}/{name}.png"; bpy.ops.render.render(write_still=True)
for v in ("front", "outer"): shoot_obj_colour(allp, f"B_segmentation_{v}", v)
# C exploded
base = {k: (np.array(L.bbox([o])[0]) + np.array(L.bbox([o])[1])) / 2 for k, o in P.items()}
axo = np.array(L.AX); s_of = {k: float((base[k] - np.array(CEN)).dot(axo)) for k in P}
off = {}
for k in P:
    c = base[k]; perp = (c - np.array(CEN)); perp = perp - axo * perp.dot(axo); n = np.linalg.norm(perp); perp = perp / n if n > 1e-6 else perp
    off[k] = axo * s_of[k] * 0.55 + perp * (0.13 if k in armor else 0.0) * (1 if n > 1e-6 else 0)
for k, o in P.items(): o.location = Vector(off[k])
VIEWS34 = {"front": (0, -1, 0), "outer": (-0.8, -0.6, 0.0)}
for v in ("front", "outer"):
    sc.display.shading.color_type = 'TEXTURE'
    for o in bpy.data.objects:
        if o.type == 'MESH': o.hide_render = o is master or False
    L.shoot(allp, f"{out}/C_exploded_{v}.png", VIEWS34[v], centre=Vector(CEN), extent=1.3)
for o in allp: o.location = Vector((0, 0, 0))
# D structure only
vis([P[k] for k in P if k not in armor]); 
for v in ("front", "outer"): L.shoot([P[k] for k in P if k not in armor], f"{out}/D_structure_{v}.png", L.VIEWS[v], centre=CEN, extent=1.08)
# F assembly sequence
seq = [["UpperArm_Core", "Elbow_Joint", "Forearm_Core"], ["CUFF"], ["Hand"], ["FOREARM_WHITE", "FOREARM_PURPLE"], ["UPPER_PURPLE", "UPPER_GOLD"], ["Shoulder_Assembly"]]
shown = []
for i, st in enumerate(seq):
    shown += st; objs = [P[k] for k in shown]
    for o in bpy.data.objects:
        if o.type == 'MESH': o.hide_render = o not in objs
    L.shoot(allp if False else objs, f"{out}/F_step{i+1}.png", L.VIEWS["front"], centre=CEN, extent=1.08)
# E every component ext / int
for k, o in P.items():
    nrm = np.zeros(3); me = o.data; me.calc_loop_triangles()
    for t in me.loop_triangles:
        if me.polygons[t.polygon_index].material_index == 0: nrm += np.array(t.normal) * t.area
    if np.linalg.norm(nrm) < 1e-6: nrm = np.array([0, -1.0, 0])
    nrm /= np.linalg.norm(nrm)
    if k in armor:
        L.shoot([o], f"{out}/E_{k}_ext.png", nrm, extent=None)
        L.shoot([o], f"{out}/E_{k}_int.png", -nrm, extent=None)
    else:
        L.shoot([o], f"{out}/E_{k}_ext.png", (0, -1, 0)); L.shoot([o], f"{out}/E_{k}_int.png", (0, 1, 0))
    L.shoot([o], f"{out}/E_{k}_graze.png", nrm + np.array([0.9, 0.0, 0.2]) * 1.0, clay=True)
# H close ups (perspective, approx bench minimum zoom)
cam = sc.camera; cam.data.type = 'PERSP'; cam.data.angle = math.radians(50)
def close(name, objs, ctr, dirv, dist=0.77):
    for o in bpy.data.objects:
        if o.type == 'MESH': o.hide_render = o not in objs
    d = Vector(dirv).normalized(); u = ((-AXV) - d * (-AXV).dot(d)).normalized(); xc = u.cross(d).normalized()
    from mathutils import Matrix
    cam.matrix_world = Matrix(((xc.x, u.x, d.x, 0), (xc.y, u.y, d.y, 0), (xc.z, u.z, d.z, 0), (0, 0, 0, 1))); cam.location = Vector(ctr) + d * dist
    sc.display.shading.color_type = 'TEXTURE'; sc.render.filepath = f"{out}/{name}.png"; bpy.ops.render.render(write_still=True)
fc = Vector(base["Forearm_Core"]); wc = Vector(base["CUFF"]); 
ec = Vector(base["Elbow_Joint"])
close("H_close_forearm_new", allp, fc, (0, -1, 0)); close("H_close_wrist_new", allp, wc, (0, -1, 0), 0.5); close("H_close_elbow_new", allp, ec, (0, -1, 0), 0.5); close("H_close_elbow_outer_new", allp, ec, (-1, -0.15, 0), 0.5); close("H_close_elbow_skel", [P[k] for k in P if k not in armor], ec, (-0.6, -0.8, 0), 0.5); close("H_close_cuff_int", [P["CUFF"]], wc, (0, 0.4, -1), 0.45)
master.hide_render = False
close("H_close_forearm_orig", [master], fc, (0, -1, 0)); close("H_close_wrist_orig", [master], wc, (0, -1, 0), 0.5); close("H_close_elbow_outer_orig", [master], ec, (-1, -0.15, 0), 0.5); close("H_close_elbow_orig", [master], ec, (0, -1, 0), 0.5)
print("DELIVER done")
