import bpy, bmesh, math, sys, os
from mathutils import Vector

OUT = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv else "/tmp/claude-0/s/883971495958/scratchpad/out"
os.makedirs(OUT, exist_ok=True)

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene

# ---------- materials ----------
def mat(name, rgb):
    m = bpy.data.materials.new(name)
    m.diffuse_color = (*rgb, 1)
    m.use_nodes = True
    m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (*rgb, 1)
    m.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 0.5
    return m

DARK = mat("Dark", (0.18, 0.19, 0.21))
WHITE = mat("White", (0.85, 0.86, 0.87))
ORANGE = mat("Orange", (0.95, 0.45, 0.05))
JOINT = mat("Joint", (0.10, 0.10, 0.11))

# coordinate helper: side-view pixel -> world. X forward, Y side, Z up
def P(px, py, y=0.0):
    return Vector(((800 - px) * 0.01, y, (685 - py) * 0.01))

def finish(o, name, m, bevel=0.04):
    bm = bmesh.new(); bm.from_mesh(o.data)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(o.data); bm.free()
    o.name = name
    o.data.name = name
    o.data.materials.append(m)
    if bevel:
        b = o.modifiers.new("Bevel", "BEVEL")
        b.width = bevel
        b.segments = 2
        b.limit_method = "ANGLE"
    return o

def box(name, center, size, m, rot=(0, 0, 0), bevel=0.04):
    bpy.ops.mesh.primitive_cube_add(size=1, location=center, rotation=rot)
    o = bpy.context.object
    o.scale = size
    bpy.ops.object.transform_apply(scale=True)
    return finish(o, name, m, bevel)

def beam(name, a, b, w, d, m, bevel=0.04, w2=None, d2=None):
    """box from point a to b; w = thickness along Y, d = thickness in the XZ plane (optionally tapered to w2,d2 at b)"""
    a, b = Vector(a), Vector(b)
    w2 = w if w2 is None else w2
    d2 = d if d2 is None else d2
    axis = (b - a).normalized()
    side = Vector((0, 1, 0))
    fwd = side.cross(axis).normalized()
    verts = []
    for p, ww, dd in ((a, w, d), (b, w2, d2)):
        for sy in (-1, 1):
            for sf in (-1, 1):
                verts.append(p + side * (sy * ww / 2) + fwd * (sf * dd / 2))
    faces = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
    me = bpy.data.meshes.new(name)
    me.from_pydata(verts, [], faces)
    me.update()
    o = bpy.data.objects.new(name, me)
    scene.collection.objects.link(o)
    return finish(o, name, m, bevel)

def loft(name, secs, m, bevel=0.02):
    """secs: list of (x, z_top, z_bottom, half_width) from back to front, centered on y=0"""
    verts = []
    for x, zt, zb, hw in secs:
        verts += [(x, -hw, zb), (x, hw, zb), (x, hw, zt), (x, -hw, zt)]
    faces = [(0, 1, 2, 3)]
    n = len(secs)
    for i in range(n - 1):
        o0, o1 = i * 4, (i + 1) * 4
        for k in range(4):
            faces.append((o0 + k, o0 + (k + 1) % 4, o1 + (k + 1) % 4, o1 + k))
    faces.append(tuple(reversed(range((n - 1) * 4, n * 4))))
    me = bpy.data.meshes.new(name)
    me.from_pydata(verts, [], faces)
    me.update()
    o = bpy.data.objects.new(name, me)
    scene.collection.objects.link(o)
    return finish(o, name, m, bevel)

def cyl(name, center, r, depth, m, axis="Y", bevel=0.02):
    rot = {"Y": (math.pi / 2, 0, 0), "X": (0, math.pi / 2, 0), "Z": (0, 0, 0)}[axis]
    bpy.ops.mesh.primitive_cylinder_add(vertices=16, radius=r, depth=depth, location=center, rotation=rot)
    return finish(bpy.context.object, name, m, bevel)

