"""Humanoid cut (from tools/dragon/cut.py): HKEY=ronin|seraph, blueprint tools/humanoid/bp_<key>.py, source/<key>/body.blend.
  Original header: Cut Azure Emperor by bp.py, add pegs and sockets, validate, export (adapted from tools/dino/cut.py).
  blender -b --factory-startup -P tools/dragon/cut.py -- [cut-only]     reads source/dragon/low.blend (prep.py), writes source/dragon/"""
import bpy, bmesh, sys, os, json, math, time
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree
from mathutils.interpolate import poly_3d_calc
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import importlib; bp = importlib.import_module("bp_" + os.environ.get("HBP", os.environ["HKEY"]))
KEY = os.environ["HKEY"]; out = "source/" + KEY; T0 = time.time(); CUT_ONLY = "cut-only" in sys.argv
CLEAR = 0.0008                                          # radial socket clearance (model is 1.9 long)
bpy.ops.wm.open_mainfile(filepath=os.path.abspath("source/" + KEY + "/body.blend"))
ob = bpy.data.objects[KEY]; SC = bpy.context.scene
if not ob.data.uv_layers: ob.data.uv_layers.new(name="UVMap")
# ---- keep a copy of the source surface for fidelity checks and normals
sm = ob.data
sV = [v.co.copy() for v in sm.vertices]; sF = [list(p.vertices) for p in sm.polygons]
sN = [sm.corner_normals[i].vector.copy() for i in range(len(sm.loops))]; sL = [list(p.loop_indices) for p in sm.polygons]
STREE = BVHTree.FromPolygons(sV, sF)
bm = bmesh.new(); bm.from_mesh(sm); bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6); bm.to_mesh(sm); bm.free()
if sm.has_custom_normals: bpy.context.view_layer.objects.active = ob; ob.select_set(True); bpy.ops.mesh.customdata_custom_splitnormals_clear()
tex = sm.materials[0] if sm.materials else None
if tex is None: tex = bpy.data.materials.new("skin"); sm.materials.append(tex)
cap = bpy.data.materials.new("cap"); cap.diffuse_color = (0.035, 0.04, 0.05, 1); cap.use_nodes = True
cap.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.035, 0.04, 0.05, 1)
sm.materials.append(cap)
for p in sm.polygons: p.material_index = 0

def obj(name, me):
    o = bpy.data.objects.new(name, me); SC.collection.objects.link(o); return o
def from_bm(name, nb, uvname=sm.uv_layers.active.name):
    nb.normal_update(); bmesh.ops.recalc_face_normals(nb, faces=nb.faces)
    if not nb.loops.layers.uv: nb.loops.layers.uv.new(uvname)
    for f in nb.faces: f.material_index = 1
    me = bpy.data.meshes.new(name); nb.to_mesh(me); nb.free(); me.materials.append(tex); me.materials.append(cap); return obj(name, me)
def prism(cell):
    nb = bmesh.new()
    if cell[0] == "plane":                                  # a big box whose one face lies on the plane
        n = Vector(cell[1]); k = n.length; n /= k; d = cell[2] / k
        bmesh.ops.create_cube(nb, size=1.0, matrix=Matrix.Translation(n * (d + 2.0)) @ n.to_track_quat("Z", "Y").to_matrix().to_4x4() @ Matrix.Scale(4.0, 4))
        return from_bm("cutter", nb)
    axis, pts, lo, hi = cell
    def v(p, t): return {"z": (p[0], p[1], t), "x": (t, p[0], p[1]), "y": (p[0], t, p[1])}[axis]
    a = [nb.verts.new(v(p, lo)) for p in pts]; b = [nb.verts.new(v(p, hi)) for p in pts]; n = len(pts)
    nb.faces.new(a); nb.faces.new(b)
    for i in range(n): nb.faces.new([a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]])
    return from_bm("cutter", nb)
def cylinder(p, d, r, a, b):
    nb = bmesh.new(); q = d.to_track_quat("Z", "Y").to_matrix().to_4x4()
    bmesh.ops.create_cone(nb, cap_ends=True, segments=20, radius1=r, radius2=r, depth=b - a, matrix=Matrix.Translation(p + d * ((a + b) / 2)) @ q)
    return from_bm("cyl", nb)
def boolean(a, b, op, name):
    m = a.modifiers.new("b", "BOOLEAN"); m.operation = op; m.object = b; m.solver = "MANIFOLD"
    dg = bpy.context.evaluated_depsgraph_get(); me = bpy.data.meshes.new_from_object(a.evaluated_get(dg)); a.modifiers.remove(m)
    if not len(me.polygons):                              # the manifold solver returns nothing on bad input: try the exact one
        m = a.modifiers.new("b", "BOOLEAN"); m.operation = op; m.object = b; m.solver = "EXACT"; m.material_mode = "INDEX"
        dg = bpy.context.evaluated_depsgraph_get(); me = bpy.data.meshes.new_from_object(a.evaluated_get(dg)); a.modifiers.remove(m)
    return obj(name, me)
def drop(o): me = o.data; bpy.data.objects.remove(o); bpy.data.meshes.remove(me)
def volume(o):
    nb = bmesh.new(); nb.from_mesh(o.data); v = nb.calc_volume(signed=True); nb.free(); return v
def open_edges(o):
    nb = bmesh.new(); nb.from_mesh(o.data); n = sum(1 for e in nb.edges if len(e.link_faces) != 2); nb.free(); return n
def components(me):
    par = list(range(len(me.vertices)))
    def f(x):
        while par[x] != x: par[x] = par[par[x]]; x = par[x]
        return x
    for e in me.edges: par[f(e.vertices[0])] = f(e.vertices[1])
    c = {}
    for p in me.polygons: c.setdefault(f(p.vertices[0]), []).append(p.index)
    return sorted(c.values(), key=len, reverse=True)
def subset(o, faces, name):
    nb = bmesh.new(); nb.from_mesh(o.data); nb.faces.ensure_lookup_table(); keep = set(faces)
    bmesh.ops.delete(nb, geom=[f for f in nb.faces if f.index not in keep], context="FACES")
    me = bpy.data.meshes.new(name); nb.to_mesh(me); nb.free()
    for m in o.data.materials: me.materials.append(m)
    return obj(name, me)
