# Final room batch: sliding window and precision tool organizer. Shares the helpers of build_furniture.py.
# blender -b --factory-startup -P tools/room/build_final.py -- <out dir>
import os
HERE = os.path.dirname(os.path.abspath(__file__))
exec(open(os.path.join(HERE, "build_furniture.py")).read().split("# ================================================================ display cabinet")[0])

# ================================================================ sliding window 200 x 120 x 10, origin bottom centre
W, H = 100.0, 120.0
for x0, x1, z0, z1 in ((-W + 1, -W + 8, 6, H - 6), (W - 8, W - 1, 6, H - 6), (-W + 6, W - 6, H - 8, H - 1), (-W + 6, W - 6, 1, 8)):
    box("Body", "graphite", x0, x1, -5.0, 5.0, z0, z1, 0.9)
for y in (-1.9, 1.9):                                                       # two sliding tracks, top and bottom
    for z0, z1 in ((8.0, 9.6), (H - 9.6, H - 8.0)):
        box("Body", "silver", -W + 8, W - 8, y - 0.45, y + 0.45, z0, z1, 0.15, 1)
    box("Body", "dark", -W + 8, W - 8, y - 1.5, y + 1.5, 7.9, 8.2, 0)
for sx in (-1, 1):
    for sz in (0, 1):                                                       # silver corner castings with flat cyan inlays
        z0, z1 = (H - 11.0, H) if sz else (0.0, 11.0)
        zc = H if sz else 0.0
        d = -1 if sz else 1
        prism("Body", "silver", [(sx * W, zc), (sx * (W - 14), zc), (sx * (W - 14), zc + d * 5), (sx * (W - 9), zc + d * 10), (sx * (W - 5), zc + d * 14), (sx * W, zc + d * 14)], "y", -5.8, 5.8, 1.1)
        x0, x1 = sorted((sx * (W - 28), sx * (W - 15)))
        box("Body", "cyan", x0, x1, -5.2, -4.9, zc + d * 2.4 - 0.9, zc + d * 2.4 + 0.9, 0.1, 1)
for name, cx, y, handle_x in (("SashLeft", -44.5, -1.9, -87.5), ("SashRight", 44.5, 1.9, 87.5)):     # they slide along X
    hw, z0, z1 = 47.5, 9.6, H - 9.6
    pivots[name] = (cx, y, z0)
    for a, b, c, d in ((cx - hw, cx - hw + 5, z0, z1), (cx + hw - 5, cx + hw, z0, z1), (cx - hw + 4, cx + hw - 4, z0, z0 + 5), (cx - hw + 4, cx + hw - 4, z1 - 5, z1)):
        box(name, "graphite", a, b, y - 1.3, y + 1.3, c, d, 0.45)
    box(name, "glass", cx - hw + 4.6, cx + hw - 4.6, y - 0.2, y + 0.2, z0 + 4.6, z1 - 4.6, 0)
    box(name, "silver", handle_x - 1.8, handle_x + 1.8, y - 1.65, y - 1.2, 48, 68, 0.2)       # handle plate with its recess
    box(name, "dark", handle_x - 0.7, handle_x + 0.7, y - 1.72, y - 1.6, 51, 65, 0.05, 1)
    for a, b in ((handle_x - 1.8, handle_x - 0.9), (handle_x + 0.9, handle_x + 1.8)):
        box(name, "silver", a, b, y - 2.05, y - 1.55, 49, 67, 0.2)
export("window")


# ================================================================ tool organizer 28 x 18 x 13
def rotated(part, mat, tm, deg, at):
    """Lean a piece built around the origin back by `deg` and put it at `at`."""
    bmesh.ops.transform(tm, matrix=Matrix.Translation(at) @ Matrix.Rotation(math.radians(-deg), 4, "X"), verts=tm.verts)
    emit(part, tm, mat)