def wedge(name, verts, faces, m, bevel=0.02):
    me = bpy.data.meshes.new(name)
    me.from_pydata(verts, [], faces)
    me.update()
    o = bpy.data.objects.new(name, me)
    scene.collection.objects.link(o)
    bpy.context.view_layer.objects.active = o
    return finish(o, name, m, bevel)

# ---------- body ----------
box("Body_Torso", P(790, 370), (4.1, 1.35, 1.45), DARK, bevel=0.12)
box("Body_ChestArmor", P(690, 345), (1.6, 1.5, 1.2), WHITE, bevel=0.1)
box("Body_BackPlate", P(830, 300, 0), (2.4, 1.0, 0.18), WHITE, bevel=0.05)
box("Body_HipBlock", P(985, 385), (1.3, 1.5, 1.4), DARK, bevel=0.1)
box("Body_Belly", P(790, 440), (3.2, 0.9, 0.35), JOINT, bevel=0.05)

# ---------- neck + head ----------
def X(px): return (800 - px) * 0.01
def Z(py): return (685 - py) * 0.01
def prism(name, pts, y, t, m, bevel=0.02):
    """extrude a convex side-view polygon (pixel coords of the side reference) sideways to thickness t at lateral offset y"""
    n = len(pts)
    verts = []
    for px, py in pts:
        verts.append((X(px), y - t / 2, Z(py)))
    for px, py in pts:
        verts.append((X(px), y + t / 2, Z(py)))
    faces = [tuple(range(n)), tuple(range(2 * n - 1, n - 1, -1))]
    for i in range(n):
        faces.append((i, (i + 1) % n, n + (i + 1) % n, n + i))
    me = bpy.data.meshes.new(name)
    me.from_pydata(verts, [], faces)
    me.update()
    o = bpy.data.objects.new(name, me)
    scene.collection.objects.link(o)
    return finish(o, name, m, bevel)

def ngon(cx, cy, r, n=8, rot=22.5):
    return [(cx + r * math.cos(math.radians(rot + i * 360 / n)), cy - r * math.sin(math.radians(rot + i * 360 / n))) for i in range(n)]


# skull: wide at the back, sharp brow, then a long sloping snout that narrows to the nose
loft("Head_Skull", [
    (X(705), Z(278), Z(368), 0.55),
    (X(650), Z(252), Z(358), 0.60),
    (X(595), Z(260), Z(346), 0.50),
], WHITE, 0.05)
loft("Head_Snout", [
    (X(595), Z(260), Z(346), 0.48),
    (X(550), Z(280), Z(342), 0.36),
    (X(505), Z(306), Z(340), 0.22),
    (X(466), Z(322), Z(338), 0.11),
], WHITE, 0.02)
loft("Head_NoseTip", [
    (X(467), Z(320), Z(340), 0.115),
    (X(452), Z(324), Z(337), 0.095),
], DARK, 0.012)
# lower jaw: angular wedge with a chin plate
loft("Head_Jaw", [
    (X(655), Z(350), Z(378), 0.44),
    (X(580), Z(347), Z(372), 0.30),
    (X(500), Z(343), Z(358), 0.14),
], DARK, 0.02)
loft("Head_ChinPlate", [
    (X(600), Z(372), Z(382), 0.26),
    (X(520), Z(358), Z(366), 0.10),
], WHITE, 0.01)
# fangs: tapered, pointing down from the upper jaw and up from the lower
for i, px in enumerate((560, 515)):
    for sy, nn in ((1, "L"), (-1, "R")):
        yy = sy * (0.27 - i * 0.07)
        beam(f"Head_Fang_Upper_{i}_{nn}", (X(px), yy, Z(341)), (X(px + 6), yy, Z(360)), 0.07, 0.11, WHITE, 0.005, w2=0.015, d2=0.015)
        beam(f"Head_Fang_Lower_{i}_{nn}", (X(px - 12), yy * 0.8, Z(347)), (X(px - 18), yy * 0.8, Z(332)), 0.06, 0.09, WHITE, 0.005, w2=0.012, d2=0.012)