def repair(o, label):
    """Local fix for pinched or pin-holed spots: drop the few faces around bad edges and patch the hole."""
    if not open_edges(o): return
    nb = bmesh.new(); nb.from_mesh(o.data)
    for ring in range(6):
        bad = [e for e in nb.edges if len(e.link_faces) != 2]
        if not bad: break
        faces = {f for e in bad for v in e.verts for f in v.link_faces} if ring >= 2 else {f for e in bad for f in e.link_faces}
        bmesh.ops.delete(nb, geom=list(faces), context="FACES")
        bmesh.ops.delete(nb, geom=[e for e in nb.edges if not e.link_faces], context="EDGES")
        bmesh.ops.delete(nb, geom=[v for v in nb.verts if not v.link_edges], context="VERTS")
        edges = [e for e in nb.edges if len(e.link_faces) == 1]
        if edges: bmesh.ops.holes_fill(nb, edges=edges, sides=0)
        bmesh.ops.triangulate(nb, faces=[f for f in nb.faces if len(f.verts) > 3])
    bmesh.ops.recalc_face_normals(nb, faces=nb.faces); nb.to_mesh(o.data); nb.free()
    print("REPAIR", label, "open edges now", open_edges(o))
def tree(o): return BVHTree.FromPolygons([v.co.copy() for v in o.data.vertices], [list(p.vertices) for p in o.data.polygons])

SOURCE_VOLUME = volume(ob); print("source volume", SOURCE_VOLUME, "open edges", open_edges(ob), "components", len(components(ob.data)))
# ---- cut: every operation splits only the piece it names
parts = {"all": obj("all", sm.copy())}
for src, new, cell in bp.OPS:
    if cell is None:
        o = parts.pop(src); o.name = new; parts[new] = o; continue
    if cell[0] == "shell":                               # a loose shell of the master, picked by its bounding box (x0, y0, z0, x1, y1, z1)
        bb = cell[1]; me_ = parts[src].data; hit = []
        for g_ in components(me_):
            vs_ = [me_.vertices[i].co for f_ in g_ for i in me_.polygons[f_].vertices]
            if all(min(v[d] for v in vs_) > bb[d] and max(v[d] for v in vs_) < bb[d + 3] for d in range(3)): hit += g_
        assert hit, ("no shell", new); keep_ = set(hit); a = subset(parts[src], hit, new); b = subset(parts[src], [f.index for f in me_.polygons if f.index not in keep_], src)
        drop(parts[src]); parts[src] = b; b.name = src; parts[new] = a; print("shell", new, len(a.data.polygons)); continue
    c = prism(cell); a = boolean(parts[src], c, "INTERSECT", new); b = boolean(parts[src], c, "DIFFERENCE", src)
    if not len(a.data.polygons) and len(b.data.polygons):          # nothing of this part lies in the box: the part does not exist
        print('EMPTY CUT skipped', src, new); drop(a); drop(b); drop(c); bp.TREE.pop(new.lstrip('+'), None); continue
    drop(c); drop(parts[src]); parts[src] = b; b.name = src
    assert len(a.data.polygons) and len(b.data.polygons), ("empty cut", src, new, len(a.data.polygons), len(b.data.polygons))
    if new.startswith("+"):                              # hand the cut-off material to another part
        t = new[1:]; u = boolean(parts[t], a, "UNION", t); drop(parts[t]); drop(a); parts[t] = u; u.name = t; continue
    parts[new] = a
    print("cut", src, "->", new, len(a.data.polygons), "rest", len(b.data.polygons), round(time.time() - T0))
assert set(parts) == set(bp.TREE), (sorted(set(parts) - set(bp.TREE)), sorted(set(bp.TREE) - set(parts)))
PARTS = [(n, m, p, None) for n, (m, p) in bp.TREE.items()]
PARTS.sort(key=lambda x: x[2] is None)
last = next(n for n, (m, p) in bp.TREE.items() if p is None)
# parents come before children so a mirrored or keyed connector sees its parent finished
def depth_of(n): return 0 if bp.TREE[n][1] is None else 1 + depth_of(bp.TREE[n][1])
PARTS.sort(key=lambda x: (x[2] is None, depth_of(x[0])))
for n, o in parts.items(): repair(o, n)
# ---- loose pieces left by a cut go back to the part whose cut face they share (a real contact), never to a merely near one
moves = []
rescued = []        # bp.RESCUE: sizeable pieces no cut face claims (separate shells in the master) are kept, not thrown away
def shared(piece, other_tree):
    a = 0.0
    for p in piece.data.polygons:
        if p.material_index != 1: continue
        hit = other_tree.find_nearest(p.center, 5e-5)
        if hit[0] is not None and p.normal.dot(hit[1]) < -0.9: a += p.area
    return a
def settle():
    for round_ in range(4):
        loose = []
        for n in list(parts):
            comps = components(parts[n].data)
            if len(comps) < 2: continue
            pieces = [subset(parts[n], c, n + "_bit") for c in comps]; pieces.sort(key=lambda o: -abs(volume(o)))
            drop(parts[n]); parts[n] = pieces[0]; pieces[0].name = n; loose += [(n, o) for o in pieces[1:]]
        if not loose: break
        trees = {n: tree(o) for n, o in parts.items()}; grown = {}
        for frm, o in loose:
            areas = {n: shared(o, trees[n]) for n in parts if n != frm}; to = max(areas, key=areas.get); v = volume(o)
            if areas[to] <= 0 or abs(v) < 2e-8:
                moves.append(dict(from_=frm, to=None, volume=v, faces=len(o.data.polygons), contact=areas[to])); 
                if getattr(bp, "RESCUE", False) and abs(v) > 2e-6: rescued.append((frm, o)); continue
                print("DROP loose from", frm, len(o.data.polygons), v); drop(o); continue
            u = boolean(parts[to], o, "UNION", to)
            if open_edges(u) > open_edges(parts[to]):          # a splinter that would leave a pinhole is discarded instead
                print("DROP splinter", frm, len(o.data.polygons), v); drop(u); drop(o); continue
            drop(parts[to]); drop(o); parts[to] = u; u.name = to; trees[to] = tree(u)
            moves.append(dict(from_=frm, to=to, volume=v, faces=0, contact=round(areas[to], 6)))
        print("round", round_, "loose pieces", len(loose))
