"""Seraph (NF-02) blueprint.  Blender coordinates: +z up, front at -y, +x is Seraph's LEFT.  Wings are cut first (everything behind y = 0.03 and
outboard of the backpack): a root disc around each wing mount, then seven feather assemblies as sectors of angle around the mount."""
import math
def side(pts, x0=-2.0, x1=2.0): return ("x", pts, x0, x1)
def R(x0, x1, y0, y1, z0, z1): return side([(y0, z0), (y1, z0), (y1, z1), (y0, z1)], x0, x1)
B = 9.0
OPS = []
def cut(src, new, cell): OPS.append((src, new, cell))
def rename(src, new): OPS.append((src, new, None))
def both(fmt, src, x0, x1, y0, y1, z0, z1):
    cut(src.replace("{S}", "L"), fmt.replace("{S}", "L"), R(x0, x1, y0, y1, z0, z1))
    cut(src.replace("{S}", "R"), fmt.replace("{S}", "R"), R(-x1, -x0, y0, y1, z0, z1))
PX, PZ = 0.42, 0.62                                              # wing mount (front view)
ANG = [100, 50, 20, -10, -35, -52, -64, -78]                      # sector boundaries, degrees from +x (counter-clockwise), outboard wing
def sector(a1, a2, k):
    pts = [(PX * k, PZ)]
    for a in (a1, (a1 + a2) / 2, a2): pts.append(((PX + 3.0 * math.cos(math.radians(a))) * k, PZ + 3.0 * math.sin(math.radians(a))))
    if k < 0: pts.reverse()
    return ("y", pts, 0.03, B)
def disc(r, k):
    pts = [((PX + r * math.cos(i * math.tau / 28)) * k, PZ + r * math.sin(i * math.tau / 28)) for i in range(28)]
    return ("y", pts[::-1] if k < 0 else pts, 0.03, B)
for S, k in (("L", 1), ("R", -1)):
    cut("all", "Wing_%s_Root" % S, disc(0.25, k))
    for i in range(7): cut("all", "Wing_%s_F%d" % (S, i + 1), sector(ANG[i], ANG[i + 1], k))
cut("all", "Backpack", R(-0.28, 0.28, 0.04, B, 0.45, B))
cut("all", "Skirt_Rear_C", R(-0.10, 0.10, 0.06, B, -0.55, 0.35))
both("Skirt_Rear_{S}", "all", 0.10, 0.34, 0.06, B, -0.55, 0.35)
for S, k in (("L", 1), ("R", -1)):
    def lr(x0, x1): return (x0, x1) if k > 0 else (-x1, -x0)
    p = "Leg_" + S
    cut("all", p, R(*lr(0.0, B), -B, B, -B, -0.10))
    cut(p, p + "_Toe", R(-B, B, -B, -0.20, -B, -0.84))
    cut(p, p + "_Heel", R(-B, B, 0.02, B, -B, -0.78))
    cut(p, p + "_Foot", R(-B, B, -B, B, -B, -0.84))
    cut(p, p + "_Calf", R(-B, B, -B, B, -0.84, -0.70))
    cut(p, p + "_ShinFront", R(-B, B, -B, -0.10, -0.70, -0.52))
    cut(p, p + "_Shin", R(-B, B, -B, B, -0.70, -0.52))
    cut(p, p + "_Knee", R(-B, B, -B, B, -0.52, -0.40))
    cut(p, p + "_ThighSide", R(*lr(0.33, B), -B, B, -0.40, -0.10))
    rename(p, p + "_Thigh")
for S, k in (("L", 1), ("R", -1)):
    def lr(x0, x1): return (x0, x1) if k > 0 else (-x1, -x0)
    cut("all", "Arm_%s_Hand" % S, R(*lr(0.27, B), -B, B, -B, 0.10))
    cut("all", "Arm_%s_Guard" % S, R(*lr(0.27, B), -B, B, 0.10, 0.28))
    cut("all", "Arm_%s_Forearm" % S, R(*lr(0.27, B), -B, B, 0.28, 0.37))
    cut("all", "Arm_%s_Elbow" % S, R(*lr(0.27, B), -B, B, 0.37, 0.45))
    cut("all", "Shoulder_%s_Gold" % S, R(*lr(0.45, B), -B, B, 0.45, B))
    cut("all", "Shoulder_%s_Pad" % S, R(*lr(0.27, B), -B, B, 0.55, B))
    cut("all", "Arm_%s_Upper" % S, R(*lr(0.27, B), -B, B, 0.45, 0.55))