# visor: orange canopy over the brow, plus slanted eye slits wrapping the sides
loft("Head_Visor", [
    (X(655), Z(246), Z(258), 0.40),
    (X(595), Z(251), Z(264), 0.36),
    (X(548), Z(272), Z(288), 0.20),
], ORANGE, 0.015)
for sy, nn in ((1, "L"), (-1, "R")):
    prism(f"Head_EyeSlit_{nn}", [(640, 282), (590, 284), (570, 296), (625, 300)], sy * 0.58, 0.04, ORANGE, 0.008)
    # sharp brow blade
    prism(f"Head_BrowBlade_{nn}", [(672, 262), (610, 248), (560, 262), (600, 276), (660, 278)], sy * 0.50, 0.12, WHITE, 0.02)
    # cheek armor: angular wedge, cheek joint disc on top of it
    prism(f"Head_CheekPlate_{nn}", [(650, 300), (605, 306), (560, 330), (590, 352), (645, 350), (668, 325)], sy * 0.58, 0.1, WHITE, 0.02)
    cyl(f"Head_Cheek_{nn}", (X(628), sy * 0.67, Z(328)), 0.24, 0.1, JOINT, "Y", 0.015)
    # ears: wide-based blades leaning back
    beam(f"Head_Ear_{nn}", (X(655), sy * 0.34, Z(262)), (X(690), sy * 0.34, Z(160)), 0.12, 0.52, DARK, 0.015, w2=0.04, d2=0.06)
    beam(f"Head_EarArmor_{nn}", (X(650), sy * 0.405, Z(262)), (X(680), sy * 0.405, Z(190)), 0.05, 0.38, WHITE, 0.01, w2=0.03, d2=0.05)
box("Head_Crest", (X(680), 0, Z(256)), (0.5, 0.3, 0.2), DARK, bevel=0.03)

# move the head forward and up so it sits in front of the chest, then connect it with a real neck
HEAD_SHIFT = Vector((1.8, 0, 0.25))
for o in list(bpy.data.objects):
    if o.name.startswith("Head_"):
        o.location += HEAD_SHIFT
n0 = Vector((1.7, 0, 3.15))   # inside the chest
n1 = Vector((2.95, 0, 3.6))   # back of the skull
beam("Neck_Core", n0, n1, 0.9, 0.9, DARK, 0.08, w2=0.78, d2=0.78)
beam("Neck_Under", n0 + Vector((0.1, 0, -0.35)), n1 + Vector((0, 0, -0.33)), 0.6, 0.25, JOINT, 0.04)
beam("Neck_PlateTop", n0 + Vector((0.25, 0, 0.5)), n1 + Vector((0.05, 0, 0.42)), 0.7, 0.12, WHITE, 0.03)
beam("Neck_PlateTop2", n0 + Vector((0.7, 0, 0.62)), n1 + Vector((-0.05, 0, 0.5)), 0.5, 0.1, ORANGE, 0.02)
for sy, nn in ((1, "L"), (-1, "R")):
    mid = (n0 + n1) / 2
    beam(f"Neck_PlateSide_{nn}", n0 + Vector((0.35, sy * 0.46, 0.2)), n1 + Vector((-0.05, sy * 0.4, 0.15)), 0.08, 0.5, WHITE, 0.025)
    cyl(f"Neck_Joint_{nn}", (mid.x + 0.05, sy * 0.5, mid.z), 0.3, 0.1, JOINT, "Y", 0.015)
# collar rings where the neck meets chest and skull
for i, t in enumerate((0.2, 0.9)):
    p = n0.lerp(n1, t)
    box(f"Neck_Collar_{i}", (p.x, 0, p.z), (0.14, 1.05, 1.0), WHITE if i == 0 else DARK, rot=(0, math.radians(-19), 0), bevel=0.04)