settle()
for part, to, cell in bp.TRIM:                           # trim a flap off one part; its material goes to the neighbour
    c = prism(cell); a = boolean(parts[part], c, "INTERSECT", part + "_flap"); b = boolean(parts[part], c, "DIFFERENCE", part); drop(c)
    if not len(a.data.polygons) or not len(b.data.polygons): print("TRIM nothing", part); drop(a); drop(b); continue
    drop(parts[part]); parts[part] = b; b.name = part
    u = boolean(parts[to], a, "UNION", to)
    if open_edges(u) > open_edges(parts[to]): print("TRIM discarded", part, volume(a)); drop(u); drop(a); continue
    print("TRIM", part, "->", to, volume(a)); drop(parts[to]); drop(a); parts[to] = u; u.name = to
settle()
for o in parts.values():                                # triangles only: a face's centre must lie on the face for the contact tests
    nb = bmesh.new(); nb.from_mesh(o.data); bmesh.ops.triangulate(nb, faces=nb.faces[:]); nb.to_mesh(o.data); nb.free()
STEM = getattr(bp, "STEM", 0.006)                          # radius of the hidden welds
def rescue():
    for frm, o in sorted(rescued, key=lambda x: -abs(volume(x[1]))):
        def gap(n):
            t = tree(parts[n]); best = (1e9, None, None)
            for w in o.data.vertices:
                h = t.find_nearest(w.co, min(best[0], 1.0))
                if h[0] is not None and h[3] < best[0]: best = (h[3], w.co.copy(), h[0])
            return best
        g = {n: gap(n) for n in parts}; to = min(g, key=lambda n: g[n][0]); d, p0, p1 = g[to]
        had = len(components(parts[to].data))
        u = boolean(parts[to], o, "UNION", to)
        if len(components(u.data)) > had:          # it does not overlap: a short hidden stem joins it to its neighbour
            drop(u); axis = p1 - p0
            if axis.length < 1e-4: axis = Vector((0, 0, 0.001))
            axis.normalize(); bm = bmesh.new()
            bmesh.ops.create_cone(bm, cap_ends=True, segments=10, radius1=STEM, radius2=STEM, depth=d + 3.4 * STEM)
            bmesh.ops.transform(bm, matrix=Matrix.Translation((p0 + p1) / 2) @ axis.to_track_quat("Z", "Y").to_matrix().to_4x4(), verts=bm.verts)
            me = bpy.data.meshes.new("stem"); bm.to_mesh(me); bm.free()
            for m in o.data.materials: me.materials.append(m)
            for f in me.polygons: f.material_index = 1
            near = min((q for q in o.data.polygons if o.data.materials[q.material_index].name != "cap"), key=lambda q: (q.center - p0).length_squared, default=None)
            if near is not None and STEM < 0.006:                                                      # a hair-thin weld in the colour of the skin beside it
                uv_ = [o.data.uv_layers.active.data[i].uv.copy() for i in near.loop_indices]; own = sum(uv_, Vector((0, 0))) / len(uv_); L_ = me.uv_layers.new(name=o.data.uv_layers.active.name)
                for q in L_.data: q.uv = own
                for f in me.polygons: f.material_index = 0
            st = bpy.data.objects.new("stem", me); SC.collection.objects.link(st)
            t1 = boolean(parts[to], st, "UNION", to); u = boolean(t1, o, "UNION", to); drop(t1); drop(st)
        print("RESCUE", frm, "->", to, len(o.data.polygons), round(d, 4), "pieces now", len(components(u.data)), "open", open_edges(u))
        drop(parts[to]); drop(o); parts[to] = u; u.name = to
    rescued.clear()
    for n in list(parts):                      # crumbs a union leaves behind
        comps = components(parts[n].data)
        if len(comps) < 2: continue
        bits = [subset(parts[n], c, n + "_bit") for c in comps]; bits.sort(key=lambda o: -abs(volume(o)))
        print("PIECES", n, [(len(o.data.polygons), round(abs(volume(o)) * 1e6, 1)) for o in bits[:4]], len(bits))
        for o in bits[1:]: drop(o)
        drop(parts[n]); parts[n] = bits[0]; bits[0].name = n
