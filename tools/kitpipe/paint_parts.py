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
L = bm.faces.layers.int.new("seg"); SRC = bm.faces.layers.int.new("src"); worst = 0.0
for f in bm.faces:
    _, i, d = tree.find(f.calc_center_median()); worst = max(worst, d); f[L] = lab[i] if lab[i] >= 0 else REST; f[SRC] = i + 1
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
    left = dict.fromkeys(faces); out_ = []
    while left:
        f0 = next(iter(left)); del left[f0]; st = [f0]; c = [f0]
        while st:
            g = st.pop()
            for e in g.edges:
                for h in e.link_faces:
                    if h in left and same(g, h): del left[h]; st.append(h); c.append(h)
        out_.append(c)
    return out_
import numpy as np
pieces = [[] for _ in range(REST + 1)]; bounds = {}
planes = []                                                               # (point, unit normal) of every flat cut made
def bisect(faces, co, no):
    fs = list(dict.fromkeys(faces))
    geom = list(dict.fromkeys(v for f in fs for v in f.verts)) + list(dict.fromkeys(e for f in fs for e in f.edges)) + fs
    bmesh.ops.bisect_plane(bm, geom=geom, plane_co=co, plane_no=no, dist=1e-6)
def whole_shell(f0):
    seen = {f0: None}; st = [f0]
    while st:
        g = st.pop()
        for e in g.edges:
            for h in e.link_faces:
                if h not in seen: seen[h] = None; st.append(h)
    return list(seen)
