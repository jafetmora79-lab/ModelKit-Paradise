# Room batch 04: light tent, softbox, computer desk, overhead task bar, floor rug. Shares the helpers of build_furniture.py.
# blender -b --factory-startup -P tools/room/build_studio.py -- <out dir> <texture dir>
import os
HERE = os.path.dirname(os.path.abspath(__file__))
exec(open(os.path.join(HERE, "build_furniture.py")).read().split("# ================================================================ display cabinet")[0])
TEX = sys.argv[-1]
PALETTE.update({
    "fabric_w": ((226, 228, 232), 0.0, 0.95, 1), "fabric_k": ((30, 31, 35), 0.0, 0.9, 1),
    "diffuser": ((236, 237, 240), 0.0, 0.85, 1), "rug": ((44, 46, 52), 0.0, 1.0, 1), "bead": ((24, 25, 29), 0.0, 0.95, 1),
})
NAMES.update({"diffuser": "Diffuser"})
ORDER = list(PALETTE) + ["legend"]
_plain_material, _plain_emit = material, emit


def image_node(m, path, colour=True):
    t = m.node_tree.nodes.new("ShaderNodeTexImage")
    t.image = bpy.data.images.load(path)
    if not colour:
        t.image.colorspace_settings.name = "Non-Color"
    return t


def material(n):
    fresh = bpy.data.materials.get(NAMES.get(n, "M_" + n)) is None
    m = _plain_material(n)
    if fresh and (n.startswith("fabric") or n in ("diffuser", "rug")):
        nt = m.node_tree
        b = nt.nodes["Principled BSDF"]
        t = image_node(m, TEX + ("/rug_normal.jpg" if n == "rug" else "/fabric_normal.png"), False)
        nm = nt.nodes.new("ShaderNodeNormalMap")
        nm.inputs["Strength"].default_value = 0.35 if n == "rug" else 0.25
        nt.links.new(t.outputs["Color"], nm.inputs["Color"])
        nt.links.new(nm.outputs["Normal"], b.inputs["Normal"])
        if n == "rug":
            nt.links.new(image_node(m, TEX + "/rug_albedo.jpg").outputs["Color"], b.inputs["Base Color"])
    return m


def emit(part, tm, mat):
    """As before, but cloth repeats its weave every 12 cm."""
    if mat.startswith("fabric") or mat == "diffuser":
        uv = uvl(tm)
        tm.normal_update()
        for f in tm.faces:
            ax = max(range(3), key=lambda i: abs(f.normal[i]))
            for lp in f.loops:
                co = lp.vert.co
                lp[uv].uv = ((co.y if ax == 0 else co.x) / 12, (co.z if ax != 2 else co.y) / 12)
        _plain_emit(part, tm, "legend")                       # "legend" keeps the UVs just written
        bm = parts[part]
        for f in bm.faces:
            if f.material_index == ORDER.index("legend"):
                f.material_index = ORDER.index(mat)
    else:
        _plain_emit(part, tm, mat)


def beam(part, mat, p0, p1, w, d=None, bv=0.25):
    """A square-section bar between two points."""
    p0, p1 = V(p0), V(p1)
    tm = bmesh.new()
    bmesh.ops.create_cube(tm, size=1)
    bmesh.ops.scale(tm, vec=(w, d or w, (p1 - p0).length), verts=tm.verts)
    bevel(tm, bv)
    rot = (p1 - p0).to_track_quat("Z", "Y").to_matrix().to_4x4()
    bmesh.ops.transform(tm, matrix=Matrix.Translation((p0 + p1) / 2) @ rot, verts=tm.verts)
    emit(part, tm, mat)


def sheet(part, mat, prof, x0, x1):
    """A profile in (y, z) swept across x, facing the front and upwards."""
    tm = bmesh.new()
    rows = [[tm.verts.new((x, y, z)) for x in (x0, x1)] for y, z in prof]
    for r0, r1 in zip(rows, rows[1:]):
        tm.faces.new((r0[0], r1[0], r1[1], r0[1]))
    bmesh.ops.recalc_face_normals(tm, faces=tm.faces)
    if sum(f.normal.z - f.normal.y for f in tm.faces) < 0:
        bmesh.ops.reverse_faces(tm, faces=tm.faces)
    emit(part, tm, mat)


