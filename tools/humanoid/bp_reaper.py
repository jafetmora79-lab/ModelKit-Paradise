"""Reaper (NF-08) blueprint.  Blender coordinates: +z up, front at -y, +x is Reaper's LEFT (the scythe arm).
Cut order: scythe (it stands clear in front), arms, the blade-cloak behind each shoulder, head, torso, skirts, legs.
The figure is not symmetric: the left arm is bent forward to the haft, the right one hangs."""
import math
def side(pts, x0=-2.0, x1=2.0): return ("x", pts, x0, x1)
def R(x0, x1, y0, y1, z0, z1): return side([(y0, z0), (y1, z0), (y1, z1), (y0, z1)], x0, x1)
def front(pts, y0, y1): return ("y", pts, y0, y1)                # outline seen from the front, (x, z)
B = 9.0
OPS = []
def cut(src, new, cell): OPS.append((src, new, cell))
def rename(src, new): OPS.append((src, new, None))

# ---- the fist first, so the haft stays inside it and the two haft halves plug in from above and below
cut("all", "Arm_L_Hand", front([(0.235, 0.155), (0.425, 0.155), (0.425, 0.300), (0.235, 0.300)], -B, -0.06))
# ---- scythe head (everything right of / above the left shoulder), then split
HEAD = [(0.08, 0.69), (0.08, 0.99), (0.99, 0.99), (0.99, -0.06), (0.74, -0.06), (0.62, 0.40), (0.52, 0.56), (0.455, 0.56), (0.455, 0.660), (0.36, 0.660), (0.33, 0.70)]
cut("all", "Scythe_Hub", front(HEAD, -B, 0.06))
cut("Scythe_Hub", "Scythe_Back", front([(0.0, 0.60), (0.325, 0.60), (0.325, 0.99), (0.0, 0.99)], -B, B))
cut("Scythe_Hub", "Scythe_Top", front([(0.40, 0.875), (0.585, 0.835), (0.585, 0.99), (0.40, 0.99)], -B, B))
cut("Scythe_Hub", "Scythe_Guard", front([(0.53, 0.835), (0.585, 0.99), (0.99, 0.99), (0.99, 0.40), (0.86, 0.42), (0.75, 0.62), (0.63, 0.73)], -B, B))
cut("Scythe_Hub", "Scythe_Blade", front([(0.53, 0.835), (0.63, 0.73), (0.75, 0.62), (0.86, 0.42), (0.99, 0.40), (0.99, -0.10), (0.50, -0.10), (0.50, 0.70)], -B, B))
cut("Scythe_Blade", "Scythe_Tip", front([(0.50, -0.10), (0.99, -0.10), (0.99, 0.36), (0.50, 0.36)], -B, B))
# ---- haft above and below the fist, and the butt blade
cut("all", "Scythe_Haft_Upper", front([(0.292, 0.300), (0.400, 0.300), (0.470, 0.695), (0.350, 0.695)], -0.42, -0.055))
cut("all", "Scythe_Haft_Lower", front([(0.270, 0.155), (0.392, 0.155), (0.345, -0.400), (0.210, -0.400), (0.230, -0.10)], -0.42, -0.055))
cut("all", "Scythe_Butt", front([(0.210, -0.400), (0.345, -0.400), (0.320, -0.770), (0.230, -0.770), (0.195, -0.585)], -0.36, -0.020))
# ---- right arm (hangs at -x)
cut("all", "Arm_R_Hand", R(-B, -0.33, -B, 0.07, -0.13, 0.045))
cut("all", "Arm_R_Forearm", R(-B, -0.30, -B, 0.07, 0.045, 0.27))
cut("all", "Arm_R_Spike", R(-B, -0.42, -B, 0.10, 0.27, 0.64))
cut("all", "Shoulder_R_Pad", R(-B, -0.24, -B, 0.10, 0.47, 0.72))
cut("all", "Arm_R_Upper", R(-B, -0.28, -B, 0.07, 0.27, 0.47))
# ---- left arm (bent forward to the haft)
cut("all", "Arm_L_Forearm", R(0.185, 0.50, -B, -0.025, 0.13, 0.400))
cut("all", "Shoulder_L_Pad", R(0.215, B, -B, 0.10, 0.475, 0.665))
cut("all", "Arm_L_Upper", R(0.205, 0.50, -B, 0.08, 0.20, 0.475))
# ---- the blade cloak: everything behind, outboard of the backpack and legs
def wing_outline(k):
    pts = [(0.115, 0.76), (1.5, 0.76), (1.5, -1.2), (0.50, -1.2), (0.50, -0.62), (0.35, -0.40), (0.21, -0.12), (0.115, 0.30)]
    return [(x * k, z) for x, z in pts]