def drilled(w, h, d, holes):
    """A block (x width, z height, y depth) with blind holes in its front face; holes are ("o", x, z, r) or ("s", x, z, w, h)."""
    def solid(name, build):
        bm = bmesh.new()
        build(bm)
        me = bpy.data.meshes.new(name)
        bm.to_mesh(me)
        bm.free()
        o = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(o)
        return o

    def block(bm):
        bmesh.ops.create_cube(bm, size=1)
        bmesh.ops.scale(bm, vec=(w, d, h), verts=bm.verts)

    plate = solid("plate", block)
    for k, hole in enumerate(holes):
        def cutter(bm, hole=hole):
            if hole[0] == "o":
                bmesh.ops.create_cone(bm, cap_ends=True, segments=20, radius1=hole[3], radius2=hole[3], depth=d * 1.4)
                bmesh.ops.transform(bm, matrix=Matrix.Rotation(math.pi / 2, 4, "X"), verts=bm.verts)
            else:
                bmesh.ops.create_cube(bm, size=1)
                bmesh.ops.scale(bm, vec=(hole[3], d * 1.4, hole[4]), verts=bm.verts)
            bmesh.ops.translate(bm, vec=(hole[1], -d * 0.45, hole[2]), verts=bm.verts)
        c = solid("cut%d" % k, cutter)
        m = plate.modifiers.new("b%d" % k, "BOOLEAN")
        m.operation, m.object, m.solver = "DIFFERENCE", c, "EXACT"
        c.hide_viewport = True
    out = bmesh.new()
    out.from_object(plate, bpy.context.evaluated_depsgraph_get())
    for o in [o for o in bpy.context.scene.objects if o.name.startswith(("cut", "plate"))]:
        bpy.data.objects.remove(o)
    return out


X = 14.0
box("Body", "graphite", -X + 0.8, X - 0.8, -8.6, 8.6, 0.0, 1.2, 0.3)                          # base
box("Body", "rubber", -X + 1.6, X - 1.6, -8.0, -3.8, 1.2, 1.45, 0.08, 1)                       # front tray mat
box("Body", "graphite", -X + 1.2, X - 1.2, -9.0, -8.1, 0.2, 2.4, 0.3)                          # tray lip
box("Body", "cyan", -9.0, 9.0, -9.08, -8.9, 0.9, 1.35, 0.04, 1)
anchor("Anchor_tray_1", (0, -5.9, 1.45))
for sx in (-1, 1):                                                                             # stepped side walls
    x0, x1 = sorted((sx * (X - 1.1), sx * X))
    prism("Body", "graphite", [(-9, 0), (9, 0), (9, 13), (6.6, 13), (-3.6, 6.4), (-3.6, 4.4), (-9, 2.8)], "x", x0, x1, 0.3)
    for y0, y1, z0, z1 in ((-9.3, -6.8, 0, 3.2), (7.0, 9.3, 10.6, 13.4), (7.6, 9.3, 0, 3.0)):
        box("Body", "silver", sx * X - 1.5, sx * X + 1.5, y0, y1, z0, z1, 0.7)
    beam_x = sx * (X + 0.02)
    box("Body", "cyan", beam_x - 0.08, beam_x + 0.08, 6.6, 7.2, 3.4, 9.8, 0.03, 1)
box("Body", "graphite", -X + 1, X - 1, 8.0, 9.0, 1.0, 12.8, 0.3)                               # back panel
box("Body", "silver", -X + 2, X - 2, 7.8, 9.2, 12.4, 13.0, 0.2)
box("Body", "cyan", -9.5, 1.0, 7.7, 7.85, 12.55, 12.9, 0.03, 1)
box("Body", "graphite", -X + 1, X - 1, -3.6, 8.2, 3.4, 4.4, 0.25)                              # the raised deck
# six accessory compartments, front left
for x in (-12.9, -10.0, -7.1, -4.2):
    box("Body", "silver", x - 0.16, x + 0.16, -3.5, 2.6, 4.4, 6.0, 0.07, 1)
