"""RHINO: cut the Meshy rhino GLB into ~27 chunky kit parts with pegs and holes, then export an assembled GLB,
a flat parts-sheet GLB and preview renders.

  python kitcut.py -- <wolf.stl> <outdir>
Meshy coordinates: X lateral, Y long (nose at -Y, tail at +Y), Z up, ground at z=0, ~116 units long.
"""
import bpy, bmesh, sys, os, math, time
import numpy as np
import trimesh
from shapely.geometry import Polygon, Point
from shapely.ops import polylabel
from mathutils import Vector

SRC = sys.argv[sys.argv.index("--") + 1]
OUT = sys.argv[sys.argv.index("--") + 2]
os.makedirs(OUT, exist_ok=True)
T0 = time.time()
def log(*a):
    print("[%5.0fs]" % (time.time() - T0), *a, flush=True)

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene

# ------------------------------------------------------------------ helpers
def select_only(o):
    bpy.ops.object.select_all(action="DESELECT")
    o.select_set(True)
    bpy.context.view_layer.objects.active = o

def nm_edges(o):
    bm = bmesh.new(); bm.from_mesh(o.data)
    n = sum(1 for e in bm.edges if not e.is_manifold); bm.free()
    return n

def volume(o):
    bm = bmesh.new(); bm.from_mesh(o.data)
    v = abs(bm.calc_volume()); bm.free()
    return v

def apply_mod(o, mod):
    select_only(o)
    bpy.ops.object.modifier_apply(modifier=mod.name)

def remesh(o, voxel):
    m = o.modifiers.new("Remesh", "REMESH"); m.mode = "VOXEL"; m.voxel_size = voxel
    apply_mod(o, m)

def decimate(o, ratio):
    m = o.modifiers.new("Dec", "DECIMATE"); m.ratio = ratio
    apply_mod(o, m)

def boolean(o, other, op):
    m = o.modifiers.new("Bool", "BOOLEAN"); m.operation = op; m.object = other; m.solver = "EXACT"; m.use_self = True
    apply_mod(o, m)

def keep_largest_island(o):
    select_only(o)
    bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.separate(type="LOOSE"); bpy.ops.object.mode_set(mode="OBJECT")
    base = o.name
    islands = sorted([x for x in bpy.data.objects if x.type == "MESH" and (x.name == base or x.name.startswith(base + "."))],
                     key=lambda x: -len(x.data.polygons))
    dropped = [len(x.data.polygons) for x in islands[1:]]
    for x in islands[1:]:
        bpy.data.objects.remove(x)
    islands[0].name = base
    return islands[0], dropped

def duplicate(o, name):
    d = o.copy(); d.data = o.data.copy(); d.name = name; d.data.name = name
    bpy.context.collection.objects.link(d)
    return d

def make_box(lo, hi):
    bpy.ops.mesh.primitive_cube_add(location=[(a + b) / 2 for a, b in zip(lo, hi)])
    b = bpy.context.object
    b.scale = [(h - l) / 2 for l, h in zip(lo, hi)]
    return b

def arrays(o):
    me = o.data
    v = np.empty(len(me.vertices) * 3); me.vertices.foreach_get("co", v); v = v.reshape(-1, 3)
    me.calc_loop_triangles()
    t = np.empty(len(me.loop_triangles) * 3, dtype=np.int32); me.loop_triangles.foreach_get("vertices", t)
    return v, t.reshape(-1, 3)

AX = {"x": 0, "y": 1, "z": 2}

def section_poly(o, axis, coord):
    v, f = arrays(o)
    tm = trimesh.Trimesh(v, f, process=False)
    n = [0, 0, 0]; n[AX[axis]] = 1
    org = [0, 0, 0]; org[AX[axis]] = coord
    sec = tm.section(plane_origin=org, plane_normal=n)
    if sec is None:
        return None
    keep = [i for i in range(3) if i != AX[axis]]
    reg = None
    for loop in sec.discrete:
        pts = loop[:, keep]
        if len(pts) < 4:
            continue
        p = Polygon(pts).buffer(0)
        if p.is_empty:
            continue
        reg = p if reg is None else reg.union(p)
    return reg

