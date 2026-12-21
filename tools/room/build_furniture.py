# Room batch 03: hand modelled furniture (display cabinet, paint desk, paint rack, photo table, keyboard).
# blender -b --factory-startup -P tools/room/build_furniture.py -- <out dir> <legends.png>
# Units are cm, Z up, front = -Y (glTF +Z), origin at bottom centre. No bevel or shading is baked into textures.
import bpy, bmesh, math, os, sys
from mathutils import Vector as V, Matrix
exec(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "keyboard_layout.py")).read())
OUT, LEGENDS = sys.argv[-2], sys.argv[-1]


def lin(c):
    return tuple(((v / 255 + 0.055) / 1.055) ** 2.4 if v / 255 > 0.04045 else v / 255 / 12.92 for v in c)


# name -> (sRGB, metallic, roughness, alpha): the palette every piece shares
PALETTE = {
    "graphite": ((50, 53, 60), 0.3, 0.55, 1), "dark": ((24, 26, 30), 0.1, 0.7, 1), "white": ((222, 224, 227), 0.0, 0.42, 1),
    "silver": ((178, 182, 189), 0.55, 0.32, 1), "satin": ((196, 200, 206), 0.3, 0.4, 1), "cyan": ((0, 196, 214), 0.1, 0.3, 1),
    "rubber": ((18, 18, 20), 0.0, 0.9, 1), "glass": ((200, 224, 236), 0.0, 0.05, 0.14), "backdrop": ((238, 239, 240), 0.0, 0.8, 1),
    "key_d": (TONES["d"], 0.0, 0.55, 1), "key_s": (TONES["s"], 0.0, 0.55, 1), "key_l": (TONES["l"], 0.0, 0.5, 1),
}
NAMES = {"glass": "Glass", "backdrop": "Backdrop"}
ORDER = list(PALETTE) + ["legend"]


def material(n):
    name = NAMES.get(n, "M_" + n)
    m = bpy.data.materials.get(name)
    if m:
        return m
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    if n == "legend":
        t = m.node_tree.nodes.new("ShaderNodeTexImage")
        t.image = bpy.data.images.load(LEGENDS)
        m.node_tree.links.new(t.outputs["Color"], b.inputs["Base Color"])
        b.inputs["Roughness"].default_value = 0.55
        return m
    c, metal, rough, alpha = PALETTE[n]
    b.inputs["Base Color"].default_value = (*lin(c), 1)
    b.inputs["Metallic"].default_value = metal
    b.inputs["Roughness"].default_value = rough
    b.inputs["Alpha"].default_value = alpha
    if alpha < 1:
        m.blend_method = "BLEND"
    return m


parts, pivots, anchors = {}, {}, []


def uvl(tm):
    """The one UV layer, by name: a differently named layer would be dropped beside it and the texture lost."""
    return tm.loops.layers.uv.get("UVMap") or tm.loops.layers.uv.new("UVMap")


def emit(part, tm, mat):
    """Append a temporary bmesh to a part, box-projected UVs, one material."""
    uv = uvl(tm)
    tm.normal_update()
    for f in tm.faces:
        f.material_index = ORDER.index(mat)
        if mat != "legend":
            n = f.normal
            ax = max(range(3), key=lambda i: abs(n[i]))
            for lp in f.loops:
                co = lp.vert.co
                lp[uv].uv = ((co.y if ax == 0 else co.x) / 100, (co.z if ax != 2 else co.y) / 100)
    me = bpy.data.meshes.new("t")
    tm.to_mesh(me)
    tm.free()
    bm = parts.get(part)
    if bm is None:
        bm = parts[part] = bmesh.new()
        bm.loops.layers.uv.new("UVMap")
    bm.from_mesh(me)
    bpy.data.meshes.remove(me)


def bevel(tm, w, segs=2):
    if w > 0:
        es = [e for e in tm.edges if len(e.link_faces) == 2 and e.calc_face_angle(0) > 0.3]
        bmesh.ops.bevel(tm, geom=es, offset=w, segments=segs, profile=0.5, affect="EDGES", clamp_overlap=True)


