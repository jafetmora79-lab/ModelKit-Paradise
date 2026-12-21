"""MF-01 Azure Emperor blueprint.  Blender coordinates of the source: +z up, head at -y, +x is the dragon's left.
First the validated binary plane tree (planes.json, glTF coordinates: kept side = first name), then local
refinements.  Every operation cuts only the piece it names, never the whole dragon."""
import json, os
def side(pts, x0=-2.0, x1=2.0): return ("x", pts, x0, x1)          # polygon in (y, z), extruded across x
def rect(y0, y1, z0, z1, x0=-2.0, x1=2.0): return side([(y0, z0), (y1, z0), (y1, z1), (y0, z1)], x0, x1)
def plane(n, d): return ("plane", n, d)                             # keeps n.p >= d, Blender coordinates

OPS = []                                                            # (source piece, new piece, cell)
# ---- 0. shoulder and hip balls with the upper limb, taken before the tree so each comes out whole
for tag, x0, x1, pts in (
        ("FL", 0.045, 0.4, [(-0.550, -0.244), (-0.461, -0.244), (-0.407, -0.298), (-0.461, -0.341), (-0.535, -0.329), (-0.551, -0.285)]),
        ("RL", 0.045, 0.4, [(0.231, -0.244), (0.320, -0.244), (0.364, -0.296), (0.335, -0.333), (0.276, -0.333), (0.231, -0.296)]),
        ("FR", -0.4, -0.045, [(-0.557, -0.248), (-0.631, -0.248), (-0.687, -0.318), (-0.642, -0.341), (-0.594, -0.326), (-0.557, -0.296)]),
        ("RR", -0.4, -0.045, [(0.305, -0.257), (0.216, -0.257), (0.176, -0.348), (0.220, -0.367), (0.264, -0.356), (0.305, -0.304)])):
    OPS.append(("all", "Leg_%s_Upper" % tag, side(pts, x0, x1)))
# the elbow blade reaches below the paw line, so it is taken whole here too
OPS.append(("all", "Leg_FL_Blade", side([(-0.405, -0.335), (-0.37, -0.31), (-0.24, -0.30), (-0.24, -0.44), (-0.39, -0.44)], 0.10, 0.4)))
# ---- 1. the validated tree.  glTF (x, y, z) -> Blender (x, -z, y)
for src, pos, neg, n, d in json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "planes.json"))):
    OPS.append((src, pos, plane((n[0], -n[2], n[1]), d)))
    OPS.append((src, neg, None))                                    # what remains is renamed

def cut(src, new, cell): OPS.append((src, new, cell))
def rename(src, new): OPS.append((src, new, None))
# ---- 2. head
for tag, x0, x1 in (("L", 0.022, 0.3), ("R", -0.3, -0.022)):
    cut("head", "Head_Horn_" + tag, side([(-0.775, 0.34), (-0.70, 0.362), (-0.62, 0.374), (-0.52, 0.364), (-0.45, 0.372), (-0.38, 0.41),
                                          (-0.38, 0.52), (-0.70, 0.52), (-0.785, 0.372)], x0, x1))
for tag, x0, x1, zlo, ztop in (("L", 0.030, 0.4, 0.19, 0.46), ("R", -0.4, -0.074, 0.20, 0.34)):   # the mesh is not exactly symmetric: the left arc rises higher
    cut("head", "Head_Whisker_" + tag, rect(-1.05, -0.815, zlo, ztop, x0, x1))
# the outer arc of each whisker curls back past that box and, beyond the cheeks, belongs to the whisker too
cut("head", "+Head_Whisker_L", rect(-0.815, -0.62, 0.19, 0.46, 0.09, 0.4))
cut("head", "+Head_Whisker_R", rect(-0.96, -0.88, 0.21, 0.34, -0.078, -0.040))     # a small plug of snout at the root to carry the peg (the right tube leaves the snout further out)
cut("head", "Head_Jaw", side([(-1.0, 0.04), (-1.0, 0.196), (-0.87, 0.200), (-0.81, 0.214), (-0.765, 0.212), (-0.752, 0.175),
                              (-0.79, 0.11), (-0.85, 0.05)], -0.075, 0.075))
