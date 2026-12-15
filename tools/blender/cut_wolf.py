"""Cut the Meshy wolf STL into ~27 chunky kit parts with pegs and holes, then export an assembled GLB,
a flat parts-sheet GLB and preview renders.

  python cut_wolf.py -- <wolf.glb> <outdir> <wolf_tex.png>
Meshy coordinates: X lateral, Y long (nose at -Y, tail at +Y), Z up, ground at z=0, ~116 units long.
"""
import bpy, bmesh, sys, os, math, time
import numpy as np
import trimesh
from shapely.geometry import Polygon, Point
from shapely.ops import polylabel
from mathutils import Vector

SRC = sys.argv[sys.argv.index("--") + 1]  # textured Meshy GLB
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
    m = o.modifiers.new("Bool", "BOOLEAN"); m.operation = op; m.object = other; m.solver = "EXACT"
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
        reg = p if reg is None else reg.symmetric_difference(p)
    return reg

def largest_polygon(g):
    if g is None or g.is_empty:
        return None
    if g.geom_type == "Polygon":
        return g
    polys = [p for p in getattr(g, "geoms", []) if p.geom_type == "Polygon"]
    return max(polys, key=lambda p: p.area) if polys else None


# ------------------------------------------------------------------ import the ORIGINAL textured Meshy wolf (no remesh / smoothing / decimation)
from mathutils import Matrix
from PIL import Image
from scipy import ndimage
GLB = SRC
TEX = sys.argv[sys.argv.index("--") + 3]
bpy.ops.import_scene.gltf(filepath=GLB)
src = [o for o in bpy.data.objects if o.type == "MESH"][0]
src.parent = None
bpy.context.view_layer.update()
src.data.transform(src.matrix_world); src.matrix_world = Matrix.Identity(4)
for o in list(bpy.data.objects):
    if o is not src: bpy.data.objects.remove(o)
sv_ = [v.co for v in src.data.vertices]
lo_ = Vector((min(v.x for v in sv_), min(v.y for v in sv_), min(v.z for v in sv_)))
hi_ = Vector((max(v.x for v in sv_), max(v.y for v in sv_), max(v.z for v in sv_)))
STL_MIN = Vector((-14.05, -58.04, 0.0)); K = 50.0 / (hi_.z - lo_.z)
src.data.transform(Matrix.Translation(STL_MIN) @ Matrix.Scale(K, 4) @ Matrix.Translation(-lo_))   # same frame as the cut boxes
src.name = "SRC"
SRCMAT = src.data.materials[0]
log("source", len(src.data.polygons), "faces, custom normals", src.data.has_custom_normals, "scale", round(K, 2))

timg = np.asarray(Image.open(TEX).convert("RGB"), dtype=np.float32) / 255.0
mx_, mn_ = timg.max(2), timg.min(2)
for sat, vlo, vhi in ((0.10, 0.18, 0.42), (0.15, 0.15, 0.6), (0.25, 0.1, 0.8)):
    mask = ((mx_ - mn_) < sat) & (mx_ > vlo) & (mx_ < vhi)
    dist = ndimage.distance_transform_edt(mask)
    if dist.max() >= 8: break
gy, gx = np.unravel_index(np.argmax(dist), dist.shape)
GREY_UV = ((gx + 0.5) / timg.shape[1], 1.0 - (gy + 0.5) / timg.shape[0])
log("neutral texel", gx, gy, "radius", round(float(dist.max()), 1), timg[gy, gx].round(2).tolist())

# split the three loose components: body, orange pod (x>0), the mistaken blue pod (dropped)
bm = bmesh.new(); bm.from_mesh(src.data)
bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-4)
cid = bm.faces.layers.int.new("comp")
n_ = 0
for f in bm.faces: f[cid] = -1
for f in bm.faces:
    if f[cid] != -1: continue
    st = [f]; f[cid] = n_
    while st:
        c = st.pop()
        for v in c.verts:
            for g in v.link_faces:
                if g[cid] == -1: g[cid] = n_; st.append(g)
    n_ += 1
cs = {}
for f in bm.faces: cs.setdefault(f[cid], []).append(f)
order = sorted(cs, key=lambda k: -len(cs[k]))
log("components", [len(cs[k]) for k in order])
def comp_obj(name, faces):
    b2 = bm.copy(); b2.faces.ensure_lookup_table()
    keep = {f.index for f in faces}
    bmesh.ops.delete(b2, geom=[f for f in b2.faces if f.index not in keep], context="FACES")
    bmesh.ops.delete(b2, geom=[v for v in b2.verts if not v.link_faces], context="VERTS")
    me = bpy.data.meshes.new(name); b2.to_mesh(me); b2.free()
    o = bpy.data.objects.new(name, me); bpy.context.collection.objects.link(o)
    o.data.materials.append(SRCMAT)
    return o
