"""Seraph (NF-06) blueprint, second cut (2026-12-26).  Blender coordinates: +z up, front at -y, +x is Seraph's LEFT.
The figure is not symmetric: its body axis is x = -0.03, the left wing is fused to the arm and sits about 0.1 further forward, and the right wing
and the right side plate are shells of their own.  Every limit below was read off slices of the master, so each part is a whole wing, arm or plate."""
B = 9.0; MID = -0.031
OPS = []; TRIM = []; PLUGS = []; RESCUE = True; STEM = 0.0025
def side(pts, x0, x1): return ("x", pts, x0, x1)                       # (y, z) outline
def front(pts, y0=-B, y1=B): return ("y", pts, y0, y1)                 # (x, z) outline
def top(pts, z0, z1): return ("z", pts, z0, z1)                        # (x, y) outline
def R(x0, x1, y0, y1, z0, z1): return side([(y0, z0), (y1, z0), (y1, z1), (y0, z1)], x0, x1)
def cut(src, new, cell): OPS.append((src, new, cell))
def rename(src, new): OPS.append((src, new, None))
def m(x): return 2 * MID - x                                           # mirror about the body axis
def box(k, x0, x1, *r): return R(x0, x1, *r) if k > 0 else R(m(x1), m(x0), *r)
SIDES = (("L", 1), ("R", -1))
# ---- wings and side plates come off first
cut("all", "WingR", ("shell", (-1.0, -0.1, -1.0, -0.15, 0.3, 1.0)))
cut("all", "Leg_R_ThighSide", ("shell", (-0.45, -0.2, -0.55, -0.22, 0.4, 0.0)))
cut("all", "WingL", R(0.20, B, -B, B, 0.695, B))
cut("all", "+WingL", R(0.402, B, -B, B, 0.36, 0.695))
cut("all", "+WingL", R(0.44, B, -B, B, 0.27, 0.36))
cut("all", "+WingL", side([(-0.035, 0.36), (0.004, 0.27), (B, 0.27), (B, 0.36)], 0.402, 0.44))
cut("all", "+WingL", R(0.46, B, -B, B, -B, 0.27))
cut("all", "+WingL", side([(0.003, 0.695), (0.004, 0.565), (-0.016, 0.545), (-0.016, 0.505), (0.003, 0.48), (0.006, 0.36), (0.013, 0.31), (0.013, 0.27), (B, 0.27), (B, 0.695)], 0.135, 0.402))
cut("all", "+WingL", side([(0.013, 0.27), (0.020, 0.24), (0.020, 0.20), (0.012, 0.15), (B, 0.15), (B, 0.27)], 0.365, 0.46))
cut("all", "+WingL", R(0.412, 0.46, 0.0, B, -B, 0.235))
P = "Leg_L_ThighSide"; far = [(0.5, 0.5), (0.5, -0.3)]
for i, (z0, z1, line) in enumerate((
        (-0.12, -0.045, [(.24, -.3), (.24, -.15), (.215, -.03), (.2, .02), (.19, .12), (.19, .5)]),
        (-0.16, -0.12, [(.255, -.3), (.252, -.15), (.235, -.04), (.2, .02), (.18, .13), (.18, .5)]),
        (-0.20, -0.16, [(.275, -.3), (.272, -.12), (.255, -.03), (.21, .03), (.18, .14), (.18, .5)]),
        (-0.245, -0.20, [(.282, -.3), (.28, -.1), (.262, -.02), (.225, .05), (.19, .17), (.19, .5)]),
        (-0.295, -0.245, [(.31, -.3), (.308, -.08), (.298, 0), (.262, .06), (.21, .2), (.21, .5)]),
        (-0.35, -0.295, [(.325, -.3), (.32, -.08), (.315, .03), (.27, .075), (.2, .17), (.2, .5)]),
        (-0.55, -0.35, [(.5, .08), (.35, .08), (.3, .09), (.22, .13), (.2, .3), (.2, .5)]))):
    cut("all", ("+" if i else "") + P, top(line + (far if i < 6 else far[:1]), z0, z1))
