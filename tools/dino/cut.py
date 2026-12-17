"""Cut a dinosaur by bp_<kit>.py, add pegs and sockets, validate, export (from tools/ironjaw/cut.py).
  blender -b --factory-startup -P tools/dino/cut.py -- <kit>      reads source/meshy/<kit>.glb, writes source/dino/<kit>/"""
import bpy, bmesh, sys, os, json, math, time
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree
from mathutils.interpolate import poly_3d_calc
import importlib
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); kit = sys.argv[sys.argv.index("--") + 1]; PARTS = importlib.import_module("bp_" + kit).PARTS
src, out = f"source/meshy/{kit}.glb", f"source/dino/{kit}"; os.makedirs(out, exist_ok=True); T0 = time.time()
CLEAR = 0.0008                                          # radial socket clearance (model is 1.9 long)
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=os.path.abspath(src))
ob = next(o for o in bpy.context.scene.objects if o.type == "MESH"); SC = bpy.context.scene
ob.data.transform(ob.matrix_world); ob.matrix_world = Matrix()
# ---- keep a copy of the source surface for fidelity checks and normals
sm = ob.data
sV = [v.co.copy() for v in sm.vertices]; sF = [list(p.vertices) for p in sm.polygons]
sN = [sm.corner_normals[i].vector.copy() for i in range(len(sm.loops))]; sL = [list(p.loop_indices) for p in sm.polygons]
STREE = BVHTree.FromPolygons(sV, sF)
bm = bmesh.new(); bm.from_mesh(sm); bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6); bm.to_mesh(sm); bm.free()
if sm.has_custom_normals: bpy.context.view_layer.objects.active = ob; ob.select_set(True); bpy.ops.mesh.customdata_custom_splitnormals_clear()
tex = sm.materials[0]; cap = bpy.data.materials.new("cap"); cap.diffuse_color = (0.035, 0.04, 0.05, 1); cap.use_nodes = True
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
    axis, pts, lo, hi = cell; nb = bmesh.new()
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
def tree(o): return BVHTree.FromPolygons([v.co.copy() for v in o.data.vertices], [list(p.vertices) for p in o.data.polygons])

SOURCE_VOLUME = volume(ob); print("source volume", SOURCE_VOLUME, "open edges", open_edges(ob), "components", len(components(ob.data)))
# ---- cut
rest = obj("rest", sm.copy()); parts = {}
for name, group, parent, cells in PARTS[:-1]:
    c = prism(cells[0]); parts[name] = boolean(rest, c, "INTERSECT", name); nr = boolean(rest, c, "DIFFERENCE", "rest"); drop(rest); drop(c); rest = nr
    print("cut", name, len(parts[name].data.polygons), "rest", len(rest.data.polygons), round(time.time() - T0))
last = PARTS[-1][0]; rest.name = last; parts[last] = rest
assert all(len(o.data.polygons) for o in parts.values()), [n for n, o in parts.items() if not len(o.data.polygons)]
# ---- loose pieces left by a cut go back to the part whose cut face they share (a real contact), never to a merely near one
moves = []
def shared(piece, other_tree):
    a = 0.0
    for p in piece.data.polygons:
        if p.material_index != 1: continue
        hit = other_tree.find_nearest(p.center, 5e-5)
        if hit[0] is not None and p.normal.dot(hit[1]) < -0.9: a += p.area
    return a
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
            moves.append(dict(from_=frm, to=None, volume=v, faces=len(o.data.polygons), contact=areas[to])); drop(o); continue
        u = boolean(parts[to], o, "UNION", to); drop(parts[to]); drop(o); parts[to] = u; u.name = to; trees[to] = tree(u)
        moves.append(dict(from_=frm, to=to, volume=v, faces=0, contact=round(areas[to], 6)))
    print("round", round_, "loose pieces", len(loose))
for o in parts.values():                                # triangles only: a face's centre must lie on the face for the contact tests
    nb = bmesh.new(); nb.from_mesh(o.data); bmesh.ops.triangulate(nb, faces=nb.faces[:]); nb.to_mesh(o.data); nb.free()
