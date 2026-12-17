"""Split painted head/body regions into pieces (cheetah trial). Where painted groups share one surface it is cut exactly along
the painted edge and both openings are capped; whole separate shells are never cut.  Peg on each child, socket in its parent.
  blender -b --factory-startup -P tools/kitpipe/paint_parts.py -- <regions.json> <source.glb> <out dir>"""
import bpy, bmesh, json, sys, os, math
from mathutils import Vector, Matrix, kdtree, geometry

args = sys.argv[sys.argv.index("--") + 1:]
regions, src, out = args[:3]
os.makedirs(out, exist_ok=True)
R = json.load(open(regions)); names = [g["name"] for g in R["groups"]]; REST = len(names)
lab = [g for g, n in R["rle"] for _ in range(n)]
BODY = REST
PARENT = {"lower jaw": "Upper jaw", "Head Cabin": "Upper jaw", "Upper jaw": "Body 1", "Body 2": "Body 1"}
PAR = {names.index(c): names.index(p) for c, p in PARENT.items()}
# ---- load, and label faces by matching centroids (Blender may reorder faces; glTF (x,y,z) -> Blender (x,-z,y))
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=os.path.abspath(src))
ob = next(o for o in bpy.context.scene.objects if o.type == "MESH")
bpy.context.view_layer.objects.active = ob
me = ob.data; me.transform(ob.matrix_world); ob.matrix_world = Matrix()
import struct
b = open(src, "rb").read(); n = struct.unpack("<I", b[12:16])[0]; j = json.loads(b[20:20+n]); bn = b[28+n:]
pr = j["meshes"][0]["primitives"][0]
def acc(i):
    a = j["accessors"][i]; v = j["bufferViews"][a["bufferView"]]; o = v.get("byteOffset", 0) + a.get("byteOffset", 0)
    k = {"SCALAR": 1, "VEC3": 3}[a["type"]]; f = {5126: "f", 5123: "H", 5125: "I"}[a["componentType"]]
    st = v.get("byteStride", k*struct.calcsize(f)); return [struct.unpack_from("<%d%s" % (k, f), bn, o+x*st) for x in range(a["count"])]
P = acc(pr["attributes"]["POSITION"]); I = [x[0] for x in acc(pr["indices"])]
tree = kdtree.KDTree(len(lab))
for f in range(len(lab)):
    c = [sum(P[I[3*f+k]][d] for k in range(3))/3 for d in range(3)]
    tree.insert((c[0], -c[2], c[1]), f)
tree.balance()
bm = bmesh.new(); bm.from_mesh(me); bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
L = bm.faces.layers.int.new("seg"); worst = 0.0
for f in bm.faces:
    _, i, d = tree.find(f.calc_center_median()); worst = max(worst, d); f[L] = lab[i] if lab[i] >= 0 else REST
print("faces", len(bm.faces), "worst label match", worst)

# ---- render helpers
def paint_mat(i):
    m = bpy.data.materials.new("p%d" % i); h = R["groups"][i]["color"][1:]
    m.diffuse_color = tuple(int(h[k:k+2], 16) / 255 for k in (0, 2, 4)) + (1,); return m
def shot(path, objs, view, color):
    sc = bpy.context.scene; sc.render.engine = "BLENDER_WORKBENCH"
    sc.display.shading.light = "STUDIO"; sc.display.shading.color_type = color; sc.display.shading.show_cavity = True
    pts = [o.matrix_world @ v.co for o in objs for v in o.data.vertices]
    lo = Vector(min(p[d] for p in pts) for d in range(3)); hi = Vector(max(p[d] for p in pts) for d in range(3)); c = (lo + hi) / 2
    cam = bpy.data.cameras.new("c"); cam.type = "ORTHO"; cam.ortho_scale = (hi - lo).length * 1.05
    co = bpy.data.objects.new("c", cam); sc.collection.objects.link(co); sc.camera = co
    d = Vector(view).normalized(); co.location = c + d * 3; co.rotation_euler = d.to_track_quat("Z", "Y").to_euler()
    sc.render.resolution_x = 1000; sc.render.resolution_y = 750; sc.render.filepath = os.path.abspath(path)
    sc.world = sc.world or bpy.data.worlds.new("w"); sc.world.color = (0.25, 0.27, 0.3)
    bpy.ops.render.render(write_still=True); bpy.data.objects.remove(co)


