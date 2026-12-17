# Prepare the Meshy room models: scale to game centimetres, origin bottom centre, split moving parts, repair small defects.
# usage: blender -b --factory-startup -P tools/room/prep.py -- <raw dir> <out dir>   (inputs <id>.glb, textures embedded)
import bpy, bmesh, sys, math, mathutils
import numpy as np
V = mathutils.Vector
RAW, OUT = sys.argv[sys.argv.index("--") + 1:]


def load(n):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=f"{RAW}/{n}.glb")
    o = [o for o in bpy.context.scene.objects if o.type == "MESH"][0]
    m = o.matrix_world.copy()
    o.parent = None
    o.data.transform(m)
    o.matrix_world = mathutils.Matrix.Identity(4)
    for e in list(bpy.context.scene.objects):
        if e is not o:
            bpy.data.objects.remove(e)
    o.name = o.data.name = n
    return o


def bounds(o):
    a = np.array([v.co for v in o.data.vertices])
    return V(a.min(0)), V(a.max(0))


def image_of(o):
    nt = o.data.materials[0].node_tree
    return [x for x in nt.nodes if x.type == "TEX_IMAGE" and x.image][0].image


def repaint(o, pick, need):
    """Paint over wrongly textured triangles: faces chosen by pick(centre, normal) whose texel passes need(rgb) get the median colour."""
    img = image_of(o)
    w, h = img.size
    px = np.array(img.pixels[:], dtype=np.float32).reshape(h, w, 4)
    uv = o.data.uv_layers.active.data
    chosen, others = [], []
    for p in o.data.polygons:
        if pick(p.center, p.normal):
            t = np.array([uv[i].uv for i in p.loop_indices]) * [w, h]
            c = t.mean(0).astype(int)
            rgb = px[c[1] % h, c[0] % w, :3]
            (chosen if need(rgb) else others).append((t, rgb))
    if not chosen or not others:
        return 0
    col = np.median(np.array([r for _, r in others]), axis=0)
    for t, _ in chosen:
        lo = np.floor(t.min(0) - 2).astype(int).clip(0)
        hi = np.ceil(t.max(0) + 2).astype(int).clip(0, [w - 1, h - 1])
        yy, xx = np.mgrid[lo[1]:hi[1] + 1, lo[0]:hi[0] + 1]
        pts = np.stack([xx + 0.5, yy + 0.5], -1)
        inside = np.ones(xx.shape, bool)
        area = np.cross(t[1] - t[0], t[2] - t[0])
        if abs(area) < 1e-6:
            continue
        for i in range(3):
            a, b = t[i], t[(i + 1) % 3]
            e = b - a
            d = (e[0] * (pts[..., 1] - a[1]) - e[1] * (pts[..., 0] - a[0])) * np.sign(area)
            inside &= d > -1.5 * np.linalg.norm(e)
        px[yy[inside], xx[inside], :3] = col
    img.pixels = px.ravel()
    img.update()
    return len(chosen)


def islands(o):
    bm = bmesh.new()
    bm.from_mesh(o.data)
    seen, out = set(), []
    for f in bm.faces:
        if f.index in seen:
            continue
        stack, group = [f], []
        seen.add(f.index)
        while stack:
            g = stack.pop()
            group.append(g.index)
            for e in g.edges:
                for n in e.link_faces:
                    if n.index not in seen:
                        seen.add(n.index)
                        stack.append(n)
        out.append(group)
    bm.free()
    return out


def delete_faces(o, idx):
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bm.faces.ensure_lookup_table()
    bmesh.ops.delete(bm, geom=[bm.faces[i] for i in idx], context="FACES")
    bm.to_mesh(o.data)
    bm.free()