bm.faces.index_update(); bm.faces.ensure_lookup_table()
body = comp_obj("BODY", cs[order[0]])
cands = [comp_obj("PODC%d" % i, cs[k]) for i, k in enumerate(order[1:3])]
def cx(o): return sum(v.co.x for v in o.data.vertices) / len(o.data.vertices)
pod = max(cands, key=cx)                      # the orange one is on +X
for o in cands:
    if o is not pod: bpy.data.objects.remove(o)
pod.name = "POD"
bm.free()
body_vol = volume(body)
log("body", len(body.data.polygons), "nm", nm_edges(body), "| pod", len(pod.data.polygons), "nm", nm_edges(pod))

podr = duplicate(pod, "PODR")                 # right pod = mirror of the orange one
podr.scale.x = -1
select_only(podr); bpy.ops.object.transform_apply(scale=True)
bm_ = bmesh.new(); bm_.from_mesh(podr.data); bmesh.ops.reverse_faces(bm_, faces=bm_.faces); bm_.to_mesh(podr.data); bm_.free()


# ------------------------------------------------------------------ cut regions (disjoint boxes)
BIG = 80
SIDE_X = 4.0
def mirror(lo, hi):
    return [-hi[0], lo[1], lo[2]], [-lo[0], hi[1], hi[2]]

specs = []      # (name, [(lo, hi), ...])
def add(name, *boxes): specs.append((name, list(boxes)))
add("Head_Skull",  ([-20, -70, 22], [20, -37.5, 41.5]))
add("Head_Ear_L",  ([0, -70, 41.5], [20, -37.5, 60]))
add("Head_Ear_R",  ([-20, -70, 41.5], [0, -37.5, 60]))
add("Body_Chest",  ([-SIDE_X, -37.5, -5], [SIDE_X, -17, 60]))
add("Body_Mid",    ([-SIDE_X, -17, -5], [SIDE_X, 2, 60]))
add("Body_Rear",   ([-SIDE_X, 2, -5], [SIDE_X, 18, 60]))
for s, n in ((1, "L"), (-1, "R")):
    def sx(lo, hi):
        return (list(lo), list(hi)) if s > 0 else mirror(lo, hi)
    add(f"Leg_Front_{n}_Shoulder", sx([SIDE_X, -37.5, 21], [20, -15, 60]))
    add(f"Leg_Front_{n}_Lower",    sx([SIDE_X, -70, 5.8], [20, -15, 21]))
    add(f"Leg_Front_{n}_Paw",      sx([SIDE_X, -70, -5], [20, -15, 5.8]))
    add(f"Leg_Hind_{n}_Hip",       sx([SIDE_X, -15, 22.5], [20, 18, 60]))
    add(f"Leg_Hind_{n}_Upper",     sx([SIDE_X, -15, 16], [20, 18, 22.5]), sx([SIDE_X, 18, 16], [20, 37, 28.8]))
    add(f"Leg_Hind_{n}_Lower",     sx([SIDE_X, -15, 5.8], [20, 40, 16]))
    add(f"Leg_Hind_{n}_Paw",       sx([SIDE_X, -15, -5], [20, 40, 5.8]))
tail_y = [18, 24.3, 31, 37, 43.6, 70]
for i in range(5):
    zlo = 28.8 if tail_y[i + 1] <= 37 else 20
    add(f"Tail_{i}", ([-20, tail_y[i], zlo], [20, tail_y[i + 1], 60]))

# cutter boxes carry the neutral texel UVs so the new cut faces take that colour
def make_box_uv(lo, hi):
    b = make_box(lo, hi)
    if not b.data.uv_layers: b.data.uv_layers.new(name="UVMap")
    for d_ in b.data.uv_layers.active.data: d_.uv = GREY_UV
    b.data.materials.append(SRCMAT)
    return b