import numpy as np
uvl = bm.loops.layers.uv.active
def comps(faces, same):
    left = set(faces); out_ = []
    while left:
        f0 = left.pop(); st = [f0]; c = [f0]
        while st:
            g = st.pop()
            for e in g.edges:
                for h in e.link_faces:
                    if h in left and same(g, h): left.remove(h); st.append(h); c.append(h)
        out_.append(c)
    return out_
pieces = [[] for _ in range(REST + 1)]; bounds = {}
for sh in comps(list(bm.faces), lambda a, b_: True):
    cnt = [sum(1 for f in sh if f[L] == i) for i in range(REST)]
    if sum(1 for c in cnt if c >= 150) < 2:                              # a separate shell goes whole to whoever painted most of it
        i = cnt.index(max(cnt)) if sum(cnt) > 0.5 * len(sh) else REST
        pieces[i].append(sh); continue
    todo = [f for f in sh if f[L] == REST]                                # fused surface: fill unpainted gaps from their neighbours
    while todo:
        new = {}
        for f in todo:
            n_ = [h[L] for e in f.edges for h in e.link_faces if h[L] != REST]
            if n_: new[f] = max(set(n_), key=n_.count)
        if not new: break
        for f, i in new.items(): f[L] = i
        todo = [f for f in todo if f[L] == REST]
    for _ in range(3):                                                    # dabs and stray specks join what surrounds them
        for c in comps(sh, lambda a, b_: a[L] == b_[L]):
            if len(c) >= 80: continue
            n_ = [h[L] for f in c for e in f.edges for h in e.link_faces if h[L] != c[0][L]]
            if n_:
                i = max(set(n_), key=n_.count)
                for f in c: f[L] = i
    for f in sh:
        for e in f.edges:
            for h in e.link_faces:
                if h[L] != f[L]: bounds.setdefault((f[L], h[L]), []).append((e.verts[0].co + e.verts[1].co) / 2)
    for i in range(REST):
        part = [f for f in sh if f[L] == i]
        if part: pieces[i].append(part); print("cut piece", names[i], len(part), "faces from a fused surface of", len(sh))

def open_edges(o):
    nb = bmesh.new(); nb.from_mesh(o.data); n_ = sum(1 for e in nb.edges if len(e.link_faces) != 2); nb.free(); return n_
def obj(name, nb):
    m = bpy.data.meshes.new(name); nb.to_mesh(m); nb.free(); m.materials.append(me.materials[0])
    o = bpy.data.objects.new(name, m); bpy.context.scene.collection.objects.link(o); return o
def make(name, faces):
    nb = bmesh.new(); nu = nb.loops.layers.uv.new(me.uv_layers.active.name); vm = {}
    for f in faces:
        nf = nb.faces.new([vm.get(v) or vm.setdefault(v, nb.verts.new(v.co)) for v in f.verts])
        for a, c in zip(f.loops, nf.loops): c[nu].uv = a[uvl].uv
    edges = [e for e in nb.edges if len(e.link_faces) == 1]
    if edges:
        cap = bmesh.ops.holes_fill(nb, edges=edges, sides=0)["faces"]
        uv = nb.faces.ensure_lookup_table() or nb.faces[0].loops[0][nu].uv.copy()
        for f in cap:
            for l in f.loops: l[nu].uv = uv
    bmesh.ops.recalc_face_normals(nb, faces=nb.faces)
    return obj(name, nb)
def cylinder(a, b_, r, uv):
    d = b_ - a; nb = bmesh.new()
    bmesh.ops.create_cone(nb, cap_ends=True, segments=16, radius1=r, radius2=r, depth=d.length, matrix=Matrix.Translation((a + b_) / 2) @ d.to_track_quat("Z", "Y").to_matrix().to_4x4())
    nu = nb.loops.layers.uv.new(me.uv_layers.active.name)
    for f in nb.faces:
        for l in f.loops: l[nu].uv = uv
    return obj("cyl", nb)
