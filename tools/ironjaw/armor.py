"""Trial: split one leg (Front_L, Front_R, Rear_L, Rear_R) into inner frame + armour plates (white / yellow areas of the texture), with pegs.
  blender -b source/ironjaw/ironjaw.blend -P tools/ironjaw/armor.py -- <out dir> [leg]        (run cut.py first; nothing else changes)"""
import bpy, bmesh, sys, os, math, json, colorsys
import numpy as np
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree
from mathutils.geometry import convex_hull_2d
args = sys.argv[sys.argv.index("--") + 1:]; out = args[0]; LEG = args[1] if len(args) > 1 else "Front_L"; FRONT = LEG.startswith("Front"); SIDE = 1 if LEG.endswith("L") else -1; os.makedirs(out, exist_ok=True); SC = bpy.context.scene; CLEAR = 0.0008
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
            vs = {v for f_ in got for v in f_.verts}; found.append((area, n, [v.co.copy() for v in vs] + [v.co + v.normal * 0.007 for v in vs]))
    nb.free(); return sorted(found, key=lambda x: -x[0])
def cutter(n, pts):
    nb = bmesh.new()
    for q in pts: nb.verts.new(q + n * 0.004); nb.verts.new(q - n * 0.016)
    got = bmesh.ops.convex_hull(nb, input=nb.verts)
    bmesh.ops.delete(nb, geom=[v for v in nb.verts if not v.link_faces], context="VERTS")
    bmesh.ops.recalc_face_normals(nb, faces=nb.faces)
    return from_bm("cutter", nb)
result = {}; report = []; seats = {}
# left and right split alike: one leg of each pair is the master, the other gets its cutting shapes mirrored
# (only the cutters are mirrored, so every leg keeps its own surface and texture)
MASTER = "Front_L" if FRONT else "Rear_R"
JP = {j["child"]: Vector(j["peg"]["point"]) for j in json.load(open("source/ironjaw/report.json"))["joints"]}
def plates_for(seg, base):
    if LEG == MASTER: return plates(base)
    a, b = JP[MASTER + "_" + seg], JP[LEG + "_" + seg]
    return [(area, Vector((-n.x, n.y, n.z)), [Vector((b.x - (q.x - a.x), q.y + b.y - a.y, q.z + b.z - a.z)) for q in pts])
            for area, n, pts in plates(bpy.data.objects[MASTER + "_" + seg])]
for part in (LEG + "_Upper", LEG + "_Lower"):
    base = bpy.data.objects[part]; base.name = part + "_orig"
    rest = obj(part + "_frame", base.data.copy()); k = 0
    for area, n, pts in plates_for(part.split("_")[-1], base):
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
# ---- a real inner frame: original joints kept, everything between them new
metal = bpy.data.materials.new("metal"); metal.diffuse_color = (0.22, 0.24, 0.27, 1)
J = {j["child"]: j for j in json.load(open("source/ironjaw/report.json"))["joints"]}
P1 = Vector(J[LEG + "_Upper"]["peg"]["point"]); P2 = Vector(J[LEG + "_Lower"]["peg"]["point"]); P3 = Vector(J[LEG + "_Foot"]["peg"]["point"])
def rod(a, b, r, seg=32, mat=1):
    d = b - a; nb = bmesh.new()
    bmesh.ops.create_cone(nb, cap_ends=True, segments=seg, radius1=r, radius2=r, depth=d.length, matrix=Matrix.Translation((a + b) / 2) @ d.to_track_quat("Z", "Y").to_matrix().to_4x4())
    o = from_bm("rod", nb)
    if mat == 2:
        o.data.materials.append(metal)
        for p in o.data.polygons: p.material_index = 2
    return o
def ball(c, r):
    nb = bmesh.new(); bmesh.ops.create_icosphere(nb, subdivisions=5, radius=r, matrix=Matrix.Translation(c)); return from_bm("ball", nb)
def add(a, b):
    u = boolean(a, b, "UNION", "u"); drop(a); drop(b); return u