parts = {}
for name, boxes in specs:
    pieces = []
    for k, (lo, hi) in enumerate(boxes):
        d = duplicate(body, f"{name}__{k}")
        b = make_box_uv(lo, hi)
        boolean(d, b, "INTERSECT"); bpy.data.objects.remove(b)
        pieces.append(d)
    p = pieces[0]
    for extra in pieces[1:]:
        boolean(p, extra, "UNION"); bpy.data.objects.remove(extra)
    p.name = name; p.data.name = name
    if len(p.data.polygons) == 0:
        log("EMPTY", name); bpy.data.objects.remove(p); continue
    p, dropped = keep_largest_island(p)
    parts[name] = p
    log("%-24s faces %6d  nm %d  dropped islands %s" % (name, len(p.data.polygons), nm_edges(p), dropped))
parts["Pod_L"] = pod; pod.name = "Pod_L"
parts["Pod_R"] = podr; podr.name = "Pod_R"
bpy.data.objects.remove(body)
vols = {n: volume(p) for n, p in parts.items() if not n.startswith("Pod")}
log("volume of the %d body pieces / body = %.3f" % (len(vols), sum(vols.values()) / body_vol))


# ------------------------------------------------------------------ pegs and holes
def clamp(x, lo, hi):
    return max(lo, min(hi, x))

def extreme(o, axis, which):
    v, _ = arrays(o)
    return float(v[:, AX[axis]].max() if which > 0 else v[:, AX[axis]].min())

def cyl(center, axis, radius, depth):
    rot = {"x": (0, math.pi / 2, 0), "y": (math.pi / 2, 0, 0), "z": (0, 0, 0)}[axis]
    bpy.ops.mesh.primitive_cylinder_add(vertices=32, radius=radius, depth=depth, location=center, rotation=rot)
    c_ = bpy.context.object
    if not c_.data.uv_layers: c_.data.uv_layers.new(name="UVMap")
    for d_ in c_.data.uv_layers.active.data: d_.uv = GREY_UV
    c_.data.materials.append(SRCMAT)
    return c_

report = []
markers = []
def connect(a, b, axis, sign, c):
    """peg on A pointing toward B, matching hole in B. sign = direction from A to B along axis."""
    A, B = parts[a], parts[b]
    if c is None:
        a_face = extreme(A, axis, sign)
        b_face = extreme(B, axis, -sign)
    else:
        a_face = b_face = c
    pa = section_poly(A, axis, a_face - sign * 0.6)
    pb = section_poly(B, axis, b_face + sign * 0.6)
    if pa is None or pb is None:
        report.append((a, b, "NO SECTION")); return
    inter = largest_polygon(pa.intersection(pb))
    if inter is None or inter.area < 4:
        report.append((a, b, "NO OVERLAP")); return
    pt = polylabel(inter, 0.05)
    r = inter.boundary.distance(pt)
    if r < 1.4:
        report.append((a, b, "TOO THIN r=%.1f" % r)); return
    rp = clamp(0.6 * r, 0.9, 3.5)
    keep = [i for i in range(3) if i != AX[axis]]
    def at(s):
        p = [0, 0, 0]; p[keep[0]] = pt.x; p[keep[1]] = pt.y; p[AX[axis]] = s
        return p
    s0 = a_face - sign * 1.5
    s1 = b_face + sign * 3.5
    peg = cyl(at((s0 + s1) / 2), axis, rp, abs(s1 - s0))
    boolean(A, peg, "UNION"); bpy.data.objects.remove(peg)
    h0 = b_face - sign * 0.5
    h1 = b_face + sign * 3.9
    hole = cyl(at((h0 + h1) / 2), axis, rp + 0.22, abs(h1 - h0))
    boolean(B, hole, "DIFFERENCE"); bpy.data.objects.remove(hole)
    d = [0, 0, 0]; d[AX[axis]] = sign
    markers.append(dict(a=a, b=b, p=at((a_face + b_face) / 2), r=rp, d=d))
    report.append((a, b, "ok r=%.1f peg=%.1f gap=%.1f" % (r, rp, abs(b_face - a_face))))

conns = [("Head_Skull", "Body_Chest", "y", +1, -37.5),
         ("Body_Chest", "Body_Mid", "y", +1, -17),
         ("Body_Mid", "Body_Rear", "y", +1, 2),
         ("Body_Rear", "Tail_0", "y", +1, 18)]
for i, cy in enumerate(tail_y[1:5]):
    conns.append((f"Tail_{i}", f"Tail_{i+1}", "y", +1, cy))
