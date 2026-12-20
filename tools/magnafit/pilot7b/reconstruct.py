"""blender -b -P reconstruct.py -- <legacy glb> <albedo> <out.glb> <part> [thickness_frac]
Selective boundary reconstruction of ONE legacy part (pilot, 7B):
  1 weld, drop the old jagged cut surface (zero-area-UV faces); the original exterior skin is untouched
  2 clean the rim: morphological opening (removes needles/tongues), ear removal, small islands, hole fill
  3 smooth the rim curve and project it back onto the original skin
  4 manufacture the inside: constant-thickness inward shell, rim lip bevel, neutral plastic material
metrics written next to the glb (<out>.json)."""
import sys, os, json, math, bpy, bmesh
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
sys.path.insert(0, os.path.dirname(__file__))
glb, albedo, out, part = sys.argv[sys.argv.index("--") + 1:][:4]
tfrac = float(sys.argv[sys.argv.index("--") + 5]) if len(sys.argv) > sys.argv.index("--") + 5 else 0.022
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=glb)
src = [o for o in bpy.data.objects if o.type == 'MESH' and o.name.split(".")[0] == part][0]
diag = src.dimensions.length; metrics = {"part": part, "diag": round(diag, 4)}

def uv_cut(f, uv):
    us = [l[uv].uv for l in f.loops]
    return max(max(u.x for u in us) - min(u.x for u in us), max(u.y for u in us) - min(u.y for u in us)) < 2e-4

bm = bmesh.new(); bm.from_mesh(src.data); bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
uv = bm.loops.layers.uv.active; total_faces = len(bm.faces)
cut = [f for f in bm.faces if uv_cut(f, uv)]; ext_n = total_faces - len(cut)
bmesh.ops.delete(bm, geom=cut, context='FACES')
bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context='VERTS')
true_skin = bm.copy(); true_skin.faces.ensure_lookup_table()
metrics.update(faces_total=total_faces, cut_faces_removed=len(cut), exterior_faces=ext_n)

def boundary_verts(b): return {v for e in b.edges if len(e.link_faces) == 1 for v in e.verts}

def largest_island(b, keep_frac=0.02):
    seen = set(); comps = []
    for f in b.faces:
        if f in seen: continue
        st = [f]; c = []
        while st:
            x = st.pop()
            if x in seen: continue
            seen.add(x); c.append(x)
            for e in x.edges:
                for g in e.link_faces:
                    if g not in seen: st.append(g)
        comps.append(c)
    comps.sort(key=len, reverse=True); drop = [f for c in comps[1:] if len(c) < 0.03 * len(comps[0]) for f in c]
    bmesh.ops.delete(b, geom=drop, context='FACES'); bmesh.ops.delete(b, geom=[v for v in b.verts if not v.link_faces], context='VERTS')
    return len(comps)

def needles(b):
    bad = []
    for f in b.faces:
        l = sorted(e.calc_length() for e in f.edges)
        if l[-1] > 0.05 * diag and (l[-1] ** 2) / max(f.calc_area(), 1e-12) > 45: bad.append(f)
    return bad
nn = 0
for _ in range(6):
    bad = needles(bm)
    if not bad: break
    nn += len(bad); bmesh.ops.delete(bm, geom=bad, context='FACES'); bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context='VERTS')
metrics["needle_faces_removed"] = nn
n0 = len(bm.faces); isl = largest_island(bm)
orig_skin = bm.copy(); orig_skin.faces.ensure_lookup_table()          # needle-free skin: the opening works on this
kf = lambda v: tuple(round(c, 6) for c in v.co)
def opening(R):
    """morphological opening of the face set by R rings; returns indices of orig_skin faces to keep"""
    if R == 0: return list(range(len(orig_skin.faces)))
    b = orig_skin.copy(); b.faces.ensure_lookup_table()
    for _ in range(R):
        bv = boundary_verts(b); er = [f for f in b.faces if any(v in bv for v in f.verts)]
        bmesh.ops.delete(b, geom=er, context='FACES')
    eroded = {kf(v) for v in b.verts if v.link_faces}; b.free()
    cur = set(eroded); added = set(); ofs = [(i, [kf(v) for v in f.verts]) for i, f in enumerate(orig_skin.faces)]
    for _ in range(R):
        grow = [i for i, ks in ofs if i not in added and any(k in cur for k in ks)]
        for i in grow: added.add(i); cur.update(ofs[i][1])
    return [i for i, ks in ofs if i in added or all(k in eroded for k in ks)]
