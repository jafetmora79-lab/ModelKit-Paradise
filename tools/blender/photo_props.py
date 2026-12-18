"""Builds the photography-set props as small GLBs (assets/props/photo_<name>.glb): bevelled, with believable miniature proportions.
Original geometry, flat materials, no textures. One Blender unit = 1 cm (the photo station works in room centimetres); every prop
stands on y = 0 and is centred on the origin.
    blender -b -P tools/blender/photo_props.py [-- sheet.png]
All coordinates are GODOT coordinates (x, y up, z); P() converts to Blender's Z-up."""
import math
import os
import random
import sys

import bpy
import bmesh
from mathutils import Vector, noise

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "props")
NAMES = []


def P(x, y, z):
    return Vector((x, -z, y))


def lin(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def mat(name, rgb, rough=0.6, metal=0.0, emit=0.0):
    m = bpy.data.materials.get(name)
    if m:
        return m
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    c = [lin(v) for v in rgb]
    b.inputs["Base Color"].default_value = (*c, 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    if emit > 0:
        b.inputs["Emission Color"].default_value = (*c, 1)
        b.inputs["Emission Strength"].default_value = emit
    return m


def obj(name, bm, material, smooth=False):
    me = bpy.data.meshes.new(name)
    bm.normal_update()
    bm.to_mesh(me)
    bm.free()
    me.materials.append(material)
    for f in me.polygons:
        f.use_smooth = smooth
    o = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(o)
    return o


def bevel(o, width, segments=2, angle=35):
    mod = o.modifiers.new("bevel", "BEVEL")
    mod.width = width
    mod.segments = segments
    mod.limit_method = "ANGLE"
    mod.angle_limit = math.radians(angle)
    mod.harden_normals = True
    for p in o.data.polygons:
        p.use_smooth = True
    return o


def box(name, center, size, material, bev=0.08, rot_y=0.0, rot_x=0.0, rot_z=0.0):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    sx, sy, sz = size
    bmesh.ops.scale(bm, vec=(sx, sz, sy), verts=bm.verts)
    o = obj(name, bm, material)
    o.location = P(*center)
    o.rotation_euler = (rot_x, rot_z, rot_y)
    if bev > 0:
        bevel(o, min(bev, min(size) * 0.45), 2)
    return o


def cyl(name, center, r_top, r_bottom, h, material, sides=24, bev=0.0, rot_x=0.0, rot_z=0.0):
    """A (truncated) cone standing on y; Blender's cone axis is its Z, which P() turns into Godot's up."""
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=sides, radius1=r_bottom, radius2=r_top, depth=h)
    o = obj(name, bm, material, smooth=True)
    o.location = P(*center)
    o.rotation_euler = (rot_x, rot_z, 0)
    if bev > 0:
        bevel(o, bev, 2, 50)
    return o


def rod(name, a, b, r, material, sides=8):
    a, b = P(*a), P(*b)
    d = b - a
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=sides, radius1=r, radius2=r, depth=d.length)
    o = obj(name, bm, material, smooth=True)
    o.location = (a + b) / 2
    o.rotation_mode = "QUATERNION"
    o.rotation_quaternion = d.to_track_quat("Z", "Y")
    return o


def blob(name, center, radii, material, seed, rough=0.25, sub=2, flat_bottom=True, facets=True):
    """A rock or a sack: an icosphere pushed about by noise, stretched to `radii` (x, y, z), flat on the bottom."""
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=sub, radius=1.0)
    rnd = random.Random(seed)
    off = Vector((rnd.random() * 50, rnd.random() * 50, rnd.random() * 50))
    for v in bm.verts:
        n = noise.noise(v.co * 1.6 + off)
        v.co *= 1.0 + rough * n
        v.co.x *= radii[0]
        v.co.y *= radii[2]
        v.co.z *= radii[1]
        if flat_bottom and v.co.z < -radii[1] * 0.55:
            v.co.z = -radii[1] * 0.55
    o = obj(name, bm, material, smooth=not facets)
    o.location = P(center[0], center[1] + radii[1] * 0.55, center[2])
    o.rotation_euler = (0, 0, rnd.random() * 6.28)
    return o


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def export(name):
    os.makedirs(OUT, exist_ok=True)
    path = os.path.join(OUT, "photo_" + name + ".glb")
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", export_apply=True, export_yup=True,
                              export_materials="EXPORT", export_animations=False)
    tris = 0
    dg = bpy.context.evaluated_depsgraph_get()
    for o in bpy.context.scene.objects:
        if o.type == "MESH":
            me = o.evaluated_get(dg).to_mesh()
            me.calc_loop_triangles()
            tris += len(me.loop_triangles)
    print("PROP %-10s %6d tris %7d bytes" % (name, tris, os.path.getsize(path)))
    NAMES.append(name)