for s, n in ((1, "L"), (-1, "R")):
    conns += [(f"Head_Ear_{n}", "Head_Skull", "z", -1, 41.5),
              (f"Leg_Front_{n}_Shoulder", "Body_Chest", "x", -s, s * SIDE_X),
              (f"Leg_Hind_{n}_Hip", "Body_Mid", "x", -s, s * SIDE_X),
              (f"Leg_Hind_{n}_Hip", "Body_Rear", "x", -s, s * SIDE_X),
              (f"Leg_Front_{n}_Lower", f"Leg_Front_{n}_Shoulder", "z", +1, None),
              (f"Leg_Front_{n}_Paw", f"Leg_Front_{n}_Lower", "z", +1, 5.8),
              (f"Leg_Hind_{n}_Paw", f"Leg_Hind_{n}_Lower", "z", +1, 5.8),
              (f"Leg_Hind_{n}_Lower", f"Leg_Hind_{n}_Upper", "z", +1, 16),
              (f"Leg_Hind_{n}_Upper", f"Leg_Hind_{n}_Hip", "z", +1, 22.5),
              (f"Pod_{n}", f"Leg_Front_{n}_Shoulder", "z", -1, None)]
for a, b, axis, sign, c in conns:
    if a in parts and b in parts:
        connect(a, b, axis, sign, c)
for r in report:
    log("connect %-22s -> %-22s %s" % r)


# ------------------------------------------------------------------ original normals back, flat hidden faces, material, final transform
def is_grey_poly(me, p):
    uv = me.uv_layers.active.data
    return all(abs(uv[l].uv[0] - GREY_UV[0]) < 1e-4 and abs(uv[l].uv[1] - GREY_UV[1]) < 1e-4 for l in p.loop_indices)
for n, p in parts.items():
    me = p.data
    me.materials.clear(); me.materials.append(SRCMAT)
    for q in me.polygons: q.material_index = 0
    me.polygons.foreach_set("use_smooth", [True] * len(me.polygons)); me.update()
    if n == "Pod_R":
        continue
    dt = p.modifiers.new("DT", "DATA_TRANSFER"); dt.object = src; dt.use_loop_data = True
    dt.data_types_loops = {"CUSTOM_NORMAL"}; dt.loop_mapping = "POLYINTERP_NEAREST"
    apply_mod(p, dt)
    me = p.data
    ln = [tuple(l.normal) for l in me.loops]
    for q in me.polygons:
        if is_grey_poly(me, q):
            for l in q.loop_indices: ln[l] = tuple(q.normal)
    me.normals_split_custom_set(ln)
log("normals transferred")
bpy.data.objects.remove(src)


for p in parts.values():
    p.rotation_euler = (0, 0, math.radians(90))
    p.scale = (0.1, 0.1, 0.1)
    select_only(p); bpy.ops.object.transform_apply(rotation=True, scale=True)
import json
def fin(v): return [-v[1] * 0.1, v[0] * 0.1, v[2] * 0.1]
for m in markers:
    m["p"] = fin(m["p"]); m["d"] = [-m["d"][1], m["d"][0], m["d"][2]]; m["r"] = m["r"] * 0.1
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

c = (0, 0, 2.5)
shoot("assembled_persp", (9, -10, 7), (0, 0, 2.6))
shoot("assembled_side", (0, 30, 2.5), c, ortho=14)
# exploded: push every part away from the wolf's centre
home = {n: p.location.copy() for n, p in parts.items()}
for n, p in parts.items():
    v, _ = arrays(p)
    ctr = Vector(v.mean(axis=0)) if len(v) else Vector((0, 0, 0))
    d = (ctr - Vector((0, 0, 2.5)))
    if d.length > 0.01:
        p.location = home[n] + d.normalized() * 1.2
shoot("assembled_exploded", (9, -11, 7), (0, 0, 2.6))
for n, p in parts.items():
    p.location = home[n]

for im_ in bpy.data.images:
    if im_.type == "IMAGE" and im_.name != "Render Result": im_.scale(8, 8)
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "wolf_blockout.glb"), export_format="GLB", export_vertex_color="NONE")
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "wolf_meshy_kit.blend"))
log("exported assembled; parts:", len(parts))

# ---- flat parts sheet (same part names, parts keep their assembled orientation)
def group_of(n):
    if n.startswith("Head"): return 0
    if n.startswith("Body"): return 1
    if n.startswith("Pod"): return 2
    if n.startswith("Tail"): return 3
    if n.startswith("Leg_Front"): return 4
    return 5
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
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "wolf_parts_flat.glb"), export_format="GLB", export_vertex_color="NONE")
log("DONE. sheet %.1f x %.1f" % (W, H))