rescue()
def plug(name, parent, p1, p2, depth=0.036):
    """Hollow shell cut open: a solid wall inside the outline of the cut, on both sides of it (front-view line p1-p2, material "cap")."""
    a = Vector((p1[0], 0, p1[1])); u = (Vector((p2[0], 0, p2[1])) - a).normalized(); d = Vector((0, 1, 0)).cross(u); vs = [v.co for v in parts[name].data.vertices]
    if sum((v - a).dot(d) for v in vs) < 0: d = -d                                                     # d points into the tip
    pts = sorted({(round((v - a).dot(u), 5), round(v.y, 5)) for v in vs if abs((v - a).dot(d)) < 2e-5})
    deep = []                                                                                          # the outline one wall thickness further into the tip: feathers run at a slant to their cut
    for e in parts[name].data.edges:
        p, q = vs[e.vertices[0]], vs[e.vertices[1]]; s0, s1 = (p - a).dot(d) - depth, (q - a).dot(d) - depth
        if (s0 < 0) != (s1 < 0): x = p.lerp(q, s0 / (s0 - s1)); deep.append((round((x - a).dot(u), 5), round(x.y, 5)))
    deep.sort()
    def half(q):
        h = []
        for x in q:
            while len(h) > 1 and (h[-1][0] - h[-2][0]) * (x[1] - h[-2][1]) - (h[-1][1] - h[-2][1]) * (x[0] - h[-2][0]) <= 0: h.pop()
            h.append(x)
        return h[:-1]
    hull = half(pts) + half(pts[::-1]); far = half(deep) + half(deep[::-1])
    x0, x1 = min(x for x, y in hull), max(x for x, y in hull); y0, y1 = min(y for x, y in hull), max(y for x, y in hull); my, mt = (y0 + y1) / 2, (y1 - y0) * 0.2
    mid = [x for x, y in pts if abs(y - my) < mt]                                                      # the shell is open on the side without material at half thickness
    lo, hi = (min(mid), max(mid)) if mid else (x0, x1); wide = x1 - x0
    def clip(h, c, s):                                                                                 # keep s * x <= s * c
        q = []
        for i in range(len(h)):
            a_, b_ = h[i - 1], h[i]; ia, ib = s * a_[0] <= s * c, s * b_[0] <= s * c
            if ia != ib: t = (c - a_[0]) / (b_[0] - a_[0]); q.append((c, a_[1] + (b_[1] - a_[1]) * t))
            if ib: q.append(b_)
        return q
    side = 1 if x1 - hi > 0.12 * wide and x1 - hi >= lo - x0 else -1 if lo - x0 > 0.12 * wide else 0
    def ring(h, k):
        cx = (min(x for x, y in h) + max(x for x, y in h)) / 2; cy = (min(y for x, y in h) + max(y for x, y in h)) / 2
        return [(cx + (x - cx) * k, cy + (y - cy) * k) for x, y in h]
    def inner(h, l, r, k):                                                                             # the wall keeps away from both edges, and the more from an open one
        a_, b_ = min(x for x, y in h), max(x for x, y in h); w_ = b_ - a_
        return ring(clip(clip(h, a_ + l * w_, -1), b_ - r * w_, 1), k)
    c0, c1 = ([sum(q[i] for q in ring(h, 0)) / len(h) for i in (0, 1)] for h in (hull, far)); back_ = [(x - (c1[0] - c0[0]), y - (c1[1] - c0[1])) for x, y in hull]
    for n, sg, h1 in ((name, 1, far), (parent, -1, back_)):
        skin = tree(parts[n]); best = None
        def covered(r0, r1):                                                                           # skin of the part in front of and behind every point of the wall: it cannot be seen
            for t in (0.03, 0.5, 1.0):
                for (xa, ya), (xb, yb) in zip(r0, r1):
                    c_ = a + u * (xa + (xb - xa) * t) + Vector((0, ya + (yb - ya) * t, 0)) + d * (sg * depth * t)
                    for dy in (1, -1):
                        if skin.ray_cast(c_, Vector((0, dy, 0)), 0.8 * (y1 - y0))[0] is None: return False
            return True
        def even(h, m=40):                                                                             # the same number of points on both rings
            L_ = [((h[i][0] - h[i - 1][0]) ** 2 + (h[i][1] - h[i - 1][1]) ** 2) ** 0.5 for i in range(len(h))]; T_ = sum(L_); q = []; i = 0; run = 0.0
            for g in range(m):
                while run + L_[i] < T_ * g / m and i < len(h) - 1: run += L_[i]; i += 1
                f = (T_ * g / m - run) / max(L_[i], 1e-9); q.append((h[i - 1][0] + (h[i][0] - h[i - 1][0]) * f, h[i - 1][1] + (h[i][1] - h[i - 1][1]) * f))
            return q
        for l in [x * 0.04 for x in range(1 if side >= 0 else 7, 14)]:
            for r in [x * 0.04 for x in range(1 if side <= 0 else 7, 14)]:
                if l + r > 0.76 or best and l + r >= best[0]: continue
                for k in (0.94, 0.86, 0.78):
                    r0, r1 = even(inner(hull, l, r, k)), even(inner(h1, l, r, k - 0.05))
                    if covered(r0, r1): best = (l + r, l, r, k, r0, r1); break
        if best is None: print("PLUG none fits", n, "at", name); continue
        side_ = "l %.2f r %.2f k %.2f" % best[1:4]
        nb = bmesh.new(); vv = [nb.verts.new(a + u * x + Vector((0, y, 0)) + d * t) for h, t in ((best[4], 0.0), (best[5], sg * depth)) for x, y in h]
        bmesh.ops.convex_hull(nb, input=vv); bmesh.ops.delete(nb, geom=[v for v in nb.verts if not v.link_faces], context="VERTS")
        w = from_bm("plug", nb); src = parts[n].data; own = None
        for x, y in best[4][::4]:                                                                      # its sides take the colour of the skin beside them, so that nothing dark shows down in a groove
            hit = parts[n].closest_point_on_mesh(a + u * x + Vector((0, y, 0)) + d * (sg * depth * 0.6))
            if hit[0] and src.materials[src.polygons[hit[3]].material_index].name != "cap":
                c_ = [src.uv_layers.active.data[i].uv for i in src.polygons[hit[3]].loop_indices]; own = sum((Vector(q) for q in c_), Vector((0, 0))) / len(c_); break
        if own is not None:
            for f in w.data.polygons:
                if abs(f.normal.dot(d)) > 0.98 and abs((f.center - a).dot(d)) < 1e-4: continue         # the joint face itself is a cut face like any other
                f.material_index = 0
                for i in f.loop_indices: w.data.uv_layers.active.data[i].uv = own
        else: print("PLUG no skin colour", n)
        v0 = volume(parts[n]); q = boolean(parts[n], w, "UNION", n); drop(w); drop(parts[n])
        bm = bmesh.new(); bm.from_mesh(q.data); seen = set(); dead = []
        for v in bm.verts:                                                                             # sealed pockets and specks the union leaves behind
            if v in seen: continue
            st = [v]; seen.add(v); comp = []
            while st:
                x = st.pop(); comp.append(x)
                for e in x.link_edges:
                    y = e.other_vert(x)
                    if y not in seen: seen.add(y); st.append(y)
            if sum(g.calc_center_median().dot(g.normal) * g.calc_area() for g in {g for x in comp for g in x.link_faces}) / 3 < 1e-6: dead += comp
        if dead: bmesh.ops.delete(bm, geom=dead, context="VERTS"); bm.to_mesh(q.data)
        bm.free(); parts[n] = q; q.name = n
        print("PLUG", side, side_, n, "at", name, "outline", len(hull), "added volume", round(volume(q) - v0, 7), "pieces", len(components(q.data)), "open", open_edges(q))