# ------------------------------------------------------------------ the props

def crates():
    reset()
    wood = mat("crate_wood", (0.52, 0.38, 0.22), 0.8)
    dark = mat("crate_dark", (0.30, 0.22, 0.13), 0.85)
    steel = mat("crate_steel", (0.30, 0.32, 0.34), 0.45, 0.7)
    paint = mat("crate_paint", (0.95, 0.68, 0.08), 0.6)

    def crate(cx, cz, s, rot, y0=0.0):
        """Built square to the axes, then turned about its own centre and moved."""
        before = set(bpy.data.objects)
        h = s
        t = 0.16
        box("body", (0, y0 + h / 2, 0), (s, h, s), wood, 0.05)
        for sx in (-1, 1):
            for sz in (-1, 1):                                       # corner posts
                box("post", (sx * (s / 2 - t / 2), y0 + h / 2, sz * (s / 2 - t / 2)), (t, h + 0.04, t), dark, 0.03)
        for ty in (t / 2, h - t / 2):                                # top and bottom frames
            for sd in (-1, 1):
                box("rail", (0, y0 + ty, sd * (s / 2 - t / 2)), (s, t, t), dark, 0.03)
                box("rail", (sd * (s / 2 - t / 2), y0 + ty, 0), (t, t, s), dark, 0.03)
        for sd in (-1, 1):                                           # diagonal braces on the front and back
            rod("brace", (-s / 2 + t, y0 + t, sd * (s / 2 + 0.02)), (s / 2 - t, y0 + h - t, sd * (s / 2 + 0.02)), 0.07, dark)
        for sx in (-1, 1):                                           # steel corner caps
            box("cap", (sx * s / 2, y0 + h - 0.1, 0), (0.22, 0.22, 0.22), steel, 0.04)
        box("stripe", (0, y0 + h * 0.5, -(s / 2 + 0.03)), (s * 0.55, 0.28, 0.05), paint, 0.01)
        from mathutils import Matrix
        m = Matrix.Translation(P(cx, 0, cz)) @ Matrix.Rotation(rot, 4, "Z")
        for o in set(bpy.data.objects) - before:
            o.matrix_basis = m @ o.matrix_basis
        return h

    crate(0, 0, 3.4, 0.0)
    crate(3.9, 0.6, 2.6, 0.28)
    crate(0.1, 0.0, 2.1, -0.2, 3.4)
    export("Crates")


def barrels():
    reset()
    shell = mat("drum_orange", (0.74, 0.27, 0.08), 0.5, 0.35)
    hoop = mat("drum_hoop", (0.50, 0.17, 0.05), 0.5, 0.45)
    lid = mat("drum_lid", (0.55, 0.57, 0.6), 0.35, 0.8)
    blue = mat("drum_blue", (0.12, 0.32, 0.62), 0.5, 0.35)
    hazard = mat("drum_hazard", (0.95, 0.8, 0.1), 0.55)

    def drum(x, z, m, h=3.3, r=1.12, lying=False):
        y = h / 2
        body = cyl("drum", (x, y, z), r, r, h, m, 28)
        for hy in (h * 0.18, h * 0.5, h * 0.82):                      # rolled hoops
            cyl("hoop", (x, hy, z), r + 0.07, r + 0.07, 0.17, hoop, 28)
        cyl("top", (x, h + 0.04, z), r * 0.93, r * 0.98, 0.1, lid, 28)
        cyl("rim", (x, h + 0.02, z), r + 0.05, r + 0.05, 0.12, hoop, 28)
        cyl("bung", (x + r * 0.45, h + 0.14, z + r * 0.18), 0.2, 0.2, 0.12, lid, 12)
        cyl("bung2", (x - r * 0.4, h + 0.12, z - r * 0.3), 0.14, 0.14, 0.09, lid, 10)

    drum(0, 0, shell)
    drum(2.8, 0.8, blue)
    drum(1.2, -2.4, shell)
    cyl("hz", (0, 3.3 * 0.34, 0), 1.2, 1.2, 0.24, hazard, 28)
    export("Barrels")