def fit(o, size=None, height=None, width=None):
    lo, hi = bounds(o)
    d = hi - lo
    if size:
        s = V((size[0] / d.x, size[1] / d.y, size[2] / d.z))
    else:
        k = height / d.z if height else width / d.x
        s = V((k, k, k))
    off = V(((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, lo.z))
    for v in o.data.vertices:
        c = v.co - off
        v.co = (c.x * s.x, c.y * s.y, c.z * s.z)
    o.data.update()
    return lambda p: V(((p[0] - off.x) * s.x, (p[1] - off.y) * s.y, (p[2] - off.z) * s.z))


def finish_material(o, tex=1024, rough=0.55):
    for m in o.data.materials:
        m.name = "M_" + o.name
        b = [x for x in m.node_tree.nodes if x.type == "BSDF_PRINCIPLED"][0]
        for k, val in (("Metallic", 0.0), ("Roughness", rough)):
            for link in list(b.inputs[k].links):
                m.node_tree.links.remove(link)
            b.inputs[k].default_value = val
    img = image_of(o)
    if img.size[0] > tex:
        img.scale(tex, tex)
    img.pack()


def split(o, name_of):
    """Cut one mesh into named objects by face centre; geometry, UVs and normals are kept."""
    names = [name_of(p.center) for p in o.data.polygons]
    parts = {}
    for n in dict.fromkeys(names):
        c = o.copy()
        c.data = o.data.copy()
        c.name = c.data.name = n
        bpy.context.scene.collection.objects.link(c)
        delete_faces(c, [i for i, m in enumerate(names) if m != n])
        parts[n] = c
    bpy.data.objects.remove(o)
    return parts


def set_pivot(o, p, parent=None):
    o.data.transform(mathutils.Matrix.Translation(-p))
    o.location = p
    if parent:
        bpy.context.view_layer.update()
        o.parent = parent
        o.matrix_parent_inverse = mathutils.Matrix.Identity(4)
        o.location = p - parent.matrix_world.translation
    bpy.context.view_layer.update()


def marker(name, p, parent):
    e = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(e)
    bpy.context.view_layer.update()
    e.parent = parent
    e.location = p - parent.matrix_world.translation
    return e


def export(n):
    bpy.ops.export_scene.gltf(filepath=f"{OUT}/{n}.glb", export_format="GLB", export_yup=True,
                              export_image_format="JPEG", export_jpeg_quality=90, export_apply=True)
    tris = sum(len(o.data.polygons) for o in bpy.context.scene.objects if o.type == "MESH")
    pts = [o.matrix_world @ v.co for o in bpy.context.scene.objects if o.type == "MESH" for v in o.data.vertices]
    a = np.array(pts)
    print("OUT", n, "tris", tris, "size_cm", np.round(a.max(0) - a.min(0), 1).tolist())


# ---- workbench: exact 240 x 110; top at 75.9 so the game's desktop plane (y = -0.02) stays the one visible, playable surface
o = load("workbench_body")
stray = [v for v in o.data.vertices if v.co.y > 0.2396 and v.co.z > 0.05]     # a point sticking out of the back edge
print("NOTE workbench stray points pulled in", len(stray))
for v in stray:
    v.co.y = 0.214                           # back inside the leg post
fit(o, size=(240.0, 110.0, 75.9))
top = [v for v in o.data.vertices if v.co.z > 74.4]
print("NOTE workbench top z range before flattening", round(min(v.co.z for v in top), 2), round(max(v.co.z for v in top), 2))
for p in o.data.polygons:                      # the desktop must be dead flat
    if p.normal.z > 0.95 and p.center.z > 74.4:
        for i in p.vertices:
            o.data.vertices[i].co.z = 75.9
finish_material(o, 1024, 0.6)
export("workbench_body")

# ---- chair: remove stray slivers in the base
o = load("office_chair")
fit(o, height=118.0)
# spikes: faces that bridge two casters, outside the five spokes
co = np.array([v.co for v in o.data.vertices])
hub = np.median(co[(co[:, 2] > 20) & (co[:, 2] < 32)][:, :2], axis=0)


def bridges(p):
    t = co[list(p.vertices)]
    if t[:, 2].max() > 18:
        return False
    d = t[:, :2] - hub
    far = [math.atan2(y, x) for x, y in d if math.hypot(x, y) > 13]
    return any(abs((a - b + math.pi) % math.tau - math.pi) > math.radians(35) for a in far for b in far)


spikes = [p.index for p in o.data.polygons if bridges(p)]
print("NOTE chair spike faces removed", len(spikes))
if spikes:
    delete_faces(o, spikes)
finish_material(o)
export("office_chair")

# ---- spray booth: add the duct hose that did not generate, clean stray white marks on the grate
o = load("spray_booth")
lo, hi = bounds(o)
# white specks baked into the grate: darken every bright texel of the chamber floor (the silver rim in front is outside the region)
img = image_of(o)
w, h = img.size
px = np.array(img.pixels[:], dtype=np.float32).reshape(h, w, 4)
uv = o.data.uv_layers.active.data
hit = np.zeros((h, w), bool)
for p in o.data.polygons:
    c = p.center
    if abs(p.normal.z) > 0.8 and abs(c.x) < 0.33 and lo.y + 0.10 < c.y < lo.y + 0.52 and c.z < lo.z + 0.3:
        t = np.array([uv[i].uv for i in p.loop_indices]) * [w, h]
        a_, b_ = np.floor(t.min(0)).astype(int).clip(0), np.ceil(t.max(0)).astype(int).clip(0, [w - 1, h - 1])
        yy, xx = np.mgrid[a_[1]:b_[1] + 1, a_[0]:b_[0] + 1]
        area = np.cross(t[1] - t[0], t[2] - t[0])
        if abs(area) < 1e-6:
            continue
        inside = np.ones(xx.shape, bool)
        for i in range(3):
            e = t[(i + 1) % 3] - t[i]
            d = (e[0] * (yy + 0.5 - t[i][1]) - e[1] * (xx + 0.5 - t[i][0])) * np.sign(area)
            inside &= d > -1.5 * np.linalg.norm(e)
        hit[yy[inside], xx[inside]] = True
bright = hit & (px[..., :3].mean(axis=2) > 0.45)
px[bright, :3] = 0.22
img.pixels = px.ravel()
img.update()
print("NOTE booth grate bright texels darkened", int(bright.sum()))
top = np.array([v.co for v in o.data.vertices if v.co.z > hi.z - 0.025])
cx, cy = top[:, 0].mean(), top[:, 1].mean()
rad = max(top[:, 0].max() - top[:, 0].min(), 0.09) / 2.0
bend = max((hi.y + rad * 1.2 - cy) / 2.0, rad * 1.3)
path = [V((cx, cy, hi.z - 0.02 + t * 0.09 / 8)) for t in range(8)]
z0 = hi.z + 0.07
path += [V((cx, cy + bend - math.cos(a) * bend, z0 + math.sin(a) * bend)) for a in np.linspace(0, math.pi, 28)]
end_z = lo.z + 0.45 * (hi.z - lo.z)
path += [V((cx, cy + 2 * bend, z0 - t * (z0 - end_z) / 30)) for t in range(1, 31)]
bm = bmesh.new()
rings = []
acc = 0.0
for i, p in enumerate(path):
    if i:
        acc += (p - path[i - 1]).length
    tg = (path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]).normalized()
    a = V((1, 0, 0))
    b = tg.cross(a).normalized()
    r = rad * (0.95 + 0.07 * math.cos(acc / 0.026 * math.tau))
    rings.append([bm.verts.new(p + (a * math.cos(t) + b * math.sin(t)) * r) for t in np.linspace(0, math.tau, 16, endpoint=False)])
