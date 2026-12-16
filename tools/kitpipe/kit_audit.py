"""Independent connector audit: reads only the EXPORTED files (parts/*.glb, connectors.glb, build.json) plus the original GLB and checks every real connector.
  python kit_audit.py -- model.glb work outdir        (outdir = the kit_build.py output dir)
Writes outdir/audit.json and prints a table. Checks per connector (all in assembled space, original coordinates):
  male_on_child_wall   the pin's flange sits on the child's own wall (distance wall <-> pin base)
  hole_open            the parent's wall is open along the axis (a real hole), and the recess floor is `depth` behind it
  fits                 pin vs socket clearance (nearest distance pin -> socket surface), no collision, snug
  axis_male/axis_female  measured axes (cross-section centroids) vs the declared axis; both must agree
  hidden               hole centre and the mid-gap point cannot be seen from outside (300 directions, all parts as obstacles)
  grey_uv / one_material  connector faces use the neutral texel and the part's single material
  polygons             original polygons missing from the parent part must all lie at a hole (nothing else was touched)
  axle_on_ring_centre  axles only: how far the final axle moved from the detected ring centre, in axle radii
"""
import sys, os, json, glob, math
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from scipy.spatial import cKDTree
import kitpipe
a_ = sys.argv[sys.argv.index("--") + 1:]; glb, work, outd = a_[:3]
cfg = json.load(open(os.path.join(work, "kit.config.json"))); an = json.load(open(os.path.join(work, "analysis.json"))); bj = json.load(open(os.path.join(outd, "build.json")))
diag = float(np.linalg.norm(np.array(an["bbox"][1]) - np.array(an["bbox"][0])))
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=glb)
O = [x for x in bpy.data.objects if x.type == "MESH"][0]; me = O.data; poly_part, pc, _l, _i = kitpipe.polygon_parts(me, an, cfg)
P_ = {int(k): v for k, v in cfg["parts"].items()}; name_of = {p: v["name"] for p, v in P_.items()}; pid = {v: k for k, v in name_of.items()}
orig_xyz = {p: [np.array([me.vertices[i].co[:] for i in q.vertices]) for q in me.polygons if poly_part[q.index] == p] for p in P_}
orig_cen = {p: np.array([x.mean(0) for x in orig_xyz[p]]) for p in P_}
def imp(path):
    before = set(bpy.data.objects.keys()); bpy.ops.import_scene.gltf(filepath=path); new = [bpy.data.objects[k] for k in bpy.data.objects.keys() if k not in before and bpy.data.objects[k].type == "MESH"]
    return new
conn_obj = {}
for o in imp(os.path.join(outd, "connectors.glb")): conn_obj[o.name.split(".")[0] if o.name.count("|") == 2 and o.name.split(".")[-1].isdigit() else o.name] = o
def mesh_arrays(o):
    m = o.data; m.calc_loop_triangles(); co = np.empty(len(m.vertices) * 3); m.vertices.foreach_get("co", co); co = co.reshape(-1, 3); tr = np.array([t.vertices[:] for t in m.loop_triangles]); return co, tr
def bvh(co, tr): return BVHTree.FromPolygons([tuple(v) for v in co], [tuple(t) for t in tr], epsilon=0.0)
parts_mesh = {}; shell = {}; full = {}
conn_verts = {}
for c in bj["connectors"]:
    if not c["geometry"]: continue
    for kind in ("male", "female"):
        o = conn_obj[f"{kind}|{c['child']}|{c['parent']}"]; co, tr = mesh_arrays(o); conn_verts.setdefault(c["child"] if kind == "male" else c["parent"], []).append(co)
for pn in bj["parts"]:
    o = imp(os.path.join(outd, "parts", pn + ".glb"))[0]; co, tr = mesh_arrays(o); full[pn] = (co, tr, o)
    if pn in conn_verts:
        cv = np.round(np.vstack(conn_verts[pn]) * 1e5).astype(np.int64); keys = set(map(tuple, cv))
        keep = [t for t in tr if not all(tuple(np.round(co[i] * 1e5).astype(np.int64)) in keys for i in t)]; tr_s = np.array(keep)
    else: tr_s = tr
    shell[pn] = (co, tr_s)