# ================================================================ light tent 64 x 54 x 52, open front
X, Y, H = 32.0, 27.0, 52.0
for sx in (-1, 1):
    for sy in (-1, 1):
        x, y = sx * (X - 1.2), sy * (Y - 1.2)
        box("Body", "graphite", x - 1.2, x + 1.2, y - 1.2, y + 1.2, 1.2, H - 1.2, 0.35)
        box("Body", "dark", x - 1.7, x + 1.7, y - 1.7, y + 1.7, 0, 1.4, 0.3)
        for z0 in (0.6, H - 5.0):                                                        # corner castings
            box("Body", "silver", sx * X - 3.6 * sx, sx * X + 0.2 * sx, sy * Y - 3.6 * sy, sy * Y + 0.2 * sy, z0, z0 + 4.4, 1.1) if False else \
                box("Body", "silver", min(sx * (X - 3.6), sx * X), max(sx * (X - 3.6), sx * X), min(sy * (Y - 3.6), sy * Y), max(sy * (Y - 3.6), sy * Y), z0, z0 + 4.4, 1.1)
for z0 in (1.0, H - 3.4):
    for sy in (-1, 1):
        box("Body", "graphite", -X + 2, X - 2, sy * (Y - 1.2) - 1.0, sy * (Y - 1.2) + 1.0, z0, z0 + 2.4, 0.35)
    for sx in (-1, 1):
        box("Body", "graphite", sx * (X - 1.2) - 1.0, sx * (X - 1.2) + 1.0, -Y + 2, Y - 2, z0, z0 + 2.4, 0.35)
for sx in (-1, 1):
    box("Body", "cyan", sx * 23 - 5, sx * 23 + 5, -Y - 0.15, -Y + 0.3, H - 2.9, H - 1.7, 0.1, 1)
    box("Body", "cyan", sx * X - 0.2 if sx > 0 else -X - 0.1, sx * X + 0.1 if sx > 0 else -X + 0.2, -14, 2, 1.6, 2.8, 0.1, 1)
    prism("Body", "graphite", [(sx * (X - 2.2), H - 3.2), (sx * (X - 8), H - 3.2), (sx * (X - 2.2), H - 9)], "y", -Y + 0.4, -Y + 2.0, 0.25)
    box("Body", "fabric_w", sx * (X - 1.3) - 0.15, sx * (X - 1.3) + 0.15, -Y + 2.0, Y - 2.0, 3.2, H - 3.2, 0)   # side cloth
    box("Body", "silver", sx * (X - 2.5) - 0.25, sx * (X - 2.5) + 0.25, -Y + 1.6, -Y + 2.1, 3.4, H - 6, 0.1, 1)  # front hem
box("Body", "fabric_w", -X + 2, X - 2, -Y + 2, Y - 2, H - 1.9, H - 1.6, 0)              # top cloth
box("Body", "fabric_w", -X + 2, X - 2, Y - 1.5, Y - 1.2, 3.2, H - 3.2, 0)               # back cloth
box("Body", "dark", -X + 2.2, X - 2.2, -Y + 2.2, Y - 2.2, 0.5, 1.0, 0)                  # base board
prof = [(Y - 2.2, H - 4.0), (Y - 2.2, 19.0)] + [(Y - 19.2 + 17 * math.cos(a), 18.2 - 17 * math.sin(a)) for a in [math.radians(90 * k / 28) for k in range(29)]] + [(-Y + 2.4, 1.2)]
sheet("Backdrop", "backdrop", prof, -X + 2.3, X - 2.3)
export("light_tent")