def flat_cuts(sh):
    anchor = max(sh, key=lambda f: -f.calc_center_median().x).verts[0]        # a nose vertex, survives every cut
    mean = lambda fs: sum((f.calc_center_median() for f in fs), Vector()) / len(fs)
    for child in ("lower jaw", "Head Cabin"):
        c = names.index(child); own = [f for f in sh if f[L] == c]
        edge = [(e.verts[0].co + e.verts[1].co) / 2 for f in own for e in f.edges for h in e.link_faces if h[L] not in (c, REST)]
        if len(edge) < 6: continue
        co = sum(edge, Vector()) / len(edge)
        no = Vector(np.linalg.svd(np.array([tuple(v - co) for v in edge]))[2][2].tolist()).normalized()
        if (mean(own) - co).dot(no) < 0: no = -no                              # normal points into the child
        lo = [min(v.co[d] for f in own for v in f.verts) - 0.012 for d in range(3)]
        hi = [max(v.co[d] for f in own for v in f.verts) + 0.012 for d in range(3)]
        near = [f for f in sh if all(lo[d] <= f.calc_center_median()[d] <= hi[d] for d in range(3))]
        bisect(near, co, no); sh = whole_shell(anchor.link_faces[0]); planes.append((co.copy(), no.copy()))
        side = lambda f: (f.calc_center_median() - co).dot(no) > 0
        inbox = lambda f: all(lo[d] <= f.calc_center_median()[d] <= hi[d] for d in range(3))
        st = [f for f in sh if f[L] == c and side(f)]; got = dict.fromkeys(st)
        while st:
            g = st.pop()
            for e in g.edges:
                for h in e.link_faces:
                    if h not in got and side(h) and inbox(h): got[h] = None; st.append(h)
        other = names.index(PARENT[child])
        stolen = sum(1 for f in got if f[L] != c); given = sum(1 for f in sh if f[L] == c and not side(f))
        for f in sh:
            if f in got: f[L] = c
            elif f[L] == c and not side(f): f[L] = other
        print("flat cut", child, "faces", len(got), "taken from neighbours", stolen, "handed back", given)
    # back of the lower jaw: loose neck bits behind the chin stay with the neck
    jaw = names.index("lower jaw")
    xs = sorted(f.calc_center_median().x for f in sh if f[L] == jaw); xj = xs[int(0.8 * (len(xs) - 1))]
    lo = [min(v.co[d] for f in sh if f[L] == jaw for v in f.verts) - 0.005 for d in range(3)]
    hi = [max(v.co[d] for f in sh if f[L] == jaw for v in f.verts) + 0.005 for d in range(3)]
    co, no = Vector((xj, (lo[1] + hi[1]) / 2, (lo[2] + hi[2]) / 2)), Vector((1, 0, 0))
    bisect([f for f in sh if all(lo[d] <= f.calc_center_median()[d] <= hi[d] for d in range(3))], co, no); sh = whole_shell(anchor.link_faces[0]); planes.append((co.copy(), no.copy()))
    n_ = 0
    for f in sh:
        if f[L] == jaw and f.calc_center_median().x > xj: f[L] = names.index("Body 1"); n_ += 1
    print("jaw trimmed at x", round(xj, 3), "faces left with the neck", n_)
    # waist: the spine runs through from the neck to the hips; cut it where it is thinnest
    best = None
    for k in range(17):
        x = -0.15 + k * 0.005
        pts = [e.verts[0].co.lerp(e.verts[1].co, (x - e.verts[0].co.x) / (e.verts[1].co.x - e.verts[0].co.x))
               for e in dict.fromkeys(e for f in sh for e in f.edges) if (e.verts[0].co.x - x) * (e.verts[1].co.x - x) < 0]
        if len(pts) < 3: continue
        area = (max(q.y for q in pts) - min(q.y for q in pts)) * (max(q.z for q in pts) - min(q.z for q in pts))
        if best is None or area < best[0]: best = (area, x, sum(pts, Vector()) / len(pts))
    if best:
        _, x, mid = best; co, no = Vector((x, mid.y, mid.z)), Vector((1, 0, 0))
        bisect(sh, co, no); sh = whole_shell(anchor.link_faces[0]); planes.append((co.copy(), no.copy()))
        rear = names.index("Body 2"); front = names.index("Body 1"); n_ = 0
        for f in sh:
            if f.calc_center_median().x > x and f[L] in (front, rear): f[L] = rear; n_ += 1
            elif f[L] == rear: f[L] = front
        print("waist cut at x", round(x, 3), "spine faces to Body 2", n_)
    return sh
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
            if n_: new[f] = max(dict.fromkeys(n_), key=n_.count)
        if not new: break
        for f, i in new.items(): f[L] = i
        todo = [f for f in todo if f[L] == REST]
    for _ in range(3):                                                    # dabs and stray specks join what surrounds them
        for c in comps(sh, lambda a, b_: a[L] == b_[L]):
            if len(c) >= 80: continue
            n_ = [h[L] for f in c for e in f.edges for h in e.link_faces if h[L] != c[0][L]]
            if n_:
                i = max(dict.fromkeys(n_), key=n_.count)
                for f in c: f[L] = i
    sh = flat_cuts(sh)
    for f in sh:
        for e in f.edges:
            for h in e.link_faces:
                if h[L] != f[L]: bounds.setdefault((f[L], h[L]), []).append((e.verts[0].co + e.verts[1].co) / 2)
    for i in range(REST):
        part = [f for f in sh if f[L] == i]
        if part: pieces[i].append(part); print("cut piece", names[i], len(part), "faces from a fused surface of", len(sh))

def plain_uv(shade=0.22):
    img = next(n.image for n in me.materials[0].node_tree.nodes if n.type == "TEX_IMAGE" and n.image)
    w, h = img.size; px = np.array(img.pixels[:], dtype=np.float32).reshape(h, w, 4)[:, :, :3]
    at = lambda uv: px[int(uv.y % 1 * (h - 1)), int(uv.x % 1 * (w - 1))]
    best = None
    for poly in me.polygons:
        uvs = [me.uv_layers.active.data[i].uv for i in poly.loop_indices]
        m = sum(uvs, Vector((0, 0))) / len(uvs)
        cols = [at(m.lerp(u, 0.6)) for u in uvs] + [at(m)]
        score = sum(float(np.abs(c - shade).sum() + 2 * (c.max() - c.min())) for c in cols)
        if best is None or score < best[0]: best = (score, m.copy())
    return best[1]
PLAIN = plain_uv()
PANEL = plain_uv(0.45)
def open_edges(o):
    nb = bmesh.new(); nb.from_mesh(o.data); n_ = sum(1 for e in nb.edges if len(e.link_faces) != 2); nb.free(); return n_
def obj(name, nb):
    m = bpy.data.meshes.new(name); nb.to_mesh(m); nb.free(); m.materials.append(me.materials[0])
    o = bpy.data.objects.new(name, m); bpy.context.scene.collection.objects.link(o); return o
