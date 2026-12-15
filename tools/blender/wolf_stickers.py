import bpy, sys, os, math
from mathutils import Vector, Matrix
argv = sys.argv[sys.argv.index("--")+1:]
BLEND, OUT = argv
bpy.ops.wm.open_mainfile(filepath=BLEND)
scene = bpy.context.scene
dg = bpy.context.evaluated_depsgraph_get()
objs = {o.name: o for o in scene.objects if o.type == "MESH"}
def bbox(o):
    pts = [o.matrix_world @ Vector(c) for c in o.bound_box]
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    return lo, hi
def cast(o, origin, d):
    hit, loc, nor, idx, ob, mw = scene.ray_cast(dg, origin, d)
    return hit, loc, nor, ob
made = []
def sticker(idx, tex, side, part, d, w, h, du=0.0, dv=0.0):
    o = objs[part]; lo, hi = bbox(o); c = (lo + hi) / 2
    d = Vector(d)
    up = Vector((1, 0, 0)) if abs(d.z) > 0.7 else Vector((0, 0, 1))
    right = up.cross(d).normalized() * -1   # X = Y x Z
    right = up.cross(d).normalized()
    # basis: Z = outward normal (-d), Y = up, X = right when seen from outside
    z = -d
    x = up.cross(z).normalized()
    y = z.cross(x)
    c = c + x * du + y * dv
    origin = c + z * 8
    hit, loc, nor, ob = cast(o, origin, d)
    if not hit:
        print("MISS", idx, side, part); return
    N = 8
    verts = []; faces = []; uvs = []
    for j in range(N + 1):
        for i in range(N + 1):
            u = i / N - 0.5; v = j / N - 0.5
            p = c + x * (u * w) + y * (v * h)
            hh, l2, n2, ob2 = cast(o, p + z * 8, d)
            if hh and (l2 - loc).length < max(w, h):
                pos = l2 + n2 * 0.015
            else:
                pos = loc + x * (u * w) + y * (v * h) + nor * 0.015
            verts.append(pos); uvs.append((i / N, j / N))
    for j in range(N):
        for i in range(N):
            a = j * (N + 1) + i
            faces.append((a, a + 1, a + N + 2, a + N + 1))
    me = bpy.data.meshes.new("stk"); me.from_pydata([tuple(v) for v in verts], [], faces); me.update()
    uv = me.uv_layers.new(name="UV")
    for poly in me.polygons:
        for li, vi in zip(poly.loop_indices, poly.vertices):
            uv.data[li].uv = uvs[vi]
    obj = bpy.data.objects.new(f"Stk_{idx:02d}_{tex}_{side}__{ob.name}", me)
    made.append(obj)
    print("OK", obj.name, [round(v, 2) for v in loc])
n = 0
for side, s in (("L", 1), ("R", -1)):
    def nx(): 
        global n; n += 1; return n
    sticker(nx(), "num", side, f"Leg_Front_{side}_Shoulder", (0, -s, 0), 0.95, 0.6, du=0.1 * s, dv=0.25)
    sticker(nx(), "wolf", side, f"Leg_Hind_{side}_Hip", (0, -s, 0), 1.0, 1.0, du=0.0, dv=0.0)
    sticker(nx(), "warn", side, f"Pod_{side}", (0, 0, -1), 0.55, 0.55, du=0.0, dv=0.55)
    sticker(nx(), "num", side, f"Pod_{side}", (0, -s, 0), 0.8, 0.5, du=0.5 * s, dv=0.0)
    sticker(nx(), "stripes", side, f"Pod_{side}", (0, -s, 0), 0.9, 0.45, du=-0.75 * s, dv=0.0)
    sticker(nx(), "dstripes", side, f"Leg_Hind_{side}_Upper", (0, -s, 0), 0.9, 0.45, du=0.0, dv=0.0)
for o in made: scene.collection.objects.link(o)
bpy.ops.object.select_all(action="DESELECT")
for o in made: o.select_set(True)
bpy.context.view_layer.objects.active = made[0]
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "wolf_stickers.glb"), export_format="GLB", use_selection=True, export_materials="NONE")
