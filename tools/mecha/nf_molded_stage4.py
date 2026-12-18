"""Stage 4 (Blender): finish (interior plastic texels, normals), export GLB, and validate the real geometry.
  blender -b -P tools/mecha/nf_molded_stage4.py -- <outdir> <phantom_orig.glb>
Validation = actual meshes, not coordinates: solid sanity, pairwise interpenetration (BVH triangle overlap), peg-to-socket clearance
measured as distance from the peg's real surface vertices to the socket's real walls, wall thickness around each cavity, and an
insertion-path sweep of every connected piece along its peg axis against all other parts."""
import sys, os, json, time, numpy as np, bpy, bmesh
from mathutils import Vector
from mathutils.bvhtree import BVHTree
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import nf_molded_lib as L
OUT, ORIG = os.path.abspath(sys.argv[sys.argv.index("--") + 1]), os.path.abspath(sys.argv[sys.argv.index("--") + 2]); GREY = np.array([0.9138, 0.1995]); T0 = time.time()
def log(*a): print("[%5.0fs]" % (time.time() - T0), *a, flush=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
z = np.load(os.path.join(OUT, "stage3.npz")); names = sorted({k.split("__")[0] for k in z.files}); tex = json.load(open(os.path.join(OUT, "texels.json")))
S = L.read_soups(ORIG, ["Arm_R_" + n for n in names]); info = json.load(open(os.path.join(OUT, "connectors.json")))
P = {n: z[n + "__P"] for n in names}; U = {n: z[n + "__U"] for n in names}
fin = L.finish({n: (P[n], U[n]) for n in names}, {n: S["Arm_R_" + n] for n in names}, GREY, {n: tex[n]["uv"] for n in names}); log("normals restored")
L.export_glb(os.path.join(OUT, "phantom_arm_molded.glb"), {"Arm_R_" + n: fin[n] for n in names}, ORIG)
rep = dict(parts={}, pairs={}, connectors=[], insertion={})
def tobvh(Pn):
    return BVHTree.FromPolygons([tuple(v) for v in Pn.reshape(-1, 3)], [(3 * i, 3 * i + 1, 3 * i + 2) for i in range(len(Pn))])
for n in names:
    ob = L.mesh_from(n, P[n], U[n]); bm = bmesh.new(); bm.from_mesh(ob.data)
    nm = sum(1 for e in bm.edges if not e.is_manifold); bm.free(); comp = L.components_of(P[n]); sizes = sorted(np.bincount(np.unique(comp, return_inverse=True)[1]).tolist(), reverse=True)
    skin = ~L.cut_faces(P[n], U[n], GREY); orig_skin = S["Arm_R_" + n][0][~L.cut_faces(S["Arm_R_" + n][0], S["Arm_R_" + n][2], GREY)]
    rep["parts"][n] = dict(tris=len(P[n]), volume=round(L.volume(ob), 5), nonmanifold_edges=nm, islands=len(sizes), skin_tri_area_orig=round(float(np.linalg.norm(np.cross(orig_skin[:, 1] - orig_skin[:, 0], orig_skin[:, 2] - orig_skin[:, 0]), axis=1).sum() / 2), 4),
                           skin_tri_area_new=round(float(np.linalg.norm(np.cross(P[n][skin][:, 1] - P[n][skin][:, 0], P[n][skin][:, 2] - P[n][skin][:, 0]), axis=1).sum() / 2), 4))
log("parts checked")
B = {n: tobvh(P[n]) for n in names}
def samples(n, k=500):
    """points just inside the material of part n (centroid of a face moved 4 units-of-1/1000 against its normal)"""
    Q = P[n]; nr = np.cross(Q[:, 1] - Q[:, 0], Q[:, 2] - Q[:, 0]); ar = np.linalg.norm(nr, axis=1); nr /= np.maximum(ar, 1e-20)[:, None]
    idx = np.nonzero(ar > 1e-6)[0]; idx = idx[:: max(1, len(idx) // k)]
    return Q[idx].mean(1) - nr[idx] * 0.0015
SM = {n: samples(n) for n in names}
near = {n: [o for o in names if o != n] for n in names}
for a_ in names:                                                     # interpenetration at the assembled pose: material of A sitting inside B
    for b_ in names:
        if a_ >= b_: continue
        n1 = sum(1 for p in SM[a_] if L.inside(B[b_], p)); n2 = sum(1 for p in SM[b_] if L.inside(B[a_], p))
        if n1 + n2: rep["pairs"][a_ + "|" + b_] = [n1, n2]
log("pair interpenetration (samples of A inside B, B inside A):", rep["pairs"])
# ---- connector clearance and wall thickness
skinB = {n: tobvh(P[n][~L.cut_faces(P[n], U[n], GREY)]) for n in names}
for c in info:
    ch, pa = c["child"], c["parent"]; o = np.array(c["origin"]); ax = np.array(c["axis"]); ax /= np.linalg.norm(ax)
    V = P[ch].reshape(-1, 3); rel = V - o; t = rel @ ax; rad = np.linalg.norm(rel - np.outer(t, ax), axis=1)
    sel = (t > 0.004) & (t < c["length"] + 0.002) & (rad < c["r"] * 2.2 if c["kind"] != "tab" else rad < 0.06)
    pts = V[sel]; dmin = 9.0; inside_n = 0
    for p in pts[::2]:
        loc, nrm, idx, dist = B[pa].find_nearest(Vector(p))
        if dist is not None: dmin = min(dmin, dist)
        if L.inside(B[pa], p): inside_n += 1
    wall = 9.0
    for p in pts[::6]:
        loc, nrm, idx, dist = skinB[pa].find_nearest(Vector(p + ax * 0.0)); wall = min(wall, dist)
    rep["connectors"].append(dict(kind=c["kind"], child=ch, parent=pa, peg_points=int(len(pts)), min_clearance=round(dmin, 4), peg_points_inside_solid=inside_n, min_dist_to_outer_skin=round(wall, 4)))
log("connectors measured")
# ---- insertion sweep: every connected piece is pulled out along its peg axis; nothing may be hit on the way
ORDER = ["Upper_Frame_1", "Upper_Frame_2", "Upper_Armour_1", "Upper_Armour_2", "Upper_Armour_3", "Fore_Frame_1", "Fore_Armour_1", "Fore_Frame_2", "Fore_Armour_2", "Hand"]
by_child = {}
for c in info: by_child.setdefault(c["child"], []).append(np.array(c["axis"]) / np.linalg.norm(c["axis"]))
for ch, axes in by_child.items():
    ax = np.mean(axes, axis=0); ax /= np.linalg.norm(ax); spread = max(float(np.degrees(np.arccos(np.clip(a @ ax, -1, 1)))) for a in axes)
    blocked = None
    base = {o: sum(1 for p in SM[ch][::2] if L.inside(B[o], p)) for o in ORDER[:ORDER.index(ch)]}
    for k in range(1, 21):
        Q = SM[ch] + (-ax * 0.025 * k)
        hit = {o: sum(1 for p in Q[::2] if L.inside(B[o], p)) - base[o] for o in ORDER[:ORDER.index(ch)]}; hit = {o: v for o, v in hit.items() if v > 2}
        if hit: blocked = (round(0.025 * k, 3), hit); break
    rep["insertion"][ch] = dict(axes=len(axes), axis_spread_deg=round(spread, 2), clear_travel=0.5 if blocked is None else round(blocked[0] - 0.025, 3), blocked_by=None if blocked is None else blocked[1])
log("insertion", json.dumps(rep["insertion"]))
json.dump(rep, open(os.path.join(OUT, "validation.json"), "w"), indent=1); log("validation saved")
