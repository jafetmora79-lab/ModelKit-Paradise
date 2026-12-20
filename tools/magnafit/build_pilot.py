"""MagnaFit pilot builder. blender -b -P tools/magnafit/build_pilot.py -- <recipe.json> <outdir>
Reuses the ORIGINAL shells untouched; groups them into components, caps open mouths, recentres each part on its own origin
(origin = rest transform), computes contact markers and connection metadata, validates and exports."""
import sys, os, json, math
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE); sys.path.insert(0, os.path.join(HERE, "..", "v2"))
import mlib as M, bpy, bmesh, numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
import v2lib as V
recipe_path, out = sys.argv[sys.argv.index("--")+1:][:2]
os.makedirs(out, exist_ok=True)
R = json.load(open(recipe_path))
o = M.load_master(R["master"]); isl = M.welded_islands(o) if any("shells" in c for c in R["components"].values()) else []
px, w, h = M.texture_px(o)
me0 = o.data
if R.get("rim_flatten"):      # fused masters: planar cut rims (REPAIR class), see tools/magnafit/fused/rimflat.py
    sys.path.insert(0, os.path.join(HERE, "fused")); import rimflat
    _rf = rimflat.flatten(me0, np.load(R["rim_flatten"])); print("RIM_FLATTEN moved", _rf.get("_moved_vertices"))
else: _rf = None
loopnorm0 = np.array([c.vector[:] for c in me0.corner_normals]) if len(me0.corner_normals) else None
comps = {}; report = {"components": {}, "connections": {}}
_CL = {}
def cfaces(c):
    """faces of a component: explicit face partition (fused masters, <recipe 'faces_npy'> + 'idx') or the union of master shells"""
    if "faces_npy" in c:
        if c["faces_npy"] not in _CL: _CL[c["faces_npy"]] = np.load(c["faces_npy"])
        return np.nonzero(_CL[c["faces_npy"]] == c["idx"])[0].tolist()
    return sorted(fi for s in c["shells"] for fi in isl[s])

def tint(rgb):
    r, g, b = [x/255.0 for x in rgb]; l = (r+g+b)/3
    k = float(R.get('int_shade', 1.0))        # interior plastic is moulded darker than the painted exterior
    return (min(1, (r*0.8+l*0.2)*1.05*k), min(1, (g*0.8+l*0.2)*1.05*k), min(1, (b*0.8+l*0.2)*1.05*k), 1)

for name, c in R["components"].items():
    faces = cfaces(c)
    ob = M.extract(o, faces, name)
    # sanity: grouped shells must touch the first one (no floating geometry)
    gap = []
    if "shells" in c and len(c["shells"]) > 1:
        a = M.extract(o, isl[c["shells"][0]], "_a"); a.data.calc_loop_triangles(); ba = BVHTree.FromPolygons([v.co.copy() for v in a.data.vertices], [tuple(t.vertices) for t in a.data.loop_triangles])
        for s in c["shells"][1:]:
            vs = [me0.vertices[i].co for fi in isl[s] for i in me0.polygons[fi].vertices]
            gap.append(round(min(ba.find_nearest(v)[3] for v in vs), 5))
        bpy.data.objects.remove(a)
    # interior plastic colour = area-weighted mean exterior texel colour of the component
    st = M.island_stats(o, faces, px, w, h)
    mat = bpy.data.materials.new("INT_" + name); mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]; col = tint(st["rgb"])
    bsdf.inputs["Base Color"].default_value = col; bsdf.inputs["Roughness"].default_value = 0.55
    mat.diffuse_color = col
    ob.data.materials.append(mat)
    n_ext = len(ob.data.polygons)
    _w = M.welded_copy(ob); q0 = V.qc(_w, name); bpy.data.objects.remove(_w)
    base = dict(open=q0['open_boundary_edges'], nm=q0['non_manifold_edges'], si=q0['self_intersecting_tri_pairs'])
    if hasattr(M.cap_loops_flat, 'rough'): M.cap_loops_flat.rough.clear()
    capped, newf, skipped = (M.cap_loops_flat(ob, mat_index=1) if R.get('cap_mode') == 'flat' else M.cap_loops(ob, mat_index=1, **R.get('cap_opts', {}).get(name, R.get('cap_opts', {}).get('default', {}))))
    # recentre: origin at bbox centre = the exact stored rest transform
    co = np.array([v.co[:] for v in ob.data.vertices]); ctr = (co.max(0)+co.min(0))/2
    ob.data.transform(__import__("mathutils").Matrix.Translation(-Vector(ctr)))
    ob.location = Vector(ctr)
    comps[name] = ob
    report["components"][name] = dict(shells=c.get("shells", []), cat=c["cat"], exterior_faces=n_ext, cap_faces=len(ob.data.polygons)-n_ext,
                                      base=base, loops_capped=capped, tiny_loops_left=len(skipped), rim_rough=list(getattr(M.cap_loops_flat, 'rough', [])), group_gap_mm=[round(g*1000, 2) for g in gap], rgb=st["rgb"])