for r0, r1 in zip(rings, rings[1:]):
    for j in range(16):
        f = bm.faces.new((r0[j], r0[(j + 1) % 16], r1[(j + 1) % 16], r1[j]))
        f.smooth = True
bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
me = bpy.data.meshes.new("Duct")
bm.to_mesh(me)
bm.free()
duct = bpy.data.objects.new("Duct", me)
bpy.context.scene.collection.objects.link(duct)
dm = bpy.data.materials.new("M_duct")
dm.use_nodes = True
bsdf = dm.node_tree.nodes["Principled BSDF"]
bsdf.inputs["Base Color"].default_value = (0.022, 0.024, 0.028, 1)
bsdf.inputs["Roughness"].default_value = 0.45
me.materials.append(dm)
to = fit(o, width=60.0)
k = 60.0 / (hi.x - lo.x)
for v in me.vertices:
    v.co = to(v.co)
finish_material(o, 1024)
# a few grate faces still sample white texture: give those a plain dark material
img = image_of(o)
w, h = img.size
px = np.array(img.pixels[:], dtype=np.float32).reshape(h, w, 4)
uv = o.data.uv_layers.active.data
dark = bpy.data.materials.new("M_grate_dark")
dark.use_nodes = True
dark.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.04, 0.043, 0.047, 1)
dark.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 0.6
o.data.materials.append(dark)
rng = np.random.default_rng(1)
patched = 0
for p in o.data.polygons:
    c = p.center
    if abs(p.normal.z) > 0.8 and abs(c.x) < 19 and -25 < c.y < 16 and 7 < c.z < 13:
        q = np.array([uv[i].uv for i in p.loop_indices][:3]) * [w, h]
        b = rng.dirichlet([1, 1, 1], 200) @ q
        lum = px[b[:, 1].astype(int) % h, b[:, 0].astype(int) % w, :3].mean(axis=1)
        if (lum > 0.45).mean() > 0.04:
            p.material_index = len(o.data.materials) - 1
            patched += 1
