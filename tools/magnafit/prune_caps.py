"""Manufacturing rule for cap surfaces (category D): a reconstructed cap face that can be seen from OUTSIDE the assembled model
covers an intentional opening of the original, so it is removed; hidden cap faces stay so the loose part looks finished.
blender -b <pilot.blend> -P prune_caps.py -- <recipe> <outdir> [dilate=1] [min_visible_dirs=1] [save=<blend>]
Writes <outdir>/prune_report.json and (if save=...) the pruned blend. Never touches exterior (material 0) faces."""
import sys, os, json, math
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import bpy, bmesh, numpy as np
from mathutils import Vector, kdtree
args = sys.argv[sys.argv.index("--")+1:]; recipe_path, out = args[:2]
opt = dict(a.split("=") for a in args[2:]); DIL = int(opt.get("dilate", 1)); MIN_DIRS = int(opt.get("min_visible_dirs", 1))
R = json.load(open(recipe_path)); comps = [bpy.data.objects[n] for n in R["components"]]
for o in bpy.data.objects:
    if o.type == 'MESH': o.hide_viewport = o not in comps; o.hide_render = o not in comps
bpy.context.view_layer.update(); dg = bpy.context.evaluated_depsgraph_get(); scene = bpy.context.scene
N = 96; k = np.arange(N) + 0.5; phi = np.arccos(1 - 2 * k / N); th = math.pi * (1 + 5 ** 0.5) * k
DIRS = [Vector((math.cos(t) * math.sin(p), math.sin(t) * math.sin(p), math.cos(p))) for p, t in zip(phi, th)]
report = {}
def visible_dirs(c, n):
    cnt = 0
    for u in DIRS:
        if u.dot(n) < 0.15: continue
        hit = scene.ray_cast(dg, c + u * 2e-3, u, distance=10.0)
        if not hit[0]: cnt += 1
    return cnt
for ob in comps:
    me = ob.data; W = ob.matrix_world; Wn = W.to_3x3()
    bm = bmesh.new(); bm.from_mesh(me); bm.faces.ensure_lookup_table()
    cap = [f for f in bm.faces if f.material_index == 1]
    if not cap: bm.free(); continue
    vis = set()
    for f in cap:
        c = W @ f.calc_center_median(); n = (Wn @ f.normal).normalized()
        if visible_dirs(c, n) >= MIN_DIRS: vis.add(f)
    if not vis: bm.free(); continue
    capset = set(cap); kill = set(vis)
    for _ in range(DIL):
        add = set()
        for f in kill:
            for e in f.edges:
                for g in e.link_faces:
                    if g in capset: add.add(g)
        kill |= add
    area0 = sum(f.calc_area() for f in cap); areak = sum(f.calc_area() for f in kill)
    bmesh.ops.delete(bm, geom=list(kill), context='FACES')
    # drop cap chunks that are no longer anchored on the original rim (disconnected fragments)
    kd = kdtree.KDTree(len(bm.verts)); ext_v = set()
    for f in bm.faces:
        if f.material_index == 0:
            for v in f.verts: ext_v.add(v)
    ev = list(ext_v); kd = kdtree.KDTree(len(ev))
    for i, v in enumerate(ev): kd.insert(v.co, i)
    kd.balance()
    rest = [f for f in bm.faces if f.material_index == 1]; seen = set(); frag_faces = 0
    for f0 in rest:
        if f0 in seen: continue
        st = [f0]; grp = []; seen.add(f0)
        while st:
            x = st.pop(); grp.append(x)
            for e in x.edges:
                for g in e.link_faces:
                    if g.material_index == 1 and g not in seen: seen.add(g); st.append(g)
        anchored = {v.index for g in grp for v in g.verts if kd.find(v.co)[2] < 1e-6}
        if len(anchored) < 3:
            bmesh.ops.delete(bm, geom=grp, context='FACES'); frag_faces += len(grp)
    lone = [v for v in bm.verts if not v.link_faces]; bmesh.ops.delete(bm, geom=lone, context='VERTS')
    bm.to_mesh(me); bm.free(); me.update()
    left = sum(1 for p in me.polygons if p.material_index == 1)
    report[ob.name] = dict(cap_faces=len(cap), visible=len(vis), removed=len(kill), fragments_removed=frag_faces, cap_faces_left=left,
                           removed_area_pct=round(100 * areak / area0, 1))
    print(ob.name, report[ob.name])
json.dump(report, open(os.path.join(out, "prune_report.json"), "w"), indent=1)
if "save" in opt: bpy.ops.wm.save_as_mainfile(filepath=opt["save"])
print("PRUNE DONE", len(report))
