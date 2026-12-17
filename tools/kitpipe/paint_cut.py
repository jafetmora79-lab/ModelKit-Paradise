"""Split painted regions (Region Painter export) into parts along the source mesh's closed shells, with a peg/socket per joint.
  blender -b --factory-startup -P tools/kitpipe/paint_cut.py -- <regions.json> <source.glb> <out dir> [look]
Groups are named '<bottom|middle|upper> leg <n>': each leg chains bottom -> middle -> upper -> unpainted body.
'look' only renders what was painted; 'export' writes parts.json for paint_install.py (no body joints) instead of rendering. Source units are kept; the source file is never modified."""
import bpy, bmesh, json, sys, os, math
from mathutils import Vector, Matrix, kdtree, geometry

args = sys.argv[sys.argv.index("--") + 1:]
regions, src, out = args[:3]; look = "look" in args[3:]
os.makedirs(out, exist_ok=True)
R = json.load(open(regions)); names = [g["name"] for g in R["groups"]]; BODY = len(names)
lab = [g for g, n in R["rle"] for _ in range(n)]
ORDER = {"bottom": 0, "middle": 1, "upper": 2}
chain = {}
for i, nm in enumerate(names if all(' leg ' in n for n in names) else []): chain.setdefault(int(nm.split()[-1]), [None] * 3)[ORDER[nm.split()[0].lower()]] = i
PARENT = {c[k]: (c[k + 1] if k < 2 else BODY) for c in chain.values() for k in range(3)}
CHILDREN_FIRST = [c[k] for k in range(3) for _, c in sorted(chain.items())]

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
    seen = set()
    for f0 in bm.faces:
        if f0 in seen: continue
        st = [f0]; seen.add(f0); sh = []
        while st:
            g = st.pop(); sh.append(g)
            for e in g.edges:
                for h in e.link_faces:
                    if h not in seen: seen.add(h); st.append(h)
        cnt = [sum(1 for f in sh if f[L] == i) for i in range(BODY)]
        if sum(cnt) > 20: print("shell", len(sh), {names[i]: c for i, c in enumerate(cnt) if c}, "centre", [round(sum(v.co[d] for f in sh for v in f.verts) / (3 * len(sh)), 2) for d in range(3)])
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
    seg = cnt.index(max(cnt)) if sum(cnt) > (0.3 if len(sh) < 100 else 0.5) * len(sh) else BODY
    shells.append((seg, sh))
    if seg == BODY and sum(cnt) > 20: print("unused paint: shell of", len(sh), "faces has", sum(cnt), "painted", [names[i] for i in range(BODY) if cnt[i]])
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
for i in range(BODY): print("group", names[i], "shells", [len(o.data.polygons) for o in segs[i]])
def box(o):
    pts = [v.co for v in o.data.vertices]
    return Vector(min(p[d] for p in pts) for d in range(3)), Vector(max(p[d] for p in pts) for d in range(3))
def near(a, c, m=0.02):
    (l1, h1), (l2, h2) = box(a), box(c)
    return all(l1[d] <= h2[d] + m and l2[d] <= h1[d] + m for d in range(3))
import numpy as np
planes = {}
for i in range(BODY):
    if segs[i]: continue
    cnt, k = max((sum(1 for f in sh if f[L] == i), k) for k, (_, sh) in enumerate(shells))
    j_, sh = shells[k]; assert cnt > 30 and j_ == PARENT[i], "no shell and no fused parent for " + names[i]
    mid = [e.verts[0].co.lerp(e.verts[1].co, 0.5) for f in sh if f[L] == i for e in f.edges if any(h[L] != i for h in e.link_faces)]
    c0 = sum(mid, Vector()) / len(mid)
    nv = Vector(np.linalg.svd(np.array([tuple(v - c0) for v in mid]))[2][2].tolist()).normalized()
    mine = sum((f.calc_center_median() for f in sh if f[L] == i), Vector()) / cnt
    if (mine - c0).dot(nv) > 0: nv = -nv                    # normal points from the cut into the parent
    whole = next(o for o in segs[j_] if len(o.data.polygons) == len(sh))
    def half(name, keep_parent):
        nb = bmesh.new(); nb.from_mesh(whole.data)
        bmesh.ops.bisect_plane(nb, geom=nb.verts[:] + nb.edges[:] + nb.faces[:], plane_co=c0, plane_no=nv, clear_inner=keep_parent, clear_outer=not keep_parent)
        cap = bmesh.ops.holes_fill(nb, edges=[e for e in nb.edges if len(e.link_faces) == 1], sides=0)["faces"]
        u_ = nb.loops.layers.uv.active; uv = next(l[u_].uv.copy() for f in nb.faces if f not in cap for l in f.loops)
        for f in cap:
            for l in f.loops: l[u_].uv = uv
        centre_ = sum((f.calc_center_median() for f in cap), Vector()) / max(len(cap), 1)
        m = bpy.data.meshes.new(name); nb.to_mesh(m); nb.free(); m.materials.append(me.materials[0])
        o = bpy.data.objects.new(name, m); bpy.context.scene.collection.objects.link(o); return o, centre_
    child, cc = half(names[i] + "_cut", False); parent, _ = half(names[j_] + "_cut", True)
    segs[i] = [child]; segs[j_][segs[j_].index(whole)] = parent; bpy.data.objects.remove(whole)
    planes[i] = (cc, nv)
    print("cut", names[i], "from", names[j_], "boundary points", len(mid), "open edges", open_edges(child), open_edges(parent))
