# Room batch 02: PC tower, monitor, kit shelf, tool cabinet, mouse. Shares the helpers of prep.py.
# usage: blender -b --factory-startup -P tools/room/prep2.py -- <raw dir> <out dir>
import os
exec(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "prep.py")).read().split("# ---- workbench")[0])
from mathutils.bvhtree import BVHTree


def flat_material(name, rgb, rough, alpha=1.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*rgb, 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Alpha"].default_value = alpha
    if alpha < 1.0:
        m.blend_method = "BLEND"
    return m


def grid(name, rows, mat):
    """A sheet from rows of points (top row first, left to right), with 0..1 UVs, facing -Y."""
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    vs = [[bm.verts.new(p) for p in r] for r in rows]
    nr, nc = len(rows) - 1, len(rows[0]) - 1
    for j in range(nr):
        for i in range(nc):
            f = bm.faces.new((vs[j][i], vs[j + 1][i], vs[j + 1][i + 1], vs[j][i + 1]))
            f.smooth = True
            for loop, (a, b) in zip(f.loops, ((i, j), (i, j + 1), (i + 1, j + 1), (i + 1, j))):
                loop[uv].uv = (a / nc, 1 - b / nr)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(mat)
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    return o


# ---- PC tower: the window came with stray triangles over the hardware; clear the window and fit a clean glass pane
o = load("pc_tower")
lo, hi = bounds(o)
wx, wz = (-0.375, 0.335), (-0.300, 0.345)          # inside the window frame (model units)
front = lo.y
shards = [p.index for p in o.data.polygons if p.center.y < front + 0.05 and wx[0] < p.center.x < wx[1] and wz[0] < p.center.z < wz[1]]
print("NOTE pc window faces removed", len(shards))
delete_faces(o, shards)
pane = grid("GlassPane", [[V((x, front + 0.012, z)) for x in (wx[0] - 0.015, wx[1] + 0.015)] for z in (wz[1] + 0.015, wz[0] - 0.015)],
            flat_material("Glass", (0.55, 0.65, 0.72), 0.05, 0.14))
to = fit(o, height=48.0)
for v in pane.data.vertices:
    v.co = to(v.co)
finish_material(o, 1024, 0.45)
export("pc_tower")

# ---- monitor: its own screen surface with 0..1 UVs, for future in-game content
o = load("monitor")
bvh = BVHTree.FromObject(o, bpy.context.evaluated_depsgraph_get())
sx, sz = (-0.453, 0.453), (-0.082, 0.276)


def surface_y(x, z):
    hit = bvh.ray_cast(V((x, -5, z)), V((0, 1, 0)))
    return hit[0].y if hit[0] is not None else 0.0


rows = [[V((x, surface_y(x, z) - 0.0025, z)) for x in np.linspace(*sx, 33)] for z in np.linspace(sz[1], sz[0], 7)]
ys = np.array([surface_y(float(x), 0.05) for x in np.linspace(*sx, 33)])
inside = [p.index for p in o.data.polygons if p.normal.y < -0.8 and all(sx[0] < o.data.vertices[i].co.x < sx[1] and sz[0] < o.data.vertices[i].co.z < sz[1] for i in p.vertices) and p.center.y < ys.max() + 0.02]
print("NOTE monitor faces under the screen removed", len(inside))
if inside:
    delete_faces(o, inside)
screen = grid("ScreenSurface", rows, flat_material("Screen", (0.006, 0.008, 0.012), 0.12))
to = fit(o, width=85.0)
for v in screen.data.vertices:
    v.co = to(v.co)
finish_material(o, 1024, 0.4)
export("monitor")

# ---- kit shelf: cut the three long spikes, add a slot marker for every box position
o = load("kit_shelf")
spikes = [p.index for p in o.data.polygons if any(abs(o.data.vertices[i].co.x) > 0.43 or abs(o.data.vertices[i].co.y) > 0.31 for i in p.vertices)]
print("NOTE shelf spike faces removed", len(spikes))
delete_faces(o, spikes)
bm = bmesh.new()
bm.from_mesh(o.data)
bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
bm.to_mesh(o.data)
bm.free()
k = 105.0 / (bounds(o)[1].x - bounds(o)[0].x)
fit(o, width=105.0)
levels = {}
for p in o.data.polygons:
    if p.normal.z > 0.95:
        levels[round(p.center.z)] = levels.get(round(p.center.z), 0.0) + p.area
tops = []
for z, area in sorted(levels.items(), key=lambda kv: -kv[1]):
    if area > 1500 and all(abs(z - t) > 10 for t in tops):
        tops.append(z)
tops.sort()
print("NOTE shelf surfaces at cm", tops)
n = 1
for z in tops:
    surf = max(o.data.vertices[i].co.z for p in o.data.polygons if p.normal.z > 0.95 and abs(p.center.z - z) < 1.0 and abs(p.center.x) < 25 for i in p.vertices)
    for x in (-30.0, 0.0, 30.0):
        e = bpy.data.objects.new("KitSlot_%d" % n, None)
        bpy.context.scene.collection.objects.link(e)
        e.location = (x, 0, surf)
        n += 1
finish_material(o, 1024, 0.5)
export("kit_shelf")

# ---- tool cabinet: graphite back panel (it came out blue); drawers and door as their own parts
o = load("tool_cabinet")
img = image_of(o)
px = np.array(img.pixels[:], dtype=np.float32).reshape(-1, 4)
blue = (px[:, 2] - px[:, 0] > 0.08) & (px[:, 0] > 0.17)
px[blue, :3] = px[blue, :3].mean(axis=1, keepdims=True) * 0.55
img.pixels = px.ravel()
img.update()
print("NOTE cabinet blue texels repainted", int(blue.sum()))
lo, hi = bounds(o)
cuts = [0.278, 0.194, 0.110, 0.030, -0.054, -0.176]


def cab_part(c):
    if c.y < lo.y + 0.11:
        if -0.362 < c.x < 0.070 and cuts[-1] < c.z < cuts[0]:
            return "Drawer_%d" % next(i for i in range(1, 6) if c.z > cuts[i])
        if 0.098 < c.x < 0.368 and -0.176 < c.z < 0.256:
            return "Door"
    return "Body"


fit_to = lambda p: V(p)
parts = split(o, cab_part)
whole = np.array([v.co for c in parts.values() for v in c.data.vertices])
off = V(((whole[:, 0].max() + whole[:, 0].min()) / 2, (whole[:, 1].max() + whole[:, 1].min()) / 2, whole[:, 2].min()))
k = 100.0 / (whole[:, 0].max() - whole[:, 0].min())
for c in parts.values():
    c.data.transform(mathutils.Matrix.Scale(k, 4) @ mathutils.Matrix.Translation(-off))
finish_material(parts["Body"], 1024, 0.5)
for name, c in parts.items():
    if name != "Body":
        a = np.array([v.co for v in c.data.vertices])
        hinge = a[:, 0].max() if name == "Door" else (a[:, 0].max() + a[:, 0].min()) / 2
        set_pivot(c, V((float(hinge), float(a[:, 1].max()), float((a[:, 2].max() + a[:, 2].min()) / 2))), parts["Body"])
print("NOTE cabinet parts", sorted(parts))
export("tool_cabinet")

# ---- mouse: turn so the buttons point away from the user
o = load("mouse")
o.data.transform(mathutils.Matrix.Rotation(math.pi, 4, "Z"))
lo, hi = bounds(o)
fit(o, size=(12.5 * (hi.x - lo.x) / (hi.y - lo.y), 12.5, 12.5 * (hi.z - lo.z) / (hi.y - lo.y)))
finish_material(o, 1024, 0.45)
export("mouse")