cut_volume = {n: volume(o) for n, o in parts.items()}
print("volume after cut", sum(cut_volume.values()), "of", SOURCE_VOLUME)
# ---- fidelity of the outside: every source vertex must still be on some part's original surface
def surface_tree(o):
    fs = [list(p.vertices) for p in o.data.polygons if p.material_index == 0]
    return BVHTree.FromPolygons([v.co.copy() for v in o.data.vertices], fs) if fs else None
strees = [t for t in (surface_tree(o) for o in parts.values()) if t]
dev = []
for v in sV[::5]:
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
def room(ct, pt, q, n, r, depth, anchor):
    u = n.orthogonal().normalized(); v = n.cross(u)
    for k in range(8):
        a = k * math.pi / 4; off = u * math.cos(a) + v * math.sin(a)
        if not all(inside(pt, q + off * (r + 0.0035) + n * s) for s in (0.0015, depth + 0.003)): return False
        if not inside(ct, q + off * (r + 0.0008) - n * anchor): return False
    return inside(pt, q + n * (depth + 0.004))
joints = []; order = {n: p for n, g, p, c in PARTS}
for name, group, parent, cells in PARTS:
    if parent is None: continue
    child = parts[name]; faces = interface(child, parts[parent]); wanted = parent
    if not faces:                                          # say so, and use the part it really touches
        areas = {n: sum(child.data.polygons[i].area for i in interface(child, o)) for n, o in parts.items() if n != name}
        parent = max(areas, key=areas.get); faces = interface(child, parts[parent]); order[name] = parent
        print("NOTE", name, "does not touch", wanted, "- joins", parent)
    area = sum(child.data.polygons[i].area for i in faces)
    j = dict(child=name, parent=parent, planned_parent=wanted, contact_area=area, peg=None); joints.append(j)
    ct = tree(child); pt = tree(parts[parent]); found = None
    for patch in patches(child, faces)[:4]:
        n = sum((child.data.polygons[i].normal * child.data.polygons[i].area for i in patch), Vector()).normalized()
        for clear, q in spots(child, patch)[:25]:
            for r in (min(0.014, clear * 0.65), min(0.009, clear * 0.6), 0.005, 0.0038):
                if r < 0.0036 or r > clear * 0.75: continue
                for depth, anchor in ((0.026, 0.006), (0.018, 0.005), (0.012, 0.004), (0.008, 0.003)):
                    if depth < r * 1.05: continue                  # a peg is never wider than it is long
                    if room(ct, pt, q, n, r, depth, anchor): found = (q, n, r, depth, anchor); break
                if found: break
            if found: break
        if found: break
    if not found: print("no peg", name, "->", parent, "contact", round(area, 5)); continue
    q, n, r, depth, anchor = found
    c1 = cylinder(q, n, r + CLEAR, -0.001, depth + 0.0015); np_ = boolean(parts[parent], c1, "DIFFERENCE", parent); drop(parts[parent]); drop(c1); parts[parent] = np_; np_.name = parent
    c2 = cylinder(q, n, r, -anchor, depth); nc = boolean(parts[name], c2, "UNION", name); drop(parts[name]); drop(c2); parts[name] = nc; nc.name = name
    j["peg"] = dict(point=list(q), axis=list(n), radius=r, depth=depth, anchor=anchor)
    print("peg", name, "->", parent, "r", round(r, 4), "depth", depth)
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
json.dump(report, open(os.path.join(out, "report.json"), "w"), indent=1)
drop(ob); drop_list = [o for o in SC.collection.objects if o.name not in parts]
for o in drop_list: bpy.data.objects.remove(o)
for n, o in parts.items(): o.name = n; o.data.name = n
bpy.ops.export_scene.gltf(filepath=os.path.abspath(os.path.join(out, "parts.glb")), export_image_format="NONE")
bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(os.path.join(out, "parts.blend")))
bad = {n: p for n, p in report["parts"].items() if p["open_edges"] or p["pieces"] != 1}
print("parts", len(parts), "bad", bad, "pegs", sum(1 for j in joints if j["peg"]), "of", len(joints), "clash", clash, "secs", round(time.time() - T0))