joints = []; pegs = [[] for _ in range(BODY + 1)]; placed = {}
for i in CHILDREN_FIRST:
    up = PARENT[i]
    if "export" in args[3:] and up == BODY: continue          # the game reuses the body's existing sockets
    def gap(c, p_):
        t = tree_of(p_); return min(((v.co - t.find_nearest(v.co)[0]).length, v.co.copy(), t.find_nearest(v.co)[0]) for v in c.data.vertices)
    cands = [(-len(overlap(c, p_)), gap(c, p_)[0], ci, pi) for ci, c in enumerate(segs[i]) for pi, p_ in enumerate(segs[up]) if near(c, p_)]
    n_, g_, ci, pi = min(cands); n_ = -n_
    c, p_ = segs[i][ci], segs[up][pi]
    if n_: pt = sum((c.data.polygons[a].center for a, _ in overlap(c, p_)), Vector()) / n_
    else: _, va, vb = gap(c, p_); pt = (va + vb) / 2
    print("contact", names[i], "overlapping pairs", n_, "gap", round(0.0 if n_ else g_, 4))
    target = centre([p_]) if up == BODY else centre(segs[up])
    d = (target - centre(segs[i])).normalized()
    r = max(0.008, min(0.016, 0.22 * min(c.dimensions)))
    # place the peg where most of its surface is buried inside the two parts (so nothing shows once assembled)
    ct = [tree_of(o) for o in segs[i]]; pts_ = [tree_of(o) for o in ([p_] if up == BODY else segs[up])]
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
    for x in range(-3, 4):
        for y in range(-3, 4):
            for z in (-0.01, -0.005, 0.0, 0.005, 0.01):
                q = pt + u * x * 0.007 + w * y * 0.007 + d * z
                if not (inside(q - d * 0.014, ct) and inside(q + d * 0.026, pts_)): continue
                samples = [q + d * t_ + o for t_ in (-0.014, -0.006, 0.002, 0.01, 0.018, 0.026) for o in ring]
                sc_ = sum(inside(v, ct + pts_) for v in samples) / len(samples) - 0.01 * (abs(x) + abs(y)) / 10
                if best is None or sc_ > best[0]: best = (sc_, q)
    if i in planes: pt, d = planes[i]
    elif best: pt = best[1]
    print("peg", names[i], "buried fraction", round(best[0], 2) if best else "no fully seated spot")
    mouth = 0.0; tip = 0.028
    uvc, uvp = neutral_uv(c), neutral_uv(p_)
    before = open_edges(p_)
    cut = cylinder("cut", pt + d * (mouth - 0.004), pt + d * (tip + 0.003), r + 0.002, uvp)
    mod = p_.modifiers.new("socket", "BOOLEAN"); mod.operation = "DIFFERENCE"; mod.object = cut; mod.solver = "EXACT"
    bpy.context.view_layer.objects.active = p_; bpy.ops.object.modifier_apply(modifier=mod.name); bpy.data.objects.remove(cut)
    pegs[i].append(cylinder("peg%d" % i, pt - d * 0.014, pt + d * tip, r, uvc))
    joints.append(dict(child=names[i], parent=names[up] if up < BODY else "body", point=list(pt), axis=list(d), radius=r, tip=tip, mouth=mouth, open_edges=[before, open_edges(p_)]))
    print("joint", names[i], "->", joints[-1]["parent"], "r", round(r, 4), "contact", n_, "mouth", round(mouth, 3), "tip", round(tip, 3), "open edges before/after", before, open_edges(p_))
json.dump(joints, open(os.path.join(out, "joints.json"), "w"), indent=1)

if "export" in args[3:]:
    dump = {}
    for i in range(BODY):
        tris = []
        for o in segs[i] + pegs[i]:
            m = o.data; m.calc_loop_triangles(); u_ = m.uv_layers.active.data
            for t in m.loop_triangles: tris.append([[list(m.vertices[m.loops[l].vertex_index].co), list(u_[l].uv)] for l in t.loops])
        dump[names[i]] = tris
    json.dump(dump, open(os.path.join(out, "parts.json"), "w"))
    sys.exit(0)
# ---- join each part, render the whole model assembled and with the legs pulled apart
ob.hide_render = True
parts = {}
for i in range(BODY):
    bpy.ops.object.select_all(action="DESELECT")
    for o in segs[i] + pegs[i]: o.select_set(True)
    bpy.context.view_layer.objects.active = segs[i][0]; bpy.ops.object.join(); parts[i] = bpy.context.view_layer.objects.active; parts[i].name = names[i]
for i in range(BODY): print("part", names[i], "faces", len(parts[i].data.polygons))
allp = list(parts.values()) + segs[BODY]
views = {"top": (0, -0.02, 1), "side": (-0.45, -1, 0.5)}
for k, v in views.items(): shot(os.path.join(out, "assembled_%s.png" % k), allp, v, "TEXTURE")
axis = {names.index(j_["child"]): Vector(j_["axis"]) for j_ in joints}
for i in range(BODY):
    off = Vector(); k = i
    while k != BODY: off -= axis[k] * 0.065; k = PARENT[k]
    parts[i].data.transform(Matrix.Translation(off))
for k, v in views.items(): shot(os.path.join(out, "apart_%s.png" % k), allp, v, "TEXTURE")