area = lambda idx: sum(orig_skin.faces[i].calc_area() for i in idx)
A0 = area(range(len(orig_skin.faces))); chosen = 0
for R in (2, 1):
    keep = opening(R)
    if area(keep) >= 0.93 * A0: chosen = R; break
metrics["opening_rings"] = chosen
keep = set(opening(chosen)); bm.free(); bm = orig_skin.copy(); bm.faces.ensure_lookup_table()
bmesh.ops.delete(bm, geom=[bm.faces[i] for i in range(len(bm.faces)) if i not in keep], context='FACES'); bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context='VERTS')
largest_island(bm)
# ---- peel sliver triangles off the rim (hairs / fins): boundary faces with a tiny angle or a very long thin shape
def slivers(b):
    out = []
    for f in b.faces:
        if not any(len(e.link_faces) == 1 for e in f.edges): continue
        ang = min(l.calc_angle() for l in f.loops); ls = sorted(e.calc_length() for e in f.edges)
        if ang < math.radians(14) or ls[-1] > 5.0 * max(ls[0], 1e-9): out.append(f)
    return out
peeled = 0
for _ in range(10):
    bad = slivers(bm)
    if not bad: break
    peeled += len(bad); bmesh.ops.delete(bm, geom=bad, context='FACES'); bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context='VERTS')
metrics["rim_slivers_peeled"] = peeled
# ---- ears: triangles with >=2 boundary edges, repeated
for _ in range(6):
    ears = [f for f in bm.faces if sum(1 for e in f.edges if len(e.link_faces) == 1) >= 2]
    if not ears: break
    bmesh.ops.delete(bm, geom=ears, context='FACES'); bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context='VERTS')
largest_island(bm)
# ---- boundary loops: fill small holes, smooth the rest
def loops_of(b):
    es = [e for e in b.edges if len(e.link_faces) == 1]; seen = set(); res = []
    ve = {}
    for e in es:
        for v in e.verts: ve.setdefault(v, []).append(e)
    for e in es:
        if e in seen: continue
        st = [e]; L = []
        while st:
            x = st.pop()
            if x in seen: continue
            seen.add(x); L.append(x)
            for v in x.verts: st += [y for y in ve[v] if y not in seen]
        res.append(L)
    return res
hole_n = 0
for L in loops_of(bm):
    per = sum(e.calc_length() for e in L)
    if per < 0.10 * diag:
        r = bmesh.ops.holes_fill(bm, edges=L, sides=len(L) + 2); hole_n += 1
        bmesh.ops.triangulate(bm, faces=r["faces"])
metrics["small_holes_filled"] = hole_n
tree = BVHTree.FromBMesh(true_skin)
def smooth_rim(b, iters=80, rings=4):
    """tangent-plane smoothing of the rim curve and of the rings behind it (keeps the surface shape: only in-surface movement, no projection back onto the ragged edge)"""
    b.normal_update(); bv = boundary_verts(b)
    tang = lambda v, d: d - v.normal * d.dot(v.normal)
    ringsets = [set(bv)]; seen = set(bv)
    for k in range(rings):
        nxt = {w for v in ringsets[-1] for e in v.link_edges for w in (e.other_vert(v),)} - seen
        ringsets.append(nxt); seen |= nxt
    for it in range(iters):
        new = {}
        for v in bv:
            nb = [e.other_vert(v) for e in v.link_edges if len(e.link_faces) == 1]
            if len(nb) == 2: new[v] = v.co + tang(v, 0.5 * ((nb[0].co + nb[1].co) / 2 - v.co))
        for v, p_ in new.items(): v.co = p_
        if it % 4 == 0:
            for k in range(1, len(ringsets)):
                w_ = 0.5 / k
                for v in ringsets[k]:
                    nbs = [e.other_vert(v) for e in v.link_edges]
                    v.co = v.co + tang(v, w_ * (sum((n.co for n in nbs), Vector()) / len(nbs) - v.co))
            b.normal_update()
smooth_rim(bm)
def inconsistent(b):
    n = 0
    for e in b.edges:
        if len(e.link_faces) == 2:
            d = []
            for f in e.link_faces:
                for l in f.loops:
                    if l.edge is e: d.append(l.vert.index)
            if len(d) == 2 and d[0] == d[1]: n += 1       # same direction on both faces -> opposite orientation
    return n