if os.environ.get("HPRE"): bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(os.environ["HPRE"]), copy=True)
for args in getattr(bp, "PLUGS", []): plug(*args)
for n, o in parts.items(): repair(o, n)
cut_volume = {n: volume(o) for n, o in parts.items()}
print("volume after cut", sum(cut_volume.values()), "of", SOURCE_VOLUME)
# ---- fidelity of the outside: every source vertex must still be on some part's original surface
def surface_tree(o):
    fs = [list(p.vertices) for p in o.data.polygons if p.material_index == 0]
    return BVHTree.FromPolygons([v.co.copy() for v in o.data.vertices], fs) if fs else None
strees = [t for t in (surface_tree(o) for o in parts.values()) if t]
dev = []
for v in sV[::25 if CUT_ONLY or os.environ.get("HNOPEG") else 5]:
    best = 1.0
    for t in strees:
        h = t.find_nearest(v, best)
        if h[0] is not None: best = h[3]
    dev.append(best)
dev.sort(); fidelity = dict(samples=len(dev), p999=dev[int(len(dev) * 0.999)], max=dev[-1], over_1mm=sum(d > 0.001 for d in dev))
print("fidelity", fidelity)
# ---- connectors
def interface(child, parent):
    pt = tree(parent); faces = []
    for p in child.data.polygons:
        if p.material_index != 1: continue
        h = pt.find_nearest(p.center, 5e-5)
        if h[0] is not None and p.normal.dot(h[1]) < -0.9: faces.append(p.index)
    return faces
def patches(o, faces):
    me = o.data; by_edge = {}; 
    for i in faces:
        for k in me.polygons[i].edge_keys: by_edge.setdefault(k, []).append(i)
    left = set(faces); out_ = []
    for i in faces:
        if i not in left: continue
        left.remove(i); st = [i]; got = [i]; n0 = me.polygons[i].normal.copy()
        while st:
            g = st.pop()
            for k in me.polygons[g].edge_keys:
                for h in by_edge[k]:
                    if h in left and me.polygons[h].normal.dot(n0) > 0.995: left.remove(h); st.append(h); got.append(h)
        out_.append(got)
    return sorted(out_, key=lambda g: -sum(me.polygons[i].area for i in g))
def spots(o, patch):
    me = o.data; count = {}
    for i in patch:
        for k in me.polygons[i].edge_keys: count[k] = count.get(k, 0) + 1
    rim = [(me.vertices[a].co.copy(), me.vertices[b].co.copy()) for (a, b), c in count.items() if c == 1]
    me.calc_loop_triangles(); ps = set(patch); cand = []
    for t in me.loop_triangles:
        if t.polygon_index not in ps: continue
        a, b, c = (me.vertices[i].co for i in t.vertices); N = max(1, min(14, int(max((a - b).length, (b - c).length, (c - a).length) / 0.006)))
        for i in range(1, N + 2):
            for j in range(1, N + 2 - i + 1):
                k = N + 3 - i - j
                if k >= 1: cand.append((a * i + b * j + c * k) / (i + j + k))
    scored = []
    for q in cand:
        d = 9.0
        for a, b in rim:
            ab = b - a; t = max(0.0, min(1.0, (q - a).dot(ab) / max(ab.length_squared, 1e-12))); d = min(d, (q - a - ab * t).length)
            if d < 0.0045: break
        if d >= 0.0045: scored.append((d, q))
    return sorted(scored, key=lambda x: -x[0])
def inside(t, q):
    hits = 0; o = q.copy(); d = Vector((0.5773, 0.5772, 0.5775)).normalized()
    for _ in range(200):
        h = t.ray_cast(o, d)
        if h[0] is None: break
        hits += 1; o = h[0] + d * 1e-6
    return hits % 2 == 1
# Connector system V2: sized from the mating face, central on it, chamfered; D-keyed, rectangular tab, axle or double.
def revolve(p, d, sec, profile):
    """Solid swept along axis d: cross-section `sec` (unit points) scaled by each (t, scale) of `profile`."""
    u = d.orthogonal().normalized(); v = d.cross(u); nb = bmesh.new()
    rings = [[nb.verts.new(p + d * t + (u * x + v * y) * k) for x, y in sec] for t, k in profile]
    n = len(sec); nb.faces.new(rings[0]); nb.faces.new(rings[-1])
    for i in range(len(rings) - 1):
        for j in range(n): nb.faces.new([rings[i][j], rings[i][(j + 1) % n], rings[i + 1][(j + 1) % n], rings[i + 1][j]])
    return from_bm("conn", nb)
def section(shape, spin):
    """(unit cross-section, half-diagonal) - radius 1 for round/axle/keyed, half-width 1 for a tab."""
    if shape == "tab": pts = [(2.0, 1.0), (-2.0, 1.0), (-2.0, -1.0), (2.0, -1.0)]
    else:
        pts = [(math.cos(i * math.tau / 24), math.sin(i * math.tau / 24)) for i in range(24)]
        if shape == "keyed": pts = [(min(x, 0.72), y) for x, y in pts]
    c, s = math.cos(spin), math.sin(spin)
    return [(x * c - y * s, x * s + y * c) for x, y in pts], (math.sqrt(5.0) if shape == "tab" else 1.0)
