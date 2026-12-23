"""Shared blueprint for the chibi kits (19 pieces), cut at the sculpted joints: shoulder axle, elbow cylinder, wrist, neck, waist, hip,
knee and ankle, so every piece can turn.  Blender coordinates: +z up, front at -y, +x is the figure's LEFT; left-side numbers, mirrored for the right.
Per kit only the lines in P differ: bp_chibi_phantom.py, bp_chibi_eclipse.py."""
B = 9.0
def make(P):
    ops = []; cut = lambda s, n, c: ops.append((s, n, c))
    side = lambda pts, k: ("x", pts, *((0.0, B) if k > 0 else (-B, 0.0)))                       # seen from the side: (y, z)
    front = lambda pts, k, y0=-B, y1=B: ("y", [(k * x, z) for x, z in pts], y0, y1)             # seen from the front: (x, z)
    for S, k in (("L", 1), ("R", -1)):
        A, L = "Arm_%s_" % S, "Leg_%s_" % S
        cut("all", A + "Forearm", front(P["FOREARM"], k, -B, P["FY"]))
        cut(A + "Forearm", A + "Hand", ("plane", (0, P["WRIST"][0], -1), -P["WRIST"][1]))       # below z = WRIST[1] + WRIST[0] * y
        cut("all", A + "Upper", front(P["UPPER"], k))
        cut("all", L + "Shin", front([(P["LX"], -B), (P["LX"], P["KNEE"][0][1]), (B, P["KNEE"][0][1]), (B, -B)], k))
        cut(L + "Shin", "+all", side(P["KNEE"] + [(B, B), (-B, B)], k))
        cut(L + "Shin", L + "Foot", side([(-B, -B), (B, -B), (B, P["ZF"]), (-B, P["ZF"])], k))
        cut("all", L + "Thigh", front(P["THIGH"], k))
        if "FLAP" in P: cut(L + "Thigh", "+all", side(P["FLAP"], k))                            # the rear skirt stays on the hips
    head = lambda z0, z1, y0=-B: ("x", [(y0, z0), (B, z0), (B, z1), (y0, z1)], -B, B)
    cut("all", "Face", ("x", P["NECK"] + [(B, B), (-B, B)], -B, B))
    cut("Face", "Head_Back", head(-B, B, P["HY"])); cut("Face", "Helmet", head(P["ZH"], B))
    cut("all", "Backpack", head(P["ZB"], B, P["BY"]))
    cut("all", "Chest", head(P["ZC"], B)); cut("all", "Waist", head(P["ZW"], P["ZC"]))
    if "TONGUE" in P: cut("all", "+Waist", front(P["TONGUE"], 1, -B, P["TY"]))
    ops.append(("all", "Hips", None))
    tree = {"Hips": ("Chassis", None), "Waist": ("Chassis", "Hips"), "Chest": ("Chassis", "Waist"), "Backpack": ("Chassis", "Chest"),
            "Face": ("Head", "Chest"), "Helmet": ("Head", "Face"), "Head_Back": ("Head", P.get("HBP", "Helmet"))}
    for S in "LR":
        tree.update({"Arm_%s_Upper" % S: ("Arm " + S, "Chest"), "Arm_%s_Forearm" % S: ("Arm " + S, "Arm_%s_Upper" % S), "Arm_%s_Hand" % S: ("Arm " + S, "Arm_%s_Forearm" % S),
                     "Leg_%s_Thigh" % S: ("Leg " + S, "Hips"), "Leg_%s_Shin" % S: ("Leg " + S, "Leg_%s_Thigh" % S), "Leg_%s_Foot" % S: ("Leg " + S, "Leg_%s_Shin" % S)})
    return dict(OPS=ops, TREE=tree, TRIM=[], AUTO=True, FORCE={n: p for n, (m, p) in tree.items() if p})