for y in (-3.4, -0.4, 2.5):
    box("Body", "silver", -12.9, -4.2, y - 0.16, y + 0.16, 4.4, 6.0, 0.07, 1)
for i in range(3):
    for j in range(2):
        anchor("Anchor_bin_%d" % (j * 3 + i + 1), (-11.45 + 2.9 * i, -1.9 + 2.95 * j, 4.4))
# four grooves for tweezers and files lying across, centre
for k in range(5):
    y = -3.3 + k * 1.45
    box("Body", "silver" if k in (0, 4) else "graphite", -3.8, 4.4, y - 0.22, y + 0.22, 4.3, 5.2, 0.12, 1)
for k in range(4):
    y = -2.575 + k * 1.45
    box("Body", "rubber", -3.7, 4.3, y - 0.45, y + 0.45, 4.4, 4.55, 0.04, 1)
    anchor("Anchor_file_%d" % (k + 1), (0.3, y, 4.55))
# five sanding stick slots standing front to back, front right
for k in range(6):
    x = 5.0 + k * 1.56
    prism("Body", "silver", [(-3.5, 4.4), (2.6, 4.4), (2.6, 7.6), (1.2, 7.6), (-1.6, 5.6), (-3.5, 5.3)], "x", x - 0.17, x + 0.17, 0.08)
    if k < 5:
        anchor("Anchor_sanding_%d" % (k + 1), (x + 0.78, -0.4, 4.4))
# five nipper slots, back left: 1.75 wide, open at the front and top
for k in range(6):
    x = -12.8 + k * 2.1
    prism("Body", "silver", [(2.9, 4.4), (8.1, 4.4), (8.1, 11.8), (6.4, 11.8), (5.6, 11.0), (4.9, 7.6), (3.9, 6.2), (2.9, 5.8)], "x", x - 0.18, x + 0.18, 0.09)
    if k < 5:
        box("Body", "rubber", x + 0.3, x + 1.8, 3.0, 7.9, 4.4, 4.55, 0.04, 1)
        anchor("Anchor_nipper_%d" % (k + 1), (x + 1.05, 5.4, 4.55))
# two plates of narrow slots for tweezers and precision files, back centre
for row, z in ((0, 6.7), (1, 10.0)):
    tm = drilled(6.8, 3.0, 2.0, [("s", -2.45 + i * 0.7, 0.0, 0.34, 2.0) for i in range(8)])
    rotated("Body", "graphite", tm, 18, (1.6, 6.2 + row * 0.9, z))
    for i in range(8):
        anchor("Anchor_tweezer_%d" % (row * 8 + i + 1), (1.6 - 2.45 + i * 0.7, 5.3 + row * 0.9, z + 0.3))
# round openings for cylindrical tools, back right, with a shallow shelf below
holes, n = [], 0
for count, r, z in ((4, 0.68, 1.9), (5, 0.5, 0.15), (6, 0.34, -1.55)):
    for i in range(count):
        holes.append(("o", -2.9 + (i + 0.5) * 5.8 / count, z, r))
rotated("Body", "graphite", drilled(6.8, 6.0, 2.6, holes), 24, (9.2, 6.3, 9.6))
for h in holes:
    n += 1
    a = math.radians(-24)
    anchor("Anchor_round_%d" % n, (9.2 + h[1], 6.3 + math.cos(a) * -0.2 - math.sin(a) * h[2], 9.6 + math.sin(a) * -0.2 + math.cos(a) * h[2]))
box("Body", "dark", 5.8, 12.6, 3.0, 5.4, 4.4, 4.7, 0.08, 1)
box("Body", "silver", 5.8, 12.6, 2.9, 3.3, 4.4, 5.6, 0.12, 1)
anchor("Anchor_tray_2", (9.2, 4.2, 4.7))
export("tool_organizer")