# ---- wings: strut, main blade, then whole feathers cut across their necks (front-view outlines in a 900 px drawing of the left wing)
def lw(p): return (0.512 + (p[0] - 450) * 0.0018689, 0.142 - (p[1] - 450) * 0.0018689)
_L = [(334, 105), (354, 265), (321, 17), (425, 33), (625, 303), (634, 433), (649, 622), (606, 880), (466, 699), (510, 491), (420, 267), (594, 165)]
_R = [(549, 105), (570, 260), (570, 18), (466, 49), (280, 321), (266, 459), (265, 636), (276, 880), (420, 700), (402, 499), (481, 276), (373, 182)]
def _solve(rows, rhs):
    n = 3; A = [[sum(r[i] * r[j] for r in rows) for j in range(n)] + [sum(r[i] * v for r, v in zip(rows, rhs))] for i in range(n)]
    for i in range(n):
        p = A[i][i]; A[i] = [v / p for v in A[i]]
        for j in range(n):
            if j != i: q = A[j][i]; A[j] = [a - q * b for a, b in zip(A[j], A[i])]
    return [A[i][n] for i in range(n)]
_rows = [(x, y, 1.0) for x, y in _L]; _ax, _ay = _solve(_rows, [p[0] for p in _R]), _solve(_rows, [p[1] for p in _R])     # least-squares map left drawing -> right drawing
def rw(p):
    x, y = (sum(a * b for a, b in zip(k, (p[0], p[1], 1.0))) for k in (_ax, _ay)); return (-0.537 + (x - 450) * 0.0018489, 0.12 - (y - 450) * 0.0018489)
FEATHERS = {
    "F7": [(501, 497), (538, 484), (545, 500), (557, 525), (577, 595), (640, 910), (580, 910), (505, 640)],
    "F6": [(420, 487), (500, 505), (500, 600), (485, 730), (445, 730), (418, 600)],
    "F5": [(571, 517), (580, 398), (600, 415), (670, 600), (660, 640), (630, 640)],
    "F4": [(541, 368), (582, 328), (600, 340), (650, 430), (642, 450), (625, 445)],
    "F3": [(530, 245), (531, 168), (550, 168), (640, 295), (632, 315), (612, 312)],
    "Root": [(344, 40), (361, 78), (364, 108), (352, 128), (343, 137), (351, 165), (378, 174), (378, 235), (388, 262), (384, 300), (381, 345), (360, 420), (200, 420), (200, 62), (320, 62)]}
for S, k in SIDES:
    for f, pts in FEATHERS.items(): cut("Wing" + S, "Wing_%s_%s" % (S, f), front([(lw if k > 0 else rw)(p) for p in pts]))
    rename("Wing" + S, "Wing_%s_F1" % S)
    # the outer feathers are open V-shaped shells: both sides of their cut are closed with a solid wall that also carries the pin
    for f in ("F3", "F4", "F5"): PLUGS.append(("Wing_%s_%s" % (S, f), "Wing_%s_F1" % S) + tuple((lw if k > 0 else rw)(p) for p in FEATHERS[f][:2]))