bpy.context.view_layer.update()
_used = set(fi for c in R["components"].values() for fi in cfaces(c)); _rest_faces = [i for i in range(len(me0.polygons)) if i not in _used]
if _rest_faces:
    rest = M.extract(o, _rest_faces, "context_rest"); rest.hide_render = True

# ------------------------------------------------------------- QC (technical)
def normals_dot(name, shells):
    me = comps[name].data; faces = cfaces(shells)
    na = np.array([me0.corner_normals[l].vector[:] for fi in faces for l in me0.polygons[fi].loop_indices])
    nb = np.array([me.corner_normals[l].vector[:] for p in me.polygons if p.material_index == 0 for l in p.loop_indices])
    return float((na*nb).sum(1).mean()) if len(na) == len(nb) else -1.0
def exterior_check(name, shells):
    """every master face of the component must exist in the part, matched by face centre (tolerance 2e-5 of the model size, replaces exact 1e-4 rounding keys that
    mis-reported a few faces on rounding boundaries); UVs compared on the matched faces"""
    ob = comps[name]; me = ob.data
    faces = cfaces(shells); loc = Vector(ob.location)
    a_m = sum(me0.polygons[fi].area for fi in faces); a_c = sum(p.area for p in me.polygons if p.material_index == 0)
    uv0 = me0.uv_layers.active.data; uv1 = me.uv_layers.active.data
    ext = [p for p in me.polygons if p.material_index == 0]
    kd = __import__("mathutils").kdtree.KDTree(len(ext))
    for j, p in enumerate(ext): kd.insert(p.center + loc, j)
    kd.balance(); xs = [v.co for v in me0.vertices]; tol = 2e-5 * float((Vector((max(v.x for v in xs), max(v.y for v in xs), max(v.z for v in xs))) - Vector((min(v.x for v in xs), min(v.y for v in xs), min(v.z for v in xs)))).length)
    dmax = 0.0; missing = 0
    for fi in faces:
        p0 = me0.polygons[fi]; co, j, d = kd.find(p0.center)
        if d > tol: missing += 1; continue
        p1 = ext[j]; u0 = sum((uv0[l].uv for l in p0.loop_indices), Vector((0, 0))) / len(p0.loop_indices); u1 = sum((uv1[l].uv for l in p1.loop_indices), Vector((0, 0))) / len(p1.loop_indices)
        dmax = max(dmax, (u1 - u0).length)
    return dict(missing_faces=missing, area_master=round(a_m, 6), area_component=round(a_c, 6), uv_max_diff=dmax)
for name, c in R["components"].items():
    _w = M.welded_copy(comps[name]); q = V.qc(_w, name); bpy.data.objects.remove(_w)
    q.update(exterior_check(name, c))
    q["welded_shells"] = len(M.welded_islands(comps[name]))
    q.update(normals_dot=normals_dot(name, c))
    report["components"][name]["qc"] = {k: q[k] for k in ("open_boundary_edges", "non_manifold_edges", "welded_shells", "zero_area_faces", "self_intersecting_tri_pairs", "uv_stretch_faces_gt4x", "area_master", "area_component", "uv_max_diff", "missing_faces", "normals_dot")}