def tree_of(o): return BVHTree.FromPolygons([v.co.copy() for v in o.data.vertices], [list(p.vertices) for p in o.data.polygons])
from mathutils.bvhtree import BVHTree
def uv_of(o): pts = sorted(tuple(x.uv) for x in o.data.uv_layers.active.data); return pts[len(pts) // 2]

objs = [[make("p%d_%d" % (i, k), fs) for k, fs in enumerate(pieces[i])] for i in range(REST + 1)]
for i in range(REST): print("group", names[i], "objects", sorted((len(o.data.polygons) for o in objs[i]), reverse=True)[:6], "open edges", sum(open_edges(o) for o in objs[i]))
centre = lambda os_: sum((v.co for o in os_ for v in o.data.vertices), Vector()) / sum(len(o.data.vertices) for o in os_)
big = [max(objs[i], key=lambda o: len(o.data.polygons)) for i in range(REST)]
pegs = [[] for _ in range(REST)]; axis = {}
for i in [names.index(n) for n in PARENT]:
    up = PAR[i]
    mid = bounds.get((i, up), [])
    if len(mid) >= 4:                                                     # cut joint: middle of the cut, square to it
        pt = sum(mid, Vector()) / len(mid)
        d = Vector(np.linalg.svd(np.array([tuple(v - pt) for v in mid]))[2][2].tolist()).normalized()
        if (centre(objs[up]) - centre(objs[i])).dot(d) < 0: d = -d
        target = big[up]; how = "cut"
    else:                                                                 # separate shells: where they overlap or come closest
        best = None
        for c in objs[i]:
            tc = tree_of(c)
            for p_ in objs[up]:
                t = tree_of(p_); n_ = len(tc.overlap(t))
                g_, va, vb = min(((v.co - t.find_nearest(v.co)[0]).length, v.co.copy(), t.find_nearest(v.co)[0]) for v in c.data.vertices)
                if best is None or (-n_, g_) < best[0]: best = ((-n_, g_), p_, (va + vb) / 2, c, tc.overlap(t))
        _, target, pt, c, ov = best
        if ov: pt = sum((c.data.polygons[a].center for a, _ in ov), Vector()) / len(ov)
        d = (centre(objs[up]) - centre(objs[i])).normalized(); how = "contact gap %.4f" % (0 if ov else best[0][1])
    r = 0.014
    cut = cylinder(pt - d * 0.004, pt + d * 0.031, r + 0.002, uv_of(target))
    before = open_edges(target)
    mod = target.modifiers.new("s", "BOOLEAN"); mod.operation = "DIFFERENCE"; mod.object = cut; mod.solver = "EXACT"
    bpy.context.view_layer.objects.active = target; bpy.ops.object.modifier_apply(modifier=mod.name); bpy.data.objects.remove(cut)
    pegs[i].append(cylinder(pt - d * 0.014, pt + d * 0.028, r, uv_of(big[i]))); axis[i] = d
    print("joint", names[i], "->", names[up], how, "open edges", before, open_edges(target), "faces left in parent", len(target.data.polygons))

ob.hide_render = True
parts = {}
for i in range(REST):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs[i] + pegs[i]: o.select_set(True)
    bpy.context.view_layer.objects.active = objs[i][0]; bpy.ops.object.join(); parts[i] = bpy.context.view_layer.objects.active
def shot(path, objs, view, color):
    sc = bpy.context.scene; sc.render.engine = "BLENDER_WORKBENCH"
    sc.display.shading.light = "STUDIO"; sc.display.shading.color_type = color; sc.display.shading.show_cavity = True
    pts = [o.matrix_world @ v.co for o in objs for v in o.data.vertices]
    lo = Vector(min(p[d] for p in pts) for d in range(3)); hi = Vector(max(p[d] for p in pts) for d in range(3)); c = (lo + hi) / 2
    cam = bpy.data.cameras.new("c"); cam.type = "ORTHO"; cam.ortho_scale = (hi - lo).length * 1.05
    co = bpy.data.objects.new("c", cam); sc.collection.objects.link(co); sc.camera = co
    d = Vector(view).normalized(); co.location = c + d * 3; co.rotation_euler = d.to_track_quat("Z", "Y").to_euler()
    sc.render.resolution_x = 1000; sc.render.resolution_y = 750; sc.render.filepath = os.path.abspath(path)
    sc.world = sc.world or bpy.data.worlds.new("w"); sc.world.color = (0.25, 0.27, 0.3)
    bpy.ops.render.render(write_still=True); bpy.data.objects.remove(co)

rest = objs[REST]
shot(os.path.join(out, "assembled.png"), list(parts.values()) + rest, (-0.55, -1, 0.35), "TEXTURE")
for o in rest: o.hide_render = True
head = names.index("Upper jaw")
for n, v in (("lower jaw", (-0.05, 0, -0.09)), ("Head Cabin", (-0.02, 0, 0.11)), ("Upper jaw", (-0.13, 0, 0.02)), ("Body 2", (0.24, 0, 0))):
    i = names.index(n); off = Vector(v)
    if n in ("lower jaw", "Head Cabin"): off += Vector((-0.13, 0, 0.02))
    parts[i].data.transform(Matrix.Translation(off))
shot(os.path.join(out, "apart.png"), list(parts.values()), (-0.25, -1, 0.3), "TEXTURE")