def make(name, faces):
    nb = bmesh.new(); nu = nb.loops.layers.uv.new(me.uv_layers.active.name); ns = nb.faces.layers.int.new("src"); vm = {}
    for f in faces:
        nf = nb.faces.new([vm.get(v) or vm.setdefault(v, nb.verts.new(v.co)) for v in f.verts])
        for a, c in zip(f.loops, nf.loops): c[nu].uv = a[uvl].uv
        nf[ns] = f[SRC]
    old = set(nb.faces)
    for co, no in planes:
        edges = [e for e in nb.edges if len(e.link_faces) == 1 and all(abs((v.co - co).dot(no)) < 2e-5 for v in e.verts)]
        if edges: bmesh.ops.triangle_fill(nb, edges=edges, use_beauty=True, normal=no)
    edges = [e for e in nb.edges if len(e.link_faces) == 1]
    from mathutils.geometry import tessellate_polygon
    if len(planes) > 2:                                                   # waist: the spine section is small and round, close it directly
        co, no = planes[1 + 1] if len(planes) == 3 else planes[-1]
        ring = [v for v in nb.verts if abs((v.co - co).dot(no)) < 2e-5 and any(len(e.link_faces) == 1 for e in v.link_edges)]
        if len(ring) >= 3:
            c_ = sum((v.co for v in ring), Vector()) / len(ring)
            if all((v.co - c_).length < 0.03 for v in ring):
                ring.sort(key=lambda v: np.arctan2(v.co.z - c_.z, v.co.y - c_.y))
                try: nb.faces.new(ring)
                except ValueError: pass
    edges = [e for e in nb.edges if len(e.link_faces) == 1]
    nb.edges.index_update(); left = dict.fromkeys(sorted(edges, key=lambda e: e.index))   # whatever is still open: close loop by loop
    while left:
        e = next(iter(left)); del left[e]; chain = [e.verts[0], e.verts[1]]
        while chain[-1] != chain[0]:
            nxt = next((g for g in chain[-1].link_edges if g in left), None)
            if not nxt: break
            del left[nxt]; chain.append(nxt.other_vert(chain[-1]))
        if chain[0] == chain[-1]: chain.pop()
        if len(chain) < 3: continue
        Q = np.array([tuple(x.co) for x in chain]); Q = Q - Q.mean(0)
        at_cut = any(sum(abs((x.co - co).dot(no)) < 0.004 for x in chain) >= max(3, 0.25 * len(chain)) for co, no in planes)
        if not at_cut and np.abs(Q @ np.linalg.svd(Q)[2][2]).max() > 0.003: continue   # a twisted rim away from a cut stays open: filling it makes spikes
        faces_ = [chain]
        if planes:                                                        # a rim that turns a corner (jaw cut + back cut) is closed as two flat faces
            co, no = planes[0]; flag = [abs((x.co - co).dot(no)) < 2e-5 for x in chain]
            if 3 <= sum(flag) <= len(chain) - 2:
                m_ = len(chain); end = [flag[k] and not (flag[k - 1] and flag[(k + 1) % m_]) for k in range(m_)]
                faces_ = [[x for k, x in enumerate(chain) if flag[k]], [x for k, x in enumerate(chain) if not flag[k] or end[k]]]
        for part in faces_:
            if len(part) < 3: continue
            for tri in tessellate_polygon([[x.co for x in part]]):
                try: nb.faces.new([part[k] for k in tri])
                except ValueError: pass
    for f in nb.faces:
        if f not in old:
            f.smooth = False; f[ns] = 0
            for l in f.loops: l[nu].uv = PLAIN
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

