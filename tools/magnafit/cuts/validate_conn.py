"""blender -b build/cuts/conn/eclipse_cuts_conn.blend -P validate_conn.py : connector validation + assembly manual. Needs report.json, connectors_applied.json, pieces.json (install graph) next to the blend."""
import sys, os, json, math
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE); sys.path.insert(0, os.path.join(HERE, "..")); sys.path.insert(0, os.path.join(HERE, "..", "phase8"))
import bpy, bmesh, numpy as np
import cutlib as C
from mathutils import Vector
from mathutils.bvhtree import BVHTree
d = os.path.dirname(os.path.abspath(bpy.data.filepath)); R = json.load(open(os.path.join(d, "report.json"))); order = R["order"]; rows = R["report"]["pieces"]
A = json.load(open(os.path.join(d, "connectors_applied.json"))); G = json.load(open(os.path.join(d, "pieces.json")))
res = dict(pieces={}, connectors=[], problems=[])
def bmof(n): b = bmesh.new(); b.from_mesh(bpy.data.objects[n].data); return b
ext_faces = []; trees = {}
allv = bmesh.new(); vo = 0
for n in order:
    b = bmof(n); ok = C.is_closed_manifold(b) and len(C.components(b)) == 1 and b.calc_volume(signed=True) > 0
    ext = sum(f.calc_area() for f in b.faces if f.material_index == 0); ref = rows[n]["exterior_area"]
    res["pieces"][n] = dict(closed_manifold_connected=ok, exterior_area_change=ext - ref)
    if not ok: res["problems"].append(f"{n}: not closed/manifold/connected")
    if abs(ext - ref) > 1e-6: res["problems"].append(f"{n}: exterior area changed by {ext-ref}")
    bt = bmesh.new(); bt.from_mesh(bpy.data.objects[n].data); bmesh.ops.triangulate(bt, faces=bt.faces); trees[n] = BVHTree.FromBMesh(bt); bt.free()
    for f in b.faces:
        if f.material_index == 0:
            vs = [allv.verts.new(v.co) for v in f.verts]; allv.faces.new(vs) if len({tuple(v.co) for v in vs}) == 3 else None
    b.free()
bmesh.ops.triangulate(allv, faces=allv.faces); extree = BVHTree.FromBMesh(allv)
def inside(tree, p, dirs=((0.37, 0.51, 0.78), (-0.61, 0.23, 0.44), (0.12, -0.83, 0.54))):
    votes = 0
    for dv in dirs:
        n = 0; o = Vector(p); dd = Vector(dv).normalized()
        for _ in range(60):
            h = tree.ray_cast(o, dd)
            if h[0] is None: break
            n += 1; o = h[0] + dd * 1e-6
        votes += n % 2
    return votes >= 2
for c in A["applied"]:
    mp = Vector(c["mount_point"]); dn = Vector(c["direction_into_minus_piece"]).normalized(); no = -dn
    u = no.cross(Vector((1, 0, 0)) if abs(no.x) < 0.9 else Vector((0, 1, 0))).normalized(); v = no.cross(u)
    zs = np.linspace(-(c["socket_depth"]), 0.004, 6); pts = [mp + no * z + (u * math.cos(t) + v * math.sin(t)) * c["socket_radius"] for z in zs for t in np.linspace(0, 2 * math.pi, 16, endpoint=False)]
    dmin = min(extree.find_nearest(p)[3] for p in pts)
    # peg surface must lie inside the mate (minus piece) or the bearer; no other piece may contain it
    peg_pts = [mp + no * z + (u * math.cos(t) + v * math.sin(t)) * c["peg_radius"] for z in np.linspace(-c["peg_length"], 0.003, 4) for t in np.linspace(0, 2 * math.pi, 12, endpoint=False)]
    stray = 0
    for n in order:
        if n in (c["plus_piece"], c["minus_piece"]): continue
        lo = np.array([min(v.co[i] for v in bpy.data.objects[n].data.vertices) for i in range(3)]) - 0.01; hi = np.array([max(v.co[i] for v in bpy.data.objects[n].data.vertices) for i in range(3)]) + 0.01
        for p in peg_pts + pts:
            if np.all(np.array(p) > lo) and np.all(np.array(p) < hi) and inside(trees[n], p): stray += 1
    row = dict(pair=[c["plus_piece"], c["minus_piece"]], min_distance_to_exterior_mm=round(dmin * 1000, 2), points_inside_other_pieces=stray); res["connectors"].append(row)
    if dmin < 0.004: res["problems"].append(f"{row['pair']}: connector within {dmin*1000:.1f} mm of the exterior (exposed risk)")
    if stray: res["problems"].append(f"{row['pair']}: {stray} connector points lie inside unrelated pieces")
