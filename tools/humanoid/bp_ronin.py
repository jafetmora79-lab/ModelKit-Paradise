"""Ronin (NF-03) blueprint.  Blender coordinates: +z up, front at -y, +x is Ronin's LEFT.  Every operation cuts only the piece it names
and takes whatever of it lies inside the box, so later boxes only see what earlier ones left."""
def side(pts, x0=-2.0, x1=2.0): return ("x", pts, x0, x1)
def R(x0, x1, y0, y1, z0, z1): return side([(y0, z0), (y1, z0), (y1, z1), (y0, z1)], x0, x1)      # box
B = 9.0
OPS = []
def cut(src, new, cell): OPS.append((src, new, cell))
def rename(src, new): OPS.append((src, new, None))
def both(fmt, src, x0, x1, y0, y1, z0, z1):                    # left (+x) and right (-x) copies of one box
    cut(src.replace("{S}", "L"), fmt.replace("{S}", "L"), R(x0, x1, y0, y1, z0, z1))
    cut(src.replace("{S}", "R"), fmt.replace("{S}", "R"), R(-x1, -x0, y0, y1, z0, z1))
# ---- legs below the skirt
cut("all", "Leg_L", R(0.0, B, -B, B, -B, -0.19)); cut("all", "Leg_R", R(-B, 0.0, -B, B, -B, -0.19))
for S in "LR":
    k = 1 if S == "L" else -1
    def lr(x0, x1): return (x0, x1) if k > 0 else (-x1, -x0)
    p = "Leg_" + S
    cut(p, p + "_Toe", R(*lr(-B, B), -B, -0.23, -B, -0.84))
    cut(p, p + "_Heel", R(*lr(-B, B), 0.02, B, -B, -0.78))
    cut(p, p + "_Foot", R(*lr(-B, B), -B, B, -B, -0.855))
    cut(p, p + "_Ankle", R(*lr(-B, B), -B, B, -0.855, -0.775))
    cut(p, p + "_Calf", R(*lr(-B, B), -B, B, -0.775, -0.655))
    cut(p, p + "_Shin", R(*lr(-B, B), -B, B, -0.655, -0.50))
    cut(p, p + "_Knee", R(*lr(-B, B), -B, B, -0.50, -0.40))
    cut(p, p + "_ThighGold", R(*lr(0.12, 0.34), -B, -0.12, -0.40, -0.19))
    rename(p, p + "_Thigh")
# ---- head
both("Head_Crest_{S}", "all", 0.065, B, -B, B, 0.80, B)
both("Helmet_Wing_{S}", "all", 0.12, 0.25, -B, B, 0.60, 0.80)
cut("all", "Face", R(-B, B, -B, -0.03, 0.595, 0.765))
cut("all", "Helmet", R(-B, B, -B, B, 0.765, B))
cut("all", "Neck", R(-0.12, 0.12, -B, B, 0.52, 0.66))
# ---- arms and shoulders
for S, k in (("L", 1), ("R", -1)):
    def lr(x0, x1): return (x0, x1) if k > 0 else (-x1, -x0)
    cut("all", "Arm_%s_Hand" % S, R(*lr(0.43, B), -B, B, -B, 0.02))
    cut("all", "Arm_%s_Forearm" % S, R(*lr(0.43, B), -B, B, 0.02, 0.14))
    cut("all", "Arm_%s_Guard" % S, R(*lr(0.43, B), -B, B, 0.14, 0.30))
    cut("all", "Sode_%s_Low" % S, R(*lr(0.375, B), -B, B, 0.38, 0.50))
    cut("all", "Sode_%s_Mid" % S, R(*lr(0.375, B), -B, B, 0.50, 0.62))
    cut("all", "Sode_%s_Top" % S, R(*lr(0.375, B), -B, B, 0.62, 0.90))
    cut("all", "Arm_%s_Elbow" % S, R(*lr(0.26, B), -B, B, 0.30, 0.38))
    cut("all", "Arm_%s_Upper" % S, R(*lr(0.26, B), -B, B, 0.38, 0.47))
    cut("all", "Shoulder_%s_Pad" % S, R(*lr(0.26, B), -B, B, 0.45, 0.74))