def flat_socket(child, parent, co, no, toward, uv):
    from mathutils.geometry import tessellate_polygon
    n = no.normalized(); n = n if n.dot(toward) >= 0 else -n               # from the child into the parent
    u = n.orthogonal().normalized(); v = n.cross(u)
    to2 = lambda q: ((q - co).dot(u), (q - co).dot(v))
    def loops(o):
        nb = bmesh.new(); nb.from_mesh(o.data)
        nu = nb.loops.layers.uv.verify(); nb.normal_update()
        caps = [f for f in nb.faces if all((l[nu].uv - PLAIN).length < 1e-6 for l in f.loops) and abs(f.normal.dot(n)) > 0.7 and abs((f.calc_center_median() - co).dot(n)) < 0.006]
        cs = set(caps)
        rim = [e for e in nb.edges if sum(f in cs for f in e.link_faces) == 1]
        left = dict.fromkeys(rim); out_ = []
        while left:
            e = next(iter(left)); del left[e]; chain = [e.verts[0], e.verts[1]]
            while True:
                nxt = next((g for g in chain[-1].link_edges if g in left), None)
                if not nxt: break
                del left[nxt]; chain.append(nxt.other_vert(chain[-1]))
            if chain[0] == chain[-1]: chain.pop()
            if len(chain) > 2: out_.append(chain)
        return nb, caps, out_
    def inside(q, poly):
        c = False
        for a_, b_ in zip(poly, poly[1:] + poly[:1]):
            if (a_[1] > q[1]) != (b_[1] > q[1]) and q[0] < (b_[0] - a_[0]) * (q[1] - a_[1]) / (b_[1] - a_[1]) + a_[0]: c = not c
        return c
    def dist(q, poly):
        best = 9.0
        for a_, b_ in zip(poly, poly[1:] + poly[:1]):
            ex, ey = b_[0] - a_[0], b_[1] - a_[1]; L2 = ex * ex + ey * ey or 1e-12
            t = max(0, min(1, ((q[0] - a_[0]) * ex + (q[1] - a_[1]) * ey) / L2))
            best = min(best, ((q[0] - a_[0] - t * ex) ** 2 + (q[1] - a_[1] - t * ey) ** 2) ** 0.5)
        return best
    C, P = loops(child), loops(parent)
    polys = [[[to2(x.co) for x in l] for l in side[2]] for side in (C, P)]
    if not polys[0] or not polys[1]: print("  no cap loops", len(polys[0]), len(polys[1])); return None
    allp = [q for side in polys for l in side for q in l]
    best = (0, None)
    xs, ys = [q[0] for q in allp], [q[1] for q in allp]
    for a_ in range(61):
        for b_ in range(61):
            q = (min(xs) + (max(xs) - min(xs)) * a_ / 60, min(ys) + (max(ys) - min(ys)) * b_ / 60)
            if not all(sum(inside(q, l) for l in side) % 2 for side in polys): continue
            m = min(dist(q, l) for side in polys for l in side)
            if m > best[0]: best = (m, q)
    if best[0] < 0.0035: print("  clearance only", round(best[0], 4)); return None
    q = best[1]; r = min(0.012, best[0] * 0.6); pt = co + u * q[0] + v * q[1]
    nb, caps, chains = P
    mine = [l for l in chains if inside(q, [to2(x.co) for x in l])]
    outer = min(mine, key=lambda l: (max(to2(x.co)[0] for x in l) - min(to2(x.co)[0] for x in l)))
    op = [to2(x.co) for x in outer]
    holes = [l for l in chains if l is not outer and inside(to2(l[0].co), op)]
    bmesh.ops.delete(nb, geom=[f for f in caps if inside(to2(f.calc_center_median()), op)], context="FACES_ONLY")
    nu = nb.loops.layers.uv.verify()
    R_, depth, N = r + 0.0015, 0.031, 16
    ang = [2 * 3.14159265358979 * k / N for k in range(N)]
    ring = [nb.verts.new(pt + (u * np.cos(t) + v * np.sin(t)) * R_) for t in ang]
    deep = [nb.verts.new(x.co + n * depth) for x in ring]
    flat = [outer] + holes + [ring]; verts = [x for l in flat for x in l]
    made = []
    for tri in tessellate_polygon([[x.co for x in l] for l in flat]):
        try: made.append(nb.faces.new([verts[k] for k in tri]))
        except ValueError: pass
    for f in made:
        f.normal_update()
        if f.normal.dot(n) > 0: f.normal_flip()                             # plate faces the child
    for k in range(N):
        j = (k + 1) % N
        made.append(nb.faces.new([ring[k], ring[j], deep[j], deep[k]]))
    made.append(nb.faces.new(deep))
    ns = nb.faces.layers.int.get("src")
    for f in made:
        f.smooth = False; f[ns] = 0
        for l in f.loops: l[nu].uv = PLAIN
    nb.to_mesh(parent.data); nb.free(); C[0].free()
    return pt, n, r