# ---------- legs ----------
def leg(prefix, side, hip, knee, ankle, toe, foot_back):
    s = side
    y = s * 1.05
    h, k, a = P(*hip, y), P(*knee, y), P(*ankle, y)
    cyl(f"{prefix}_HipJoint", h, 0.42, 0.5, JOINT)
    beam(f"{prefix}_Upper", h, k, 0.5, 0.55, DARK)
    beam(f"{prefix}_UpperArmor", h + Vector((0, s * 0.18, 0)), k + Vector((0, s * 0.18, 0)), 0.14, 0.7, WHITE)
    cyl(f"{prefix}_KneeJoint", k, 0.3, 0.6, JOINT)
    beam(f"{prefix}_Lower", k, a, 0.45, 0.5, DARK)
    beam(f"{prefix}_LowerArmor", k + Vector((0, s * 0.16, 0)), a + Vector((0, s * 0.16, 0)), 0.12, 0.6, WHITE)
    cyl(f"{prefix}_AnkleJoint", a, 0.22, 0.5, JOINT)
    # paw: dark heel block, white pad, three toes (2 segments each) with claws
    ax = a.x
    tipx = P(toe[0], toe[1]).x
    box(f"{prefix}_Heel", (ax - 0.05, y, 0.2), (0.55, 0.5, 0.4), DARK, bevel=0.05)
    box(f"{prefix}_Pad", (ax + 0.3, y, 0.13), (0.6, 0.52, 0.26), WHITE, bevel=0.05)
    x0 = ax + 0.55
    L = tipx - x0
    for i, dy in enumerate((-0.19, 0.0, 0.19)):
        spread = dy * 1.5
        mid = x0 + L * 0.55
        beam(f"{prefix}_Toe{i}_A", (x0, y + dy, 0.14), (mid, y + dy + spread * 0.4, 0.11), 0.15, 0.2, WHITE, 0.025, w2=0.14, d2=0.18)
        cyl(f"{prefix}_ToeJoint{i}", (mid, y + dy + spread * 0.4, 0.11), 0.07, 0.17, JOINT, "Y", 0.01)
        beam(f"{prefix}_Toe{i}_B", (mid, y + dy + spread * 0.4, 0.11), (tipx, y + dy + spread, 0.07), 0.14, 0.16, WHITE, 0.02, w2=0.11, d2=0.12)
        beam(f"{prefix}_Claw{i}", (tipx - 0.02, y + dy + spread, 0.07), (tipx + 0.22, y + dy + spread * 1.1, 0.0), 0.09, 0.1, DARK, 0.01, w2=0.015, d2=0.02)

for side, n in ((1, "L"), (-1, "R")):
    leg(f"Leg_Front_{n}", side, (700, 415), (730, 495), (650, 640), (545, 678), 0)
    leg(f"Leg_Hind_{n}", side, (985, 395), (1045, 487), (1015, 640), (940, 678), 0)
    box(f"Leg_Front_Shoulder_{n}", P(690, 405, side * 1.0), (0.9, 0.5, 0.9), WHITE, bevel=0.08)
    box(f"Leg_Hind_Thigh_{n}", P(985, 390, side * 1.1), (1.3, 0.35, 1.35), WHITE, bevel=0.08)

# ---------- tail ----------
tail_pts = [(1040, 340), (1100, 350), (1160, 365), (1215, 378)]
for i in range(len(tail_pts) - 1):
    beam(f"Tail_Seg{i}", P(*tail_pts[i]), P(*tail_pts[i + 1]), 0.35, 0.35, DARK, 0.04)
    box(f"Tail_Plate{i}", (P(*tail_pts[i]) + P(*tail_pts[i + 1])) / 2 + Vector((0, 0, 0.22)), (0.55, 0.45, 0.12), WHITE, bevel=0.03)
cyl("Tail_Thruster", P(1260, 382), 0.33, 0.9, DARK, "X", 0.04)
cyl("Tail_ThrusterTip", P(1300, 384), 0.28, 0.25, ORANGE, "X", 0.02)