def room(ct, pt, q, n, sec, r, depth, anchor):
    """True if a socket fits with a wall all round and at its floor (nothing breaks the outside), and the peg has a root."""
    u = n.orthogonal().normalized(); v = n.cross(u); wall = max(0.0032, 0.22 * r)
    step = max(1, len(sec) // 8); ring = sec[::step]
    if len(sec) == 4: ring = sec + [((sec[i][0] + sec[(i + 1) % 4][0]) / 2, (sec[i][1] + sec[(i + 1) % 4][1]) / 2) for i in range(4)]
    for x, y in ring:
        off = u * x + v * y; reach = off.length * r; off.normalize()
        if not all(inside(pt, q + off * (reach + wall) + n * s) for s in (0.0015, depth * 0.55, depth + wall)): return False
        if not inside(ct, q + off * (reach + 0.0007) - n * anchor): return False
    return inside(pt, q + n * (depth + wall))
def fit(ct, pt, q, n, shape, spin, want, small=False):
    """Biggest connector of this shape at q, up to half-size `want`."""
    sec, diag = section(shape, spin)
    for k in (1.0, 0.85, 0.72, 0.6, 0.5, 0.42):
        r = max(want * k, 0.0036 if small else 0.0045)
        for f in (2.2, 1.7, 1.35, 1.12):
            depth = min(max(r * diag * f, 0.007 if small else 0.012), 0.045); anchor = 0.003 if small else max(0.004, 0.3 * depth)
            if depth < r * diag * 1.08: continue                    # never wider than it is long
            if room(ct, pt, q, n, sec, r, depth, anchor): return (r, depth, anchor, diag)
    return None
def kind_of(name, parent, patch_long, patch_short):
    if name.startswith("Blades") or name == "Neck_Blades": return "tab"
    if name.startswith("Tail") or name.startswith("Body") or name.startswith("Neck"): return "keyed"
    if name.startswith(("Leg", "Arm")) and parent.startswith(("Leg", "Arm")) and "Armour" not in name and "Guard" not in name: return "axle"
    if any(w in name for w in ("Armour", "Guard", "Plate", "Sail", "Canopy", "Frill")) and patch_long > 1.8 * patch_short: return "tab"
    if name.startswith("Tail") and parent.startswith("Tail"): return "round"
    return "keyed"
def frame_of(o, patch):
    """area centroid, long in-plane direction and half-extents of a flat patch"""
    me = o.data; tot = sum(me.polygons[i].area for i in patch)
    c = sum((me.polygons[i].center * me.polygons[i].area for i in patch), Vector()) / tot
    n = sum((me.polygons[i].normal * me.polygons[i].area for i in patch), Vector()).normalized()
    u = n.orthogonal().normalized(); v = n.cross(u)
    pts = [me.vertices[i].co - c for p in patch for i in me.polygons[p].vertices]
    xy = [(d.dot(u), d.dot(v)) for d in pts]
    def span(a):
        s = [x * math.cos(a) + y * math.sin(a) for x, y in xy]; return max(s) - min(s)
    ang = max((i * math.pi / 18 for i in range(18)), key=span)
    return c, n, ang, span(ang) / 2, span(ang + math.pi / 2) / 2
def mirror_name(n):
    for a, b in (("_L_", "_R_"), ("_R_", "_L_")):
        if a in n: return n.replace(a, b)
    if n.endswith("_L"): return n[:-2] + "_R"
    if n.endswith("_R"): return n[:-2] + "_L"
    return None
def mx(v): return Vector((-v.x, v.y, v.z))
if CUT_ONLY:
    for o in list(SC.collection.objects):
        if o.name not in parts: bpy.data.objects.remove(o)
    for n, o in parts.items():
        o.name = n; o.data.name = n; print("PART", n, "faces", len(o.data.polygons), "open", open_edges(o), "vol", round(volume(o), 6))
    bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(os.path.join(out, os.environ.get("HOUT","cut.blend"))), compress=True)
    sys.exit(0)
# ---- humanoids: the assembly tree is derived from real contact (maximum spanning tree by shared cut-face area from the root)
if getattr(bp, "AUTO", False):
    for n_ in [n for n, o in parts.items() if not len(o.data.vertices)]: print('EMPTY part removed', n_); drop(parts.pop(n_)); bp.TREE.pop(n_, None)
    names_ = list(parts); bbx = {}
    for n_, o_ in parts.items():
        vs_ = [v.co for v in o_.data.vertices]; bbx[n_] = (Vector(min(v[d] for v in vs_) - 0.002 for d in range(3)), Vector(max(v[d] for v in vs_) + 0.002 for d in range(3)))
    W = {}
    for i_, a_ in enumerate(names_):
        for b_ in names_[i_ + 1:]:
            if any(bbx[a_][0][d] > bbx[b_][1][d] or bbx[b_][0][d] > bbx[a_][1][d] for d in range(3)): continue
            w_ = max(sum(parts[a_].data.polygons[i].area for i in interface(parts[a_], parts[b_])), sum(parts[b_].data.polygons[i].area for i in interface(parts[b_], parts[a_])))
            if w_ > 1e-7: W[(a_, b_)] = W[(b_, a_)] = w_
    have = {last}; newpar = {}
    while len(have) < len(names_):
        best_ = max(((W.get((c_, p_), 0.0), c_, p_) for c_ in names_ if c_ not in have for p_ in have), default=None)
        if best_ is None or best_[0] <= 0:                              # no real contact: hang the nearest loose part on the closest attached one (a clip joint, no peg)
            loose_ = [n for n in names_ if n not in have]; print("UNATTACHED", loose_)
            def ctr_(n): return (bbx[n][0] + bbx[n][1]) / 2
            c_, p_ = min(((c, q) for c in loose_ for q in have), key=lambda t: (ctr_(t[0]) - ctr_(t[1])).length)
            newpar[c_] = p_; have.add(c_); continue
        newpar[best_[1]] = best_[2]; have.add(best_[1])
    for c_, p_ in getattr(bp, "FORCE", {}).items():                 # the blueprint's intended parent wins wherever the two really touch
        if c_ not in newpar or W.get((c_, p_), 0.0) <= 0: continue
        k_ = p_; up_ = set()                                           # never make a part its own ancestor
        while k_ in newpar and k_ not in up_: up_.add(k_); k_ = newpar[k_]
        if c_ in up_ or p_ == c_: continue
        newpar[c_] = p_
    for c_, p_ in newpar.items():
        if bp.TREE[c_][1] != p_: print("TREE", c_, bp.TREE[c_][1], "->", p_)
        bp.TREE[c_] = (bp.TREE[c_][0], p_)
    PARTS = [(n, m, p, None) for n, (m, p) in bp.TREE.items()]; PARTS.sort(key=lambda x: (x[2] is None, depth_of(x[0])))