# ------------------------------------------------------------- connections: contact markers
def world_verts(ob): return [ob.matrix_world @ v.co for v in ob.data.vertices]
def tree(ob):
    me = ob.data; me.calc_loop_triangles(); W = [ob.matrix_world @ v.co for v in me.vertices]
    return BVHTree.FromPolygons(W, [tuple(t.vertices) for t in me.loop_triangles])
meta = {"master": R["master"], "roots": R.get("roots", []), "units_note": "Blender Z-up coordinates; Godot side converts (x,y,z)->(x,z,-y)", "components": {}, "connections": []}
for name, ob in comps.items():
    meta["components"][name] = {"rest_location": [round(x, 6) for x in ob.location], "rest_rotation": [0, 0, 0], "category": R["components"][name]["cat"]}
for a, b in R["connections"]:
    A, B = comps[a], comps[b]; tB = tree(B)
    ext_idx = sorted({i for p in A.data.polygons if p.material_index == 0 for i in p.vertices})
    wv = [A.matrix_world @ A.data.vertices[i].co for i in ext_idx]
    near = [(tB.find_nearest(v), v) for v in wv]
    contact = [v for (nr, v) in near if nr[3] is not None and nr[3] < 0.002]
    gapmin = min(nr[3] for nr, v in near)
    if contact:
        P = np.array([v[:] for v in contact]); ctr = P.mean(0); size = float(np.linalg.norm(P.max(0)-P.min(0)))
        # snap to a real surface point of A
        k = int(np.argmin(np.linalg.norm(np.array([v[:] for v in wv])-ctr, axis=1))); pA = wv[k]
    else:
        k = int(np.argmin([nr[3] for nr, v in near])); pA = wv[k]; size = 0.0
    nrB, _, _, dB = tB.find_nearest(pA); pB = nrB
    cA = np.mean(np.array([v[:] for v in wv]), axis=0)
    pull = Vector(cA) - pA
    if pull.length < 1e-6: pull = Vector((0, 0, 1))
    pull.normalize()
    scale = max(size, 0.01)
    cid = "%s__%s" % (a, b)
    meta["connections"].append({
        "id": cid, "part": a, "target": b, "type": "magnetic",
        "local_source": [round(x, 6) for x in (A.matrix_world.inverted() @ pA)],
        "local_target": [round(x, 6) for x in (B.matrix_world.inverted() @ pA)],   # seat point: where A's marker sits in B's space at rest (zero error when seated)
        "contact_point_on_target": [round(x, 6) for x in (B.matrix_world.inverted() @ pB)],
        "approach_axis": [round(-x, 4) for x in pull],
        "connection_scale": round(scale, 4),
        "position_tolerance_ratio": 0.07, "rotation_tolerance_deg": 12, "snap_duration": 0.14,
        "requires": [b], "contact_marking": bool(scale >= 0.03)})
    report["connections"][cid] = dict(contact_verts=len(contact), nearest_gap_mm=round(gapmin*1000, 2), contact_size_mm=round(size*1000, 1))

# ------------------------------------------------------------- save
report["rim_flatten"] = _rf
json.dump(report, open(os.path.join(out, "qc.json"), "w"), indent=1)
json.dump(meta, open(os.path.join(out, "kit_meta.json"), "w"), indent=1)
for n, ob in comps.items(): ob.select_set(True)
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(out, "pilot.blend"))
print("DONE", len(comps))
for n, r in report["components"].items():
    print(n, "ext", r["exterior_faces"], "cap", r["cap_faces"], "loops", r["loops_capped"], "gap", r["group_gap_mm"], "open", r["base"]["open"], "->", r["qc"]["open_boundary_edges"], "nm", r["base"]["nm"], "->", r["qc"]["non_manifold_edges"], "shells", len(r["shells"]), "->", r["qc"]["welded_shells"], "si", r["base"]["si"], "->", r["qc"]["self_intersecting_tri_pairs"], "uvd", round(r["qc"]["uv_max_diff"], 6), "missing", r["qc"]["missing_faces"], "ndot", round(r["qc"]["normals_dot"], 5), "areaΔ", round(r["qc"]["area_component"]-r["qc"]["area_master"], 7))
for cid, r in report["connections"].items(): print(cid, r)
