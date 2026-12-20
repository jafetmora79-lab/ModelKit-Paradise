"""Phase 5B: per-component contact tiles + automated defect metrics.
blender -b <pilot.blend> -P audit_parts.py -- <recipe> <outdir>
Writes <outdir>/audit/<part>_{ext,int,under,clay}.png and <outdir>/audit/metrics.json"""
import sys, os, json, math
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import mlib as M, bpy, bmesh, numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
recipe_path, out = sys.argv[sys.argv.index("--")+1:][:2]
R = json.load(open(recipe_path)); qc = json.load(open(os.path.join(out, "qc.json")))["components"]
names = list(R["components"].keys()); comps = {n: bpy.data.objects[n] for n in names}
for o in bpy.data.objects:
    if o.type == 'MESH' and o.name not in comps: o.hide_render = True
sc = bpy.context.scene
sc.render.engine = 'BLENDER_WORKBENCH'; sc.display.shading.light = 'STUDIO'; sc.display.shading.show_cavity = False
sc.world = bpy.data.worlds.new("w"); sc.world.color = (0.17, 0.18, 0.21)
VIEWS = {"ext": (math.radians(140), math.radians(25)), "int": (math.radians(-40), math.radians(25)), "under": (math.radians(140), math.radians(-35))}
RES = 200
ad = os.path.join(out, "audit"); os.makedirs(ad, exist_ok=True)
def render(path, ctr, size, view):
    sc.render.resolution_x = sc.render.resolution_y = RES
    az, el = VIEWS[view]; M.cam_view(ctr, size, az, el); sc.render.filepath = path; bpy.ops.render.render(write_still=True)
orig = {n: [m.diffuse_color[:] for m in comps[n].data.materials] for n in names}
ONLY = set(os.environ.get('ONLY', '').split(',')) - {''}
mp = os.path.join(ad, 'metrics.json'); metrics = json.load(open(mp)) if (ONLY and os.path.exists(mp)) else {}
rng = np.random.default_rng(1)
for n in names:
    if ONLY and n not in ONLY: continue
    ob = comps[n]; me = ob.data; me.calc_loop_triangles()
    W = ob.matrix_world
    co = np.array([(W @ v.co)[:] for v in me.vertices]); size = float(np.linalg.norm(co.max(0) - co.min(0))) * 0.95
    ctr = ob.location
    NOR = os.environ.get('AUDIT_NORENDER')
    for o in comps.values(): o.hide_render = o is not ob
    sc.display.shading.color_type = 'TEXTURE'
    for v in (() if NOR else ("ext", "int", "under")): render(os.path.join(ad, "%s_%s.png" % (n, v)), ctr, size, v)
    sc.display.shading.color_type = 'MATERIAL'; sc.display.shading.show_cavity = True
    for m in me.materials: m.diffuse_color = (0.62, 0.62, 0.64, 1)
    if not NOR: render(os.path.join(ad, "%s_clay.png" % n), ctr, size, "ext")
    sc.display.shading.show_cavity = False
    for i, m in enumerate(me.materials): m.diffuse_color = orig[n][i]
    # ---- metrics
    bm = bmesh.new(); bm.from_mesh(me); bm.faces.ensure_lookup_table()
    uv = bm.loops.layers.uv.active
    idx = [f.index for f in bm.faces]
    cap = [f for f in bm.faces if f.material_index == 1]; ext = [f for f in bm.faces if f.material_index == 0]
    A_ext = sum(f.calc_area() for f in ext) or 1e-12; A_cap = sum(f.calc_area() for f in cap)
    # texture stretch: UV area / 3D area relative to the part's median
    rat = []
    for f in ext:
        a3 = f.calc_area()
        if a3 < 1e-10 or uv is None: continue
        p = [l[uv].uv for l in f.loops]
        a2 = 0.0
        for i in range(1, len(p) - 1):
            a2 += abs((p[i].x - p[0].x) * (p[i+1].y - p[0].y) - (p[i+1].x - p[0].x) * (p[i].y - p[0].y)) * 0.5
        rat.append((a2 / a3, a3))
    stretch = 0.0
    if rat:
        r = np.array([x[0] for x in rat]); a = np.array([x[1] for x in rat]); med = np.median(r[r > 0]) if (r > 0).any() else 1
        bad = ((r > med * 6) | (r < med / 6)); stretch = float(a[bad].sum() / a.sum())
    # thickness + inverted normals via BVH ray casts on exterior faces
    V = [v.co.copy() for v in me.vertices]; T = [tuple(t.vertices) for t in me.loop_triangles]
    bvh = BVHTree.FromPolygons(V, T)
    sample = rng.choice(len(ext), size=min(250, len(ext)), replace=False) if ext else []
    thin = 0; inv = 0; tested = 0; lens = []
    diag = float(np.linalg.norm(co.max(0) - co.min(0)))
    for si in sample:
        f = ext[si]; c = f.calc_center_median(); nrm = f.normal
        h = bvh.ray_cast(c - nrm * 2e-4, -nrm)      # inward, starting just under the face
        hout = bvh.ray_cast(c + nrm * 1e-5, nrm)
        if h[0] is not None:
            d = h[3]; lens.append(d)
            if d < 0.0010: thin += 1
        # inverted if a ray leaving along the normal escapes AND the inward ray also escapes, (open) -> skip; parity test only when inward hit exists
        if h[0] is not None and hout[0] is not None:
            # both directions hit: ambiguous (internal faces) count as suspicious only if exit hit is near
            pass
        tested += 1
        # inverted: outward ray hits odd number of surfaces
        cnt = 0; org = c + nrm * 1e-5
        for _ in range(8):
            hh = bvh.ray_cast(org, nrm)
            if hh[0] is None: break
            cnt += 1; org = hh[0] + nrm * 1e-5
        if cnt % 2 == 1: inv += 1
    q = qc[n]["qc"]
    metrics[n] = dict(faces=len(bm.faces), cap_area_pct=round(100 * A_cap / (A_cap + A_ext), 2), cap_faces=len(cap),
                      open_edges=q["open_boundary_edges"], nonmanifold=q["non_manifold_edges"], self_x=q.get("self_intersections", None),
                      stretch_pct=round(100 * stretch, 2), thin_pct=round(100 * thin / max(tested, 1), 1),
                      inward_hit_pct=round(100 * len(lens) / max(tested, 1), 1), inverted_pct=round(100 * inv / max(tested, 1), 1),
                      median_wall_mm=round(1000 * float(np.median(lens)), 2) if lens else None, size_mm=round(1000 * diag, 1))
    bm.free()
json.dump(metrics, open(os.path.join(ad, "metrics.json"), "w"), indent=1)
print("AUDIT DONE", len(metrics))