# per-piece connector spacing
per = {}
for c in A["applied"]:
    mp = np.array(c["mount_point"]); per.setdefault(c["plus_piece"], []).append((mp, c)); per.setdefault(c["minus_piece"], []).append((mp, c))
gap = 9.0
for n, L_ in per.items():
    for i in range(len(L_)):
        for j in range(i + 1, len(L_)):
            gap = min(gap, float(np.linalg.norm(L_[i][0] - L_[j][0])) - L_[i][1]["socket_radius"] - L_[j][1]["socket_radius"])
res["min_gap_between_connectors_in_same_piece_mm"] = round(gap * 1000, 2)
if gap < 0.003: res["problems"].append("two connectors in one piece closer than 3 mm")
# assembly manual: Kahn order over the install graph, connectors by step, markers where no connector exists
done = []; remaining = dict(G); 
while remaining:
    ready = [k for k, v in remaining.items() if all(r in done for r in v["req"])]
    if not ready: res["problems"].append("install graph has a cycle"); break
    for k in sorted(ready, key=order.index): done.append(k); del remaining[k]
bcache = {n: np.array([tuple(v.co) for v in bpy.data.objects[n].data.vertices]) for n in order}
steps = []
for i, n in enumerate(done):
    mine = [c for c in A["applied"] if n in (c["plus_piece"], c["minus_piece"]) and (c["plus_piece"] if c["minus_piece"] == n else c["minus_piece"]) in done[:i]]
    conns = [dict(with_piece=(c["plus_piece"] if c["minus_piece"] == n else c["minus_piece"]), role="peg" if c["plus_piece"] == n else "socket", position=c["mount_point"], insertion_direction=c["direction_into_minus_piece"] if c["plus_piece"] == n else [-x for x in c["direction_into_minus_piece"]], peg_radius=c["peg_radius"], peg_length=c["peg_length"]) for c in mine]
    marker = None
    if G[n]["req"] and not mine:
        H = G[n]["req"][0]; a, b = bcache[n], bcache[H]; sub = a[::max(1, len(a) // 3000)]; sb = b[::max(1, len(b) // 3000)]
        dd = np.linalg.norm(sub[:, None] - sb[None], axis=2).min(1); near = sub[dd < 0.004]
        if len(near): cen = near.mean(0); dr = cen - b.mean(0); dr /= np.linalg.norm(dr); marker = dict(kind="invisible_snapping_marker", parent=H, position=[round(float(x), 5) for x in cen], direction_towards_parent=[round(float(-x), 5) for x in dr], contact_points=int(len(near)))
        else: marker = dict(kind="invisible_snapping_marker", parent=H, position=None, note="no contact within 4 mm")
    steps.append(dict(step=i + 1, piece=n, requires=G[n]["req"], connectors=conns, marker=marker, paint_exclusions="connector and cut-cap faces use material INT_graphite (unpaintable); only the kit material counts for painting completion"))
json.dump(dict(steps=steps, skipped_connectors=A["skipped"]), open(os.path.join(d, "assembly_manual.json"), "w"), indent=1)
res["markers"] = [s["piece"] for s in steps if s["marker"]]; res["pieces_without_connector_or_marker"] = [s["piece"] for s in steps if s["requires"] and not s["connectors"] and not s["marker"]]
res["all_ok"] = not res["problems"]
json.dump(res, open(os.path.join(d, "validation_connectors.json"), "w"), indent=1)
print("VALIDCONN ok", res["all_ok"], "problems", res["problems"][:8], "markers", res["markers"], "min gap mm", res["min_gap_between_connectors_in_same_piece_mm"], "min exterior dist mm", min(c["min_distance_to_exterior_mm"] for c in res["connectors"]))