def box(part, mat, x0, x1, y0, y1, z0, z1, bv=0.3, segs=2):
    tm = bmesh.new()
    bmesh.ops.create_cube(tm, size=1)
    bmesh.ops.scale(tm, vec=(x1 - x0, y1 - y0, z1 - z0), verts=tm.verts)
    bmesh.ops.translate(tm, vec=((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2), verts=tm.verts)
    bevel(tm, min(bv, 0.45 * min(x1 - x0, y1 - y0, z1 - z0)), segs)
    emit(part, tm, mat)


def prism(part, mat, pts, axis, a, b, bv=0.3):
    """Polygon pts extruded along an axis: "x" takes (y, z), "y" takes (x, z), "z" takes (x, y)."""
    at = {"x": lambda p, t: (t, p[0], p[1]), "y": lambda p, t: (p[0], t, p[1]), "z": lambda p, t: (p[0], p[1], t)}[axis]
    tm = bmesh.new()
    f = tm.faces.new([tm.verts.new(at(p, a)) for p in pts])
    top = bmesh.ops.extrude_face_region(tm, geom=[f])["geom"]
    bmesh.ops.translate(tm, verts=[v for v in top if isinstance(v, bmesh.types.BMVert)], vec=V(at((0, 0), b)) - V(at((0, 0), a)))
    bmesh.ops.recalc_face_normals(tm, faces=tm.faces)
    bevel(tm, bv)
    emit(part, tm, mat)


def cyl(part, mat, c, r, h, axis="z", segs=24, bv=0.2, r2=None):
    tm = bmesh.new()
    bmesh.ops.create_cone(tm, cap_ends=True, segments=segs, radius1=r, radius2=r if r2 is None else r2, depth=h)
    bevel(tm, bv, 1)
    rot = {"z": Matrix.Identity(4), "x": Matrix.Rotation(math.pi / 2, 4, "Y"), "y": Matrix.Rotation(math.pi / 2, 4, "X")}[axis]
    bmesh.ops.transform(tm, matrix=Matrix.Translation(c) @ rot, verts=tm.verts)
    emit(part, tm, mat)


def anchor(name, p):
    anchors.append((name, p))


def cap(part, x, y, z, side, w=8.0, d=6.0, h=4.0):
    """Silver corner block with a flat (not lit) cyan inlay on its front face."""
    box(part, "silver", x - w / 2, x + w / 2, y, y + d, z, z + h, 0.9)
    box(part, "cyan", x - w * 0.32, x + w * 0.32, y - 0.12, y + 0.4, z + h * 0.34, z + h * 0.66, 0.1, 1)


def export(name):
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete()
    for part, bm in parts.items():
        piv = V(pivots.get(part, (0, 0, 0)))
        bmesh.ops.translate(bm, verts=bm.verts, vec=-piv)
        me = bpy.data.meshes.new(part)
        bm.to_mesh(me)
        bm.free()
        for n in ORDER:
            if n != "legend" or LEGENDS_USED[0]:
                me.materials.append(material(n))
        me.shade_smooth()
        me.set_sharp_from_angle(angle=math.radians(38))
        o = bpy.data.objects.new(part, me)
        o.location = piv
        bpy.context.scene.collection.objects.link(o)
        o.modifiers.new("wn", "WEIGHTED_NORMAL").keep_sharp = True
    for n, p in anchors:
        e = bpy.data.objects.new(n, None)
        e.location = p
        bpy.context.scene.collection.objects.link(e)
    bpy.context.view_layer.update()
    pts = [o.matrix_world @ V(c) for o in bpy.context.scene.objects if o.type == "MESH" for c in o.bound_box]
    size = [max(p[i] for p in pts) - min(p[i] for p in pts) for i in range(3)]
    tris = sum(len(p.vertices) - 2 for o in bpy.context.scene.objects if o.type == "MESH" for p in o.data.polygons)
    bpy.ops.export_scene.gltf(filepath=f"{OUT}/{name}.glb", export_format="GLB", export_apply=True, export_yup=True)
    print("OUT", name, "tris", tris, "size_wdh", [round(v, 2) for v in size], "parts", len(parts), "anchors", len(anchors))
    parts.clear()
    pivots.clear()
    anchors.clear()


LEGENDS_USED = [False]

# ================================================================ display cabinet: 130 x 28 x 172, 3 x 6 compartments and two more below (41 wide: a 27 cm model fits)
W = 65.0
E = 134 / 6                                                            # the bottom row: two compartments, same size as the rest
H = 150.0 + E
for sx in (-1, 1):                                                     # feet
    box("Body", "dark", sx * 56 - 6, sx * 56 + 6, -12, 12, 0, 4.2, 0.6)
box("Body", "graphite", -W, W, -13.5, 14, 4, 10, 0.8)                  # plinth
box("Body", "graphite", -W, W, -13.5, 14, 144 + E, H, 0.8)             # crown
for sx in (-1, 1):
    for y0, y1 in ((-11.6, -8.6), (11, 14)):                           # corner posts
        box("Body", "graphite", min(sx * 62, sx * 65), max(sx * 62, sx * 65), y0, y1, 9.8, 144.2 + E, 0.5)
    box("Body", "glass", sx * 63.6 - 0.15, sx * 63.6 + 0.15, -8.7, 11.1, 10, 144 + E, 0)
    cap("Body", sx * 59, -14.6, 4.6, sx, 10, 3, 4.6)
    cap("Body", sx * 59, -14.6, 144.8 + E, sx, 10, 3, 4.6)
box("Body", "satin", -62, 62, 12.2, 13.2, 10, 144 + E, 0)                  # back panel
IW, IZ0, IZ1 = 61.6, 10.0, 144.0 + E
cw, ch = 2 * IW / 3, (IZ1 - IZ0) / 7
for i in range(1, 3):
    x = -IW + i * cw
    box("Body", "satin", x - 0.4, x + 0.4, -9.4, 12.4, IZ0 + ch, IZ1, 0.2, 1)
for x in (-cw, 0.0, cw):                                               # bottom row: two compartments in the middle
    box("Body", "satin", x - 0.4, x + 0.4, -9.4, 12.4, IZ0, IZ0 + ch, 0.2, 1)
for a, b in ((-IW, -cw), (cw, IW)):                                    # closed panels either side of them
    box("Body", "graphite", a, b, -9.4, -8.4, IZ0, IZ0 + ch, 0.2, 1)
for i in range(1, 7):
    z = IZ0 + i * ch
    box("Body", "silver", -IW - 0.4, IW + 0.4, -10, 12.4, z - 0.5, z + 0.5, 0.25, 1)
box("Body", "silver", -IW, IW, -10, 12.4, IZ0 - 0.1, IZ0 + 0.5, 0.2, 1)
n = 1
for row in range(6):                                                   # 01 is top left as the player sees it
    for col in range(3):
        anchor("ModelSlot_%02d" % n, (-IW + (col + 0.5) * cw, 1.0, IZ0 + (6 - row) * ch + 0.5))
        n += 1
for x in (-cw / 2, cw / 2):                                            # 19, 20: the bottom row
    anchor("ModelSlot_%02d" % n, (x, 1.0, IZ0 + 0.5))
    n += 1
for side, name in ((-1, "Door_L"), (1, "Door_R")):
    a, b = sorted((side * 0.15, side * 61.9))
    pivots[name] = (side * 61.9, -12.6, 10)
    for x0, x1, z0, z1 in ((a, a + 2.4, 10.2, 143.8 + E), (b - 2.4, b, 10.2, 143.8 + E), (a + 2.3, b - 2.3, 10.2, 12.8), (a + 2.3, b - 2.3, 141.2 + E, 143.8 + E)):
        box(name, "graphite", x0, x1, -13.6, -11.7, z0, z1, 0.35)
    box(name, "glass", a + 2.3, b - 2.3, -12.7, -12.5, 12.7, 141.3 + E, 0)
    hx = side * 3.0
    box(name, "silver", hx - 0.7, hx + 0.7, -16.2, -15.0, 68 + E / 2, 90 + E / 2, 0.5)
    for z in (70 + E / 2, 88 + E / 2):
        box(name, "silver", hx - 0.5, hx + 0.5, -15.2, -13.4, z - 0.8, z + 0.8, 0.2, 1)
    for z in (22, 130 + E):
        box(name, "silver", side * 61.9 - 1.3, side * 61.9 + 1.3, -14.3, -13.3, z - 3, z + 3, 0.35)
        cyl("Body", "silver", (side * 62.6, -12.6, z), 0.7, 7.0, "z", 12, 0.15)
export("display_cabinet")

# ================================================================ paint desk: 190 x 80, top at 76, hutch with shelf 82 above the top
def rounded(x, y, c):
    return [(-x + c, -y), (x - c, -y), (x, -y + c), (x, y - c), (x - c, y), (-x + c, y), (-x, y - c), (-x, -y + c)]


prism("Body", "white", rounded(95, 40, 4), "z", 73.0, 76.0, 0.8)
prism("Body", "silver", rounded(94.6, 39.6, 4), "z", 71.6, 73.1, 0.3)
for sx in (-1, 1):
    cap("Body", sx * 86, -40.3, 72.2, sx, 14, 3, 2.6)
    for y in (-34, 34):                                                # legs, feet
        box("Body", "graphite", sx * 90 - 3, sx * 90 + 3, y - 3, y + 3, 4, 71.8, 0.6)
        box("Body", "silver", sx * 90 - 4, sx * 90 + 4, y - 4, y + 4, 0, 5, 1.2)
        box("Body", "cyan", sx * 90 - 4.15, sx * 90 + 4.15, y - 4.15, y + 4.15, 2.6, 3.5, 0.15, 1)
    box("Body", "graphite", sx * 90 - 2, sx * 90 + 2, -31, 31, 14, 18, 0.5)
    # drawer pod: an open carcass so every drawer really pulls out
    cx = sx * 66
    for x0, x1 in ((cx - 21.5, cx - 20), (cx + 20, cx + 21.5)):
        box("Body", "graphite", x0, x1, -35, 31, 7, 71.8, 0.35)
    box("Body", "graphite", cx - 20, cx + 20, 29.5, 31, 7, 71.8, 0.2, 1)
    box("Body", "graphite", cx - 20, cx + 20, -35, 30, 7, 9.5, 0.35)
    box("Body", "graphite", cx - 20, cx + 20, -35, 30, 69, 71.7, 0.35)
    for i in range(4):
        z0 = 10 + i * 14.8
        name = "Drawer_%s%d" % ("L" if sx < 0 else "R", 4 - i)
        pivots[name] = (cx, -35, z0 + 7)
        zt = z0 + 14.2
        prism(name, "satin", [(cx - 19.6, z0), (cx + 19.6, z0), (cx + 19.6, zt), (cx + 9, zt), (cx + 6.8, zt - 3.4), (cx - 6.8, zt - 3.4), (cx - 9, zt), (cx - 19.6, zt)], "y", -36.6, -34.8, 0.35)
        box(name, "dark", cx - 9.4, cx + 9.4, -35.0, -34.4, zt - 4.0, zt - 0.2, 0.1, 1)       # back of the finger recess
        for x0, x1 in ((cx - 18.6, cx - 17.8), (cx + 17.8, cx + 18.6)):
            box(name, "graphite", x0, x1, -34.8, 24, z0 + 1, z0 + 10, 0.15, 1)
        box(name, "graphite", cx - 18, cx + 18, -34.8, 24, z0 + 1, z0 + 1.8, 0.15, 1)
        box(name, "graphite", cx - 18, cx + 18, 23.2, 24, z0 + 1, z0 + 10, 0.15, 1)
box("Body", "graphite", -88, 88, 32, 36, 22, 27, 0.6)                  # rear stretcher
# hutch
for sx in (-1, 1):
    x = sx * 91
    box("Body", "graphite", x - 3, x + 3, 32.5, 39.5, 75.8, 177, 0.7)
    box("Body", "graphite", x - 3, x + 3, 16, 36, 75.8, 81, 0.7)       # foot rail on the desk
    prism("Body", "silver", [(12, 76), (20, 76), (20, 82), (16, 82)], "x", x - 3.6, x + 3.6, 0.6)
    box("Body", "cyan", x - 3.75, x + 3.75, 21, 29, 77.6, 79.4, 0.2, 1)
    box("Body", "silver", x - 3.8, x + 3.8, 24, 40, 174, 181, 1.4)     # overhanging head
    box("Body", "cyan", x - 1.6, x + 1.6, 23.85, 24.4, 175.2, 179.8, 0.1, 1)
box("Body", "graphite", -88.2, 88.2, 34, 39, 169, 176, 0.8)
box("Body", "graphite", -88.2, 88.2, 35, 39, 79, 84, 0.6)
for x in (-32, 32):
    box("Body", "graphite", x - 2.2, x + 2.2, 35, 39, 83.8, 169.2, 0.5)


def pegboard(x0, x1, z0, z1, y, cell=6.0, hole=1.4):
    """A real perforated sheet: every cell is a quad ring round a square hole, front and back, with the hole walls."""
    nx, nz = max(1, int((x1 - x0) / cell)), max(1, int((z1 - z0) / cell))
    dx, dz = (x1 - x0) / nx, (z1 - z0) / nz
    tm = bmesh.new()
    for i in range(nx):
        for j in range(nz):
            cx, cz = x0 + (i + 0.5) * dx, z0 + (j + 0.5) * dz
            loops = []
            for yy in (y, y + 1.0):
                o = [tm.verts.new((cx + a * dx / 2, yy, cz + b * dz / 2)) for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
                h = [tm.verts.new((cx + a * hole / 2, yy, cz + b * hole / 2)) for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
                loops.append(h)
                for k in range(4):
                    q = (o[k], o[(k + 1) % 4], h[(k + 1) % 4], h[k])
                    tm.faces.new(q if yy == y else q[::-1])
            for k in range(4):
                tm.faces.new((loops[0][k], loops[0][(k + 1) % 4], loops[1][(k + 1) % 4], loops[1][k]))
    bmesh.ops.remove_doubles(tm, verts=tm.verts, dist=0.001)
    emit("Body", tm, "satin")


for a, b in ((-88.2, -34), (-30, 30), (34, 88.2)):
    pegboard(a, b, 83.8, 169.2, 36.4)
box("Body", "white", -87.8, 87.8, 16, 36.5, 158, 161.4, 0.8)           # upper shelf: empty, underside 82 above the desk top
box("Body", "silver", -87.6, 87.6, 15.7, 16.4, 158.6, 160.8, 0.25, 1)
for x in (-86.5, -32, 32, 86.5):
    prism("Body", "graphite", [(36, 146), (36, 158.2), (21, 158.2), (21, 155.8)], "x", x - 1.4, x + 1.4, 0.4)
export("paint_desk")

# ================================================================ paint rack: five steps of nine real recesses
PITCH, R, DEEP, STEP = 5.2, 2.1, 1.3, 5.6
for sx in (-1, 1):
    for y in (-14, 12):
        box("Body", "rubber", sx * 23 - 2.4, sx * 23 + 2.4, y - 2, y + 2, 0, 1.6, 0.6)
box("Body", "graphite", -27, 27, -16, 16, 1.5, 6.2, 0.6)


def tray(y, z):
    tm = bmesh.new()
    segs = 24
    for i in range(9):
        cx = (i - 4) * PITCH
        angs = [2 * math.pi * k / segs for k in range(segs)]
        hx, hy = PITCH / 2, 2.7
        outer = []
        for a in angs:                                                 # square cell boundary, one point per circle point
            c, s = math.cos(a), math.sin(a)
            t = min(hx / abs(c) if abs(c) > 1e-6 else 1e9, hy / abs(s) if abs(s) > 1e-6 else 1e9)
            outer.append(tm.verts.new((cx + c * t, y + s * t, z)))
        rim = [tm.verts.new((cx + math.cos(a) * R, y + math.sin(a) * R, z)) for a in angs]
        bot = [tm.verts.new((cx + math.cos(a) * (R - 0.15), y + math.sin(a) * (R - 0.15), z - DEEP)) for a in angs]
        under = [tm.verts.new((v.co.x, v.co.y, z - 1.7)) for v in outer]
        for k in range(segs):
            j = (k + 1) % segs
            tm.faces.new((outer[k], outer[j], rim[j], rim[k]))
            tm.faces.new((rim[k], rim[j], bot[j], bot[k]))
            if abs(outer[k].co.y - outer[j].co.y) < 1e-4 and abs(abs(outer[k].co.y - y) - hy) < 1e-4:
                tm.faces.new((under[k], under[j], outer[j], outer[k]))
        tm.faces.new(bot)
    bmesh.ops.recalc_face_normals(tm, faces=tm.faces)
    emit("Body", tm, "silver")
    box("Body", "silver", -4.5 * PITCH - 1.1, -4.5 * PITCH, y - 2.7, y + 2.7, z - 1.7, z + 0.25, 0.3)
    box("Body", "silver", 4.5 * PITCH, 4.5 * PITCH + 1.1, y - 2.7, y + 2.7, z - 1.7, z + 0.25, 0.3)


n = 1
for t in range(5):
    y, z = -12.6 + t * STEP, 9.4 + t * STEP
    tray(y, z)
    box("Body", "graphite", -24.6, 24.6, y - 2.0, y + 2.9, 6, z - 1.6, 0.3)
    for i in range(9):
        anchor("BottleSlot_%02d" % n, ((i - 4) * PITCH, y, z - DEEP))
        n += 1
for sx in (-1, 1):
    x0, x1 = sorted((sx * 24.6, sx * 27))
    prism("Body", "graphite", [(-15.8, 6), (15.8, 6), (15.8, 35), (8.5, 35), (-15.8, 10.5)], "x", x0, x1, 0.6)
    prism("Body", "silver", [(8, 33), (16.2, 33), (16.2, 36.5), (10, 36.5)], "x", x0 - 0.3, x1 + 0.3, 0.6)
    box("Body", "cyan", sx * 27 - 0.15, sx * 27 + 0.15, -9, 3, 12.0, 13.2, 0.08, 1)
    cap("Body", sx * 23, -16.6, 2.2, sx, 8, 3, 3.6)
box("Body", "graphite", -24.7, 24.7, 14, 15.6, 6, 35, 0.4)
for i in range(5):
    x = (i - 2) * 8.6
    box("Body", "dark", x - 2.2, x + 2.2, 13.75, 14.2, 32.6, 33.6, 0.3)
export("paint_rack")

# ================================================================ photo table: 130 x 70, top at 76, with a curved paper backdrop
prism("Body", "white", rounded(65, 35, 3), "z", 73.0, 76.0, 0.7)
prism("Body", "silver", rounded(64.6, 34.6, 3), "z", 71.6, 73.1, 0.3)
for sx in (-1, 1):
    cap("Body", sx * 55, -35.3, 72.2, sx, 14, 3, 2.6)
    for y in (-30, 30):
        x = sx * 59
        box("Body", "graphite", x - 3, x + 3, y - 3, y + 3, 7, 72, 0.6)
        box("Body", "silver", x - 3.6, x + 3.6, y - 3.6, y + 3.6, 4.5, 10, 0.9)
        cyl("Body", "silver", (x, y, 3.4), 1.1, 3.0, "z", 16, 0.15)
        cyl("Body", "rubber", (x, y, 1.1), 3.6, 2.2, "z", 24, 0.5)
        box("Body", "cyan", x - 0.8, x + 0.8, y - 3.15, y - 2.8, 28, 46, 0.1, 1)
        prism("Body", "graphite", [(sx * 56.2, 56), (sx * 56.2, 60.5), (sx * 45, 71.8), (sx * 40.5, 71.8)], "y", y - 1.5, y + 1.5, 0.35)
    box("Body", "graphite", sx * 59 - 2.2, sx * 59 + 2.2, -27.2, 27.2, 14, 18.4, 0.5)
    box("Body", "graphite", sx * 60 - 2.8, sx * 60 + 2.8, 30, 35, 75.8, 147, 0.6)             # backdrop posts
    box("Body", "silver", sx * 60 - 4, sx * 60 + 4, 20, 36, 144.5, 152, 1.3)
    box("Body", "cyan", sx * 60 - 1.5, sx * 60 + 1.5, 19.85, 20.4, 145.8, 150.6, 0.1, 1)
box("Body", "graphite", -56.2, 56.2, 27.8, 32.2, 14, 18.4, 0.5)
box("Body", "graphite", -57.5, 57.5, 27, 35, 142, 149, 0.8)
cyl("Body", "silver", (0, 25.6, 141.2), 1.2, 106, "x", 20, 0.2)
# the sweep: its own object and material, flat on the table in front, never over the working half
prof = [(26.8, 141.0), (26.8, 101.0)]
prof += [(4.8 + 22 * math.cos(a), 98.4 - 22 * math.sin(a)) for a in [math.radians(90 * k / 32) for k in range(33)]]
prof += [(-1.0, 76.22)]
tm = bmesh.new()
rows = [[tm.verts.new((x, y, z)) for x in (-52, 52)] for y, z in prof]
for r0, r1 in zip(rows, rows[1:]):
    tm.faces.new((r0[0], r1[0], r1[1], r0[1]))
bmesh.ops.recalc_face_normals(tm, faces=tm.faces)
if sum(f.normal.y for f in tm.faces) > 0:
    bmesh.ops.reverse_faces(tm, faces=tm.faces)
emit("Backdrop", tm, "backdrop")
export("photo_table")

# ================================================================ mechanical keyboard: full size ANSI
U = 1.9
LEGENDS_USED[0] = True
prism("Body", "graphite", [(-21.2, -8.2), (21.2, -8.2), (23, -6.4), (23, 6.4), (21.2, 8.2), (-21.2, 8.2), (-23, 6.4), (-23, -6.4)], "z", 0.35, 2.0, 0.5)
for sx in (-1, 1):
    for y in (-6.5, 6.5):
        box("Body", "rubber", sx * 19 - 1.6, sx * 19 + 1.6, y - 0.7, y + 0.7, 0, 0.45, 0.15, 1)
box("Body", "dark", -21.7, 21.7, -6.35, 6.45, 1.9, 2.15, 0.08, 1)                                   # recessed deck
box("Body", "graphite", -21.4, 21.4, 6.4, 8.0, 1.9, 2.9, 0.45)                                      # raised back and front lips
box("Body", "graphite", -21.4, 21.4, -8.0, -6.3, 1.9, 2.6, 0.45)
for sx in (-1, 1):
    x0, x1 = sorted((sx * 21.6, sx * 22.8))
    box("Body", "graphite", x0, x1, -6.3, 6.3, 1.9, 2.8, 0.45)
    box("Body", "cyan", sx * 23 - 0.1, sx * 23 + 0.1, -3.5, 3.5, 0.9, 1.5, 0.05, 1)
    box("Body", "cyan", sx * 18.5 - 2.6, sx * 18.5 + 2.6, -7.55, -6.85, 2.55, 2.68, 0.05, 1)
    box("Body", "cyan", sx * 18.5 - 2.6, sx * 18.5 + 2.6, 6.95, 7.65, 2.85, 2.98, 0.05, 1)
ox, oy = -22.5 * U / 2, 5.95
for key, (px, py, pw, ph) in zip(KEYS, packed()):
    label, kx, ky, kw, kh, tone = key
    x0, x1 = ox + kx * U + 0.09, ox + (kx + kw) * U - 0.09
    y1, y0 = oy - ky * U - 0.09, oy - (ky + kh) * U + 0.09
    z0, z1 = 2.1, 3.25
    tx0, tx1, ty0, ty1 = x0 + 0.2, x1 - 0.2, y0 + 0.2, y1 - 0.14
    tm = bmesh.new()
    lo = [tm.verts.new(p) for p in ((x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0))]
    hi = [tm.verts.new(p) for p in ((tx0, ty0, z1), (tx1, ty0, z1), (tx1, ty1, z1), (tx0, ty1, z1))]
    tm.faces.new(hi)
    for k in range(4):
        tm.faces.new((lo[k], lo[(k + 1) % 4], hi[(k + 1) % 4], hi[k]))
    bmesh.ops.recalc_face_normals(tm, faces=tm.faces)
    bevel(tm, 0.12, 1)
    emit("Body", tm, "key_" + tone)
    tm = bmesh.new()
    uv = uvl(tm)
    q = [(tx0 + 0.1, ty0 + 0.1), (tx1 - 0.1, ty0 + 0.1), (tx1 - 0.1, ty1 - 0.1), (tx0 + 0.1, ty1 - 0.1)]
    f = tm.faces.new([tm.verts.new((x, y, z1 + 0.012)) for x, y in q])
    uvs = [(px, py + ph), (px + pw, py + ph), (px + pw, py), (px, py)]
    for lp, (a, b) in zip(f.loops, uvs):
        lp[uv].uv = (a / ATLAS, 1 - b / ATLAS)
    emit("Body", tm, "legend")
for i in range(3):                                                                                   # media keys
    x = ox + (18.55 + i * 0.8) * U
    box("Body", "key_d", x, x + 1.35, oy - 0.95 * U, oy - 0.4 * U, 2.1, 2.75, 0.18)
knob = (ox + 21.95 * U, oy - 0.45 * U)
cyl("Body", "dark", (*knob, 2.4), 1.55, 0.6, "z", 32, 0.15)
cyl("Body", "silver", (*knob, 3.55), 1.3, 1.9, "z", 32, 0.22)
for k in range(32):                                                                                  # knurling
    a = 2 * math.pi * k / 32
    box("Body", "graphite", knob[0] + 1.3 * math.cos(a) - 0.07, knob[0] + 1.3 * math.cos(a) + 0.07, knob[1] + 1.3 * math.sin(a) - 0.07, knob[1] + 1.3 * math.sin(a) + 0.07, 2.8, 4.0, 0)
export("keyboard_mouse")