MX, MZ = 0.16, 0.56                                              # wing mount (front view)
ANG = {"L": [-2, -55, -66, -76], "R": [-2, -40, -55, -66]}           # the last feather is what is left                                   # feather boundaries, degrees from +x, falling outboard to inboard
def wedge(a1, a2, k):
    pts = [(MX * k, MZ)]
    for a in (a1, (a1 + a2) / 2, a2): pts.append(((MX + 3.0 * math.cos(math.radians(a))) * k, MZ + 3.0 * math.sin(math.radians(a))))
    return ("y", pts, -B, B)
def disc(r, k):
    return ("y", [((MX + r * math.cos(i * math.tau / 28)) * k, MZ + r * math.sin(i * math.tau / 28)) for i in range(28)], -B, B)
for S, k in (("L", 1), ("R", -1)):
    root = "Wing_%s_Root" % S
    cut("all", root, front(wing_outline(k), 0.065, B))
    cut(root, "Wing_%s_Top" % S, R(*((0.0, B) if k > 0 else (-B, 0.0)), -B, B, 0.53, B))
    cut(root, "Wing_%s_Hinge" % S, disc(0.20, k))
    for i in range(3): cut(root, "Wing_%s_F%d" % (S, i + 1), wedge(ANG[S][i], ANG[S][i + 1], k))
    rename(root, "Wing_%s_F4" % S)
cut("all", "+Wing_L_F4", R(0.0, 0.60, 0.255, B, -1.2, -0.25))           # the lowest cloak tips reach in behind the left leg
# ---- head
HC = -0.088                                                      # the head stands a little to the figure's right
cut("all", "Head_Blade_L", R(HC + 0.022, HC + 0.30, -B, 0.08, 0.715, B))
cut("all", "Head_Blade_R", R(HC - 0.25, HC - 0.022, -B, 0.08, 0.715, B))
cut("all", "Neck", R(HC - 0.085, HC + 0.085, -0.16, 0.08, 0.565, 0.625))
cut("all", "Face", R(HC - 0.14, HC + 0.14, -B, -0.085, 0.625, 0.745))
cut("all", "Head_Crest", R(HC - 0.055, HC + 0.055, -B, B, 0.745, B))
cut("all", "Helmet", R(HC - 0.18, HC + 0.18, -B, B, 0.625, B))
# ---- torso
cut("all", "Backpack", R(-0.20, 0.20, 0.045, B, 0.33, 0.70))
cut("all", "Chest_Front", R(-B, B, -B, -0.085, 0.375, 0.625))
cut("all", "Chest_Back", R(-B, B, -B, B, 0.375, 0.625))
cut("all", "Abdomen", R(-B, B, -B, B, 0.275, 0.375))
# ---- skirts, then waist and hips
cut("all", "Skirt_Front_C", R(-0.065, 0.040, -B, -0.085, -0.09, 0.19))
cut("all", "Skirt_Front_L", R(0.040, 0.36, -B, -0.035, -0.02, 0.23))
cut("all", "Skirt_Front_R", R(-0.36, -0.065, -B, -0.035, -0.02, 0.23))
cut("all", "Skirt_Rear_C", R(-0.16, 0.09, 0.030, B, -0.55, 0.245))
cut("all", "Waist", R(-B, B, -B, B, 0.175, 0.275))
# ---- legs
for S, k in (("L", 1), ("R", -1)):
    def lr(x0, x1): return (x0, x1) if k > 0 else (-x1, -x0)
    p = "Leg_" + S
    cut("all", p, R(*lr(0.012, B), -B, B, -B, 0.005))
    cut(p, p + "_Toe", R(-B, B, -B, -0.10 if k > 0 else -0.17, -B, -0.79))
    cut(p, p + "_Heel", R(-B, B, 0.05 if k > 0 else 0.03, B, -B, -0.79))
    cut(p, p + "_Foot", R(-B, B, -B, B, -B, -0.79))
    cut(p, p + "_Ankle", R(-B, B, -B, B, -0.79, -0.63))
    cut(p, p + "_ShinFront", R(-B, B, -B, -0.02 if k > 0 else -0.075, -0.63, -0.33))
    cut(p, p + "_Shin", R(-B, B, -B, B, -0.63, -0.33))
    cut(p, p + "_Knee", R(-B, B, -B, B, -0.33, -0.19))
    cut(p, p + "_ThighSide", R(*lr(0.20 if k > 0 else 0.295, B), -B, B, -0.19, 0.005))
    rename(p, p + "_Thigh")