def cones():
    reset()
    orange = mat("cone_orange", (0.96, 0.38, 0.06), 0.5)
    white = mat("cone_white", (0.94, 0.94, 0.9), 0.4)
    black = mat("cone_black", (0.07, 0.07, 0.08), 0.8)
    for i in range(3):
        x, z = i * 2.6, (i % 2) * 1.6
        box("base", (x, 0.12, z), (2.0, 0.24, 2.0), black, 0.1)
        cyl("body", (x, 1.35, z), 0.12, 0.66, 2.2, orange, 24)
        cyl("band_hi", (x, 1.55, z), 0.27, 0.36, 0.36, white, 24)
        cyl("band_lo", (x, 0.96, z), 0.46, 0.54, 0.22, white, 24)
        cyl("tip", (x, 2.48, z), 0.1, 0.14, 0.1, orange, 12)
    export("Cones")


def rocks():
    reset()
    a = mat("rock_a", (0.53, 0.43, 0.36), 0.95)
    b = mat("rock_b", (0.46, 0.38, 0.33), 0.95)
    c = mat("rock_c", (0.60, 0.50, 0.42), 0.95)
    blob("r1", (0, 0, 0), (2.6, 1.9, 2.2), a, 3, 0.42, 2)
    blob("r2", (3.3, 0, 1.0), (1.7, 1.3, 1.5), b, 11, 0.45, 2)
    blob("r3", (-2.7, 0, 1.5), (1.4, 1.0, 1.3), c, 21, 0.4, 2)
    blob("r4", (1.2, 0, -2.4), (1.0, 0.7, 1.0), b, 5, 0.4, 1)
    export("Rocks")


def sandbags():
    reset()
    sand = mat("sack_a", (0.72, 0.62, 0.44), 1.0)
    sand2 = mat("sack_b", (0.66, 0.57, 0.40), 1.0)
    rnd = random.Random(4)
    for row, count in enumerate((4, 3, 2)):
        for i in range(count):
            x = (i - (count - 1) / 2.0) * 2.5 + (row % 2) * 0.1
            bag = blob("bag", (x, row * 1.15, rnd.uniform(-0.1, 0.1)), (1.35, 0.62, 0.8), sand if (i + row) % 2 else sand2, 30 + row * 7 + i, 0.14, 2, False, False)
    export("Sandbags")


def antenna():
    reset()
    steel = mat("ant_steel", (0.52, 0.55, 0.6), 0.4, 0.75)
    dark = mat("ant_dark", (0.2, 0.22, 0.25), 0.55, 0.5)
    red = mat("ant_red", (1.0, 0.15, 0.1), 0.4, 0.0, 3.0)
    box("base", (0, 0.35, 0), (4.2, 0.7, 4.2), dark, 0.12)
    box("base2", (0, 0.9, 0), (2.6, 0.5, 2.6), dark, 0.1)
    for sx, sz in ((-1, -1), (1, -1), (1, 1), (-1, 1)):                # lattice mast: four legs, braces
        rod("leg", (sx * 0.7, 1.1, sz * 0.7), (sx * 0.22, 15.0, sz * 0.22), 0.07, steel)
    for i in range(6):
        y0, y1 = 1.5 + i * 2.2, 3.4 + i * 2.2
        w0, w1 = 0.7 - i * 0.07, 0.62 - i * 0.07
        rod("br", (-w0, y0, -w0), (w1, y1, -w1), 0.035, steel, 6)
        rod("br", (w0, y0, -w0), (-w1, y1, -w1), 0.035, steel, 6)
        rod("br", (w0, y0, w0), (-w1, y1, w1), 0.035, steel, 6)
    box("arm1", (0, 12.0, 0), (5.0, 0.22, 0.22), steel, 0.04)
    box("arm2", (0, 13.6, 0), (3.4, 0.2, 0.2), steel, 0.04, math.pi / 2)
    cyl("dish", (0, 10.2, 0.9), 0.15, 1.2, 0.7, steel, 28, rot_x=math.pi / 2)
    blob("beacon", (0, 14.9, 0), (0.45, 0.45, 0.45), red, 2, 0.0, 1, False, False)
    export("Antenna")