def largest_polygon(g):
    if g is None or g.is_empty:
        return None
    if g.geom_type == "Polygon":
        return g
    polys = [p for p in getattr(g, "geoms", []) if p.geom_type == "Polygon"]
    return max(polys, key=lambda p: p.area) if polys else None


# ------------------------------------------------------------------ import the ORIGINAL Meshy mesh (no remesh / smoothing / decimation)
GLB = sys.argv[sys.argv.index("--") + 1]
TEX = sys.argv[sys.argv.index("--") + 3]
from mathutils import Matrix
from PIL import Image
from scipy import ndimage
bpy.ops.import_scene.gltf(filepath=GLB)
src = [o for o in bpy.data.objects if o.type == "MESH"][0]
src.parent = None
bpy.context.view_layer.update()
src.data.transform(src.matrix_world); src.matrix_world = Matrix.Identity(4)
src.data.transform(Matrix.Scale(100.0, 4))
for o in list(bpy.data.objects):
    if o is not src: bpy.data.objects.remove(o)
src.name = "SRC"
SRCMAT = src.data.materials[0]
log("source", len(src.data.polygons), "faces; custom normals", src.data.has_custom_normals)

# a neutral grey texel (centre of the biggest low-saturation dark area) for hidden / cut surfaces
timg = np.asarray(Image.open(TEX).convert("RGB"), dtype=np.float32) / 255.0
mx_, mn_ = timg.max(2), timg.min(2)
mask = ((mx_ - mn_) < 0.10) & (mx_ > 0.18) & (mx_ < 0.42)
dist = ndimage.distance_transform_edt(mask)
gy, gx = np.unravel_index(np.argmax(dist), dist.shape)
GREY_UV = ((gx + 0.5) / timg.shape[1], 1.0 - (gy + 0.5) / timg.shape[0])
log("grey texel", gx, gy, "radius", round(float(dist.max()), 1), "colour", timg[gy, gx].round(2).tolist())

bm = bmesh.new(); bm.from_mesh(src.data)
import json as _json
REG = _json.load(open(sys.argv[sys.argv.index("--") + 4]))
_lab = []
for _l, _n in REG["rle"]: _lab += [_l] * _n
assert len(_lab) == len(bm.faces) == REG["faceCount"], "region file does not match the model"
labl = bm.faces.layers.int.new("lab")
bm.faces.ensure_lookup_table()
_err = 0.0
for f in bm.faces:
    f[labl] = _lab[f.index]
for i_, cx_, cy_, cz_ in REG["check"]:            # sanity: face order really is the painter's order
    c_ = bm.faces[i_].calc_center_median() / 100.0
    _err = max(_err, abs(c_.x - cx_) + abs(-c_.y - cz_) + abs(c_.z - cy_))
log("region labels attached; face-order check error", round(_err, 4))
assert _err < 0.01, "face order mismatch"
bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-3)
uvl_ = bm.loops.layers.uv.active
comp = bm.faces.layers.int.new("comp")

def set_grey(faces):
    for f in faces:
        for l in f.loops: l[uvl_].uv = GREY_UV

def label_components():
    for f in bm.faces: f[comp] = -1
    n = 0
    for f in bm.faces:
        if f[comp] != -1: continue
        stack = [f]; f[comp] = n
        while stack:
            cur = stack.pop()
            for v in cur.verts:
                for g in v.link_faces:
                    if g[comp] == -1: g[comp] = n; stack.append(g)
        n += 1
    return n

# close the few small holes of the source shell (hidden surfaces)
bnd = [e for e in bm.edges if e.is_boundary]
if bnd:
    r = bmesh.ops.holes_fill(bm, edges=bnd, sides=0)
    tri = bmesh.ops.triangulate(bm, faces=r["faces"])
    for f_ in tri["faces"]: f_[labl] = -1
    set_grey(tri["faces"]); log("filled", len(bnd), "boundary edges of the source")
ncomp = label_components()
sizes = np.bincount([f[comp] for f in bm.faces])
body_id = int(np.argmax(sizes))
log("components", ncomp, "largest", int(sizes.max()), "faces")