# ================================================================ softbox on a tripod: diffuser 40 x 56, head centre at 118
HC = 118.0
for k in range(3):
    a = math.radians(90 + 120 * k)                                     # one leg to the back, two to the front
    dx, dy = math.cos(a), math.sin(a)
    foot = (dx * 25, dy * 25, 3.0)
    beam("Body", "graphite", (dx * 2.6, dy * 2.6, 49), foot, 2.0, 2.4)
    beam("Body", "silver", (dx * 22.4, dy * 22.4, 7.9), foot, 2.9, 3.2, 0.5)
    beam("Body", "rubber", (dx * 24.4, dy * 24.4, 4.0), (dx * 25.8, dy * 25.8, 0.9), 3.4, 3.6, 0.7)
    beam("Body", "cyan", (dx * 16.6 + dy * 1.15, dy * 16.6 - dx * 1.15, 19), (dx * 19.4 + dy * 1.15, dy * 19.4 - dx * 1.15, 13), 0.3, 0.9, 0.05)
    beam("Body", "graphite", (dx * 2.0, dy * 2.0, 20), (dx * 15.6, dy * 15.6, 21), 1.1, 1.4)
cyl("Body", "graphite", (0, 0, 39), 1.7, 50, "z", 20, 0.2)
cyl("Body", "silver", (0, 0, 20), 2.6, 3.6, "z", 20, 0.4)
cyl("Body", "silver", (0, 0, 49), 3.0, 4.4, "z", 20, 0.5)
cyl("Body", "cyan", (0, 0, 49), 3.08, 1.0, "z", 20, 0.05)
cyl("Body", "graphite", (0, 0, 76), 1.35, 50, "z", 20, 0.15)
cyl("Body", "graphite", (0, 0, 103), 1.0, 14, "z", 16, 0.15)
for z in (68, 96):                                                     # height clamps
    cyl("Body", "silver", (0, 0, z), 2.2, 3.2, "z", 20, 0.35)
    box("Body", "dark", 1.8, 4.8, -0.9, 0.9, z - 1.0, z + 1.0, 0.45)
box("Body", "graphite", -2.0, 2.0, -2.0, 2.0, 108, 113, 0.6)           # tilt yoke
pivots["Head"] = (0, 0, 113)
for sx in (-1, 1):
    cyl("Head", "silver", (sx * 2.7, 0, 113), 1.5, 1.2, "x", 20, 0.25)
box("Head", "graphite", -2.0, 2.0, -2.2, 2.2, 111.5, 116, 0.5)
box("Head", "graphite", -6.5, 6.5, -1.0, 11, 112.5, 125, 1.6)          # light unit behind the box
for sx in (-1, 1):
    box("Head", "silver", sx * 6.5 - 0.6, sx * 6.5 + 0.6, 8.0, 11.2, 112.8, 124.7, 0.4)
    box("Head", "graphite", sx * 3.6 - 0.6, sx * 3.6 + 0.6, 2, 8, 125, 128, 0.3)
box("Head", "graphite", -4.2, 4.2, 2.4, 7.6, 127.4, 128.6, 0.45)       # handle
box("Head", "cyan", -3.5, 3.5, 11.0, 11.2, 115, 116.4, 0.05, 1)
for z in (119, 121, 123):
    box("Head", "dark", -4, 4, 10.9, 11.15, z - 0.35, z + 0.35, 0.1, 1)


def rect(hx, hz, y):
    return [(-hx, y, HC - hz), (hx, y, HC - hz), (hx, y, HC + hz), (-hx, y, HC + hz)]


tm = bmesh.new()                                                       # the black cloth funnel
a, b = [tm.verts.new(p) for p in rect(8, 9, -1.0)], [tm.verts.new(p) for p in rect(21.5, 29.5, -17.0)]
for k in range(4):
    tm.faces.new((a[k], a[(k + 1) % 4], b[(k + 1) % 4], b[k]))
tm.faces.new(a)
bmesh.ops.recalc_face_normals(tm, faces=tm.faces)
emit("Head", tm, "fabric_k")
for x0, x1, z0, z1 in ((-21.5, -19.7, HC - 29.5, HC + 29.5), (19.7, 21.5, HC - 29.5, HC + 29.5), (-19.8, 19.8, HC - 29.5, HC - 27.7), (-19.8, 19.8, HC + 27.7, HC + 29.5)):
    box("Head", "fabric_k", x0, x1, -20.4, -16.8, z0, z1, 0.5)
