"""blender -b build/cuts/full/eclipse_cuts.blend -P connectors_all.py -- <outdir>
Adaptive cosmetic peg/socket generator for every planar cut. For each recorded cut plane the final pieces that carry caps on it are paired, the mounting point is the point of the
shared mating surface with the greatest clearance to both caps, peg/socket are sized from that clearance and the solid depth behind the surface, mirrored joints share one size,
connectors inside one piece never intersect, and unsuitable surfaces are skipped. Writes connectors_applied.json, assembly_manual.json, eclipse_cuts_conn.blend."""
import sys, os, json, math
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE); sys.path.insert(0, os.path.join(HERE, "..")); sys.path.insert(0, os.path.join(HERE, "..", "phase8"))
import bpy, bmesh, numpy as np
import mlib as M, p8lib as L, cutlib as C
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree
out = sys.argv[sys.argv.index("--") + 1]; os.makedirs(out, exist_ok=True)
d = os.path.dirname(os.path.abspath(bpy.data.filepath)); R = json.load(open(os.path.join(d, "report.json"))); order = R["order"]; planes = json.load(open(os.path.join(d, "connectors.json")))
PM = json.load(open(os.path.join(HERE, "pieces_graph.json"))) if os.path.exists(os.path.join(HERE, "pieces_graph.json")) else None
objs = {n: bpy.data.objects[n] for n in order}
MIN_CLR, MIN_L, MIN_R, EXT_MARGIN = 0.010, 0.004, 0.004, 0.004
def cap_faces(o, co, no):
    bm = bmesh.new(); bm.from_mesh(o.data); bm.faces.ensure_lookup_table(); fs = []
    for f in bm.faces:
        if f.material_index == 0: continue
        if all(abs((v.co - co).dot(no)) < 1e-5 for v in f.verts) and abs(f.normal.dot(no)) > 0.999: fs.append(f.index)
    return bm, fs
def region(bm, fidx):
    fs = {bm.faces[i] for i in fidx}; cen = []; bnd = set()
    for f in fs:
        cen.append(f.calc_center_median())
        for e in f.edges:
            if any(g not in fs for g in e.link_faces):
                for v in e.verts: bnd.add(tuple(v.co))
    return fs, cen, np.array(list(bnd)) if bnd else np.zeros((0, 3))
def depth_behind(o, p, direction, r):
    bm = bmesh.new(); bm.from_mesh(o.data); bmesh.ops.triangulate(bm, faces=bm.faces); t = BVHTree.FromBMesh(bm); bm.free()
    n = direction.normalized(); u = n.cross(Vector((1, 0, 0)) if abs(n.x) < 0.9 else Vector((0, 1, 0))).normalized(); v = n.cross(u); ds = []
    for off in (Vector(), u * r, -u * r, v * r, -v * r):
        h = t.ray_cast(p + off + n * 0.0005, n); ds.append(h[3] if h[0] is not None else 0.0)
    return min(ds)
def cyl(co, ax, r, z0, z1, name):
    bm = bmesh.new(); bmesh.ops.create_cone(bm, cap_ends=True, segments=40, radius1=r, radius2=r, depth=abs(z1 - z0)); me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free()
    o = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(o); z = ax.normalized(); q = z.to_track_quat('Z', 'Y'); o.matrix_world = Matrix.Translation(co + z * (z0 + z1) / 2) @ q.to_matrix().to_4x4(); return o
def boolean(obj, tool, op):
    m = obj.modifiers.new("b", 'BOOLEAN'); m.operation = op; m.solver = 'EXACT'; m.object = tool; bpy.context.view_layer.objects.active = obj; bpy.ops.object.modifier_apply(modifier="b")
def valid(o):
    bm = bmesh.new(); bm.from_mesh(o.data); ok = C.is_closed_manifold(bm) and len(C.components(bm)) == 1 and bm.calc_volume(signed=True) > 0; ext = sum(f.calc_area() for f in bm.faces if f.material_index == 0); bm.free(); return ok, ext
