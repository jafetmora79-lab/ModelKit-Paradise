"""Split painted regions (Region Painter export) into parts along the source mesh's closed shells, with a peg/socket per joint.
  blender -b --factory-startup -P tools/kitpipe/paint_cut.py -- <regions.json> <source.glb> <out dir> [look]
Group order in the file is child -> parent (tip first); the last group joins the unpainted body.
'look' only renders what was painted. Source units are kept; the source file is never modified."""
import bpy, bmesh, json, sys, os, math
from mathutils import Vector, Matrix, kdtree, geometry

args = sys.argv[sys.argv.index("--") + 1:]
regions, src, out = args[:3]; look = "look" in args[3:]
os.makedirs(out, exist_ok=True)
R = json.load(open(regions)); names = [g["name"] for g in R["groups"]]; BODY = len(names)
lab = [g for g, n in R["rle"] for _ in range(n)]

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
    _, i, d = tree.find(f.calc_center_median()); worst = max(worst, d); f[L] = lab[i] if lab[i] >= 0 else BODY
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

if look:
    lm = bpy.data.meshes.new("look"); bm.to_mesh(lm); lo = bpy.data.objects.new("look", lm); bpy.context.scene.collection.objects.link(lo)
    lm.materials.clear()
    for i in range(BODY): lm.materials.append(paint_mat(i))
    grey = bpy.data.materials.new("g"); grey.diffuse_color = (0.55, 0.55, 0.57, 1); lm.materials.append(grey)
    seg = lm.attributes["seg"].data
    for p in lm.polygons: p.material_index = seg[p.index].value
    ob.hide_render = True
    shot(os.path.join(out, "painted_top.png"), [lo], (0, -0.05, 1), "MATERIAL")
    shot(os.path.join(out, "painted_side.png"), [lo], (-0.25, -1, 0.35), "MATERIAL")
    for i in range(BODY):
        fs = [f for f in bm.faces if f[L] == i]; seen = set(); comps = []
        for f in fs:
            if f in seen: continue
            st = [f]; seen.add(f); k = 0
            while st:
                g = st.pop(); k += 1
                for e in g.edges:
                    for h in e.link_faces:
                        if h not in seen and h[L] == i: seen.add(h); st.append(h)
            comps.append(k)
        print(names[i], "faces", len(fs), "connected chunks", sorted(comps, reverse=True)[:8])
    sys.exit(0)

# ---- shells: each closed shell goes whole to the group that painted most of it (no visible surface is cut)
from mathutils.bvhtree import BVHTree
seen = set(); shells = []
for f0 in bm.faces:
    if f0 in seen: continue
    st = [f0]; seen.add(f0); sh = []
    while st:
        g = st.pop(); sh.append(g)
        for e in g.edges:
            for h in e.link_faces:
                if h not in seen: seen.add(h); st.append(h)
    cnt = [sum(1 for f in sh if f[L] == i) for i in range(BODY)]
    seg = cnt.index(max(cnt)) if sum(cnt) > 0.5 * len(sh) else BODY
    shells.append((seg, sh))
uvl = bm.loops.layers.uv.active

def make(name, faces):
    nb = bmesh.new(); nu = nb.loops.layers.uv.new(me.uv_layers.active.name); vm = {}
    for f in faces:
        nf = nb.faces.new([vm.get(v) or vm.setdefault(v, nb.verts.new(v.co)) for v in f.verts])
        for a, c in zip(f.loops, nf.loops): c[nu].uv = a[uvl].uv
    m = bpy.data.meshes.new(name); nb.to_mesh(m); nb.free(); m.materials.append(me.materials[0])
    o = bpy.data.objects.new(name, m); bpy.context.scene.collection.objects.link(o); return o

