"""Builds the bench props (box, bags, nippers, tool roll, lamp, cutting mat) as small GLBs in assets/props/.
Original geometry, flat materials, no textures (printed faces get their art in Godot).
    blender -b -P tools/blender/props.py [-- preview.png]
All coordinates below are GODOT coordinates (x, y up, z); P() converts to Blender's Z-up."""
import math
import os
import random
import sys

import bpy
import bmesh
from mathutils import Vector, noise

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "props")

BOX_W, BOX_D, BOX_H, WALL = 16.0, 11.0, 5.0, 0.22
SLEEVE_D, SLEEVE_Y0, SLEEVE_Y1 = BOX_D + 0.6, -0.2, 5.32
BAG_L = 9.4


def P(x, y, z):
    return Vector((x, -z, y))


def mat(name, rgb, rough=0.6, metal=0.0, emit=0.0):
    m = bpy.data.materials.get(name)
    if m:
        return m
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    lin = [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in rgb]
    b.inputs["Base Color"].default_value = (*lin, 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    if emit > 0:
        b.inputs["Emission Color"].default_value = (*lin, 1)
        b.inputs["Emission Strength"].default_value = emit
    return m


def obj(name, bm, material, smooth=False, parent=None):
    me = bpy.data.meshes.new(name)
    bm.normal_update()
    bm.to_mesh(me)
    bm.free()
    me.materials.append(material)
    for f in me.polygons:
        f.use_smooth = smooth
    o = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(o)
    if parent:
        o.parent = parent
    return o


def bevel(o, width, segments=2, angle=40):
    mod = o.modifiers.new("bevel", "BEVEL")
    mod.width = width
    mod.segments = segments
    mod.limit_method = "ANGLE"
    mod.angle_limit = math.radians(angle)
    mod.harden_normals = True
    for p in o.data.polygons:
        p.use_smooth = True
    return o


def box(name, center, size, material, bev=0.0, rot_y=0.0, segments=2, parent=None):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    sx, sy, sz = size
    bmesh.ops.scale(bm, vec=(sx, sz, sy), verts=bm.verts)
    o = obj(name, bm, material, parent=parent)
    o.location = P(*center)
    o.rotation_euler = (0, 0, rot_y)
    if bev > 0:
        bevel(o, bev, segments)
    return o


def prism(name, outline, y0, y1, material, bev=0.0, segments=2):
    """Extrude a flat (x, z) outline from height y0 to y1."""
    bm = bmesh.new()
    lo = [bm.verts.new(P(x, y0, z)) for x, z in outline]
    hi = [bm.verts.new(P(x, y1, z)) for x, z in outline]
    n = len(outline)
    bm.faces.new(lo)
    bm.faces.new(hi)
    for i in range(n):
        bm.faces.new((lo[i], lo[(i + 1) % n], hi[(i + 1) % n], hi[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    o = obj(name, bm, material)
    if bev > 0:
        bevel(o, bev, segments)
    return o


def rod(name, a, b, r, material, sides=10, r2=None):
    a, b = P(*a), P(*b)
    d = b - a
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=sides, radius1=r, radius2=r if r2 is None else r2, depth=d.length)
    o = obj(name, bm, material, smooth=True)
    o.location = (a + b) / 2
    o.rotation_mode = "QUATERNION"
    o.rotation_quaternion = d.to_track_quat("Z", "Y")
    bevel(o, min(r * 0.25, 0.06), 1, 60)
    return o


def quad(name, tl, tr, br, bl, material, uv_rect=(0, 0, 1, 1)):
    """A printed face; corners as seen from outside. UVs are in Godot convention (v=0 is the image top)."""
    bm = bmesh.new()
    vs = [bm.verts.new(P(*c)) for c in (tl, bl, br, tr)]
    f = bm.faces.new(vs)
    uvl = bm.loops.layers.uv.new("UVMap")
    u0, v0, u1, v1 = uv_rect
    for loop, (u, v) in zip(f.loops, ((u0, v0), (u0, v1), (u1, v1), (u1, v0))):
        loop[uvl].uv = (u, 1 - v)
    return obj(name, bm, material)


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def export(name):
    os.makedirs(OUT, exist_ok=True)
    path = os.path.join(OUT, name + ".glb")
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", export_apply=True, export_yup=True,
                              export_materials="EXPORT", export_animations=False, export_vertex_color="ACTIVE")
    tris = 0
    dg = bpy.context.evaluated_depsgraph_get()
    for o in bpy.context.scene.objects:
        if o.type == "MESH":
            me = o.evaluated_get(dg).to_mesh()
            me.calc_loop_triangles()
            tris += len(me.loop_triangles)
    print("PROP %-12s %6d tris %7d bytes" % (name, tris, os.path.getsize(path)))


# ------------------------------------------------------------------ box

def shell(name, w, d, y0, y1, t, material, floor):
    """Open box of wall thickness t: a tube (plus floor or roof) with bevelled creased edges, one watertight mesh."""
    bm = bmesh.new()

    def ring(hw, hd, y):
        return [bm.verts.new(P(sx * hw, y, sz * hd)) for sx, sz in ((-1, -1), (1, -1), (1, 1), (-1, 1))]

    def bridge(a, b):
        for i in range(4):
            bm.faces.new((a[i], a[(i + 1) % 4], b[(i + 1) % 4], b[i]))

    closed_y, open_y = (y0, y1) if floor else (y1, y0)
    inner_y = closed_y + t if floor else closed_y - t
    oc, oo = ring(w / 2, d / 2, closed_y), ring(w / 2, d / 2, open_y)
    ic, io = ring(w / 2 - t, d / 2 - t, inner_y), ring(w / 2 - t, d / 2 - t, open_y)
    bm.faces.new(oc)
    bm.faces.new(ic)
    bridge(oc, oo)
    bridge(oo, io)
    bridge(io, ic)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return bevel(obj(name, bm, material), t * 0.42, 2)


def box_base():
    reset()
    card = mat("card_kraft", (0.70, 0.53, 0.34), 0.95)
    liner = mat("card_liner", (0.58, 0.43, 0.27), 0.95)
    shell("body", BOX_W, BOX_D, 0.0, BOX_H, WALL, card, True)
    # liner sheet and the folded-over rim flaps (front and back), each with a visible crease gap
    box("liner", (0, WALL + 0.03, 0), (BOX_W - 2 * WALL - 0.1, 0.06, BOX_D - 2 * WALL - 0.1), liner, 0.02)
    for s in (-1, 1):
        box("rim%d" % s, (0, BOX_H - 0.09, s * (BOX_D / 2 - WALL - 0.24)), (BOX_W - 2 * WALL - 0.5, 0.09, 0.46), card, 0.035)
        box("tab%d" % s, (s * (BOX_W / 2 - WALL - 0.04), BOX_H - 0.7, 0), (0.07, 1.2, 2.4), liner, 0.03)
    export("box_base")


def box_sleeve():
    """The printed outer box: a sleeve closed at +x and open at -x, around the inner box (origin = inner box floor).
    The game slides it toward +x to reveal the contents."""
    reset()
    white = mat("card_white", (0.92, 0.91, 0.87), 0.8)
    ink = mat("print", (0.08, 0.10, 0.18), 0.55)
    t, hw, hd = 0.18, BOX_W / 2 + 0.05, SLEEVE_D / 2
    y0, y1 = SLEEVE_Y0, SLEEVE_Y1
    mid, h = (y0 + y1) / 2, y1 - y0
    xc, w = t / 2, 2 * hw + t                     # the closed end adds its thickness on +x
    box("top", (xc, y1 - t / 2, 0), (w, t, SLEEVE_D), white, 0.07)
    box("bottom", (xc, y0 + t / 2, 0), (w, t, SLEEVE_D), white, 0.07)
    for s in (-1, 1):
        box("side%d" % s, (xc, mid, s * (hd - t / 2)), (w, h, t), white, 0.07)
    box("end", (hw + t / 2, mid, 0), (t, h, SLEEVE_D), white, 0.07)
    xa, xb = hw + t - 0.08, -hw + 0.08            # image left (+x) and right (-x) as seen by the player
    e, o = 0.08, 0.006
    top, bot = y1 - e, y0 + e + 0.2
    quad("print_top", (xa, y1 + o, hd - e), (xb, y1 + o, hd - e), (xb, y1 + o, -hd + e), (xa, y1 + o, -hd + e), ink)
    quad("print_front", (xa, top, -hd - o), (xb, top, -hd - o), (xb, bot, -hd - o), (xa, bot, -hd - o), ink)
    quad("print_back", (xb, top, hd + o), (xa, top, hd + o), (xa, bot, hd + o), (xb, bot, hd + o), ink)
    x = hw + t + o
    quad("print_left", (x, top, hd - e), (x, top, -hd + e), (x, bot, -hd + e), (x, bot, hd - e), ink)
    export("box_sleeve")


# ------------------------------------------------------------------ bags

def bag(state):
    """Poly bag of width 1 (scaled in x by the game) and length BAG_L. Heat seals at +-z, fold creases pulling from them.
    Vertex alpha marks the seals (denser film). opened = torn mouth at +z; empty = collapsed and crumpled."""
    reset()
    film = mat("film", (0.85, 0.92, 1.0), 0.1)
    nx, nz = 18, 44
    height = {"sealed": 0.95, "opened": 0.55, "empty": 0.12}[state]
    bm = bmesh.new()
    col = bm.loops.layers.float_color.new("Color")
    rng = random.Random(4)
    teeth = [rng.random() for _ in range(nx + 1)]
    for side in (1, -1):
        grid = []
        for iz in range(nz + 1):
            row = []
            t = iz / nz
            for ix in range(nx + 1):
                u = ix / nx
                x, z = u - 0.5, (t - 0.5) * BAG_L
                ex = min(u, 1 - u)                                  # fraction of the width
                ez = min(t, 1 - t) * BAG_L                          # distance from a sealed end
                dome = math.sin(min(ex / 0.22, 1.0) * math.pi / 2) * math.sin(min(max(ez - 0.45, 0) / 2.0, 1.0) * math.pi / 2)
                y = side * height * 0.5 * dome
                # creases fanning out of the heat seals, strongest just inside them
                near = math.exp(-((ez - 0.75) / 0.8) ** 2)
                y += near * 0.10 * math.sin(u * 37.0 + side * 1.7 + math.sin(u * 11.0) * 2.0)
                n = noise.noise(Vector((u * 5.0, z * 0.9, side * 3.0 + (7 if state == "empty" else 0))))
                y += n * (0.20 if state == "empty" else 0.07) * (0.35 + dome)
                zz = z
                if iz in (0, nz):
                    zz += (0.09 if ix % 2 else 0.0) * (1 if iz == nz else -1)        # crimped pinking edge
                if state != "sealed" and iz == nz:
                    zz += (teeth[ix] - 0.5) * 0.8                                     # torn
                if state == "opened" and side > 0:
                    peel = max(0.0, (t - 0.66) / 0.34) ** 2
                    y += peel * 0.95 * math.sin(min(ex / 0.15, 1.0) * math.pi / 2)
                    zz -= peel * 0.55
                if state == "empty":
                    x2 = x * (1.0 - 0.06 * abs(math.sin(t * 9.0)))
                    zz += n * 0.25
                else:
                    x2 = x * (1.0 - 0.05 * dome)
                sealed = ez < 0.45 or ex < 0.012
                row.append((bm.verts.new(P(x2, y, zz)), sealed))
            grid.append(row)
        for iz in range(nz):
            for ix in range(nx):
                q = [grid[iz][ix], grid[iz + 1][ix], grid[iz + 1][ix + 1], grid[iz][ix + 1]]
                if side < 0:
                    q.reverse()
                f = bm.faces.new([v for v, _ in q])
                crimp = 0.75 if (iz % 2 and q[0][1]) else 1.0
                for loop, (_, sealed) in zip(f.loops, q):
                    loop[col] = (1, 1, 1, 1.0 * crimp if sealed else 0.42)
    o = obj("bag", bm, film, smooth=True)
    o.data.color_attributes.active_color_index = 0
    export("bag_" + state)


# ------------------------------------------------------------------ nippers, tool roll

def nippers():
    """Lying flat, pivot at the origin, jaws toward +x, about 7 long."""
    reset()
    steel = mat("steel", (0.62, 0.64, 0.68), 0.32, 0.9)
    dark = mat("steel_dark", (0.25, 0.26, 0.29), 0.4, 0.8)
    grip = mat("grip", (0.90, 0.36, 0.08), 0.55)
    for s in (-1, 1):
        y0, y1 = (0.0, 0.2) if s < 0 else (0.2, 0.4)
        # each half: jaw on one side of the pivot, handle on the other (they cross)
        jaw = [(0.0, -s * 0.34), (0.75, -s * 0.30), (2.05, s * 0.02), (2.0, s * 0.10), (0.55, s * 0.09), (0.05, s * 0.38), (-0.45, s * 0.34)]
        prism("jaw%d" % s, jaw, y0 + 0.02, y1 - 0.02, steel, 0.05)
        shank = [(0.35, -s * 0.05), (-0.15, -s * 0.40), (-1.25, s * 0.22), (-2.3, s * 0.62), (-2.3, s * 0.95), (-1.1, s * 0.66), (0.1, s * 0.30)]
        prism("shank%d" % s, shank, y0, y1, dark, 0.06)
        path = [(-1.55, s * 0.50), (-2.5, s * 0.82), (-3.6, s * 1.02), (-4.7, s * 0.98)]
        for i in range(len(path) - 1):
            (ax, az), (bx, bz) = path[i], path[i + 1]
            rod("grip%d_%d" % (s, i), (ax, 0.2, az), (bx, 0.2, bz), 0.27, grip, 10)
            bpy.ops.mesh.primitive_uv_sphere_add(segments=10, ring_count=6, radius=0.27, location=P(bx, 0.2, bz))
            bpy.context.object.data.materials.append(grip)
            bpy.ops.object.shade_smooth()
    rod("screw", (0, -0.02, 0), (0, 0.46, 0), 0.25, steel, 16)
    box("slot", (0, 0.47, 0), (0.3, 0.03, 0.07), dark)
    for k in range(5):
        a = -0.55 - k * 0.16
        rod("spring%d" % k, (a, 0.2, -0.2), (a - 0.08, 0.2, 0.2), 0.035, steel, 6)
    export("nippers")


def toolroll():
    """Canvas roll opened flat (10 x 4), the rolled end at -x, tools in stitched pockets."""
    reset()
    canvas = mat("canvas", (0.23, 0.27, 0.33), 0.95)
    pocket = mat("canvas_dark", (0.17, 0.20, 0.26), 0.95)
    stitch = mat("stitch", (0.85, 0.74, 0.45), 0.8)
    strap = mat("leather", (0.45, 0.27, 0.14), 0.7)
    steel = mat("steel", (0.62, 0.64, 0.68), 0.32, 0.9)
    wood = mat("handle_wood", (0.66, 0.45, 0.24), 0.6)
    red = mat("handle_red", (0.72, 0.16, 0.12), 0.45)
    box("cloth", (0, 0.07, 0), (10.0, 0.14, 4.2), canvas, 0.06)
    rod("rolled", (-5.0, 0.42, -2.1), (-5.0, 0.42, 2.1), 0.44, canvas, 14)
    rod("band", (-5.0, 0.42, -0.25), (-5.0, 0.42, 0.25), 0.47, strap, 14)
    handles = [wood, red, wood, red, wood]
    for i, h in enumerate(handles):
        x = -3.4 + i * 1.6
        rod("shaft%d" % i, (x, 0.26, -0.4), (x, 0.26, 1.3 + (i % 3) * 0.2), 0.09, steel, 8)
        tip = 1.3 + (i % 3) * 0.2
        rod("tip%d" % i, (x, 0.26, tip), (x, 0.26, tip + 0.35), 0.09, steel, 8, 0.015)
        rod("handle%d" % i, (x, 0.34, -1.75), (x, 0.34, -0.3), 0.22 - (i % 2) * 0.03, h, 10)
        rod("ferrule%d" % i, (x, 0.34, -0.42), (x, 0.34, -0.22), 0.16, steel, 10)
    box("pocket", (0.3, 0.40, 0.35), (8.4, 0.16, 1.1), pocket, 0.06)
    for i in range(6):
        box("seam%d" % i, (-4.2 + i * 1.6 + 0.0, 0.49, 0.35), (0.05, 0.03, 1.0), stitch)
    for z in (-0.12, 0.82):
        for i in range(34):
            box("dash%.1f_%d" % (z, i), (-3.8 + i * 0.245, 0.49, z), (0.14, 0.03, 0.04), stitch)
    export("toolroll")


# ------------------------------------------------------------------ lamp, mat

def lamp():
    """Architect lamp, base at the origin, head reaching toward -x (over the bench). About 17 tall."""
    reset()
    black = mat("lamp_black", (0.10, 0.10, 0.12), 0.42, 0.6)
    steel = mat("steel", (0.62, 0.64, 0.68), 0.32, 0.9)
    orange = mat("lamp_orange", (0.88, 0.46, 0.10), 0.38, 0.2)
    bulb = mat("bulb", (1.0, 0.91, 0.70), 0.4, 0.0, 2.2)
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=28, radius1=2.3, radius2=2.0, depth=0.6)
    base = obj("base", bm, black)
    base.location = P(0, 0.3, 0)
    bevel(base, 0.18, 2)
    rod("post", (0, 0.6, 0), (0, 1.5, 0), 0.45, black, 14)
    joints = [(0.0, 1.4), (2.6, 9.0), (-3.4, 15.6)]
    for i in range(2):
        (ax, ay), (bx, by) = joints[i], joints[i + 1]
        for z in (-0.3, 0.3):
            rod("arm%d_%.1f" % (i, z), (ax, ay, z), (bx, by, z), 0.15, black, 8)
        rod("spring%d" % i, (ax + 0.55, ay + 0.6, 0), (ax + (bx - ax) * 0.55 + 0.55, ay + (by - ay) * 0.55 + 0.3, 0), 0.11, steel, 8)
    for i, (x, y) in enumerate(joints):
        rod("joint%d" % i, (x, y, -0.62), (x, y, 0.62), 0.34, steel, 14)
    # head: a hollow bell pointing down and toward -x
    head = Vector((-3.9, 15.4, 0))
    axis = Vector((-0.45, -0.89, 0)).normalized()
    side = Vector((0, 0, 1))
    up = axis.cross(side).normalized()
    rings = [(-0.55, 0.45), (-0.25, 0.85), (0.4, 1.15), (1.3, 1.85), (2.2, 2.35), (2.35, 2.42)]
    n = 28
    bm = bmesh.new()
    loops = []
    for off, r in rings + [(d, r - 0.14) for d, r in reversed(rings)]:
        ring = []
        for k in range(n):
            a = k / n * math.tau
            p = head + axis * off + (side * math.cos(a) + up * math.sin(a)) * r
            ring.append(bm.verts.new(P(*p)))
        loops.append(ring)
    for i in range(len(loops) - 1):
        for k in range(n):
            bm.faces.new((loops[i][k], loops[i][(k + 1) % n], loops[i + 1][(k + 1) % n], loops[i + 1][k]))
    bm.faces.new(loops[0])
    bm.faces.new(loops[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bevel(obj("shade", bm, orange), 0.04, 1, 50)
    bpy.ops.mesh.primitive_uv_sphere_add(segments=16, ring_count=10, radius=0.9, location=P(*(head + axis * 1.45)))
    bpy.context.object.data.materials.append(bulb)
    bpy.ops.object.shade_smooth()
    export("lamp")


def cutting_mat():
    """4 x 4 slab with rounded corners. The game pushes the vertices outward to size it, keeping the corners."""
    reset()
    rubber = mat("mat_edge", (0.07, 0.21, 0.17), 0.9)
    r, pts = 0.8, []
    for cx, cz, a0 in ((1, 1, 0), (-1, 1, 90), (-1, -1, 180), (1, -1, 270)):
        for i in range(5):
            a = math.radians(a0 + i * 22.5)
            pts.append((cx * (2.0 - r) + math.cos(a) * r, cz * (2.0 - r) + math.sin(a) * r))
    prism("slab", pts, -0.04, 0.04, rubber, 0.025, 1)
    export("cutting_mat")


box_base()
box_sleeve()
for s in ("sealed", "opened", "empty"):
    bag(s)
nippers()
toolroll()
lamp()
cutting_mat()

if "--" in sys.argv:            # contact sheet of all props, for a visual check
    reset()
    for i, name in enumerate(["box_base", "box_sleeve", "bag_sealed", "bag_opened", "bag_empty", "nippers", "toolroll", "lamp", "cutting_mat"]):
        before = set(bpy.context.scene.objects)
        bpy.ops.import_scene.gltf(filepath=os.path.join(OUT, name + ".glb"))
        col, row = i % 3, i // 3
        for o in set(bpy.context.scene.objects) - before:
            if o.parent is None:
                if name.startswith("bag"):
                    o.scale.x *= 4.5
                if name == "cutting_mat":
                    o.scale = (2.5, 2.5, 3)
                o.location += Vector((col * 20, -row * 18, 0))
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = 66
    bpy.context.scene.collection.objects.link(cam)
    cam.location = Vector((20, -18 - 80, 80))
    cam.rotation_euler = (math.radians(45), 0, 0)
    bpy.context.scene.camera = cam
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.energy = 3
    sun.rotation_euler = (math.radians(40), math.radians(25), 0)
    bpy.context.scene.collection.objects.link(sun)
    w = bpy.data.worlds.new("w")
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs["Color"].default_value = (0.25, 0.25, 0.28, 1)
    bpy.context.scene.world = w
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_EEVEE"
    sc.render.resolution_x, sc.render.resolution_y = 1500, 1100
    sc.render.filepath = os.path.abspath(sys.argv[sys.argv.index("--") + 1])
    bpy.ops.render.render(write_still=True)