def cactus():
    reset()
    g = mat("cac_green", (0.24, 0.48, 0.27), 0.85)
    d = mat("cac_dark", (0.17, 0.34, 0.2), 0.9)
    s = mat("cac_spine", (0.92, 0.88, 0.7), 0.7)
    cyl("trunk", (0, 4.6, 0), 1.05, 1.2, 9.2, g, 10)
    blob("top", (0, 8.6, 0), (1.05, 1.0, 1.05), g, 1, 0.0, 2, False, False)
    for i in range(10):                                                # ribs
        a = i * math.tau / 10
        box("rib", (math.cos(a) * 1.1, 4.6, math.sin(a) * 1.1), (0.1, 9.0, 0.1), d, 0.02)
    for side, h0 in ((1, 4.2), (-1, 5.6)):                             # two arms with a bend
        rod("armH", (side * 0.9, h0, 0), (side * 2.7, h0, 0), 0.6, g, 10)
        rod("armV", (side * 2.7, h0, 0), (side * 2.7, h0 + 3.0 - (0.0 if side > 0 else 0.4), 0), 0.58, g, 10)
        blob("armtop", (side * 2.7, h0 + 3.0 - (0.0 if side > 0 else 0.4), 0), (0.58, 0.55, 0.58), g, 4, 0.0, 2, False, False)
    for k in range(14):
        a = k * 2.399
        y = 1.0 + (k * 0.55) % 7.5
        rod("spine", (math.cos(a) * 1.1, y, math.sin(a) * 1.1), (math.cos(a) * 1.35, y + 0.15, math.sin(a) * 1.35), 0.02, s, 4)
    export("Cactus")


def lightbars():
    reset()
    base = mat("lb_base", (0.25, 0.27, 0.3), 0.5, 0.5)
    amber = mat("lb_amber", (1.0, 0.6, 0.15), 0.4, 0.0, 2.2)
    cyan = mat("lb_cyan", (0.4, 0.75, 1.0), 0.4, 0.0, 2.2)
    box("foot", (1.6, 0.4, 0), (5.4, 0.8, 1.8), base, 0.15)
    for x, m in ((0, amber), (3.2, cyan)):
        box("post", (x, 0.9, 0), (0.7, 0.4, 0.7), base, 0.08)
        box("tube", (x, 5.8, 0), (0.7, 10.0, 0.7), m, 0.2)
        box("capt", (x, 11.0, 0), (0.85, 0.3, 0.85), base, 0.08)
    export("Lightbars")