for sx in (-1, 1):
    for sz in (-1, 1):                                                 # silver corner guards
        cx, cz = sx * 19.6, HC + sz * 27.6
        box("Head", "silver", cx - 2.6, cx + 2.6, -21.0, -16.6, cz - 2.6, cz + 2.6, 1.3)
        beam("Head", "cyan", (cx - sx * 0.3, -21.1, cz + sz * 1.5), (cx + sx * 1.6, -21.1, cz - sz * 0.4), 0.8, 0.25, 0.05)
box("Head", "diffuser", -19.8, 19.8, -18.9, -18.6, HC - 27.8, HC + 27.8, 0)
export("softbox_light")

# ================================================================ computer desk 180 x 80, top at 76, rear shelf 12 above it
def rounded(x, y, c):
    return [(-x + c, -y), (x - c, -y), (x, -y + c), (x, y - c), (x - c, y), (-x + c, y), (-x, y - c), (-x, -y + c)]


prism("Body", "white", rounded(90, 40, 3.5), "z", 72.6, 76.0, 0.8)
prism("Body", "silver", rounded(89.6, 39.6, 3.5), "z", 71.2, 72.7, 0.3)
for sx in (-1, 1):
    cap("Body", sx * 80, -40.3, 72.0, sx, 14, 3, 2.6)
    x0, x1 = sorted((sx * 76, sx * 84))
    prism("Body", "graphite", [(-34, 5), (-25, 5), (9, 36), (9, 40), (-17, 71.4), (-28, 71.4), (-2, 39), (-2, 37)], "x", x0, x1, 0.8)   # the angled strut
    box("Body", "graphite", x0, x1, 24, 33, 5, 71.4, 0.8)                                  # rear upright
    box("Body", "graphite", x0 + 1, x1 - 1, 4, 25, 35.5, 40.5, 0.6)
    box("Body", "silver", x0 - 0.6, x1 + 0.6, -37, 36, 0, 6, 1.4)                          # foot
    for y in (-37.2, 36.2):
        box("Body", "silver", x0 - 1.2, x1 + 1.2, y - 2.0 if y > 0 else y, y if y > 0 else y + 2.0, 0, 7, 0.8)
    beam("Body", "cyan", (sx * 84.1, -24.5, 10), (sx * 84.1, -2.5, 30), 0.25, 2.6, 0.08)
    box("Body", "graphite", x0, x1, -32, 36, 68.4, 71.4, 0.5)                              # top rail
    # shelf end blocks
    ex = sx * 86
    box("Body", "graphite", ex - 4, ex + 4, 12, 40, 75.8, 90.5, 1.6)
    box("Body", "silver", ex - 4.4, ex + 4.4, 11.4, 22, 84, 92, 1.8)
    box("Body", "cyan", ex - 1.6, ex + 1.6, 11.25, 11.8, 85.5, 90.5, 0.1, 1)
    cyl("Body", "silver", (sx * 74, 4, 76.15), 4.2, 0.5, "z", 32, 0.12)                    # cable grommets
    cyl("Body", "dark", (sx * 74, 4, 76.45), 3.2, 0.2, "z", 32, 0.04)
box("Body", "graphite", -82, 82, 14, 40, 85.0, 88.0, 0.6)                                  # full width shelf
box("Body", "graphite", -46, 16, -6, 14.6, 85.0, 88.0, 0.6)                                # monitor deck
for x in (-44, 14):
    box("Body", "graphite", x - 1.4, x + 1.4, -4, 0, 75.8, 85.2, 0.4)
for a, b in ((-82, -28), (-27, 27), (28, 82)):                                             # back panel with cable slots
    box("Body", "graphite", a, b, 37, 39.4, 75.8, 85.2, 0.35)
    box("Body", "dark", a + 9, b - 9, 36.85, 37.2, 79, 81.6, 0.5)