for tag, x0, x1 in (("L", 0.0, 0.4), ("R", -0.4, 0.0)):
    cut("head", "Head_Mane_" + tag, side([(-0.648, 0.10), (-0.665, 0.25), (-0.64, 0.40), (-0.35, 0.40), (-0.35, 0.10)], x0, x1))
rename("head", "Head_Skull")
# ---- 3. neck (n1 upper, n2 lower)
cut("n1", "Neck_4", plane((0.0, -0.20, 0.98), 0.182))
rename("n1", "Neck_3")
cut("n2", "Neck_2", plane((0.0, 0.25, 0.968), -0.239))
rename("n2", "Neck_1")
cut("Neck_3", "Neck_Blades", side([(-0.593, 0.13), (-0.625, 0.02), (-0.60, -0.035), (-0.45, -0.02), (-0.45, 0.14)], -0.035, 0.035))
# ---- 4. chest
for tag, x0, x1 in (("L", 0.004, 0.4), ("R", -0.4, -0.018)):    # the left plume roots closer in
    cut("chestcore", "Chest_Plume_" + tag, side([(-0.545, -0.17), (-0.47, -0.135), (-0.30, -0.14), (-0.30, -0.24), (-0.44, -0.262), (-0.53, -0.225)], x0, x1))
cut("chestcore", "Chest_Back", plane((0.0, 1.0, 0.0), -0.50))
rename("chestcore", "Chest_Core")
# ---- 5. dorsal combs: the cut runs just under the skin of the back so every blade keeps a shared spine
cut("arch", "Blades_Body_1", side([(-0.345, -0.155), (-0.29, -0.108), (-0.22, -0.072), (-0.165, -0.058), (-0.165, 0.06), (-0.40, 0.06), (-0.40, -0.13)], -0.028, 0.028))
rename("arch", "Body_1")
cut("mid1", "Blades_Body_2", side([(-0.19, -0.058), (-0.11, -0.046), (-0.03, -0.055), (0.015, -0.068), (0.015, 0.07), (-0.19, 0.07)], -0.028, 0.028))
rename("mid1", "Body_2")
cut("mid2", "Blades_Body_3", side([(-0.03, -0.062), (0.04, -0.095), (0.09, -0.145), (0.14, -0.20), (0.20, -0.16), (0.12, -0.03), (-0.03, 0.02)], -0.028, 0.028))
rename("mid2", "Body_3")
cut("hipscore", "Blades_Hips", side([(0.12, -0.235), (0.20, -0.262), (0.28, -0.262), (0.335, -0.232), (0.30, -0.14), (0.12, -0.14)], -0.028, 0.028))
rename("hipscore", "Hips")
# ---- 6. legs: chestR / hipsR are on +x (the dragon's left)
rename("chestRleg", "Leg_FL_Lower"); rename("chestRfoot", "Leg_FL_Paw")
rename("chestLleg", "Leg_FR_Lower"); rename("chestLfoot", "Leg_FR_Paw")
rename("hipsRleg", "Leg_RL_Lower"); rename("hipsRfoot", "Leg_RL_Paw")
rename("hipsLleg", "Leg_RR_Lower"); rename("hipsLfoot", "Leg_RR_Paw")
# a thin chest tendril runs past the front-right forearm: it belongs to the chest, not dangling from the leg
OPS.append(("Leg_FR_Lower", "+Chest_Core", side([(-0.608, -0.36), (-0.608, -0.27), (-0.53, -0.27), (-0.53, -0.36)])))
# thin flaps left by the cuts (they arrive with the loose bits cut.py merges back, so they are trimmed after that)
TRIM = []
for part, to, box in (("Leg_FR_Lower", "Chest_Core", (-0.668, -0.606, -0.352, -0.322, -0.150, -0.100)),
                      ("Leg_FL_Lower", "Chest_Back", (-0.485, -0.420, -0.348, -0.306, 0.060, 0.119)),
                      ("Leg_FL_Paw", "Leg_FL_Lower", (-0.446, -0.390, -0.385, -0.362, 0.100, 0.200)),
                      ("Hips", "Leg_RR_Upper", (0.222, 0.312, -0.370, -0.312, -0.110, -0.030))):
    TRIM.append((part, to, rect(*box)))
