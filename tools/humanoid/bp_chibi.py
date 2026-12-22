"""Shared simple blueprint for the chibi kits (about 20 pieces).  Blender coordinates: +z up, front at -y, +x is the figure's LEFT.
Per kit only the levels in P differ: bp_chibi_phantom.py, bp_chibi_eclipse.py."""
B = 9.0
def R(x0, x1, y0, y1, z0, z1): return ("x", [(y0, z0), (y1, z0), (y1, z1), (y0, z1)], x0, x1)
def make(P):
    ops = []; cut = lambda s, n, c: ops.append((s, n, c))
    for S, k in (("L", 1), ("R", -1)):
        lr = (lambda a, b: (a, b)) if k > 0 else (lambda a, b: (-b, -a))
        cut("all", "Leg_%s_Foot" % S, R(*lr(0.0, P["LX"]), -B, B, -B, P["ZF"]))
        cut("all", "Leg_%s_Shin" % S, R(*lr(0.0, P["LX"]), -B, B, P["ZF"], P["ZS"]))
        cut("all", "Leg_%s_Thigh" % S, R(*lr(0.0, P["LX"]), -B, B, P["ZS"], P["ZL"]))
    cut("all", "Head_Back", R(-P["HX"], P["HX"], P["HY"], B, P["HZ"], B))
    cut("all", "Helmet", R(-P["HX"], P["HX"], -B, B, P["ZH"], B))
    cut("all", "Face", R(-P["HX"], P["HX"], -B, B, P["HZ"], P["ZH"]))
    for S, k in (("L", 1), ("R", -1)):
        lr = (lambda a, b: (a, b)) if k > 0 else (lambda a, b: (-b, -a))
        cut("all", "Arm_%s_Hand" % S, R(*lr(P["AX"], B), -B, B, -B, P["ZA1"]))
        cut("all", "Arm_%s_Forearm" % S, R(*lr(P["AX"], B), -B, B, P["ZA1"], P["ZA2"]))
        cut("all", "Arm_%s_Upper" % S, R(*lr(P["AX"], B), -B, B, P["ZA2"], B))
    cut("all", "Backpack", R(-B, B, P["BY"], B, P["ZB"], B))
    cut("all", "Chest", R(-B, B, -B, B, P["ZC"], B))
    cut("all", "Waist", R(-B, B, -B, B, P["ZW"], P["ZC"]))
    ops.append(("all", "Hips", None))
    tree = {"Hips": ("Chassis", None), "Waist": ("Chassis", "Hips"), "Chest": ("Chassis", "Waist"), "Backpack": ("Chassis", "Chest"),
            "Face": ("Head", "Chest"), "Helmet": ("Head", "Face"), "Head_Back": ("Head", P.get("HBP", "Helmet"))}
    for S in "LR":
        tree.update({"Arm_%s_Upper" % S: ("Arm " + S, "Chest"), "Arm_%s_Forearm" % S: ("Arm " + S, "Arm_%s_Upper" % S), "Arm_%s_Hand" % S: ("Arm " + S, "Arm_%s_Forearm" % S),
                     "Leg_%s_Thigh" % S: ("Leg " + S, "Hips"), "Leg_%s_Shin" % S: ("Leg " + S, "Leg_%s_Thigh" % S), "Leg_%s_Foot" % S: ("Leg " + S, "Leg_%s_Shin" % S)})
    force = {"Waist": "Hips", "Chest": "Waist", "Face": "Chest", "Helmet": "Face", "Head_Back": P.get("HBP", "Helmet")}
    for S in "LR": force.update({"Leg_%s_Thigh" % S: "Hips", "Arm_%s_Upper" % S: "Chest"})
    return dict(OPS=ops, TREE=tree, TRIM=[], AUTO=True, FORCE=force)