# ---------- shoulder pods ----------
for s, n in ((1, "L"), (-1, "R")):
    y = s * 1.15
    box(f"Pod_{n}_Body", P(830, 242, y), (2.45, 0.85, 0.75), WHITE, bevel=0.07)
    box(f"Pod_{n}_Stripe", P(930, 242, y), (0.25, 0.88, 0.78), ORANGE, bevel=0.03)
    box(f"Pod_{n}_Rear", P(960, 242, y), (0.35, 0.9, 0.78), DARK, bevel=0.03)
    box(f"Pod_{n}_Mount", P(830, 290, y), (0.6, 0.5, 0.45), JOINT, bevel=0.04)
    for i, (dy, dz) in enumerate(((-0.17, -0.12), (0.17, -0.12), (-0.17, 0.12), (0.17, 0.12))):
        cyl(f"Pod_{n}_Port{i}", (P(705, 242).x, y + dy, P(0, 242).z + dz), 0.08, 0.06, ORANGE, "X", 0)

# ---------- armor plates ----------
for s_, n in ((1, "L"), (-1, "R")):
    # torso side: octagon plates around the shoulder and hip joints, center panel, orange tag
    prism(f"Armor_Torso_ShoulderHex_{n}", ngon(705, 385, 72), s_ * 0.76, 0.12, WHITE, 0.025)
    cyl(f"Armor_Torso_ShoulderDisc_{n}", (X(705), s_ * 0.86, Z(385)), 0.3, 0.1, JOINT, "Y", 0.015)
    prism(f"Armor_Torso_HipHex_{n}", ngon(985, 385, 68), s_ * 0.80, 0.12, WHITE, 0.025)
    cyl(f"Armor_Torso_HipDisc_{n}", (X(985), s_ * 0.90, Z(385)), 0.28, 0.1, JOINT, "Y", 0.015)
    prism(f"Armor_Torso_MidPanel_{n}", [(790, 320), (880, 330), (900, 400), (830, 425), (780, 395)], s_ * 0.73, 0.08, DARK, 0.02)
    prism(f"Armor_Torso_OrangeTag_{n}", [(805, 395), (850, 390), (860, 425), (815, 430)], s_ * 0.80, 0.06, ORANGE, 0.012)
    # front pauldron: angular wedge over the front shoulder
    prism(f"Armor_Pauldron_{n}", [(630, 405), (665, 372), (745, 368), (790, 392), (770, 428), (700, 440)], s_ * 1.40, 0.16, WHITE, 0.03)
    prism(f"Armor_PauldronTrim_{n}", [(745, 368), (790, 392), (785, 405), (740, 385)], s_ * 1.50, 0.06, ORANGE, 0.012)
    # hind thigh: big hex plate + slanted orange stripe
    prism(f"Armor_Thigh_{n}", [(928, 345), (1005, 318), (1062, 360), (1058, 435), (985, 452), (930, 410)], s_ * 1.42, 0.14, WHITE, 0.03)
    prism(f"Armor_ThighStripe_{n}", [(1000, 345), (1050, 375), (1040, 398), (990, 368)], s_ * 1.52, 0.05, ORANGE, 0.01)
    # per-leg plates
    for pre, (kp, ap, hp) in (("Front", ((730, 495), (650, 640), (700, 415))), ("Hind", ((1045, 487), (1015, 640), (985, 395)))):
        y = s_ * 1.05
        k, a = P(*kp, y), P(*ap, y)
        prism(f"Armor_{pre}_KneeCap_{n}", ngon(kp[0], kp[1], 36, 6, 0), s_ * 1.38, 0.1, WHITE, 0.02)
        # shin guard (tapered) + orange tag
        top = k + Vector((0, s_ * 0.34, -0.15)); bot = a + Vector((0, s_ * 0.34, 0.2))
        beam(f"Armor_{pre}_ShinGuard_{n}", top, bot, 0.08, 0.55, WHITE, 0.02, w2=0.08, d2=0.4)
        mid = (top + bot) / 2
        box(f"Armor_{pre}_ShinTag_{n}", (mid.x, s_ * 1.42, mid.z + 0.05), (0.18, 0.05, 0.4), ORANGE, bevel=0.01)
        # ankle guard
        box(f"Armor_{pre}_AnkleGuard_{n}", (a.x, s_ * 1.37, a.z + 0.15), (0.35, 0.08, 0.3), WHITE, bevel=0.025)
        # calf / upper-leg side plate
        h = P(*hp, y)
        top2 = h + Vector((0, s_ * 0.40, -0.35)); bot2 = k + Vector((0, s_ * 0.40, 0.3))
        beam(f"Armor_{pre}_ThighGuard_{n}", top2, bot2, 0.07, 0.5, WHITE, 0.02, w2=0.07, d2=0.35)