# ---- cut regions (disjoint boxes) -- same kit layout as before
# ------------------------------------------------------------------ cut regions (disjoint boxes)
INF = 200.0
specs = []
def add(name, lo, hi): specs.append((name, lo, hi))
# top layer (z > 12)
add("Top_Cannon_Upper", [-INF, -INF, 19], [-4, INF, INF])
add("Top_Cannon_Lower", [-INF, -INF, 12], [-4, INF, 19])
add("Top_Turret",       [-4, -10, 12], [32, 10, INF])
add("Top_Turret_Side_L", [-4, 10, 12], [12, INF, INF])
add("Top_Turret_Side_R", [-4, -INF, 12], [12, -10, INF])
add("Top_Radar_L", [12, 10, 12], [32, INF, INF])
add("Top_Radar_R", [12, -INF, 12], [32, -10, INF])
add("Top_Antenna", [32, -INF, 22], [INF, INF, INF])
add("Top_Rear_L", [32, 0, 12], [INF, INF, 22])
add("Top_Rear_R", [32, -INF, 12], [INF, 0, 22])
# head
add("Head_Horn",  [-INF, -INF, -INF], [-32, INF, 12])
add("Head_Skull", [-32, -INF, -INF], [-16, INF, 12])   # refined below into Jaw / Skull / Crest
add("Head_Jaw", [1e3, 1e3, 1e3], [1e3 + 1, 1e3 + 1, 1e3 + 1])
# body (centre strip)
for nm, x0, x1 in (("Chest", -16, -4), ("Mid", -4, 14), ("Rear", 14, 32)):
    add(f"Body_{nm}", [x0, -10, -INF], [x1, 10, 12])
add("Body_End", [32, -10, -INF], [INF, 10, 12])
# sides
for sd, y0, y1 in (("L", 10, INF), ("R", -INF, -10)):
    add(f"Side_Shoulder_Front_{sd}", [-22, y0, -14], [4, y1, 12])
    add(f"Side_Missile_{sd}",        [4, y0, -14], [22, y1, 12])
    add(f"Side_Shoulder_Hind_{sd}",  [22, y0, -14], [INF, y1, 12])
    for leg, xa, xb in (("Front", -22, 4), ("Hind", 22, INF)):
        add(f"Leg_{leg}_{sd}_Thigh", [xa, y0, -22], [xb, y1, -14])
        add(f"Leg_{leg}_{sd}_Lower", [xa, y0, -29], [xb, y1, -22])
        add(f"Leg_{leg}_{sd}_Foot",  [xa, y0, -INF], [xb, y1, -29])

# ---- head regions painted by the user: spread the labels over the unpainted head faces, then tidy specks
_mins = {}
for f in bm.faces:
    _mins[f[comp]] = min(_mins.get(f[comp], 1e9), f.calc_center_median().x)
horn_id = min((k for k in _mins if k != body_id), key=lambda k: _mins[k])
zone = [f for f in bm.faces if f[labl] >= 0 or f[comp] == horn_id or (f[comp] == body_id and f.calc_center_median().x < -16)]
zset = set(zone)
def nbrs(f):
    for e in f.edges:
        for g in e.link_faces:
            if g is not f and g in zset: yield g
front = [f for f in zone if f[labl] >= 0]
while front:
    nxt = []
    for f in front:
        for g in nbrs(f):
            if g[labl] < 0: g[labl] = f[labl]; nxt.append(g)
    front = nxt
for _ in range(4):                                 # majority smoothing removes single-face specks
    new_ = {}
    for f in zone:
        cnt_ = {}
        for g in nbrs(f): cnt_[g[labl]] = cnt_.get(g[labl], 0) + 1
        if cnt_:
            best_ = max(cnt_, key=cnt_.get)
            if cnt_[best_] >= 2 and cnt_[best_] > cnt_.get(f[labl], 0): new_[f] = best_
    for f, l in new_.items(): f[labl] = l
HN = {0: "Head_Horn", 1: "Head_Jaw", 2: "Head_Skull"}
for f in zone:
    if f[labl] < 0: f[labl] = 2
def head_part(p): return "Head_Skull"
def horn_part(p): return "Head_Skull"
log("head regions from painted labels:", {HN[k]: sum(1 for f in zone if f[labl] == k) for k in HN})

