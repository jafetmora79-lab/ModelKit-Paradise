"""Trial: split the front left leg into inner frame + armour plates (white / yellow areas of the texture), with pegs.
  blender -b source/ironjaw/ironjaw.blend -P tools/ironjaw/armor.py -- <out dir>        (run cut.py first; nothing else changes)"""
import bpy, bmesh, sys, os, math, json, colorsys
import numpy as np
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree
from mathutils.geometry import convex_hull_2d
out = sys.argv[sys.argv.index("--") + 1]; os.makedirs(out, exist_ok=True); SC = bpy.context.scene; CLEAR = 0.0008
src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "cut.py")).read()
sm = bpy.data.objects["Front_L_Upper"].data; tex = sm.materials[0]; cap = sm.materials[1]
exec(src[src.index("def obj(name"):src.index("SOURCE_VOLUME =")])          # prism helpers and booleans
exec(src[src.index("def interface("):src.index("joints = []; order")])      # peg placement
exec(src[src.index("def interface(") :][:0])
bpy.ops.wm.read_homefile if False else None
glb = bpy.data.images
# the texture, from the source model
before = set(bpy.data.objects); bpy.ops.import_scene.gltf(filepath=os.path.abspath("source/meshy/ironjaw.glb"))
imp = [o for o in bpy.data.objects if o not in before]
img = next(n for n in imp[0].data.materials[0].node_tree.nodes if n.type == "TEX_IMAGE" and n.outputs["Color"].links and n.outputs["Color"].links[0].to_socket.name == "Base Color").image
W, H = img.size; PX = np.array(img.pixels[:], dtype=np.float32).reshape(H, W, 4)[:, :, :3]
for o in imp: bpy.data.objects.remove(o)
for n in tex.node_tree.nodes:
    if n.type == "TEX_IMAGE" and n.outputs["Color"].links and n.outputs["Color"].links[0].to_socket.name == "Base Color": n.image = img
def is_armour(me, p, uv):
    hits = 0; uvs = [uv[i].uv for i in p.loop_indices]; c = sum(uvs, Vector((0, 0))) / len(uvs)
    for q in [c] + [c.lerp(u, 0.6) for u in uvs]:
        r, g, b = PX[int(q.y % 1 * (H - 1)), int(q.x % 1 * (W - 1))]
        h, s, v = colorsys.rgb_to_hsv(r, g, b)
        hits += (v > 0.42 and s < 0.22) or (0.06 < h < 0.17 and s > 0.55 and v > 0.4)
    return hits >= 2
def plates(o):
    nb = bmesh.new(); nb.from_mesh(o.data); nb.faces.ensure_lookup_table(); nb.normal_update(); me = o.data; uv = me.uv_layers.active.data
    lab = {f.index: f.material_index == 0 and is_armour(me, me.polygons[f.index], uv) for f in nb.faces}
    for _ in range(3):                                          # close pin holes and ragged edges
        lab = {f.index: (lab[f.index] if f.material_index else sum(lab[g.index] for e in f.edges for g in e.link_faces if g != f) >= (2 if not lab[f.index] else 1)) and f.material_index == 0 for f in nb.faces}
    seen = set(); found = []
    for f in nb.faces:
        if not lab[f.index] or f.index in seen: continue
        seen.add(f.index); st = [f]; got = [f]
        while st:
            g = st.pop()
            for e in g.edges:
                for h in e.link_faces:
                    if h.index not in seen and lab[h.index] and h.normal.dot(g.normal) > 0.5:   # a sharp fold ends the plate
                        seen.add(h.index); st.append(h); got.append(h)
        area = sum(f_.calc_area() for f_ in got)
        if area > 0.004:
            n = sum((f_.normal * f_.calc_area() for f_ in got), Vector()).normalized()
            found.append((area, n, [v.co.copy() for v in {v for f_ in got for v in f_.verts}]))
    nb.free(); return sorted(found, key=lambda x: -x[0])
def cutter(n, pts):
    u = n.orthogonal().normalized(); v = n.cross(u)
    two = [(p.dot(u), p.dot(v)) for p in pts]; hgt = sorted(p.dot(n) for p in pts)
    hull = [two[i] for i in convex_hull_2d([Vector(t) for t in two])]
    while len(hull) > 10:                                       # straight, moulded-looking edges: drop the least useful corner
        def a(k):
            p0, p1, p2 = hull[k - 1], hull[k], hull[(k + 1) % len(hull)]
            return abs((p1[0] - p0[0]) * (p2[1] - p0[1]) - (p2[0] - p0[0]) * (p1[1] - p0[1]))
        del hull[min(range(len(hull)), key=a)]
    cx = sum(q[0] for q in hull) / len(hull); cy = sum(q[1] for q in hull) / len(hull)
    hull = [(x + 0.012 * (x - cx) / max(math.hypot(x - cx, y - cy), 1e-9), y + 0.012 * (y - cy) / max(math.hypot(x - cx, y - cy), 1e-9)) for x, y in hull]
    top = hgt[-1] + 0.006; seat = min(hgt[int(0.04 * (len(hgt) - 1))] - 0.003, top - 0.022)
    nb = bmesh.new()
    lo = [nb.verts.new(u * x + v * y + n * seat) for x, y in hull]; hi = [nb.verts.new(u * x + v * y + n * top) for x, y in hull]
    nb.faces.new(lo); nb.faces.new(hi)
    for i in range(len(hull)): nb.faces.new([lo[i], lo[(i + 1) % len(hull)], hi[(i + 1) % len(hull)], hi[i]])
    return from_bm("cutter", nb)