objs = [[make("p%d_%d" % (i, k), fs) for k, fs in enumerate(pieces[i])] for i in range(REST + 1)]
for o in list(objs[names.index("lower jaw")]):                          # loose bits behind the jaw would fall off: they stay with the neck
    if min(v.co.x for v in o.data.vertices) > -0.4:
        objs[names.index("lower jaw")].remove(o); objs[names.index("Body 1")].append(o); print("loose jaw bit to Body 1,", len(o.data.polygons), "faces")
for i in range(REST): print("group", names[i], "objects", sorted((len(o.data.polygons) for o in objs[i]), reverse=True)[:6], "open edges", sum(open_edges(o) for o in objs[i]))
centre = lambda os_: sum((v.co for o in os_ for v in o.data.vertices), Vector()) / sum(len(o.data.vertices) for o in os_)
big = [max(objs[i], key=lambda o: len(o.data.polygons)) for i in range(REST)]
pegs = [[] for _ in range(REST)]; axis = {}; joints = []
for i in [names.index(n) for n in PARENT]:
    up = PAR[i]
    mid = bounds.get((i, up), [])
    if names[i] == "Body 2" and planes: mid = [v.co.copy() for o in objs[up] for v in o.data.vertices if abs((v.co - planes[-1][0]).dot(planes[-1][1])) < 2e-5]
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
    r = 0.012
    if names[i] in ("lower jaw", "Head Cabin", "Body 2"):
        on = lambda o, P: sum(1 for x in o.data.vertices if abs((x.co - P[0]).dot(P[1])) < 2e-5)
        co_, no_ = planes[-1] if names[i] == "Body 2" else planes[0 if names[i] == "lower jaw" else 1]
        kid = max(objs[i], key=lambda o: on(o, (co_, no_))); mum = max(objs[up], key=lambda o: on(o, (co_, no_)))
        found = flat_socket(kid, mum, co_, no_, (centre(objs[up]) - centre(objs[i])), uv_of(big[up]))
        if found: pt, d, r = found; how += ", flat socket r %.4f" % r
        else: how += ", NO SOCKET (no room on the flat faces)"
    pegs[i].append(cylinder(pt - d * 0.014, pt + d * 0.028, r, uv_of(big[i]))); axis[i] = d
    joints.append(dict(child=names[i], parent=names[up], point=list(pt), axis=list(d), radius=r, tip=0.028, socket="flat socket" in how))
    print("joint", names[i], "->", names[up], how, "faces in parent", len(target.data.polygons))

def hull2(pts):
    pts = sorted(set(pts)); cr = lambda o, a_, b_: (a_[0] - o[0]) * (b_[1] - o[1]) - (a_[1] - o[1]) * (b_[0] - o[0])
    out_ = []
    for seq in (pts, pts[::-1]):
        h = []
        for q in seq:
            while len(h) > 1 and cr(h[-2], h[-1], q) <= 0: h.pop()
            h.append(q)
        out_ += h[:-1]
    return out_
def simplify(poly, keep=9):
    poly = list(poly)
    while len(poly) > keep:                                              # drop the corner that changes the outline least
        area = lambda k: abs((poly[k][0] - poly[k - 1][0]) * (poly[(k + 1) % len(poly)][1] - poly[k - 1][1]) - (poly[(k + 1) % len(poly)][0] - poly[k - 1][0]) * (poly[k][1] - poly[k - 1][1]))
        del poly[min(range(len(poly)), key=area)]
    return poly