def region_of(p):
    for name, lo, hi in specs:
        if all(lo[i] <= p[i] < hi[i] for i in range(3)): return name
    return None

bm.faces.index_update(); bm.faces.ensure_lookup_table()
assign = {}
cent_sum = {}
for f in bm.faces:
    k = f[comp]
    if k in (body_id, horn_id): continue
    cent_sum.setdefault(k, []).append(f.calc_center_median())
comp_region = {k: region_of(sum(v, Vector()) / len(v)) for k, v in cent_sum.items()}
for f in bm.faces:
    if f[comp] not in (body_id, horn_id): assign[f.index] = comp_region[f[comp]]
# tiny regions are merged into the nearest bigger region instead of being dropped (Body_/Head_ regions are joined to the solid pieces below)
cnt = {}; fc = {}
for i, r in assign.items():
    cnt[r] = cnt.get(r, 0) + 1; fc.setdefault(r, []).append(bm.faces[i].calc_center_median())
cen = {r: sum(v, Vector()) / len(v) for r, v in fc.items()}
for r in [r for r, c in cnt.items() if c < 150 and not r.startswith(("Body_", "Head_"))]:
    others = [q for q in cen if q != r and cnt[q] >= 150]
    tgt = min(others, key=lambda q: (cen[q] - cen[r]).length)
    log("merge small region", r, cnt[r], "faces ->", tgt)
    for i in [i for i, q in assign.items() if q == r]: assign[i] = tgt

def faces_obj(name, idxset):
    b2 = bm.copy(); b2.faces.ensure_lookup_table()
    bmesh.ops.delete(b2, geom=[f for f in b2.faces if f.index not in idxset], context="FACES")
    bmesh.ops.delete(b2, geom=[v for v in b2.verts if not v.link_faces], context="VERTS")
    be = [e for e in b2.edges if e.is_boundary]
    if be:                                            # (small leftovers only: whole components are closed)
        r = bmesh.ops.holes_fill(b2, edges=be, sides=0)
        tri = bmesh.ops.triangulate(b2, faces=r["faces"])
        uvb = b2.loops.layers.uv.active
        for f in tri["faces"]:
            for l in f.loops: l[uvb].uv = GREY_UV
    me = bpy.data.meshes.new(name); b2.to_mesh(me); b2.free()
    o = bpy.data.objects.new(name, me); bpy.context.collection.objects.link(o); o.data.materials.append(SRCMAT)
    return o

pieces = {}                                           # part name -> list of objects (joined later)
for name, lo, hi in specs:
    fidx = {i for i, r in assign.items() if r == name}
    if not fidx: continue
    o = faces_obj(name, fidx)
    if len(o.data.polygons) < 40 and not name.startswith(("Body_", "Head_")):
        log("TINY", name, len(o.data.polygons)); bpy.data.objects.remove(o); continue
    pieces.setdefault(name, []).append(o)

# ---- the fused body core and the fused horn block become true solids, cut by BOOLEANS (closed, matching cuts)
core = faces_obj("CORE", {f.index for f in bm.faces if f[comp] == body_id})
hornc = faces_obj("HORNC", {f.index for f in bm.faces if f[comp] == horn_id})
log("core faces", len(core.data.polygons), "nm", nm_edges(core), "| horn block", len(hornc.data.polygons), "nm", nm_edges(hornc))
def make_box_uv(lo, hi):
    b = make_box(lo, hi)
    if not b.data.uv_layers: b.data.uv_layers.new(name="UVMap")
    for d_ in b.data.uv_layers.active.data: d_.uv = GREY_UV
    b.data.materials.append(SRCMAT)
    return b
def inter(obj, lo, hi, name):
    d = duplicate(obj, name); b = make_box_uv(lo, hi)
    boolean(d, b, "INTERSECT"); bpy.data.objects.remove(b)
    return d
for nm_, x0, x1 in (("Body_Chest", -16, -4), ("Body_Mid", -4, 14), ("Body_Rear", 14, 32), ("Body_End", 32, INF)):
    d = inter(core, [x0, -INF, -INF], [x1, INF, INF], nm_)
    if len(d.data.polygons) < 40: bpy.data.objects.remove(d); continue
    pieces.setdefault(nm_, []).append(d)