# ---- rear skirts, thighs up to the ball joint, lower legs
for S, k in SIDES:
    p = "Leg_" + S; sk = "Skirt_Rear_" + S
    cut("all", sk, box(k, MID, 0.30, 0.004, B, -0.0005, 0.165))
    cut("all", "+" + sk, side([(0.004, -0.0005), (0.02, -0.045), (B, -0.045), (B, -0.0005)], *((MID, 0.30) if k > 0 else (m(0.30), MID))))
    cut("all", "+" + sk, box(k, MID, 0.145, 0.075, B, -0.30, -0.045))
    def tp(pts): return pts if k > 0 else [(m(x), y) for x, y in pts]
    cut("all", p, box(k, MID, B, -B, B, -B, -0.10))
    cut("all", "+" + p, top(tp([(-.003, -.24), (.225, -.24), (.225, .012), (-.003, .012)]), -0.10, 0.045))
    cut("all", "+" + p, top(tp([(.005, -.15), (.03, -.198), (.18, -.198), (.205, -.15), (.205, -.02), (.16, .003), (.03, .003), (.006, -.05)]), 0.045, 0.08))
    cut("all", "+" + p, top(tp([(.008, -.15), (.03, -.188), (.17, -.188), (.197, -.15), (.197, -.02), (.15, .003), (.03, .003), (.010, -.05)]), 0.08, 0.135))
    cut(p, p + "_Toe", R(-B, B, -B, -0.20, -B, -0.84))
    cut(p, p + "_Heel", R(-B, B, 0.02, B, -B, -0.78))
    cut(p, p + "_Foot", R(-B, B, -B, B, -B, -0.84))
    cut(p, p + "_Calf", R(-B, B, -B, B, -0.84, -0.70))
    cut(p, p + "_ShinFront", R(-B, B, -B, -0.10, -0.70, -0.52))
    cut(p, p + "_Shin", R(-B, B, -B, B, -0.70, -0.52))
    cut(p, p + "_Knee", R(-B, B, -B, 0.09, -0.52, -0.40))
    rename(p, p + "_Thigh")
# ---- arms (the left one hangs closer to the body than the right one)
ARM = {"L": [(.145, .72), (.145, .70), (.1163, .60), (.1163, .50), (.145, .46), (.145, .40), (.19, .30), (.20, .24), (.235, .18), (.265, .12), (.28, .03), (.288, -.03), (.288, -.075), (B, -.075), (B, .72)],
       "R": [(-.26, .75), (-.22, .70), (-.178, .60), (-.178, .56), (-.185, .50), (-.195, .46), (-.195, .40), (-.25, .30), (-.26, .24), (-.29, .18), (-.325, .12), (-.336, .09), (-.342, 0), (-.346, -.075), (-B, -.075), (-B, .75)]}
for S, k in SIDES:
    a = "Arm_" + S; s = "Shoulder_" + S
    cut("all", a, front(ARM[S]))
    cut(a, a + "_Hand", R(*((-B, 0.397) if k > 0 else (-0.463, B)), -B, B, -B, 0.062))
    cut(a, a + "_Guard", R(-B, B, -B, B, -B, 0.26))
    cut(a, "+" + a + "_Guard", R(*((0.325, B) if k > 0 else (-B, -0.372)), -B, 0.02, 0.26, 0.40))         # the shield rises past the elbow
    cut(a, a + "_Forearm", R(-B, B, -B, B, 0.26, 0.325))
    cut(a, a + "_Elbow", R(-B, B, -B, B, 0.325, 0.40))
    cut(a, a + "_Upper", R(-B, B, -B, B, 0.40, 0.50))
    cut(a, s + "_Gold", R(*((0.275, B) if k > 0 else (-B, -0.32)), -B, B, 0.50, B))
    rename(a, s + "_Pad")
# ---- head: the fin comes off as left pair, right pair and centre
FIN = [(-0.3, 0.65), (-0.178, 0.65), (-0.15, 0.69), (-0.15, 0.80), (-0.3, 0.80)]
for S, k in SIDES:
    b = "Head_Blade_" + S; e = -0.012 if k > 0 else -0.004                   # the centre spike leans right: keep clear of it
    def xr(x0): return (x0, B) if k > 0 else (-B, m(x0))
    cut("all", b, side(FIN, *xr(e)))
    cut("all", "+" + b, box(k, 0.022, B, -B, -0.128, 0.688, 0.735))
    cut("all", "+" + b, box(k, 0.014, B, -B, -0.128, 0.735, 0.765))
    cut("all", "+" + b, box(k, 0.014, B, -B, B, 0.765, B))
    cut("all", "+" + b, front([(x if k > 0 else m(x), z) for x, z in ((.06, .69), (.058, .705), (.048, .715), (.042, .73), (.04, .766), (.4, .766), (.4, .69))]))