rename("all", "Hips")

TRIM = []
RESCUE = True            # two ankle plates are separate shells in the master
AUTO = True
TREE = {"Head_Crest": ("Head", "Helmet"), "Arm_R_Spike": ("Arm R", "Shoulder_R_Pad"), "Chest_Back": ("Chassis", None), "Chest_Front": ("Chassis", "Chest_Back"), "Abdomen": ("Chassis", "Chest_Back"), "Waist": ("Chassis", "Abdomen"), "Hips": ("Chassis", "Waist"),
        "Backpack": ("Chassis", "Chest_Back"), "Neck": ("Head", "Chest_Back"), "Face": ("Head", "Neck"), "Helmet": ("Head", "Face"),
        "Head_Blade_L": ("Head", "Helmet"), "Head_Blade_R": ("Head", "Helmet"), "Skirt_Front_C": ("Skirt", "Hips"), "Skirt_Front_L": ("Skirt", "Hips"),
        "Skirt_Front_R": ("Skirt", "Hips"), "Skirt_Rear_C": ("Skirt", "Hips"),
        "Scythe_Haft_Upper": ("Weapons", "Arm_L_Hand"), "Scythe_Haft_Lower": ("Weapons", "Arm_L_Hand"), "Scythe_Butt": ("Weapons", "Scythe_Haft_Lower"),
        "Scythe_Hub": ("Weapons", "Scythe_Haft_Upper"), "Scythe_Back": ("Weapons", "Scythe_Hub"), "Scythe_Top": ("Weapons", "Scythe_Hub"),
        "Scythe_Guard": ("Weapons", "Scythe_Hub"), "Scythe_Blade": ("Weapons", "Scythe_Hub"),
        "Scythe_Tip": ("Weapons", "Scythe_Blade")}
for S in "LR":
    TREE.update({"Shoulder_%s_Pad" % S: ("Arm " + S, "Chest_Back"), "Arm_%s_Upper" % S: ("Arm " + S, "Shoulder_%s_Pad" % S),
                 "Arm_%s_Forearm" % S: ("Arm " + S, "Arm_%s_Upper" % S), "Arm_%s_Hand" % S: ("Arm " + S, "Arm_%s_Forearm" % S), "Wing_%s_Hinge" % S: ("Wing " + S, "Backpack"),
                 "Wing_%s_Top" % S: ("Wing " + S, "Wing_%s_Hinge" % S)})
    for i in range(1, 5): TREE["Wing_%s_F%d" % (S, i)] = ("Wing " + S, "Wing_%s_Hinge" % S)
    q = "Leg_" + S
    TREE.update({q + "_Thigh": ("Leg " + S, "Hips"), q + "_ThighSide": ("Leg " + S, q + "_Thigh"), q + "_Knee": ("Leg " + S, q + "_Thigh"), q + "_Shin": ("Leg " + S, q + "_Knee"),
                 q + "_ShinFront": ("Leg " + S, q + "_Shin"), q + "_Ankle": ("Leg " + S, q + "_Shin"), q + "_Foot": ("Leg " + S, q + "_Ankle"), q + "_Toe": ("Leg " + S, q + "_Foot"), q + "_Heel": ("Leg " + S, q + "_Foot")})
FORCE = {"Hips": "Waist", "Skirt_Front_C": "Hips", "Skirt_Front_L": "Hips", "Skirt_Front_R": "Hips", "Skirt_Rear_C": "Hips",
         "Leg_L_Thigh": "Hips", "Leg_R_Thigh": "Hips", "Head_Blade_L": "Helmet", "Head_Blade_R": "Helmet", "Wing_L_Hinge": "Backpack", "Wing_R_Hinge": "Backpack",
         "Scythe_Haft_Upper": "Arm_L_Hand", "Scythe_Haft_Lower": "Arm_L_Hand", "Scythe_Hub": "Scythe_Haft_Upper", "Scythe_Butt": "Scythe_Haft_Lower"}
for S in "LR":
    for i in range(1, 5): FORCE["Wing_%s_F%d" % (S, i)] = "Wing_%s_Hinge" % S