from scipy.spatial import cKDTree
from scipy.ndimage import binary_dilation, gaussian_filter
from skimage.measure import marching_cubes
PITCH = 0.6
def cell_cutters(solid, label_faces):
    """one watertight cutter per painted label: the part of space nearest to that label's faces (a Voronoi cell, +1 voxel overlap)"""
    P = np.array([f.calc_center_median()[:] for f in label_faces]); Lb = np.array([f[labl] for f in label_faces])
    v, _ = arrays(solid); lo = v.min(0) - 4 * PITCH; hi = v.max(0) + 4 * PITCH
    ax = [np.arange(lo[i], hi[i], PITCH) for i in range(3)]
    G = np.stack(np.meshgrid(*ax, indexing="ij"), -1).reshape(-1, 3)
    lab = Lb[cKDTree(P).query(G)[1]].reshape(len(ax[0]), len(ax[1]), len(ax[2]))
    out = {}
    for k in np.unique(Lb):
        fld = gaussian_filter((lab == k).astype(np.float32), 2.0)      # smooth cell walls; threshold < 0.5 gives a little overlap
        fld = np.pad(fld, 1)
        vv, ff, _, _ = marching_cubes(fld, 0.42, spacing=(PITCH, PITCH, PITCH))
        vv = vv - PITCH + lo
        me = bpy.data.meshes.new("CELL%d" % k); me.from_pydata([tuple(p) for p in vv], [], [tuple(f) for f in ff[:, ::-1]]); me.update()
        o = bpy.data.objects.new("CELL%d" % k, me); bpy.context.collection.objects.link(o)
        bm_ = bmesh.new(); bm_.from_mesh(me)
        if bm_.calc_volume(signed=True) < 0: bmesh.ops.reverse_faces(bm_, faces=bm_.faces)
        bm_.to_mesh(me); bm_.free()
        me.uv_layers.new(name="UVMap")
        for d_ in me.uv_layers.active.data: d_.uv = GREY_UV
        me.materials.append(SRCMAT)
        out[int(k)] = o
    return out
core_head = inter(core, [-INF, -INF, -INF], [-16, INF, INF], "COREHEAD")
for solid, pred in ((core_head, lambda f: f[comp] == body_id), (hornc, lambda f: f[comp] == horn_id)):
    lf = [f for f in bm.faces if pred(f) and f[labl] >= 0 and (solid is not core_head or f.calc_center_median().x < -14)]
    cells = cell_cutters(solid, lf)
    for k, cut in cells.items():
        d = duplicate(solid, HN[k] + "_p"); boolean(d, cut, "INTERSECT")
        if len(d.data.polygons) >= 20: pieces.setdefault(HN[k], []).append(d)
        else: bpy.data.objects.remove(d)
        bpy.data.objects.remove(cut)
for o in (core, hornc, core_head): bpy.data.objects.remove(o)
bm.free()

parts = {}
for name, objs in pieces.items():
    if len(objs) > 1:
        select_only(objs[0])
        for o in objs: o.select_set(True)
        bpy.ops.object.join()
    o = objs[0]; o.name = name; o.data.name = name
    parts[name] = o
    log("%-26s faces %6d  nm %d  islands %d" % (name, len(o.data.polygons), nm_edges(o), len(objs)))

# ------------------------------------------------------------------ pegs and holes from real contact between parts
from scipy.spatial import cKDTree
from mathutils import Quaternion
report = []; markers = []
def world_verts(o):
    v, _ = arrays(o); return v
def cyl_dir(center, d, radius, depth):
    bpy.ops.mesh.primitive_cylinder_add(vertices=24, radius=radius, depth=depth, location=center)
    c_ = bpy.context.object
    c_.rotation_euler = Vector(d).to_track_quat("Z", "Y").to_euler()
    me_ = c_.data
    if not me_.uv_layers: me_.uv_layers.new(name="UVMap")
    for d_ in me_.uv_layers.active.data: d_.uv = GREY_UV
    me_.materials.append(SRCMAT)
    return c_