cut("all", "Head_Crest", side(FIN, -0.08, 0.02))
cut("all", "+Head_Crest", R(-0.08, -0.036, -B, B, 0.79, B))
cut("all", "Neck", R(-0.075, 0.012, -0.1235, 0.01, 0.593, 0.638))
cut("all", "Face", R(-0.122, 0.07, -B, -0.112, 0.585, 0.72))
cut("all", "Helmet", R(-0.122, 0.07, -B, 0.05, 0.595, B))
# ---- trunk
cut("all", "Backpack", R(-B, B, 0.0483, B, 0.3863, B))
cut("all", "Chest_Front", R(-B, B, -B, -0.1017, 0.3857, B))
cut("all", "Chest_Back", R(-B, B, -B, B, 0.385, B))
cut("all", "Abdomen", R(-B, B, -B, B, 0.30, 0.385))
cut("all", "Skirt_Front_C", R(-0.20, 0.14, -B, -0.197, -0.10, 0.25))
for S, k in SIDES:
    cut("all", "Skirt_Front_" + S, box(k, 0.145, B, -B, B, 0.135, 0.31))
    cut("all", "+Skirt_Front_" + S, box(k, 0.03, B, -B, B, -0.2, 0.135))
cut("all", "Skirt_Rear_C", R(-0.21, 0.15, -0.012, B, 0.165, 0.31))
cut("all", "Waist", R(-B, B, -B, B, 0.20, 0.31))
rename("all", "Hips")
TREE = {"Chest_Back": ("Chassis", None), "Chest_Front": ("Chassis", "Chest_Back"), "Backpack": ("Chassis", "Chest_Back"), "Abdomen": ("Chassis", "Chest_Back"), "Waist": ("Chassis", "Abdomen"), "Hips": ("Chassis", "Waist"),
        "Neck": ("Head", "Chest_Back"), "Helmet": ("Head", "Neck"), "Face": ("Head", "Helmet"), "Head_Crest": ("Head", "Helmet"), "Head_Blade_L": ("Head", "Helmet"), "Head_Blade_R": ("Head", "Helmet"),
        "Skirt_Front_C": ("Skirt", "Waist"), "Skirt_Front_L": ("Skirt", "Waist"), "Skirt_Front_R": ("Skirt", "Waist"), "Skirt_Rear_C": ("Skirt", "Waist"), "Skirt_Rear_L": ("Skirt", "Skirt_Rear_C"), "Skirt_Rear_R": ("Skirt", "Skirt_Rear_C")}
for S, k in SIDES:
    a = "Arm_" + S; s = "Shoulder_" + S; q = "Leg_" + S; w = "Wing_" + S
    for c, p in ((s + "_Pad", "Chest_Back"), (s + "_Gold", s + "_Pad"), (a + "_Upper", s + "_Pad"), (a + "_Elbow", a + "_Upper"), (a + "_Forearm", a + "_Elbow"), (a + "_Guard", a + "_Forearm"), (a + "_Hand", a + "_Guard")): TREE[c] = ("Arm " + S, p)
    for c, p in (("_Thigh", "Hips"), ("_ThighSide", q + "_Thigh"), ("_Knee", q + "_Thigh"), ("_Shin", q + "_Knee"), ("_ShinFront", q + "_Shin"), ("_Calf", q + "_Shin"), ("_Foot", q + "_Calf"), ("_Toe", q + "_Foot"), ("_Heel", q + "_Calf")): TREE[q + c] = ("Leg " + S, p)
    TREE[w + "_Root"] = ("Wing " + S, "Backpack"); TREE[w + "_F1"] = ("Wing " + S, w + "_Root")
    for i in range(3, 8): TREE[w + "_F%d" % i] = ("Wing " + S, w + "_F1")