# chest shield (V of two plates) on the front of the torso, below the jaw
for s_, n in ((1, "L"), (-1, "R")):
    box(f"Armor_Chest_{n}", (2.3, s_ * 0.33, 2.72), (0.12, 0.7, 0.75), WHITE, rot=(0, 0, math.radians(-s_ * 22)), bevel=0.03)
box("Armor_Chest_Tag", (2.36, 0, 2.55), (0.08, 0.18, 0.4), ORANGE, bevel=0.015)
# dorsal plates along the back, between the pods
for i, x in enumerate((1.7, 0.75, -0.2, -1.15, -2.05)):
    box(f"Armor_Dorsal_{i}", (x, 0, 3.93 + 0.01 * i), (0.85, 0.7 - 0.04 * i, 0.12), WHITE if i % 2 == 0 else DARK, bevel=0.03)
# hip/flank skirt plates
for s_, n in ((1, "L"), (-1, "R")):
    box(f"Armor_Flank_{n}", (-0.2, s_ * 0.72, 3.45), (1.5, 0.07, 0.5), DARK, bevel=0.02)

# ---------- lighting / render ----------
bpy.ops.object.select_all(action="DESELECT")
for o in bpy.data.objects:
    if o.type == "MESH":
        o.select_set(True)
bpy.context.view_layer.objects.active = [o for o in bpy.data.objects if o.type == "MESH"][0]
bpy.ops.object.shade_smooth_by_angle(angle=math.radians(35))

scene.render.engine = "CYCLES"
scene.cycles.device = "CPU"
scene.cycles.samples = 48
scene.cycles.use_denoising = False
scene.render.resolution_x = 1000
scene.render.resolution_y = 700
scene.render.film_transparent = False
scene.world = bpy.data.worlds.new("W")
scene.world.use_nodes = True
scene.world.node_tree.nodes["Background"].inputs[0].default_value = (0.7, 0.72, 0.75, 1)
scene.world.node_tree.nodes["Background"].inputs[1].default_value = 1.0
sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
sun.data.energy = 3.0
sun.rotation_euler = (math.radians(50), math.radians(10), math.radians(-35))
scene.collection.objects.link(sun)

cam_data = bpy.data.cameras.new("Cam")
cam = bpy.data.objects.new("Cam", cam_data)
scene.collection.objects.link(cam)
scene.camera = cam

def shoot(name, loc, target, ortho=None, lens=50):
    cam.location = loc
    d = Vector(target) - Vector(loc)
    cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
    if ortho:
        cam_data.type = "ORTHO"
        cam_data.ortho_scale = ortho
    else:
        cam_data.type = "PERSP"
        cam_data.lens = lens
    scene.render.filepath = os.path.join(OUT, name + ".png")
    bpy.ops.render.render(write_still=True)

c = (0.6, 0, 2.5)
shoot("side", (c[0], 30, c[2]), c, ortho=13)
shoot("front", (30, 0, c[2]), c, ortho=7)
scene.render.resolution_x, scene.render.resolution_y = 700, 1000
shoot("top", (c[0], 0, 40), (c[0], 0, 0), ortho=10.5)
scene.render.resolution_x, scene.render.resolution_y = 1000, 700
shoot("persp", (8, -9, 6), (-0.3, 0, 2.5), lens=45)