# ---- back plates and torso
cut("all", "Backplate_1", R(-0.22, 0.22, -0.03, B, 0.58, 0.80))
cut("all", "Backplate_2", R(-0.22, 0.22, -0.03, B, 0.40, 0.58))
cut("all", "Skirt_Rear", R(-B, B, 0.00, B, -0.19, 0.30))
cut("all", "Obi", R(-B, B, -B, B, 0.17, 0.30))
cut("all", "Waist", R(-B, B, -B, B, 0.30, 0.40))
both("Chest_Side_{S}", "all", 0.19, B, -B, B, 0.40, 0.62)
cut("all", "Chest_Back", R(-B, B, -0.08, B, 0.40, 0.66))
cut("all", "Chest_Core", R(-B, B, -B, B, 0.40, B))
cut("all", "Obi_Tassels", R(-0.11, 0.11, -B, -0.10, -0.19, 0.17))
both("Skirt_Side_{S}", "all", 0.32, B, -B, B, -0.19, 0.17)
both("Skirt_Front_{S}", "all", 0.09, 0.32, -B, B, -0.19, 0.17)
# Skirt_Rear is split into three after it has been taken whole
cut("Skirt_Rear", "Skirt_Rear_L", R(0.09, B, -B, B, -B, B)); cut("Skirt_Rear", "Skirt_Rear_R", R(-B, -0.09, -B, B, -B, B))
rename("Skirt_Rear", "Skirt_Rear_C")
rename("all", "Hips")
TRIM = []
AUTO = True
TREE = {"Chest_Core": ("Chassis", None), "Chest_Back": ("Chassis", "Chest_Core"), "Backplate_1": ("Chassis", "Chest_Back"), "Backplate_2": ("Chassis", "Backplate_1"),
        "Chest_Side_L": ("Chassis", "Chest_Core"), "Chest_Side_R": ("Chassis", "Chest_Core"),
        "Waist": ("Chassis", "Chest_Core"), "Hips": ("Chassis", "Waist"), "Obi": ("Chassis", "Waist"), "Obi_Tassels": ("Chassis", "Obi"),
        "Neck": ("Head", "Chest_Core"), "Face": ("Head", "Neck"), "Helmet": ("Head", "Face"),
        "Head_Crest_L": ("Head", "Helmet"), "Head_Crest_R": ("Head", "Helmet"), "Helmet_Wing_L": ("Head", "Helmet"), "Helmet_Wing_R": ("Head", "Helmet"),
        "Skirt_Front_L": ("Skirt", "Hips"), "Skirt_Front_R": ("Skirt", "Hips"), "Skirt_Side_L": ("Skirt", "Hips"),
        "Skirt_Side_R": ("Skirt", "Hips"), "Skirt_Rear_L": ("Skirt", "Hips"), "Skirt_Rear_C": ("Skirt", "Hips"), "Skirt_Rear_R": ("Skirt", "Hips")}
for S in "LR":
    TREE.update({"Shoulder_%s_Pad" % S: ("Arm " + S, "Chest_Side_" + S), "Sode_%s_Top" % S: ("Arm " + S, "Shoulder_%s_Pad" % S), "Sode_%s_Mid" % S: ("Arm " + S, "Sode_%s_Top" % S),
                 "Sode_%s_Low" % S: ("Arm " + S, "Sode_%s_Mid" % S), "Arm_%s_Upper" % S: ("Arm " + S, "Shoulder_%s_Pad" % S), "Arm_%s_Elbow" % S: ("Arm " + S, "Arm_%s_Upper" % S),
                 "Arm_%s_Guard" % S: ("Arm " + S, "Arm_%s_Elbow" % S), "Arm_%s_Forearm" % S: ("Arm " + S, "Arm_%s_Guard" % S), "Arm_%s_Hand" % S: ("Arm " + S, "Arm_%s_Forearm" % S)})
    q = "Leg_" + S
    TREE.update({q + "_Thigh": ("Leg " + S, "Hips"), q + "_ThighGold": ("Leg " + S, q + "_Thigh"), q + "_Knee": ("Leg " + S, q + "_Thigh"), q + "_Shin": ("Leg " + S, q + "_Knee"),
                 q + "_Calf": ("Leg " + S, q + "_Shin"), q + "_Ankle": ("Leg " + S, q + "_Calf"), q + "_Foot": ("Leg " + S, q + "_Ankle"),
                 q + "_Toe": ("Leg " + S, q + "_Foot"), q + "_Heel": ("Leg " + S, q + "_Foot")})

FORCE = {"Helmet_Wing_L": "Helmet", "Helmet_Wing_R": "Helmet", "Backplate_1": "Chest_Back", "Backplate_2": "Backplate_1", "Chest_Side_L": "Chest_Core", "Chest_Side_R": "Chest_Core",
         "Sode_L_Mid": "Sode_L_Top", "Sode_R_Mid": "Sode_R_Top", "Hips": "Waist", "Skirt_Front_L": "Hips", "Skirt_Front_R": "Hips", "Skirt_Rear_C": "Hips", "Skirt_Rear_L": "Hips",
         "Skirt_Rear_R": "Hips", "Skirt_Side_L": "Hips", "Skirt_Side_R": "Hips", "Leg_L_Thigh": "Hips", "Leg_R_Thigh": "Hips", "Leg_L_Heel": "Leg_L_Foot", "Leg_R_Heel": "Leg_R_Foot", "Obi_Tassels": "Obi"}