def beam(a, b):
    d = (b - a).normalized(); side = d.cross(Vector((1, 0, 0))).normalized()
    o = rod(a, b, 0.021)
    for t in (0.0, 1.0): o = add(o, rod(a.lerp(b, t) - d * 0.009, a.lerp(b, t) + d * 0.009, 0.029, 32))
    o = add(o, rod(a.lerp(b, 0.45), a.lerp(b, 0.57), 0.026, 32))
    for s_ in (-1, 1):                                          # twin pistons on lugs
        q0 = a.lerp(b, 0.14) + side * s_ * 0.030; q1 = a.lerp(b, 0.86) + side * s_ * 0.030; m = q0.lerp(q1, 0.55)
        o = add(o, rod(q0, m, 0.0085, 20)); o = add(o, rod(m - d * 0.004, q1, 0.0052, 20, 2))
        for q in (q0, q1): o = add(o, rod(q - side * s_ * 0.028, q + side * s_ * 0.008, 0.0075, 20))
    return o, d
segments = {LEG + "_Upper": (P1, P2), LEG + "_Lower": (P2, P3)}
X, Y, Z = Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))
AX1 = Vector(J[LEG + "_Upper"]["peg"]["axis"]); AX2 = Vector(J[LEG + "_Lower"]["peg"]["axis"]).normalized()
X = X * SIDE                                                                  # from here X points outwards from the body
if LEG == "Front_L": DISC, DISC_R = Vector((0.43, -0.299, -0.022)), 0.056     # knee disc: round face outwards, centred on the knee peg
elif FRONT: DISC, DISC_R = Vector((-0.364, -0.289, -0.019)), 0.056
else: DISC, DISC_R = Vector((P2.x + SIDE * 0.028, 0.240, -0.133)), 0.031      # rear legs: a small round cap low on the shin
def peg(at, ax, r=0.014): return rod(at - ax * 0.012, at + ax * 0.026, r)
# the paw: take off the ragged slab left by the joint cut, give it a round ankle collar and a clean peg
paw = bpy.data.objects[LEG + "_Foot"]
paw0 = obj("paw_original", paw.data.copy()); paw0.hide_render = True
# the paw: shave the ragged lip of the joint cut (4 mm), then a snug round ankle deck with a clean peg
top = [paw.data.vertices[i].co for p in paw.data.polygons if p.material_index == 1 and p.center.z > -0.19 for i in p.vertices]
lo = [min(v[i] for v in top) for i in (0, 1)]; hi = [max(v[i] for v in top) for i in (0, 1)]; cx, cy = (lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2
t = rod(Vector((cx, cy, -0.1785)), Vector((cx, cy, -0.12)), math.hypot(hi[0] - lo[0], hi[1] - lo[1]) / 2 + 0.015, 48)
x = boolean(paw, t, "DIFFERENCE", "x"); drop(t); drop(paw); paw = x
bits = sorted((subset(paw, cc, "v") for cc in components(paw.data)), key=lambda o: -abs(volume(o))); drop(paw); paw = bits[0]
for o in bits[1:]: drop(o)
paw = add(paw, rod(Vector((P3.x, (P3.y + cy) / 2, -0.190)), Vector((P3.x, (P3.y + cy) / 2, -0.171)), 0.056, 48))
paw = add(paw, peg(Vector((P3.x, P3.y, -0.173)), Z)); paw.name = LEG + "_Foot"
for part, (a, b) in segments.items():
    old = result[part + "_frame"][0]
    new, d = beam(a, b)
    mine = [n_ for n_, v in result.items() if v[1] == part + "_frame"]
    if part.endswith("Upper"):
        new = add(new, rod(a - X * 0.020, a + X * 0.020, 0.044, 48)); new = add(new, peg(a, AX1))   # hip hub and peg
        new = add(new, rod(b - Y * 0.026, b + Y * 0.020, 0.034, 48) if FRONT else rod(b - X * 0.028, b + X * 0.028, 0.038, 48))                                  # knee clevis
    else:
        k = obj("k", bpy.data.objects[part + "_orig"].data.copy())
        # rear shin: the armour wraps round the ankle, so everything below a straight line stays on the frame
        t = rod(DISC, DISC + X * 0.12, DISC_R, 64) if FRONT else rod(Vector((P3.x, P3.y, -0.40)), Vector((P3.x, P3.y, -0.108)), 0.3, 4)
        disc = boolean(k, t, "INTERSECT", "disc"); drop(k); drop(t)
        new = add(new, disc); new = add(new, rod(DISC - X * 0.025, DISC + X * 0.01, 0.040, 48) if FRONT else rod(a - X * 0.030, a + X * 0.030, 0.040, 48))
        if not FRONT: new = add(new, rod(a.lerp(b, max(0.0, min(1.0, (DISC - a).dot(d) / (b - a).length))), DISC + X * 0.008, 0.018, 24))
        new = add(new, rod(a - AX2 * 0.05, a + AX2 * 0.026, 0.014)); new = add(new, rod(a - AX2 * 0.046, a.lerp(b, 0.55), 0.013, 24))
        ankle = rod(Vector((P3.x, P3.y, -0.171)), Vector((P3.x, P3.y, -0.130)), 0.034, 48)
        ankle = add(ankle, rod(b - Y * 0.038, b + Y * 0.038, 0.016, 32)); new = add(new, ankle)
        t = rod(Vector((P3.x, P3.y, -0.19)), Vector((P3.x, P3.y, -0.144)), 0.014 + CLEAR, 32); x = boolean(new, t, "DIFFERENCE", "x"); drop(t); drop(new); new = x
    for t in [bpy.data.objects[LEG + "_Hip"], paw] + ([result[LEG + "_Upper_frame"][0]] if part.endswith("Lower") else []):
        x = boolean(new, t, "DIFFERENCE", "x"); drop(new); new = x
    if part.endswith("Upper"):                                   # room for the knee disc and the lower leg's peg
        for t in (rod(DISC - X * 0.002, DISC + X * 0.13, DISC_R + 0.001, 64), rod(b - AX2 * 0.053, b + AX2 * 0.027, 0.014 + CLEAR), rod(b - AX2 * 0.046, b.lerp(P3, 0.55), 0.0138, 24), rod(b - AX2 * 0.0015, b + AX2 * 0.0015, 0.0182, 32)):
            x = boolean(new, t, "DIFFERENCE", "x"); drop(t); drop(new); new = x
    if part.endswith("Lower"):
        x = boolean(new, result[LEG + "_Upper_frame"][0], "DIFFERENCE", "x"); drop(new); new = x
    for n_ in mine:
        plate, parent, pn = result[n_]
        d_ = (b - a).normalized(); u_ = d_.orthogonal().normalized(); v_ = d_.cross(u_); nb = bmesh.new()
        for c_ in (a, b):                                        # channel for the beam, open along the pull direction
            for i in range(24):
                q_ = c_ + (u_ * math.cos(i * math.pi / 12) + v_ * math.sin(i * math.pi / 12)) * 0.043
                nb.verts.new(q_); nb.verts.new(q_ - pn * 0.09)
        bmesh.ops.convex_hull(nb, input=nb.verts); bmesh.ops.delete(nb, geom=[v for v in nb.verts if not v.link_faces], context="VERTS"); bmesh.ops.recalc_face_normals(nb, faces=nb.faces)
        tool = from_bm("tool", nb); x = boolean(plate, tool, "DIFFERENCE", "x"); drop(tool); drop(plate); plate = x
        for other in (new, paw):
            x = boolean(plate, other, "DIFFERENCE", "x"); drop(plate); plate = x
        if not FRONT and part.endswith("Lower"):              # one straight edge between shin plate and ankle
            t = rod(Vector((P3.x, P3.y, -0.40)), Vector((P3.x, P3.y, -0.106)), 0.3, 4); x = boolean(plate, t, "DIFFERENCE", "x"); drop(t); drop(plate); plate = x
        # seat: a point on the back of the plate reached from the beam along the pull direction, with plate material behind it
        bv = tree(plate); hits = []; side = pn.cross(d_).normalized(); up = pn.cross(side).normalized()
        for tt in [i / 20 for i in range(2, 19)]:
            for ou in (0.0, 0.012, -0.012, 0.024, -0.024, 0.036, -0.036, 0.05, -0.05):
                for ov in (0.0, 0.015, -0.015, 0.03, -0.03):
                    o0 = a.lerp(b, tt) + side * ou + up * ov
                    h = bv.ray_cast(o0, pn, 0.2)
                    if h[0] is None or h[1].dot(pn) > -0.35: continue
                    back = bv.ray_cast(h[0] + pn * 1e-4, pn, 0.2)
                    if back[0] is None or back[3] < 0.007: continue
                    hits.append((h[3] + abs(ou) + abs(ov) + 0.3 * abs(tt - 0.5) * (b - a).length, o0, h[0], min(back[3], 0.03)))
        if not hits: print("NO SEAT", n_); result[n_] = (plate, parent, pn); plate.name = n_; continue
        _, o0, h, thick = min(hits, key=lambda x: x[0])
        r, depth = 0.0062, 0.012
        foot = a + d_ * max(0.0, min((b - a).length, (o0 - a).dot(d_)))
        stem = add(rod(foot, h - pn * 0.01, 0.0115, 24), rod(h - pn * (depth + 0.006), h, 0.0135, 32))
        for t in (bpy.data.objects[LEG + "_Hip"], paw): x = boolean(stem, t, "DIFFERENCE", "x"); drop(stem); stem = x
        x = boolean(plate, stem, "DIFFERENCE", "x"); drop(plate); plate = x
        new = add(new, stem)
        t = cylinder(h, pn, r + CLEAR, -(depth + 0.0015), 0.001); x = boolean(new, t, "DIFFERENCE", "x"); drop(t); drop(new); new = x
        pin = cylinder(h, pn, r, -depth, min(0.006, thick * 0.6)); x = boolean(plate, pin, "UNION", "u"); drop(pin); drop(plate); plate = x
        seats[n_] = (parent, h.copy(), pn.copy(), r, depth, 0.006); report.append(dict(plate=n_, peg=True))
        plate.name = n_; result[n_] = (plate, parent, pn)
    comps = components(new.data); bits = sorted((subset(new, cc, "v") for cc in comps), key=lambda o: -abs(volume(o))); drop(new)
    print(part, "frame pieces", len(bits), "dropped volumes", ["%.1g" % abs(volume(o)) for o in bits[1:]])
    for o in bits[1:]: drop(o)
    drop(old); bits[0].name = part + "_frame"; result[part + "_frame"] = (bits[0], None, None)
for name in list(result):
    o, parent, n = result[name]; cs = components(o.data)
    if len(cs) > 1:
        bits = sorted((subset(o, cc, "v") for cc in cs), key=lambda x: -abs(volume(x))); keep = [x for x in bits if abs(volume(x)) > 8e-6]
        for x in bits:
            if x not in keep: drop(x)
        base_ = keep[0]
        for x in keep[1:]: print("chip left on", name, "%.1g" % abs(volume(x))); base_ = add(base_, x)
        drop(o); base_.name = name; result[name] = (base_, parent, n)
for n_, v in seats.items():
    x = boolean(result[n_][0], result[v[0]][0], "INTERSECT", "x"); print("overlap", n_, "%.2g" % (abs(volume(x)) if len(x.data.polygons) else 0)); drop(x)
for name, (o, parent, n) in result.items():
    if parent is not None: continue
    nb = bmesh.new(); nb.from_mesh(o.data); nb.normal_update()
    for f in nb.faces:
        # round parts shade smooth; flat faces (end caps, the ankle seat) stay flat or they streak
        if f.material_index: f.smooth = not (len(f.verts) > 4 or all(abs(v.co.z + 0.108) < 0.001 for v in f.verts))
    for e in nb.edges:
        if len(e.link_faces) == 2 and any(f.material_index for f in e.link_faces) and e.calc_face_angle(0) > math.radians(35): e.smooth = False
    nb.to_mesh(o.data); nb.free()
for name, (o, parent, n) in result.items():
    if parent is None: continue
    others = [x for k, (x, _, _) in result.items() if k != name] + [bpy.data.objects[k] for k in (LEG + "_Hip", LEG + "_Foot")]
    worst = 0.0
    for dist in (0.006, 0.015, 0.03, 0.06):
        o.location = n * dist; bpy.context.view_layer.update(); vol = 0.0
        for other in others:
            m = obj("m", o.data.copy()); m.data.transform(Matrix.Translation(n * dist))
            x = boolean(m, other, "INTERSECT", "x"); vol += abs(volume(x)) if len(x.data.polygons) else 0; drop(x); drop(m)
        worst = max(worst, vol)
    o.location = Vector(); print("slide", name, "blocked volume %.2g" % worst)
for name, (o, parent, n) in result.items():
    cs = components(o.data)
    if len(cs) > 1:
        v = []
        for cc in cs: x = subset(o, cc, "v"); v.append(abs(volume(x))); drop(x)
        print("loose in", name, "main", "%.2g" % max(v), "others", ["%.1g" % q for q in sorted(v, reverse=True)[1:]])
for name, (o, parent, n) in result.items():
    print(name, "pieces", len(components(o.data)), "open", open_edges(o), "tris", len(o.data.polygons))
print(report)
# ---- the leg's parts for the game (export_game.py picks them up): the plates, the new frames and the paw with its deck
bpy.ops.object.select_all(action="DESELECT")
for x in [bpy.data.objects[n_] for n_ in list(result) + [LEG + "_Foot"]]: x.select_set(True)
legs = os.path.abspath("source/ironjaw/legs"); os.makedirs(legs, exist_ok=True)
bpy.ops.export_scene.gltf(filepath=os.path.join(legs, LEG + ".glb"), export_image_format="NONE", use_selection=True)
json.dump([dict(child=n_, parent=v[0], point=list(v[1]), axis=list(v[2]), radius=v[3], depth=v[4]) for n_, v in seats.items()], open(os.path.join(legs, LEG + ".json"), "w"))
# ---- pictures: assembled leg, then pulled apart
keep = [LEG + "_Hip", LEG + "_Foot"] + list(result)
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
VIEW = (0.75 * SIDE, -0.75, 0.5)
sh.color_type = "TEXTURE"; shot(os.path.join(out, "1.png"), VIEW)
for o in SC.collection.objects:
    if o.name in (LEG + "_Upper_orig", LEG + "_Lower_orig"): o.location = Vector()
hid = [o for o in SC.collection.objects if o.type == "MESH" and not o.hide_render]
for o in hid:
    if o.name in result: o.hide_render = True
for n_ in (LEG + "_Upper_orig", LEG + "_Lower_orig"): bpy.data.objects[n_].hide_render = False
paw0.hide_render = False; bpy.data.objects[LEG + "_Foot"].hide_render = True
shot(os.path.join(out, "0.png"), VIEW)
paw0.hide_render = True
for n_ in (LEG + "_Upper_orig", LEG + "_Lower_orig"): bpy.data.objects[n_].hide_render = True; bpy.data.objects[n_].location = Vector((9, 9, 9))
for o in hid: o.hide_render = False
for name, (o, parent, n) in result.items():
    lower = Vector((0.03 * SIDE, -0.03, -0.09)) if "Lower" in name else Vector()
    o.location = lower + (n * 0.1 if parent else Vector())
bpy.data.objects[LEG + "_Foot"].location = Vector((0.05 * SIDE, -0.05, -0.17))
shot(os.path.join(out, "2.png"), VIEW)
for name in result:
    if "plate" in name: bpy.data.objects[name].hide_render = True
shot(os.path.join(out, "3.png"), VIEW)