both("Head_Blade_{S}", "all", 0.10, B, -B, B, 0.66, B)
cut("all", "Head_Crest", R(-B, B, -B, B, 0.80, B))
cut("all", "Neck", R(-0.10, 0.10, -B, B, 0.54, 0.64))
cut("all", "Face", R(-B, B, -B, -0.03, 0.64, B))
cut("all", "Helmet", R(-B, B, -B, B, 0.64, B))
cut("all", "Chest_Front", R(-B, B, -B, -0.08, 0.38, 0.62))
cut("all", "Chest_Back", R(-B, B, -B, B, 0.38, 0.62))
cut("all", "Abdomen", R(-B, B, -B, B, 0.25, 0.38))
cut("all", "Waist", R(-B, B, -B, B, 0.12, 0.25))
both("Skirt_Front_{S}", "all", 0.08, B, -B, -0.02, -0.10, 0.12)
cut("all", "Skirt_Front_C", R(-0.08, 0.08, -B, -0.02, -0.10, 0.12))
rename("all", "Hips")
TRIM = []
AUTO = True
TREE = {"Chest_Back": ("Chassis", None), "Chest_Front": ("Chassis", "Chest_Back"), "Abdomen": ("Chassis", "Chest_Back"), "Waist": ("Chassis", "Abdomen"), "Hips": ("Chassis", "Waist"),
        "Backpack": ("Chassis", "Chest_Back"), "Neck": ("Head", "Chest_Back"), "Face": ("Head", "Neck"), "Helmet": ("Head", "Face"), "Head_Crest": ("Head", "Helmet"),
        "Head_Blade_L": ("Head", "Helmet"), "Head_Blade_R": ("Head", "Helmet"), "Skirt_Front_C": ("Skirt", "Hips"), "Skirt_Front_L": ("Skirt", "Hips"),
        "Skirt_Front_R": ("Skirt", "Hips"), "Skirt_Rear_C": ("Skirt", "Hips"), "Skirt_Rear_L": ("Skirt", "Hips"), "Skirt_Rear_R": ("Skirt", "Hips")}
for S in "LR":
    TREE.update({"Shoulder_%s_Pad" % S: ("Arm " + S, "Chest_Back"), "Shoulder_%s_Gold" % S: ("Arm " + S, "Shoulder_%s_Pad" % S), "Arm_%s_Upper" % S: ("Arm " + S, "Shoulder_%s_Pad" % S),
                 "Arm_%s_Elbow" % S: ("Arm " + S, "Arm_%s_Upper" % S), "Arm_%s_Forearm" % S: ("Arm " + S, "Arm_%s_Elbow" % S), "Arm_%s_Guard" % S: ("Arm " + S, "Arm_%s_Forearm" % S),
                 "Arm_%s_Hand" % S: ("Arm " + S, "Arm_%s_Guard" % S), "Wing_%s_Root" % S: ("Wing " + S, "Backpack")})
    for i in range(1, 8): TREE["Wing_%s_F%d" % (S, i)] = ("Wing " + S, "Wing_%s_Root" % S)
    q = "Leg_" + S
    TREE.update({q + "_Thigh": ("Leg " + S, "Hips"), q + "_ThighSide": ("Leg " + S, q + "_Thigh"), q + "_Knee": ("Leg " + S, q + "_Thigh"), q + "_Shin": ("Leg " + S, q + "_Knee"),
                 q + "_ShinFront": ("Leg " + S, q + "_Shin"), q + "_Calf": ("Leg " + S, q + "_Shin"), q + "_Foot": ("Leg " + S, q + "_Calf"), q + "_Toe": ("Leg " + S, q + "_Foot"), q + "_Heel": ("Leg " + S, q + "_Foot")})
FORCE = {"Hips": "Waist", "Skirt_Front_C": "Hips", "Skirt_Front_L": "Hips", "Skirt_Front_R": "Hips", "Skirt_Rear_C": "Hips", "Skirt_Rear_L": "Hips", "Skirt_Rear_R": "Hips",
         "Leg_L_Thigh": "Hips", "Leg_R_Thigh": "Hips", "Head_Blade_L": "Helmet", "Head_Blade_R": "Helmet", "Leg_L_Heel": "Leg_L_Foot", "Leg_R_Heel": "Leg_R_Foot",
         "Wing_L_Root": "Backpack", "Wing_R_Root": "Backpack"}
for S in "LR":
    for i in range(1, 8): FORCE["Wing_%s_F%d" % (S, i)] = "Wing_%s_Root" % S