# ---- 7. tail
rename("rise2", "Tail_1")
rename("rise1", "Tail_2")
cut("trail", "Tail_4", plane((0.0, 0.83, 0.56), 0.645))
rename("trail", "Tail_3")
rename("flame", "Tail_Flame")
# dorsal crests of the four tail segments, each a thin slab above a line just under the skin, and the flame split into base and tips
CREST = (("Tail_1", [(0.3854, -0.26), (0.4141, -0.03), (0.30, -0.03), (0.30, -0.26)], -0.045, 0.042),
         ("Tail_2", [(0.40, -0.0273), (0.62, 0.1336), (0.62, 0.25), (0.35, 0.25), (0.35, -0.0273)], -0.070, -0.004),
         ("Tail_3", [(0.55, 0.075), (0.76, 0.092), (0.76, 0.25), (0.55, 0.25)], -0.045, 0.0),
         ("Tail_4", [(0.69, 0.070), (0.84, 0.1645), (0.84, 0.30), (0.69, 0.30)], -0.025, 0.017))
for seg, pts, x0, x1 in CREST:
    cut(seg, "Blades_" + seg, side(pts, x0, x1))
_n = (0.0, -0.081, 1.0); _l = (_n[1] ** 2 + _n[2] ** 2) ** 0.5
cut("Tail_Flame", "Tail_Flame_Tip", plane((0.0, _n[1] / _l, _n[2] / _l), (_n[1] * 0.775 + _n[2] * 0.20) / _l))

# ---- assembly tree: child -> (module, parent).  The root has no parent.
TREE = {"Chest_Core": ("Chassis", None), "Chest_Back": ("Chassis", "Chest_Core"), "Chest_Plume_L": ("Chassis", "Chest_Back"), "Chest_Plume_R": ("Chassis", "Chest_Back"),
        "Body_1": ("Chassis", "Chest_Back"), "Body_2": ("Chassis", "Body_1"), "Body_3": ("Chassis", "Body_2"), "Hips": ("Chassis", "Body_3"),
        "Blades_Body_1": ("Chassis", "Body_1"), "Blades_Body_2": ("Chassis", "Body_2"), "Blades_Body_3": ("Chassis", "Body_3"), "Blades_Hips": ("Chassis", "Hips"),
        "Neck_1": ("Head", "Chest_Core"), "Neck_2": ("Head", "Neck_1"), "Neck_3": ("Head", "Neck_2"), "Neck_4": ("Head", "Neck_3"), "Neck_Blades": ("Head", "Neck_3"),
        "Head_Skull": ("Head", "Neck_4"), "Head_Jaw": ("Head", "Head_Skull"), "Head_Horn_L": ("Head", "Head_Skull"), "Head_Horn_R": ("Head", "Head_Skull"),
        "Head_Whisker_L": ("Head", "Head_Skull"), "Head_Whisker_R": ("Head", "Head_Skull"), 
        "Head_Mane_L": ("Head", "Head_Skull"), "Head_Mane_R": ("Head", "Head_Skull"),
        "Tail_1": ("Tail", "Hips"), "Tail_2": ("Tail", "Tail_1"), "Tail_3": ("Tail", "Tail_2"), "Tail_4": ("Tail", "Tail_3"), "Tail_Flame": ("Tail", "Tail_4"), "Tail_Flame_Tip": ("Tail", "Tail_Flame"),
        "Blades_Tail_1": ("Tail", "Tail_1"), "Blades_Tail_2": ("Tail", "Tail_2"), "Blades_Tail_3": ("Tail", "Tail_3"), "Blades_Tail_4": ("Tail", "Tail_4")}
for tag, side_, chest in (("FL", "Front Leg L", "Chest_Back"), ("FR", "Front Leg R", "Chest_Core"), ("RL", "Rear Leg L", "Hips"), ("RR", "Rear Leg R", "Hips")):
    TREE["Leg_%s_Upper" % tag] = (side_, chest); TREE["Leg_%s_Lower" % tag] = (side_, "Leg_%s_Upper" % tag); TREE["Leg_%s_Paw" % tag] = (side_, "Leg_%s_Lower" % tag)
TREE["Leg_FL_Blade"] = ("Front Leg L", "Leg_FL_Lower")