def tree_of(o): return BVHTree.FromPolygons([v.co.copy() for v in o.data.vertices], [list(p.vertices) for p in o.data.polygons])
def neutral_uv(o):
    u = o.data.uv_layers.active.data; pts = sorted((tuple(x.uv) for x in u)); return pts[len(pts)//2]
def cylinder(name, a, b_, r, uv):
    d = b_ - a; nb = bmesh.new()
    bmesh.ops.create_cone(nb, cap_ends=True, segments=16, radius1=r, radius2=r, depth=d.length, matrix=Matrix.Translation((a + b_) / 2) @ d.to_track_quat("Z", "Y").to_matrix().to_4x4())
    nu = nb.loops.layers.uv.new(me.uv_layers.active.name)
    for f in nb.faces:
        for l in f.loops: l[nu].uv = uv
    m = bpy.data.meshes.new(name); nb.to_mesh(m); nb.free(); m.materials.append(me.materials[0])
    o = bpy.data.objects.new(name, m); bpy.context.scene.collection.objects.link(o); return o
def open_edges(o):
    nb = bmesh.new(); nb.from_mesh(o.data); n_ = sum(1 for e in nb.edges if len(e.link_faces) != 2); nb.free(); return n_

segs = [[make("%s_%d" % (names[i] if i < BODY else "body", k), sh) for k, (s_, sh) in enumerate(shells) if s_ == i] for i in range(BODY + 1)]
def overlap(a, c): return tree_of(a).overlap(tree_of(c))
centre = lambda objs: sum((v.co for o in objs for v in o.data.vertices), Vector()) / sum(len(o.data.vertices) for o in objs)
joints = []; pegs = [[] for _ in range(BODY + 1)]
for i in range(BODY):
    def gap(c, p_):
        t = tree_of(p_); return min(((v.co - t.find_nearest(v.co)[0]).length, v.co.copy(), t.find_nearest(v.co)[0]) for v in c.data.vertices)
    cands = [(-len(overlap(c, p_)), gap(c, p_)[0], ci, pi) for ci, c in enumerate(segs[i]) for pi, p_ in enumerate(segs[i + 1])]
    n_, g_, ci, pi = min(cands); n_ = -n_
    c, p_ = segs[i][ci], segs[i + 1][pi]
    if n_: pt = sum((c.data.polygons[a].center for a, _ in overlap(c, p_)), Vector()) / n_
    else: _, va, vb = gap(c, p_); pt = (va + vb) / 2
    print("contact", names[i], "overlapping pairs", n_, "gap", round(0.0 if n_ else g_, 4))
    target = centre([p_]) if i + 1 == BODY else centre(segs[i + 1])
    d = (target - centre(segs[i])).normalized()
    r = max(0.008, min(0.016, 0.22 * min(c.dimensions)))
    # place the peg where most of its surface is buried inside the two parts (so nothing shows once assembled)
    ct = [tree_of(o) for o in segs[i]]; pts_ = [tree_of(o) for o in segs[i + 1]]
    def inside(q, trees):
        for t in trees:
            k, o = 0, q.copy()
            while k < 40:
                h = t.ray_cast(o, Vector((0.5773, 0.5774, 0.5772)))[0]
                if h is None: break
                k += 1; o = h + Vector((0.5773, 0.5774, 0.5772)) * 1e-6
            if k % 2: return True
        return False
    u = d.orthogonal().normalized(); w = d.cross(u); best = None
    ring = [(u * math.cos(k * math.pi / 4) + w * math.sin(k * math.pi / 4)) * r for k in range(8)]
    for x in range(-5, 6):
        for y in range(-5, 6):
            for z in (-0.012, -0.006, 0.0, 0.006, 0.012):
                q = pt + u * x * 0.005 + w * y * 0.005 + d * z
                if not (inside(q - d * 0.014, ct) and inside(q + d * 0.026, pts_)): continue
                samples = [q + d * t_ + o for t_ in (-0.014, -0.006, 0.002, 0.01, 0.018, 0.026) for o in ring]
                sc_ = sum(inside(v, ct + pts_) for v in samples) / len(samples) - 0.01 * (abs(x) + abs(y)) / 10
                if best is None or sc_ > best[0]: best = (sc_, q)
    if best: pt = best[1]
    print("peg", names[i], "buried fraction", round(best[0], 2) if best else "no fully seated spot")
    mouth = 0.0; tip = 0.028
    uvc, uvp = neutral_uv(c), neutral_uv(p_)
    before = open_edges(p_)
    cut = cylinder("cut", pt + d * (mouth - 0.004), pt + d * (tip + 0.003), r + 0.002, uvp)
    mod = p_.modifiers.new("socket", "BOOLEAN"); mod.operation = "DIFFERENCE"; mod.object = cut; mod.solver = "EXACT"
    bpy.context.view_layer.objects.active = p_; bpy.ops.object.modifier_apply(modifier=mod.name); bpy.data.objects.remove(cut)
    pegs[i].append(cylinder("peg%d" % i, pt - d * 0.014, pt + d * tip, r, uvc))
    joints.append(dict(child=names[i], parent=names[i + 1] if i + 1 < BODY else "body", point=list(pt), axis=list(d), radius=r, tip=tip, mouth=mouth, open_edges=[before, open_edges(p_)]))
    print("joint", names[i], "->", joints[-1]["parent"], "r", round(r, 4), "contact", n_, "mouth", round(mouth, 3), "tip", round(tip, 3), "open edges before/after", before, open_edges(p_))
json.dump(joints, open(os.path.join(out, "joints.json"), "w"), indent=1)

# ---- join each part, render assembled and pulled apart
ob.hide_render = True
body_i = max(range(len(segs[BODY])), key=lambda k: len(overlap(segs[BODY][k], segs[BODY - 1][0])) + sum(len(overlap(segs[BODY][k], o)) for o in segs[BODY - 1][1:]))
body = segs[BODY][body_i]
for k, o in enumerate(segs[BODY]):
    if k != body_i: o.hide_render = True
parts = []
for i in range(BODY):
    bpy.ops.object.select_all(action="DESELECT")
    objs = segs[i] + pegs[i]
    for o in objs: o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]; bpy.ops.object.join(); parts.append(bpy.context.view_layer.objects.active); parts[-1].name = names[i]
for i, o in enumerate(parts): print("part", o.name, "faces", len(o.data.polygons))
allp = parts + [body]
views = {"a": (-1, -0.35, 0.3), "b": (-0.35, -0.3, 1)}
for k, v in views.items(): shot(os.path.join(out, "assembled_%s.png" % k), allp, v, "TEXTURE")
off = Vector()
for i in range(BODY - 1, -1, -1):
    off = off - Vector(joints[i]["axis"]) * 0.085; parts[i].location = off
bpy.context.view_layer.update()
def shot_moved(path, view):
    for o in parts: o.data.transform(Matrix.Translation(o.location)); o.location = Vector()
    shot(path, allp, view, "TEXTURE")
for k, v in views.items(): shot_moved(os.path.join(out, "apart_%s.png" % k), v)