bm.verts.index_update(); metrics["winding_flips_before"] = inconsistent(bm)
if metrics["winding_flips_before"]:
    ref_n = {tuple(round(c, 4) for c in f.calc_center_median()): f.normal.copy() for f in true_skin.faces}
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    agree = sum(1 for f in bm.faces if (ref_n.get(tuple(round(c, 4) for c in f.calc_center_median())) or f.normal).dot(f.normal) > 0)
    if agree < 0.5 * len(bm.faces): bmesh.ops.reverse_faces(bm, faces=bm.faces)
bm.verts.index_update(); metrics["winding_flips_after"] = inconsistent(bm)
bm.normal_update()
rim_loops = loops_of(bm); metrics["rim_loops"] = len(rim_loops); metrics["skin_faces"] = len(bm.faces)
# ---- compare to the original skin: how much of the exterior survived untouched (vertex positions unchanged)
orig_pos = {tuple(round(c, 6) for c in v.co) for v in true_skin.verts}
unchanged = sum(1 for f in bm.faces if all(tuple(round(c, 6) for c in v.co) in orig_pos for v in f.verts))
metrics["exterior_faces_unchanged"] = unchanged; metrics["exterior_faces_kept"] = len(bm.faces); metrics["exterior_faces_dropped"] = ext_n - len(bm.faces)
me = bpy.data.meshes.new(part); bm.to_mesh(me); bm.free(); orig_skin.free(); true_skin.free()
ob = bpy.data.objects.new(part, me); bpy.context.scene.collection.objects.link(ob)
# materials: 0 = kit texture (original), 1 = neutral plastic interior
kit_mat = src.data.materials[0]
img = bpy.data.images.load(os.path.abspath(albedo))
for n in kit_mat.node_tree.nodes:
    if n.type == 'TEX_IMAGE': n.image = img
me.materials.append(kit_mat)
pm = bpy.data.materials.new("INT_plastic"); pm.use_nodes = True; pm.diffuse_color = (0.80, 0.80, 0.78, 1)
bsdf = pm.node_tree.nodes.get("Principled BSDF"); bsdf.inputs["Base Color"].default_value = (0.80, 0.80, 0.78, 1); bsdf.inputs["Roughness"].default_value = 0.55
me.materials.append(pm)
for p in me.polygons: p.use_smooth = True
# ---- manufactured inside: constant wall thickness shell with a rim wall
t = tfrac * diag; metrics["wall_thickness"] = round(t, 5)
md = ob.modifiers.new("shell", 'SOLIDIFY'); md.thickness = t; md.offset = -1.0; md.use_even_offset = False; md.use_rim = True; md.thickness_clamp = 1.0; md.use_thickness_angle_clamp = True
md.solidify_mode = 'EXTRUDE'; md.material_offset = 1; md.material_offset_rim = 1
bpy.context.view_layer.objects.active = ob; bpy.ops.object.modifier_apply(modifier="shell")
# ---- restrained bevel on the rim lip (edges between exterior skin and rim wall)
bm = bmesh.new(); bm.from_mesh(ob.data); bm.edges.ensure_lookup_table()
lip = [e for e in bm.edges if len(e.link_faces) == 2 and {f.material_index for f in e.link_faces} == {0, 1}]
inner_lip = [e for e in bm.edges if len(e.link_faces) == 2 and e.link_faces[0].material_index == 1 and e.link_faces[1].material_index == 1 and False]
if lip:
    bmesh.ops.bevel(bm, geom=lip, offset=t * 0.18, segments=2, profile=0.5, affect='EDGES')
bm.to_mesh(ob.data); bm.free()
for p in ob.data.polygons: p.use_smooth = True
ob.data.update()
# metrics: closed? volume
bm = bmesh.new(); bm.from_mesh(ob.data)
metrics.update(final_faces=len(bm.faces), open_edges=sum(1 for e in bm.edges if len(e.link_faces) == 1), nonmanifold=sum(1 for e in bm.edges if len(e.link_faces) > 2), volume=round(bm.calc_volume(signed=True), 6))
bm.free()
# export only this part
for o in list(bpy.data.objects):
    if o is not ob: bpy.data.objects.remove(o)
bpy.ops.export_scene.gltf(filepath=out, export_format='GLB', use_selection=False)
bpy.ops.wm.save_as_mainfile(filepath=out.replace(".glb", ".blend"))
json.dump(metrics, open(out.replace(".glb", ".json"), "w"), indent=1); print("RECON", metrics)