def barrier():
    reset()
    concrete = mat("jb_concrete", (0.60, 0.60, 0.58), 0.95)
    paint = mat("jb_paint", (0.95, 0.68, 0.08), 0.6)
    black = mat("jb_black", (0.08, 0.08, 0.09), 0.8)
    L = 7.0
    outline = [(-L / 2, -1.15), (L / 2, -1.15), (L / 2, -0.8), (L / 2 - 0.0, -0.8)]
    # a jersey-barrier profile (wide foot, slanted lower face, narrow top) extruded along x
    prof = [(-1.45, 0.0), (1.45, 0.0), (1.45, 0.45), (0.95, 1.5), (0.55, 3.0), (-0.55, 3.0), (-0.95, 1.5), (-1.45, 0.45)]
    bm = bmesh.new()
    lo = [bm.verts.new(P(-L / 2, y, z)) for z, y in prof]
    hi = [bm.verts.new(P(L / 2, y, z)) for z, y in prof]
    n = len(prof)
    bm.faces.new(lo[::-1])
    bm.faces.new(hi)
    for i in range(n):
        bm.faces.new((lo[i], lo[(i + 1) % n], hi[(i + 1) % n], hi[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    o = obj("barrier", bm, concrete)
    bevel(o, 0.12, 2, 50)
    for k in range(5):                                                 # hazard stripes on the top
        x = -L / 2 + 0.8 + k * 1.35
        box("stripe", (x, 2.7, 0), (0.55, 0.5, 1.2), paint if k % 2 == 0 else black, 0.04, rot_y=0.0)
    for sx in (-1, 1):                                                 # lifting loops
        rod("loop", (sx * 2.3, 3.0, -0.2), (sx * 2.3, 3.45, -0.2), 0.12, black)
        rod("loop2", (sx * 2.3, 3.0, 0.2), (sx * 2.3, 3.45, 0.2), 0.12, black)
        rod("loop3", (sx * 2.3, 3.45, -0.2), (sx * 2.3, 3.45, 0.2), 0.12, black)
    export("Barrier")


def pallet():
    reset()
    wood = mat("pl_wood", (0.63, 0.5, 0.32), 0.9)
    dark = mat("pl_dark", (0.46, 0.36, 0.22), 0.9)
    cargo = mat("pl_cargo", (0.28, 0.33, 0.28), 0.6, 0.2)
    strap = mat("pl_strap", (0.95, 0.68, 0.08), 0.6)
    w, d = 5.2, 4.2
    for i in range(5):                                                 # top boards
        box("top", (0, 0.95, -d / 2 + 0.4 + i * (d - 0.8) / 4), (w, 0.2, 0.7), wood, 0.04)
    for i in range(3):                                                 # blocks and stringers
        for j in range(3):
            box("blk", (-w / 2 + 0.45 + i * (w - 0.9) / 2, 0.5, -d / 2 + 0.45 + j * (d - 0.9) / 2), (0.7, 0.7, 0.7), dark, 0.05)
    for j in range(3):
        box("bot", (0, 0.1, -d / 2 + 0.35 + j * (d - 0.7) / 2), (w, 0.2, 0.7), wood, 0.04)
    box("load", (0, 2.6, 0), (4.4, 3.2, 3.4), cargo, 0.15)
    box("strap1", (0, 2.6, 0), (4.5, 3.25, 0.22), strap, 0.02)
    box("strap2", (-1.4, 2.6, 0), (0.22, 3.25, 3.5), strap, 0.02)
    export("Pallet")


def tyres():
    reset()
    rubber = mat("ty_rubber", (0.07, 0.07, 0.075), 0.9)
    rim = mat("ty_rim", (0.55, 0.57, 0.6), 0.35, 0.8)
    for k, (x, z, y) in enumerate(((0, 0, 0.0), (0.15, 0.1, 1.2), (3.6, 0.4, 0.0))):
        bm = bmesh.new()
        n, m = 28, 10
        R, r = 1.9, 0.62
        ring = []
        for i in range(n):
            a = i * math.tau / n
            row = []
            for j in range(m):
                b = j * math.tau / m
                rr = R + r * math.cos(b)
                row.append(bm.verts.new(P(math.cos(a) * rr, r + math.sin(b) * r * 1.0, math.sin(a) * rr)))
            ring.append(row)
        for i in range(n):
            for j in range(m):
                bm.faces.new((ring[i][j], ring[(i + 1) % n][j], ring[(i + 1) % n][(j + 1) % m], ring[i][(j + 1) % m]))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        o = obj("tyre", bm, rubber, smooth=True)
        o.location = P(x, y, z)
        cyl("hub", (x, y + r, z), 1.1, 1.1, 0.3, rim, 24)
    export("Tyres")


def jerrycans():
    reset()
    olive = mat("jc_olive", (0.34, 0.38, 0.22), 0.6, 0.2)
    dark = mat("jc_dark", (0.16, 0.18, 0.1), 0.7)
    red = mat("jc_red", (0.7, 0.12, 0.08), 0.55, 0.2)
    for i, (x, z, m) in enumerate(((0, 0, olive), (2.3, 0.2, olive), (1.1, -2.0, red))):
        box("can", (x, 1.5, z), (1.9, 3.0, 0.9), m, 0.15, 0.2 * i)
        box("handle", (x, 3.1, z), (1.0, 0.25, 0.35), dark, 0.06, 0.2 * i)
        box("spout", (x + 0.7, 3.2, z), (0.45, 0.35, 0.45), dark, 0.06, 0.2 * i)
        box("rib1", (x, 1.0, z), (1.95, 0.12, 0.96), dark, 0.03, 0.2 * i)
        box("rib2", (x, 2.0, z), (1.95, 0.12, 0.96), dark, 0.03, 0.2 * i)
    export("JerryCans")


crates()
barrels()
cones()
rocks()
sandbags()
antenna()
cactus()
lightbars()
barrier()
pallet()
tyres()
jerrycans()

if "--" in sys.argv:                  # contact sheet for a visual check
    out_png = sys.argv[sys.argv.index("--") + 1]
    reset()
    for i, name in enumerate(NAMES):
        before = set(bpy.context.scene.objects)
        bpy.ops.import_scene.gltf(filepath=os.path.join(OUT, "photo_" + name + ".glb"))
        col, row = i % 4, i // 4
        for o in set(bpy.context.scene.objects) - before:
            if o.parent is None:
                o.location += Vector((col * 12, -row * 12, 0))
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = 50
    bpy.context.scene.collection.objects.link(cam)
    cam.location = Vector((18, -12 - 40, 36))
    cam.rotation_euler = (math.radians(55), 0, 0)
    bpy.context.scene.camera = cam
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.energy = 3.5
    sun.rotation_euler = (math.radians(45), math.radians(20), math.radians(25))
    bpy.context.scene.collection.objects.link(sun)
    w = bpy.data.worlds.new("w")
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (0.62, 0.64, 0.68, 1)
    bpy.context.scene.world = w
    bpy.context.scene.render.resolution_x = 1400
    bpy.context.scene.render.resolution_y = 1000
    bpy.context.scene.render.filepath = out_png
    try:
        bpy.context.scene.render.engine = "BLENDER_EEVEE"
    except TypeError:
        bpy.context.scene.render.engine = "BLENDER_EEVEE_NEXT"
    bpy.ops.render.render(write_still=True)