def segdist(a0, a1, b0, b1):
    ts = np.linspace(0, 1, 24); A = np.array([a0 + (a1 - a0) * t for t in ts]); B = np.array([b0 + (b1 - b0) * t for t in ts])
    return float(np.min(np.linalg.norm(A[:, None] - B[None], axis=2)))
# ---- 1. candidate connectors from the final pieces
cands = []
for pi, rec in enumerate(planes):
    co = Vector(rec["plane_point"]); no = Vector(rec["plane_normal"]).normalized(); plus, minus = [], []
    for n in order:
        bm, fi = cap_faces(objs[n], co, no)
        if fi:
            side = plus if bm.faces[fi[0]].normal.dot(no) < 0 else minus   # outward cap normal -no => piece lies on +no side
            fs, cen, bnd = region(bm, fi); side.append((n, bm, fs, cen, bnd))
    for X in plus:
        best = None
        for Y in minus:
            tri = bmesh.new(); ys = [f for f in Y[2]]
            geom = {}
            vm = {v: tri.verts.new(v.co) for f in ys for v in f.verts}
            for f in ys: tri.faces.new([vm[v] for v in f.verts])
            bmesh.ops.triangulate(tri, faces=tri.faces); tree = BVHTree.FromBMesh(tri); tri.free()
            step = max(1, len(X[3]) // 500)
            for p in X[3][::step]:
                if tree.find_nearest(p)[3] > 1e-5: continue
                cx = float(np.min(np.linalg.norm(X[4] - np.array(p), axis=1))) if len(X[4]) else 9; cy = float(np.min(np.linalg.norm(Y[4] - np.array(p), axis=1))) if len(Y[4]) else 9
                c = min(cx, cy)
                if best is None or c > best[0]: best = (c, p.copy(), X[0], Y[0])
        if best: cands.append(dict(plane=pi, plus=best[2], minus=best[3], mount=best[1], clearance=best[0], normal=no, co=co))
        else: cands.append(dict(plane=pi, plus=X[0], minus=None, skip="no mating partner found on the opposite side"))
# ---- 2. sizes
for c in cands:
    if c.get("skip"): continue
    clr = c["clearance"]; c["r"] = min(0.45 * clr, 0.016)
    dX = depth_behind(objs[c["plus"]], c["mount"], c["normal"], c["r"] * 1.15); dY = depth_behind(objs[c["minus"]], c["mount"], -c["normal"], c["r"] * 1.15)
    c["depth"] = min(dX, dY); c["L"] = min(0.9 * clr, 0.022, 0.4 * c["depth"])
    if clr < MIN_CLR: c["skip"] = f"clearance {clr*1000:.1f} mm below {MIN_CLR*1000:.0f} mm"
    elif c["L"] < MIN_L or c["r"] < MIN_R: c["skip"] = "too thin"
    elif c["depth"] < c["L"] + 0.010: c["skip"] = f"solid depth {c['depth']*1000:.1f} mm too small"
def mirror_name(n): return n.replace("_L_", "_R_") if "_L_" in n else n.replace("_R_", "_L_") if "_R_" in n else None
key = lambda c: (c["plus"], c["minus"])
byk = {key(c): c for c in cands if c.get("minus")}
for c in cands:
    if c.get("skip") or not c.get("minus"): continue
    mp, mm = mirror_name(c["plus"]), mirror_name(c["minus"])
    m = byk.get((mp, mm)) or byk.get((mm, mp))
    if m and not m.get("skip"):
        r, Lp = min(c["r"], m["r"]), min(c["L"], m["L"]); c["r"] = m["r"] = r; c["L"] = m["L"] = Lp; c["mirror_of"] = f"{m['plus']}|{m['minus']}"
allv = bmesh.new()
for n in order:
    b = bmesh.new(); b.from_mesh(objs[n].data)
    for f in b.faces:
        if f.material_index == 0:
            vs = [allv.verts.new(v.co) for v in f.verts]
            if len({tuple(v.co) for v in vs}) == 3: allv.faces.new(vs)
    b.free()
bmesh.ops.triangulate(allv, faces=allv.faces); EXTREE = BVHTree.FromBMesh(allv)
def exterior_gap(mp, no, r, Lp):
    u = no.cross(Vector((1, 0, 0)) if abs(no.x) < 0.9 else Vector((0, 1, 0))).normalized(); v = no.cross(u)
    return min(EXTREE.find_nearest(mp + no * z + (u * math.cos(t) + v * math.sin(t)) * r * 1.14)[3] for z in np.linspace(-(Lp + 0.003), 0.004, 6) for t in np.linspace(0, 2 * math.pi, 16, endpoint=False))
# ---- 3. apply, with intersection / validity checks
occupied = {n: [] for n in order}; applied = []; skipped = []
def region_materials(o, mp, no, r, Lp):
    for p in o.data.polygons:
        c = Vector(p.center) - mp; z = c.dot(no); rad = (c - no * z).length
        if p.material_index == 0 and -Lp - 0.004 < z < 0.0045 and rad < r * 1.2: p.material_index = 2; p.use_smooth = False
for c in cands:
    base = dict(plane=c["plane"], plus_piece=c["plus"], minus_piece=c["minus"])
    if c.get("skip"): skipped.append(dict(base, reason=c["skip"])); continue
    A, B = objs[c["plus"]], objs[c["minus"]]; no = c["normal"]; mp = c["mount"]; r, Lp = c["r"], c["L"]; ok = False
    for shrink in (1.0, 0.8, 0.6):
        r2, L2 = r * shrink, Lp * shrink
        if L2 < MIN_L or r2 < MIN_R: break
        if exterior_gap(mp, no, r2, L2) < 0.005: continue
        segA = (mp + no * 0.004, mp - no * L2, r2); segB = (mp, mp - no * (L2 + 0.003), r2 * 1.14)
        clash = any(segdist(np.array(s[0]), np.array(s[1]), np.array(segA[0]), np.array(segA[1])) < s[2] + segA[2] + 0.003 for s in occupied[c["plus"]]) or any(segdist(np.array(s[0]), np.array(s[1]), np.array(segB[0]), np.array(segB[1])) < s[2] + segB[2] + 0.003 for s in occupied[c["minus"]])
        if clash: continue
        oldA, oldB = A.data, B.data; A.data = oldA.copy(); B.data = oldB.copy(); a0 = valid(A)[1]; b0 = valid(B)[1]
        peg = cyl(mp, no, r2, -L2, 0.004, "peg"); sock = cyl(mp, no, r2 * 1.14, -(L2 + 0.003), 0.004, "sock")
        try: boolean(A, peg, 'UNION'); boolean(B, sock, 'DIFFERENCE'); region_materials(A, mp, no, r2, L2); region_materials(B, mp, no, r2, L2); (okA, a1), (okB, b1) = valid(A), valid(B)
        except Exception as ex: okA = okB = False; a1 = b1 = 0
        bpy.data.objects.remove(peg); bpy.data.objects.remove(sock)
        if okA and okB and abs(a1 - a0) < 1e-8 and abs(b1 - b0) < 1e-8:
            occupied[c["plus"]].append(segA); occupied[c["minus"]].append(segB); ok = True
            applied.append(dict(base, mount_point=[round(x, 5) for x in mp], direction_into_minus_piece=[round(x, 5) for x in (-no)], peg_radius=round(r2, 5), peg_length=round(L2, 5), socket_radius=round(r2 * 1.14, 5), socket_depth=round(L2 + 0.003, 5), clearance=round(c["clearance"], 5), solid_depth=round(c["depth"], 5), reduced=shrink < 1.0, mirror_group=c.get("mirror_of"))); break
        A.data, B.data = oldA, oldB
    if not ok: skipped.append(dict(base, reason="too close to the exterior, intersects another connector, or invalid result after boolean"))
json.dump(dict(applied=applied, skipped=skipped), open(os.path.join(out, "connectors_applied.json"), "w"), indent=1)
print("CONN applied", len(applied), "skipped", len(skipped), [s["reason"] for s in skipped])
bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(os.path.join(out, "eclipse_cuts_conn.blend")))