PV = {n: world_verts(p) for n, p in parts.items()}
TREE = {n: cKDTree(v) for n, v in PV.items()}
root = "Body_Mid" if "Body_Mid" in parts else list(parts)[0]
intree = [root]; left = [n for n in parts if n != root]
while left:
    best = None
    for c in left:
        for p in intree:
            dd, _ = TREE[p].query(PV[c])
            near = dd < 2.5
            score = (int(near.sum()), -float(dd.min()))
            if best is None or score > best[0]: best = (score, c, p, near, dd)
    (cnt_, _), c, p, near, dd = best
    C, P = parts[c], parts[p]
    if near.sum() >= 3: q = PV[c][near].mean(0)
    else: q = PV[c][int(np.argmin(dd))]
    # direction: from C's centre toward P, snapped to the dominant axis
    dv = PV[p].mean(0) - PV[c].mean(0)
    k = int(np.argmax(np.abs(dv))); d = [0, 0, 0]; d[k] = 1.0 if dv[k] > 0 else -1.0
    size = PV[c].max(0) - PV[c].min(0)
    r = float(np.clip(0.12 * np.sort(size)[1], 0.8, 2.2))
    dq = Vector(d); qv = Vector(q.tolist())
    peg = cyl_dir(qv + dq * 0.5, d, r, 6.0)         # 2.5 inside C, 3.5 out toward P
    boolean(C, peg, "UNION"); bpy.data.objects.remove(peg)
    hole = cyl_dir(qv + dq * 1.7, d, r + 0.22, 4.4)  # from 0.5 before the contact point into P
    boolean(P, hole, "DIFFERENCE"); bpy.data.objects.remove(hole)
    markers.append(dict(a=c, b=p, p=[float(x) for x in (qv + dq * 1.5)], r=r, d=d))
    report.append((c, p, "contact verts %d  r=%.1f  axis %s" % (cnt_, r, "xyz"[k] + ("+" if d[k] > 0 else "-"))))
    intree.append(c); left.remove(c)
for r_ in report:
    log("joint %-24s -> %-24s %s" % r_)

# ------------------------------------------------------------------ original normals back, flat hidden faces, material, final transform
def is_grey_poly(me, p):
    uv = me.uv_layers.active.data
    return all(abs(uv[l].uv[0] - GREY_UV[0]) < 1e-4 and abs(uv[l].uv[1] - GREY_UV[1]) < 1e-4 for l in p.loop_indices)
for n, p in parts.items():
    me = p.data
    for q in me.polygons: q.material_index = 0
    me.polygons.foreach_set("use_smooth", [True] * len(me.polygons)); me.update()
    dt = p.modifiers.new("DT", "DATA_TRANSFER"); dt.object = src; dt.use_loop_data = True
    dt.data_types_loops = {"CUSTOM_NORMAL"}; dt.loop_mapping = "POLYINTERP_NEAREST"
    apply_mod(p, dt)
    me = p.data
    ln = [tuple(l.normal) for l in me.loops]
    for q in me.polygons:
        if is_grey_poly(me, q):
            for l in q.loop_indices: ln[l] = tuple(q.normal)
    me.normals_split_custom_set(ln)
log("normals transferred from the source mesh")
bpy.data.objects.remove(src)
import json
for p in parts.values():
    p.rotation_euler = (0, 0, math.pi); p.scale = (0.1, 0.1, 0.1); p.location = (0, 0, 3.42)
    select_only(p); bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
def fin(v): return [-v[0] * 0.1, -v[1] * 0.1, v[2] * 0.1 + 3.42]
for m in markers:
    m["p"] = fin(m["p"]); m["d"] = [-m["d"][0], -m["d"][1], m["d"][2]]; m["r"] = m["r"] * 0.1
json.dump(markers, open(os.path.join(OUT, "markers.json"), "w"))