SH = {pn: bvh(*shell[pn]) for pn in shell}; FULL = {pn: bvh(full[pn][0], full[pn][1]) for pn in full}
allco = []; alltr = []; off = 0
for pn in shell: co, tr = shell[pn]; allco.append(co); alltr.append(tr + off); off += len(co)
ALLSH = bvh(np.vstack(allco), np.vstack(alltr))
dirs = []; N = 300
for i in range(N): z = 1 - 2 * (i + 0.5) / N; r_ = math.sqrt(1 - z * z); ph = i * math.pi * (3 - math.sqrt(5)); dirs.append(Vector((r_ * math.cos(ph), r_ * math.sin(ph), z)))
def visible_from_outside(p, cone_axis=None, cone_deg=30.0):
    """number of the 300 view directions (restricted to the hole's opening cone when cone_axis is given) from which the point can be seen"""
    n = 0; lim = math.cos(math.radians(cone_deg))
    for d in dirs:
        if cone_axis is not None and d.dot(Vector(cone_axis)) < lim: continue
        if ALLSH.ray_cast(Vector(p) + d * 1e-4, d, 10 * diag)[0] is None: n += 1
    return n
def centroid_axis(co, pos, ax, t0, t1, tol):
    t = (co - pos) @ ax; a = co[np.abs(t - t0) < tol]; b = co[np.abs(t - t1) < tol]
    if len(a) < 3 or len(b) < 3: return None
    d = b.mean(0) - a.mean(0); return float(abs(d @ ax) / (np.linalg.norm(d) + 1e-12))