prism("Body", "graphite", [(-58, 71.4), (58, 71.4), (58, 66), (52, 60), (-52, 60), (-58, 66)], "y", 6, 26, 0.6)   # cable tray
for i in range(4):
    for z in (63.2, 66.2):
        x = -36 + i * 24
        box("Body", "dark", x - 8, x + 8, 5.85, 6.3, z - 0.6, z + 0.6, 0.3)
export("computer_desk")

# ================================================================ overhead task bar 180 x 14, hanging 24 below the ceiling
box("Body", "graphite", -87, 87, -6.5, 6.5, 0.9, 6.0, 1.2)
box("Body", "diffuser", -86, 86, -4.8, 4.8, 0.0, 1.2, 0.35)
for sx in (-1, 1):
    x0, x1 = sorted((sx * 86, sx * 90))
    box("Body", "silver", x0, x1, -7.0, 7.0, 0.2, 6.6, 1.4)
    beam("Body", "cyan", (sx * 72, -6.6, 4.1), (sx * 85, -6.6, 4.1), 0.25, 0.7, 0.05)
    beam("Body", "cyan", (sx * 69, -6.6, 2.4), (sx * 72, -6.6, 4.1), 0.25, 0.7, 0.05)
    box("Body", "dark", sx * 33 - 9, sx * 33 + 9, -3, 3, 5.95, 6.15, 0.05, 1)
    x = sx * 62
    for dx in (-3.4, 3.4):                                                                  # hinge cheeks and pin
        box("Body", "silver", x + dx - 1.0, x + dx + 1.0, -3.6, 3.6, 5.6, 11.4, 1.0)
        cyl("Body", "graphite", (x + dx * 1.34, 0, 9.0), 1.3, 0.5, "x", 20, 0.1)
    box("Body", "silver", x - 2.4, x + 2.4, -2.6, 2.6, 7.6, 23.2, 0.5)                      # stem into the ceiling plate
    box("Body", "silver", x - 6, x + 6, -5.5, 5.5, 23.0, 24.0, 0.3)
    for dx in (-4, 4):
        for y in (-3.6, 3.6):
            cyl("Body", "graphite", (x + dx, y, 22.95), 0.7, 0.3, "z", 12, 0.05)
export("led_task_bar")

# ================================================================ floor rug 278 x 230 x 0.8
RW, RD, T = 139.0, 115.0, 0.55


def rr(hx, hy, r, n=8):
    pts = []
    for cx, cy, a0 in ((hx - r, hy - r, 0), (-hx + r, hy - r, 90), (-hx + r, -hy + r, 180), (hx - r, -hy + r, 270)):
        pts += [(cx + r * math.cos(math.radians(a0 + 90 * k / n)), cy + r * math.sin(math.radians(a0 + 90 * k / n))) for k in range(n + 1)]
    return pts


outline = rr(RW, RD, 6.0)
tm = bmesh.new()
uv = uvl(tm)
top = tm.faces.new([tm.verts.new((x, y, T)) for x, y in outline])
for lp in top.loops:
    lp[uv].uv = ((lp.vert.co.x + RW) / (2 * RW), (lp.vert.co.y + RD) / (2 * RD))
bmesh.ops.recalc_face_normals(tm, faces=tm.faces)
if top.normal.z < 0:
    bmesh.ops.reverse_faces(tm, faces=[top])
_plain_emit("Body", tm, "legend")                                       # keeps the pattern UVs
for f in parts["Body"].faces:
    f.material_index = ORDER.index("rug")
inner, outer = rr(RW - 1.3, RD - 1.3, 4.8), rr(RW, RD, 6.0)             # the bound edge: a low rounded bead
tm = bmesh.new()
rings = [[tm.verts.new((x, y, z)) for x, y in loop] for loop, z in ((inner, T), (rr(RW - 0.7, RD - 0.7, 5.4), 0.8), (outer, 0.55), (outer, 0.0))]
for r0, r1 in zip(rings, rings[1:]):
    for k in range(len(r0)):
        j = (k + 1) % len(r0)
        tm.faces.new((r0[k], r0[j], r1[j], r1[k]))
bmesh.ops.recalc_face_normals(tm, faces=tm.faces)
emit("Body", tm, "bead")
export("floor_rug")