result = {}; report = []
for part in ("Front_L_Upper", "Front_L_Lower"):
    base = bpy.data.objects[part]; base.name = part + "_orig"
    rest = obj(part + "_frame", base.data.copy()); k = 0
    for area, n, pts in plates(base):
        c = cutter(n, pts); pl = boolean(rest, c, "INTERSECT", "pl")
        if len(pl.data.polygons) == 0: drop(c); drop(pl); continue
        comps = components(pl.data); big = max((subset(pl, cc, "bit") for cc in comps), key=lambda o: abs(volume(o))); drop(pl)
        for o in [o for o in SC.collection.objects if o.name.startswith("bit") and o != big]: drop(o)
        if abs(volume(big)) < 1.5e-5: drop(big); drop(c); continue
        nr = boolean(rest, big, "DIFFERENCE", "r"); drop(c)
        comps = components(nr.data)
        if len(comps) > 1:
            bits = sorted((subset(nr, cc, "chk") for cc in comps), key=lambda o: -abs(volume(o))); drop(nr); nr = bits[0]
            for chip in bits[1:]:
                u = boolean(big, chip, "UNION", "u"); drop(big); drop(chip); big = u
        k += 1; big.name = "%s_plate%d" % (part, k); name = nr.name; drop(rest); rest = nr; rest.name = part + "_frame"
        result[big.name] = (big, part + "_frame", n)
    base.hide_render = True; base.location = Vector((9, 9, 9)); result[part + "_frame"] = (rest, None, None)
    print(part, "plates", k)
for name, (o, parent, n) in result.items():                    # pegs: on the frame, into the plate
    if parent is None: continue
    frame = result[parent][0]; faces = interface(frame, o); found = None
    if faces:
        ct = tree(frame); pt = tree(o)
        for patch in patches(frame, faces)[:3]:
            d = sum((frame.data.polygons[i].normal * frame.data.polygons[i].area for i in patch), Vector()).normalized()
            for clear, q in spots(frame, patch)[:30]:
                for r in (0.009, 0.0065, 0.0045, 0.0036):
                    if r > clear * 0.75: continue
                    for depth, anchor in ((0.014, 0.006), (0.009, 0.004), (0.006, 0.003)):
                        if room(ct, pt, q, d, r, depth, anchor): found = (q, d, r, depth, anchor); break
                    if found: break
                if found: break
            if found: break
    if found:
        q, d, r, depth, anchor = found
        c1 = cylinder(q, d, r + CLEAR, -0.001, depth + 0.0015); np_ = boolean(o, c1, "DIFFERENCE", "p"); drop(c1); drop(o); np_.name = name
        c2 = cylinder(q, d, r, -anchor, depth); nf = boolean(frame, c2, "UNION", "f"); drop(c2); drop(frame); nf.name = parent
        result[name] = (np_, parent, n); result[parent] = (nf, None, None)
    report.append(dict(plate=name, peg=bool(found), volume=volume(result[name][0])))
for name, (o, parent, n) in result.items():
    cs = components(o.data)
    if len(cs) > 1:
        v = []
        for cc in cs: x = subset(o, cc, "v"); v.append(abs(volume(x))); drop(x)
        print("loose in", name, "main", "%.2g" % max(v), "others", ["%.1g" % q for q in sorted(v, reverse=True)[1:]])
for name, (o, parent, n) in result.items():
    print(name, "pieces", len(components(o.data)), "open", open_edges(o), "tris", len(o.data.polygons))
print(report)
# ---- pictures: assembled leg, then pulled apart
keep = ["Front_L_Hip", "Front_L_Foot"] + list(result)
for o in SC.collection.objects:
    if o.type == "MESH": o.hide_render = o.name not in keep
SC.render.engine = "BLENDER_WORKBENCH"; sh = SC.display.shading; sh.light = "STUDIO"; sh.show_cavity = True
SC.world = SC.world or bpy.data.worlds.new("w"); SC.world.color = (0.3, 0.32, 0.35)
def shot(path, view):
    bpy.context.view_layer.update()
    pts = [o.matrix_world @ Vector(c) for o in SC.collection.objects if o.type == "MESH" and not o.hide_render for c in o.bound_box]
    lo = Vector(min(p[d] for p in pts) for d in range(3)); hi = Vector(max(p[d] for p in pts) for d in range(3)); c = (lo + hi) / 2
    cam = bpy.data.cameras.new("c"); cam.type = "ORTHO"; cam.ortho_scale = (hi - lo).length * 0.95
    co = bpy.data.objects.new("c", cam); SC.collection.objects.link(co); SC.camera = co; v = Vector(view).normalized()
    co.location = c + v * 8; co.rotation_euler = v.to_track_quat("Z", "Y").to_euler()
    SC.render.resolution_x = 1000; SC.render.resolution_y = 850; SC.render.filepath = os.path.abspath(path); bpy.ops.render.render(write_still=True); bpy.data.objects.remove(co)
VIEW = (0.75, -0.75, 0.5)
sh.color_type = "TEXTURE"; shot(os.path.join(out, "1.png"), VIEW)
for name, (o, parent, n) in result.items():
    lower = Vector((0.03, -0.03, -0.09)) if "Lower" in name else Vector()
    o.location = lower + (n * 0.1 if parent else Vector())
bpy.data.objects["Front_L_Foot"].location = Vector((0.05, -0.05, -0.17))
shot(os.path.join(out, "2.png"), VIEW)
for name in result:
    if "plate" in name: bpy.data.objects[name].hide_render = True
shot(os.path.join(out, "3.png"), VIEW)