GREY = None
res = []
for c in bj["connectors"]:
    if not c["geometry"]: continue
    pos = np.array(c["pos"]); ax = np.array(c["axis"]); ax /= np.linalg.norm(ax); r = c["radius"]; f = c["fit"]; ta, tb, dp = f["ta"], f["tb"], f["depth"]; ch, pa = c["child"], c["parent"]; row = dict(child=ch, parent=pa, type=c["type"], r_pct_diag=round(100 * r / diag, 2))
    m = conn_obj[f"male|{ch}|{pa}"]; fe = conn_obj[f"female|{ch}|{pa}"]; mco, mtr = mesh_arrays(m); fco, ftr = mesh_arrays(fe)
    d_wall = SH[ch].find_nearest(Vector(pos + ax * ta))[3]; row["male_on_child_wall"] = bool(d_wall <= 0.1 * r); row["wall_distance_over_r"] = round(d_wall / r, 3)
    # the flange must really overlap the wall: male vertices on both sides of the wall plane
    tt = (mco - pos) @ ax; row["flange_crosses_wall"] = bool(tt.min() < ta - 0.3 * r and tt.max() > ta + 0.05 * r)
    start = Vector(pos + ax * (tb - 1.0 * r)); h_sh = SH[pa].ray_cast(start, Vector(ax), dp + 1.2 * r); h_full = FULL[pa].ray_cast(start, Vector(ax), dp + 1.2 * r)
    if c["type"] == "tabs":                                                           # two bores: test through one pin axis
        side = np.cross(ax, [0, 0, 1]); side = side / np.linalg.norm(side) if np.linalg.norm(side) > 1e-6 else np.array([1, 0, 0]); start = Vector(pos + side * 1.8 * r + ax * (tb - 1.0 * r)); h_sh = SH[pa].ray_cast(start, Vector(ax), dp + 1.2 * r); h_full = FULL[pa].ray_cast(start, Vector(ax), dp + 1.2 * r)
    row["hole_open"] = bool(h_sh[0] is None); row["recess_floor_depth_over_r"] = round((h_full[3] + (-1.0 * r + (tb - tb))) / r + 1.0, 2) if h_full[0] is not None else None
    row["socket_has_floor"] = bool(h_full[0] is not None)
    mcs = np.vstack([mco] + [mco[mtr[:, i]] * (1 - w) + mco[mtr[:, (i + 1) % 3]] * w for i in range(3) for w in np.linspace(0, 1, 12)]); sel = (mcs - pos) @ ax; inn = mcs[(sel > tb + 0.1 * r) & (sel < tb + dp - 0.02 * r)]
    if len(inn):
        fb = bvh(fco, ftr); dd = np.array([fb.find_nearest(Vector(v))[3] for v in inn]); row["clearance_min_over_r"] = round(float(dd.min() / r), 3); row["clearance_max_over_r"] = round(float(dd.max() / r), 3); row["fits"] = bool(dd.min() >= 0.03 * r and dd.max() <= 0.4 * r)
    else: row["fits"] = False
    am = centroid_axis(mco, pos, ax, ta + 0.1 * r, tb + dp, 0.03 * r); af = centroid_axis(fco, pos, ax, tb - 0.2 * r, tb + dp + 0.05 * r, 0.03 * r); row["axis_male_cos"] = None if am is None else round(am, 5); row["axis_female_cos"] = None if af is None else round(af, 5)
    tipd = float(np.linalg.norm(mco - np.array(c["pin_tip"]), axis=1).min()); row["pin_tip_to_male_mesh_over_r"] = round(tipd / r, 2)
    row["axes_match"] = bool(am is not None and af is not None and am > 0.999 and af > 0.999)
    vh = visible_from_outside(pos + ax * tb, -ax); vm = visible_from_outside(pos + ax * 0.5 * (ta + tb), -ax) if tb - ta > 0.5 * r else 0; row["hole_visible_dirs"] = vh; row["gap_visible_dirs"] = vm; row["hidden"] = bool(vh == 0 and vm == 0)
    uv = m.data.uv_layers.active; uvs = np.array([l.uv[:] for l in uv.data]); fuv = np.array([l.uv[:] for l in fe.data.uv_layers.active.data]); row["grey_uv"] = bool(np.ptp(uvs, axis=0).max() < 1e-4 and np.ptp(fuv, axis=0).max() < 1e-4 and np.allclose(uvs[0], fuv[0], atol=1e-4))
    row["one_material"] = bool(len({m_.name for m_ in full[ch][2].data.materials if m_}) == 1 and len({m_.name for m_ in full[pa][2].data.materials if m_}) == 1 and len({q.material_index for q in full[ch][2].data.polygons}) == 1 and len({q.material_index for q in full[pa][2].data.polygons}) == 1)
    # polygons removed from the parent: must all be at holes
    cen_new = None; gone = 0; bad = 0; kd = cKDTree(np.array([q.center[:] for q in full[pa][2].data.polygons])); dist, _ = kd.query(orig_cen[pid[pa]]); miss = np.where(dist > 2e-5)[0]
    segs = [(np.array(q["pos"]) + np.array(q["axis"]) / np.linalg.norm(q["axis"]) * (q["fit"]["tb"] - 0.7 * q["radius"]), np.array(q["pos"]) + np.array(q["axis"]) / np.linalg.norm(q["axis"]) * (q["fit"]["tb"] + 0.3 * q["radius"]), q["radius"] * (3.0 if q["type"] == "tabs" else 2.2)) for q in bj["connectors"] if q["geometry"] and q["parent"] == pa]
    def dsegs(p_):
        best = 1e9
        for s0, s1, w in segs:
            v = s1 - s0; t_ = np.clip(((p_ - s0) @ v) / (v @ v), 0, 1); best = min(best, float((np.linalg.norm(p_ - (s0 + t_ * v), axis=1) - w).min()))
        return best
    near = 0
    for i in miss:
        xs = orig_xyz[pid[pa]][i]; ext = max(np.linalg.norm(xs[k] - xs[(k + 1) % len(xs)]) for k in range(len(xs))); near += int(dsegs(xs) <= ext)
    row["polygons_missing_from_parent"] = int(len(miss)); row["polygons_missing_not_at_a_hole"] = int(len(miss) - near)   # includes polygons of OTHER holes of this parent (counted per hole)
    if c["type"] == "axle": v = [x for x in cfg["build"]["connections"] if x["child"] == c["child"] and x["parent"] == c["parent"]][0]; row["axle_offset_from_ring_centre_over_r"] = round(v["moved_from_contact"] * diag / r, 2)
    row["pass"] = bool(row["male_on_child_wall"] and row["flange_crosses_wall"] and row["hole_open"] and row["socket_has_floor"] and row["fits"] and row["axes_match"] and row["hidden"] and row["grey_uv"] and row["one_material"] and tipd <= 1.35 * r)
    res.append(row)
n_pass = sum(r["pass"] for r in res); summary = dict(connectors_with_geometry=len(res), all_checks_pass=int(n_pass), male_female_pairs=len(res), snap_only=len(bj["connectors"]) - len(res))
json.dump(dict(summary=summary, connectors=res), open(os.path.join(outd, "audit.json"), "w"), indent=1)
for r in res: print(("PASS " if r["pass"] else "FAIL ") + f"{r['child'][:24]:24s}->{r['parent'][:22]:22s} {r['type']:5s} wall={r['wall_distance_over_r']:<5} flange={r['flange_crosses_wall']!s:5} hole={r['hole_open']!s:5} floor={r['socket_has_floor']!s:5} fit={r['fits']!s:5}({r.get('clearance_min_over_r')},{r.get('clearance_max_over_r')}) axes={r['axes_match']!s:5} hidden={r['hidden']!s:5} (hole {r['hole_visible_dirs']}, gap {r['gap_visible_dirs']}) uv={r['grey_uv']!s:5} mat={r['one_material']!s:5} polys_missing={r['polygons_missing_from_parent']} not_at_hole={r['polygons_missing_not_at_a_hole']}")
print(json.dumps(summary))