joints = []; order = {n: p for n, g, p, c in PARTS}; done = {}
for name, group, parent, cells in PARTS:
    if parent is None: continue
    if os.environ.get("HNOPEG"):                              # pins are added later on the finished kit by tools/magnafit/peg_joints.py
        d_ = (sum((v.co for v in parts[parent].data.vertices), Vector()) / len(parts[parent].data.vertices) - sum((v.co for v in parts[name].data.vertices), Vector()) / len(parts[name].data.vertices)).normalized()
        c_ = sum((v.co for v in parts[name].data.vertices), Vector()) / len(parts[name].data.vertices)
        joints.append(dict(child=name, parent=parent, planned_parent=parent, contact_area=0.0, peg=dict(point=list(c_), axis=list(d_), radius=0.012, depth=0.02, anchor=0.0, shape="round", spin=0.0, marker_radius=0.012, offset=0.0, count=1, second=[], virtual=True))); continue
    child = parts[name]; faces = interface(child, parts[parent]); wanted = parent
    if not faces:                                          # say so, and use the part it really touches
        def below_(x):
            while x in order:
                if x == name: return True
                x = order[x]
            return x == name
        areas = {n: sum(child.data.polygons[i].area for i in interface(child, o)) for n, o in parts.items() if n != name and not below_(n)}
        if not areas or max(areas.values()) <= 0:         # a part that really floats free (separate island in the master): a clip joint at the closest approach
            pt_ = tree(parts[parent]); bq = (9.0, None, None)
            for v_ in list(child.data.vertices)[::5]:
                h_ = pt_.find_nearest(v_.co)
                if h_[0] is not None and h_[3] < bq[0]: bq = (h_[3], v_.co.copy(), h_[0])
            ax_ = (bq[2] - bq[1]).normalized() if bq[1] is not None and bq[0] > 1e-6 else Vector((0, 1, 0))
            joints.append(dict(child=name, parent=parent, planned_parent=wanted, contact_area=0.0, peg=dict(point=list(bq[1]), axis=list(ax_), radius=0.012, depth=0.02, anchor=0.0, shape="round", spin=0.0,
                                                                                         marker_radius=0.012, offset=0.0, count=1, second=[], virtual=True)))
            done[name] = joints[-1]["peg"]; print("FLOATING", name, "->", parent, "gap", round(bq[0], 4), "(clip joint)"); continue
        parent = max(areas, key=areas.get); faces = interface(child, parts[parent]); order[name] = parent
        print("NOTE", name, "does not touch", wanted, "- joins", parent)
    area = sum(child.data.polygons[i].area for i in faces)
    j = dict(child=name, parent=parent, planned_parent=wanted, contact_area=area, peg=None); joints.append(j)
    ct = tree(child); pt = tree(parts[parent]); best = None
    twin = done.get(mirror_name(name))
    pats = patches(child, faces)[:5]
    if not pats: print('no contact patches', name, parent); continue
    biggest = max(sum(child.data.polygons[i].area for i in g) for g in pats)
    for patch in pats:
        parea = sum(child.data.polygons[i].area for i in patch)
        if parea < 0.25 * biggest and best: break
        c, n, ang, long_, short_ = frame_of(child, patch)
        cand = spots(child, patch)
        if not cand: continue
        clear_max = cand[0][0]; shape = kind_of(name, parent, long_, short_)
        want = min(0.032, max(0.0065, clear_max * 0.52))
        if shape == "tab": want = min(0.016, max(0.005, clear_max * 0.45))
        spin = ang if shape == "tab" else 0.0
        # candidates: a mirrored copy of the twin's connector first, then the most central roomy points
        ranked = sorted(cand, key=lambda x: -(min(x[0], want * 1.6) - 0.3 * (x[1] - c).length))[:14]
        tries = [(x[1], n, shape, spin) for x in ranked]
        if twin:
            q0 = mx(Vector(twin["point"])); h = ct.find_nearest(q0, 0.006)
            if h[0] is not None: tries.insert(0, (h[0], n, twin["shape"], math.pi - twin["spin"] if twin["shape"] == "tab" else spin)); want = twin["radius"]
        for q, nn, sh, sp in tries:
            got = fit(ct, pt, q, nn, sh, sp, want)
            if not got: continue
            off = (q - c).length / max(long_, 1e-6)
            score = got[0] * got[3] - 0.012 * off + (0.02 if twin and q is tries[0][0] else 0.0)
            if not best or score > best[0]: best = (score, q, nn, sh, sp, got, off, cand, c, clear_max)
            if twin and q is tries[0][0]: break
        if best and patch is pats[0]: break
    if not best:                                            # thin joint: a short small key rather than nothing
        for patch in patches(child, faces)[:12]:
            c, n, ang, long_, short_ = frame_of(child, patch); cand = spots(child, patch)
            for clear, q in cand[::max(1, len(cand) // 250)]:
                got = fit(ct, pt, q, n, "keyed", 0.0, min(0.0065, max(0.0036, clear * 0.6)), small=True)
                if got: best = (0, q, n, "keyed", 0.0, got, (q - c).length / max(long_, 1e-6), cand, c, cand[0][0]); break
            if best: break
    if not best:                                            # too thin for any peg (feathers): a clip joint, marked but not modelled
        pats_ = patches(child, faces)
        if pats_:
            c, n, ang, long_, short_ = frame_of(child, pats_[0])
            j["peg"] = dict(point=list(c), axis=list(n), radius=0.004, depth=0.008, anchor=0.0, shape="round", spin=0.0, marker_radius=0.004, offset=0.0, count=1, second=[], virtual=True)
            done[name] = j["peg"]
        print("no peg", name, "->", parent, "contact", round(area, 5), "(clip joint)" if j["peg"] else ""); continue
    score, q, n, shape, spin, (r, depth, anchor, diag), off, cand, c, clear_max = best
    pegs = [q]
    if shape in ("round", "keyed") and clear_max >= 0.010:      # wide face: a second peg stops the part turning
        sec, _ = section("round", 0.0)
        for clear, q2 in sorted(cand, key=lambda x: -(x[1] - q).length):
            if (q2 - q).length < max(3.2 * r, 0.035) or abs((q2 - q).dot(n)) > 0.0008: continue
            if clear >= r * 0.75 and room(ct, pt, q2, n, sec, r * 0.7, depth * 0.8, anchor): pegs.append(q2); break
    for k, qq in enumerate(pegs):
        sh, rr, dd = (shape, r, depth) if k == 0 else ("round", r * 0.7, depth * 0.8)
        sec, dg = section(sh, spin); ch = 0.18 * rr
        hole = revolve(qq, n, sec, [(-0.0012, rr + CLEAR + ch), (ch, rr + CLEAR), (dd + 0.0016, rr + CLEAR)])
        np_ = boolean(parts[parent], hole, "DIFFERENCE", parent); drop(parts[parent]); drop(hole); parts[parent] = np_; np_.name = parent
        pin = revolve(qq, n, sec, [(-anchor, rr), (dd - ch, rr), (dd, rr - ch)])
        nc = boolean(parts[name], pin, "UNION", name); drop(parts[name]); drop(pin); parts[name] = nc; nc.name = name
    wall_ok = True
    j["peg"] = dict(point=list(q), axis=list(n), radius=r, depth=depth, anchor=anchor, shape=shape, spin=spin,
                    marker_radius=r * diag, offset=round(off, 3), count=len(pegs), second=[list(x) for x in pegs[1:]])
    done[name] = j["peg"]
    print("peg", name, "->", parent, shape, "x%d" % len(pegs), "r", round(r, 4), "depth", round(depth, 4), "off", round(off, 2))
# ---- validation of the finished parts
for n in list(parts):                                   # zero-size specks left where a peg boolean touched a point
    comps = components(parts[n].data)
    if len(comps) < 2: continue
    bits = [subset(parts[n], c, n + "_bit") for c in comps]; bits.sort(key=lambda o: -abs(volume(o)))
    if all(abs(volume(o)) < 2e-8 for o in bits[1:]):
        for o in bits[1:]: drop(o)
        drop(parts[n]); parts[n] = bits[0]; bits[0].name = n
    else:
        for o in bits: drop(o)
report = {"modules": {n: g for n, g, p, c in PARTS}, "source_volume": SOURCE_VOLUME, "cut_volume_sum": sum(cut_volume.values()), "fidelity": fidelity, "loose_pieces": moves, "joints": joints, "parts": {}}
for n, o in parts.items():
    report["parts"][n] = dict(triangles=len(o.data.polygons), open_edges=open_edges(o), pieces=len(components(o.data)), volume=volume(o))
bbox = {n: (Vector(min(v.co[d] for v in o.data.vertices) for d in range(3)), Vector(max(v.co[d] for v in o.data.vertices) for d in range(3))) for n, o in parts.items()}
clash = []; names = list(parts)
for i, a in enumerate(names):
    for b in names[i + 1:]:
        if any(bbox[a][0][d] > bbox[b][1][d] or bbox[b][0][d] > bbox[a][1][d] for d in range(3)): continue
        x = boolean(parts[a], parts[b], "INTERSECT", "x"); v = abs(volume(x)) if len(x.data.polygons) else 0.0; drop(x)
        if v > 2e-8: clash.append(dict(a=a, b=b, volume=v))
report["interference"] = clash
report["joint_tree_connected"] = True
par = {j["child"]: j["parent"] for j in joints}
for n in names:
    seen = set(); k = n
    while k in par and k not in seen: seen.add(k); k = par[k]
    if k != last: report["joint_tree_connected"] = False; print("not connected", n, "ends at", k)
# ---- original normals back onto the original faces
for o in parts.values():
    me = o.data; ln = [None] * len(me.loops); base = [v.vector.copy() for v in me.corner_normals]
    for p in me.polygons:
        p.use_smooth = p.material_index == 0
        for li in p.loop_indices:
            ln[li] = p.normal.copy()
            if p.material_index: continue
            v = me.vertices[me.loops[li].vertex_index].co
            h = STREE.find_nearest(v * 0.9 + p.center * 0.1, 0.002)
            if h[0] is None: ln[li] = base[li]; continue
            f = sF[h[2]]; w = poly_3d_calc([sV[i] for i in f], STREE.find_nearest(v, 0.002)[0] or h[0])
            nn = sum((sN[sL[h[2]][k]] * w[k] for k in range(len(f))), Vector()); ln[li] = nn.normalized() if nn.length else base[li]
    me.normals_split_custom_set(ln)
G = [(j["child"], j["peg"]) for j in joints if j["peg"]]
pm = {n: g for n, g in G}; twins = [(n, mirror_name(n)) for n, g in G if "_L" in n and mirror_name(n) in pm]
report["connector_checks"] = dict(
    pegs=len(G), extra_pegs=sum(g["count"] - 1 for n, g in G), shapes={s: sum(g["shape"] == s for n, g in G) for s in ("axle", "keyed", "round", "tab")},
    thin=[n for n, g in G if g["marker_radius"] < 0.006], off_centre=[n for n, g in G if g["offset"] > 0.6],
    median_radius=sorted(g["radius"] for n, g in G)[len(G) // 2], shallow=[n for n, g in G if g["depth"] < g["marker_radius"] * 1.05],
    mirror_mismatch=[n for n, m in twins if (mx(Vector(pm[n]["point"])) - Vector(pm[m]["point"])).length > 0.02 or abs(pm[n]["radius"] - pm[m]["radius"]) > 0.25 * pm[n]["radius"]], mirror_pairs=len(twins))
print("CHECKS", json.dumps(report["connector_checks"]))
json.dump(report, open(os.path.join(out, "report.json"), "w"), indent=1)
drop(ob); drop_list = [o for o in SC.collection.objects if o.name not in parts]
for o in drop_list: bpy.data.objects.remove(o)
for n, o in parts.items(): o.name = n; o.data.name = n
bpy.ops.export_scene.gltf(filepath=os.path.abspath(os.path.join(out, "parts.glb")), export_image_format="NONE")
bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(os.path.join(out, "parts.blend")))
bad = {n: p for n, p in report["parts"].items() if p["open_edges"] or p["pieces"] != 1}
print("parts", len(parts), "bad", bad, "pegs", sum(1 for j in joints if j["peg"]), "of", len(joints), "clash", clash, "secs", round(time.time() - T0))