# ------------------------------------------------------------------ renders + exports
scene.render.engine = "CYCLES"; scene.cycles.device = "CPU"; scene.cycles.samples = 24
scene.world = bpy.data.worlds.new("W"); scene.world.use_nodes = True
scene.world.node_tree.nodes["Background"].inputs[0].default_value = (0.7, 0.72, 0.75, 1)
sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN")); sun.data.energy = 3
sun.rotation_euler = (math.radians(50), math.radians(10), math.radians(-35)); scene.collection.objects.link(sun)
cd = bpy.data.cameras.new("Cam"); cam = bpy.data.objects.new("Cam", cd); scene.collection.objects.link(cam); scene.camera = cam
def shoot(name, loc, target, ortho=None, lens=45, w=1000, h=700):
    scene.render.resolution_x, scene.render.resolution_y = w, h
    cam.location = loc; cam.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    if ortho: cd.type = "ORTHO"; cd.ortho_scale = ortho
    else: cd.type = "PERSP"; cd.lens = lens
    scene.render.filepath = os.path.join(OUT, name + ".png"); bpy.ops.render.render(write_still=True)

c = (0, 0, 3.4)
shoot("assembled_persp", (-9, -10, 8), (0, 0, 3.4))
shoot("assembled_side", (0, 30, 3.4), c, ortho=13)
# exploded: push every part away from the wolf's centre
home = {n: p.location.copy() for n, p in parts.items()}
for n, p in parts.items():
    v, _ = arrays(p)
    ctr = Vector(v.mean(axis=0)) if len(v) else Vector((0, 0, 0))
    d = (ctr - Vector((0, 0, 3.4)))
    if d.length > 0.01:
        p.location = home[n] + d.normalized() * 1.2
shoot("assembled_exploded", (-9, -11, 8), (0, 0, 3.4))
for n, p in parts.items():
    p.location = home[n]

for im_ in bpy.data.images:
    if im_.type == 'IMAGE' and im_.name != 'Render Result': im_.scale(8, 8)   # the game uses the lossless original PNG; GLBs carry only a stub
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "rhino_blockout.glb"), export_format="GLB", export_vertex_color="NONE")
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "rhino_kit.blend"))
log("exported assembled; parts:", len(parts))

# ---- flat parts sheet (same part names, parts keep their assembled orientation)
def group_of(n):
    for i, pre in enumerate(("Head", "Body", "Top", "Side", "Leg_Front", "Leg_Hind")):
        if n.startswith(pre): return i
    return 6
def bbox(o):
    bpy.context.view_layer.update()
    pts = [o.matrix_world @ Vector(cc) for cc in o.bound_box]
    return (Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts))),
            Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts))))
order = sorted(parts.values(), key=lambda o: (group_of(o.name), -(bbox(o)[1].z - bbox(o)[0].z), o.name))
cx, cz, row_h, last_g, gap, sheet_w = 0.0, 0.0, 0.0, 0, 0.5, 18.0
for o in order:
    g = group_of(o.name); mn, mx = bbox(o); w, h = mx.x - mn.x, mx.z - mn.z
    if g != last_g:
        cx, cz, row_h = 0.0, cz - row_h - 1.0, 0.0; last_g = g
    if cx + w > sheet_w:
        cx, cz, row_h = 0.0, cz - row_h - gap, 0.0
    tx, tz = -(cx + w / 2), cz - h / 2
    ctr = (mn + mx) / 2
    o.location += Vector((tx - ctr.x, -ctr.y, tz - ctr.z))
    cx += w + gap; row_h = max(row_h, h)
lo = Vector((1e9, 0, 1e9)); hi = Vector((-1e9, 0, -1e9))
for o in order:
    mn, mx = bbox(o); lo.x, lo.z = min(lo.x, mn.x), min(lo.z, mn.z); hi.x, hi.z = max(hi.x, mx.x), max(hi.z, mx.z)
W, H = hi.x - lo.x, hi.z - lo.z
mid = ((lo.x + hi.x) / 2, 0, (lo.z + hi.z) / 2)
scene.world.node_tree.nodes["Background"].inputs[0].default_value = (0.2, 0.22, 0.26, 1)
shoot("parts_sheet", (mid[0], 60, mid[2]), mid, ortho=max(W, H) + 1.5, w=1600, h=int(1600 * (H + 1.5) / (W + 1.5)))
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "rhino_parts_flat.glb"), export_format="GLB", export_vertex_color="NONE")
log("DONE. sheet %.1f x %.1f" % (W, H))