print("NOTE booth grate faces given the dark material", patched)
# some grate faces are inside out (culled in game, so the table shows through): turn them up
bm = bmesh.new()
bm.from_mesh(o.data)
bm.faces.ensure_lookup_table()
bm.normal_update()
down = [f for f in bm.faces if f.normal.z < -0.5 and abs(f.calc_center_median().x) < 19 and -25 < f.calc_center_median().y < 16 and 7 < f.calc_center_median().z < 13]
bmesh.ops.reverse_faces(bm, faces=down)
for f in down:
    f.material_index = len(o.data.materials) - 1
    f.smooth = False
bm.to_mesh(o.data)
bm.free()
print("NOTE booth inside-out grate faces turned", len(down))
# the grate has gaps and nothing solid under it, so the table showed through: a dark tray just below it
bm = bmesh.new()
tray = [bm.verts.new((x, y, 8.9)) for x, y in ((-18, -24), (18, -24), (18, 15), (-18, 15))]
bm.faces.new(tray)
tm = bpy.data.meshes.new("Tray")
bm.to_mesh(tm)
bm.free()
tm.materials.append(dark)
bpy.context.scene.collection.objects.link(bpy.data.objects.new("Tray", tm))
export("spray_booth")

# ---- tripod camera: camera body separate from the stand
o = load("tripod_camera")
fit(o, height=128.0)
finish_material(o)
p = split(o, lambda c: "Camera" if c.z > 0.775 * 128.0 else "Tripod")
cam = p["Camera"]
pts = np.array([v.co for v in cam.data.vertices])
mid = V((0.0, float(np.median(pts[:, 1])), 0.775 * 128.0))
set_pivot(cam, mid)
front = pts[:, 1].min()
near = pts[pts[:, 1] < front + 2.0]
marker("Lens", V((float(near[:, 0].mean()), float(front), float(near[:, 2].mean()))), cam)
export("tripod_camera")

# ---- desk lamp: base, two arm links and head with pivots at the joints
o = load("desk_lamp")
bm = bmesh.new()
bm.from_mesh(o.data)
inverted = [f for f in bm.faces if f.normal.z < -0.9 and -0.45 < f.calc_center_median().x < -0.08 and f.calc_center_median().z > 0.365]
for f in inverted:
    f.normal_flip()
bm.to_mesh(o.data)
bm.free()
print("NOTE lamp inside-out faces flipped", len(inverted))
if True:                                   # the flipped faces kept their old normals: give the head's top its own face normals
    me = o.data
    normals = [n.vector.copy() for n in me.corner_normals]
    for p in me.polygons:
        if p.normal.z > 0.9 and -0.47 < p.center.x < -0.05 and p.center.z > 0.36:
            for i in p.loop_indices:
                normals[i] = V((0, 0, 1))
    me.normals_split_custom_set(normals)
top_head = lambda c, n: n.z > 0.6 and c.x < 0.05 and c.z > 0.25
print("NOTE lamp head faces repainted", repaint(o, top_head, lambda rgb: rgb.mean() > 0.16 and rgb.max() - rgb.min() < 0.12))
lo, hi = bounds(o)
ctr = (lo + hi) / 2


def lamp_part(c):
    x, z = c.x - ctr.x, c.z - ctr.z
    if z < -0.315:
        return "Base"
    if x < 0.14 and z > 0.22:
        return "Head"
    if z > 0.14:
        return "Arm_Upper"
    return "Arm_Lower"


parts_of = [lamp_part(p.center) for p in o.data.polygons]
base_pts = np.array([o.data.vertices[i].co for p, n in zip(o.data.polygons, parts_of) if n == "Base" and p.center.z - ctr.z < -0.36 for i in p.vertices])
bx, by = (base_pts[:, 0].max() + base_pts[:, 0].min()) / 2, (base_pts[:, 1].max() + base_pts[:, 1].min()) / 2
joints = {"Arm_Lower": V((ctr.x + 0.19, ctr.y, ctr.z - 0.27)), "Arm_Upper": V((ctr.x + 0.42, ctr.y, ctr.z + 0.14)),
          "Head": V((ctr.x + 0.17, ctr.y, ctr.z + 0.34))}
light_at = V((ctr.x - 0.22, ctr.y, ctr.z + 0.325))
parts = split(o, lamp_part)
k = 33.0 / (hi.z - lo.z)
off = V((bx, by, lo.z))
for c in parts.values():
    c.data.transform(mathutils.Matrix.Scale(k, 4) @ mathutils.Matrix.Translation(-off))
finish_material(parts["Base"], 1024, 0.5)
parent = parts["Base"]
for n in ("Arm_Lower", "Arm_Upper", "Head"):
    set_pivot(parts[n], (joints[n] - off) * k, parent)
    parent = parts[n]
marker("LightPoint", (light_at - off) * k, parts["Head"])
export("desk_lamp")