def plate(points, co, n, inset, thick):
    """Bevelled cover plate with a raised centre panel, outline taken from `points`; lies against the plane (co, n) on the -n side, its face toward +n."""
    n = n.normalized(); u = n.orthogonal().normalized(); v = n.cross(u)
    poly = simplify(hull2([((q - co).dot(u), (q - co).dot(v)) for q in points]))
    cx = sum(q[0] for q in poly) / len(poly); cy = sum(q[1] for q in poly) / len(poly)
    nb = bmesh.new(); nu = nb.loops.layers.uv.new(me.uv_layers.active.name)
    ring = lambda k, z: [nb.verts.new(co + u * (cx + (q[0] - cx) * k) + v * (cy + (q[1] - cy) * k) + n * z) for q in poly]
    def band(a_, b_, uv):
        for k in range(len(a_)):
            f = nb.faces.new([a_[k], a_[(k + 1) % len(a_)], b_[(k + 1) % len(b_)], b_[k]])
            for l in f.loops: l[nu].uv = uv
    def face(r_, uv):
        f = nb.faces.new(r_)
        for l in f.loops: l[nu].uv = uv
    back, side, edge = ring(inset, -thick), ring(inset, -thick * 0.35), ring(inset * 0.9, 0)
    p0, p1 = ring(inset * 0.62, 0), ring(inset * 0.55, thick * 0.25)
    band(back, side, PLAIN); band(side, edge, PANEL); band(edge, p0, PLAIN); band(p0, p1, PLAIN); face(p1, PANEL); face(back[::-1], PLAIN)
    bmesh.ops.recalc_face_normals(nb, faces=nb.faces)
    return obj("plate", nb)

# lower jaw: a deck over the thin walls and loose teeth, on the jaw cut
jaw = names.index("lower jaw")
on = lambda P: [x.co.copy() for o in objs[jaw] for x in o.data.vertices if abs((x.co - P[0]).dot(P[1])) < 2e-5]
co_, no_ = planes[0]
if (centre(objs[PAR[jaw]]) - centre(objs[jaw])).dot(no_) < 0: no_ = -no_
pegs[jaw].append(plate(on((co_, no_)), co_, no_, 0.92, 0.006)); print("plate on lower jaw")
# front body: a bulkhead closing its ragged back
front = names.index("Body 1"); X = -0.09
xs = sorted(x.co.x for o in objs[front] for x in o.data.vertices if not (abs(x.co.y) < 0.02 and x.co.z < 0.055))
print("bulk rear x percentiles (spine left out)", [round(xs[int(f * (len(xs) - 1))], 3) for f in (0.75, 0.9, 0.95, 0.98, 1.0)])
pts = [x.co.copy() for o in objs[front] for x in o.data.vertices if X - 0.05 < x.co.x <= X + 0.02 and not (abs(x.co.y) < 0.02 and x.co.z < 0.055)]
pegs[front].append(plate(pts, Vector((X, 0, sum(q.z for q in pts) / len(pts))), Vector((1, 0, 0)), 0.86, 0.016))
print("bulkhead on Body 1 from", len(pts), "points, y", round(min(q.y for q in pts), 3), round(max(q.y for q in pts), 3), "z", round(min(q.z for q in pts), 3), round(max(q.z for q in pts), 3))

def dump(o):
    m = o.data; m.calc_loop_triangles(); uv = m.uv_layers.active.data; a = m.attributes.get("src")
    return [[a.data[t.polygon_index].value - 1 if a else -1, [[list(m.vertices[m.loops[l].vertex_index].co), list(uv[l].uv)] for l in t.loops]] for t in m.loop_triangles]
json.dump({names[i]: [t for o in objs[i] + pegs[i] for t in dump(o)] for i in range(REST)}, open(os.path.join(out, "parts.json"), "w"))
json.dump(joints, open(os.path.join(out, "joints.json"), "w"))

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
for n, v in (("lower jaw", (-0.05, 0, -0.09)), ("Head Cabin", (-0.02, 0, 0.11)), ("Upper jaw", (-0.13, 0, 0.02)), ("Body 2", (0.16, 0, 0))):
    i = names.index(n); off = Vector(v)
    if n in ("lower jaw", "Head Cabin"): off += Vector((-0.13, 0, 0.02))
    parts[i].data.transform(Matrix.Translation(off))
shot(os.path.join(out, "apart.png"), list(parts.values()), (-0.25, -1, 0.3), "TEXTURE")
shot(os.path.join(out, "faces.png"), list(parts.values()), (0.75, -0.6, 0.55), "TEXTURE")

# close-ups of the two plated pieces
for o in parts.values(): o.hide_render = True
for n_, view, tag in (("Body 1", (1, -0.25, 0.3), "back"), ("lower jaw", (0.25, -0.35, 1), "jaw")):
    o = parts[names.index(n_)]; o.hide_render = False; shot(os.path.join(out, "close_%s.png" % tag), [o], view, "TEXTURE"); o.hide_render = True