shoot("persp_back", (-9, 9, 6), (-0.3, 0, 2.5), lens=45)
shoot("torso_persp", (6, -7, 4.5), (0.2, -1, 2.8), lens=45)
shoot("head_side", (X(580), 30, Z(300)), (X(580), 0, Z(300)), ortho=3.6)
shoot("head_persp", (X(380), -3.5, Z(330) + 1.2), (X(590), 0, Z(310)), lens=60)
shoot("head_front", (30, 0, Z(300)), (0, 0, Z(300)), ortho=3.6)
shoot("paw_persp", (X(500), -3.2, 1.6), (X(600), -1.05, 0.2), lens=60)

# ---------- flat parts layout ----------
def group_of(n):
    if n.startswith(("Head", "Neck")): return 0
    if n.startswith(("Body", "Armor_Torso", "Armor_Chest", "Armor_Dorsal", "Armor_Flank")): return 1
    if n.startswith("Pod"): return 2
    if n.startswith("Tail"): return 3
    if n.startswith(("Leg_Front", "Armor_Front", "Armor_Pauldron")): return 4
    return 5  # Leg_Hind, Armor_Hind, Armor_Thigh

def bbox(o):
    bpy.context.view_layer.update()
    pts = [o.matrix_world @ Vector(c) for c in o.bound_box]
    mn = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    mx = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    return mn, mx

def layout_parts(sheet_w=22.0, gap=0.35, group_gap=1.4):
    parts = [o for o in bpy.data.objects if o.type == "MESH"]
    hts = {o.name: bbox(o)[1].z - bbox(o)[0].z for o in parts}
    parts.sort(key=lambda o: (group_of(o.name), -hts[o.name], o.name))
    cx, cz, row_h, last_g = 0.0, 0.0, 0.0, 0
    placed = []
    for o in parts:
        g = group_of(o.name)
        mn, mx = bbox(o)
        w, h = mx.x - mn.x, mx.z - mn.z
        if g != last_g:
            cx, cz, row_h = 0.0, cz - row_h - group_gap, 0.0
            last_g = g
        if cx + w > sheet_w:
            cx, cz, row_h = 0.0, cz - row_h - gap, 0.0
        # camera looks from +Y, so +X runs leftwards on screen: pack toward -X
        tx, tz = -(cx + w / 2), cz - h / 2
        c = (mn + mx) / 2
        o.location += Vector((tx - c.x, -c.y, tz - c.z))
        bpy.context.view_layer.update()
        cx += w + gap
        row_h = max(row_h, h)
        placed.append(o)
    return placed

bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "wolf_blockout.glb"), export_format="GLB")
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "wolf_blockout.blend"))

placed = layout_parts()
lo = Vector((1e9, 0, 1e9)); hi = Vector((-1e9, 0, -1e9))
for o in placed:
    mn, mx = bbox(o)
    lo.x, lo.z = min(lo.x, mn.x), min(lo.z, mn.z)
    hi.x, hi.z = max(hi.x, mx.x), max(hi.z, mx.z)
W, H = hi.x - lo.x, hi.z - lo.z
scene.render.resolution_x = 2200
scene.render.resolution_y = int(2200 * (H + 2) / (W + 2))
mid = ((lo.x + hi.x) / 2, 0, (lo.z + hi.z) / 2)
scene.world.node_tree.nodes["Background"].inputs[0].default_value = (0.16, 0.18, 0.21, 1)
scene.cycles.samples = 24
sun.data.energy = 5.0
scene.world.node_tree.nodes["Background"].inputs[1].default_value = 3.0
shoot("parts_sheet", (mid[0], 60, mid[2]), mid, ortho=max(W + 2, H + 2))
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "wolf_parts_flat.glb"), export_format="GLB")
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "wolf_parts_flat.blend"))
print("sheet", round(W, 1), "x", round(H, 1))
print("done", len([o for o in bpy.data.objects if o.type == "MESH"]), "parts")
