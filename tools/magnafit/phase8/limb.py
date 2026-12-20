"""Per-limb configuration for the shared limb generators (arm approved in Phase 8C = reference). LIMB env var: arm_l (default), arm_r, leg_l, leg_r.
Right limbs are mirrored into left-hand space for the pipeline and mirrored back at export, so every generator is written once."""
import os, numpy as np
LIMB = os.environ.get("LIMB", "arm_l")
def _n(v): v = np.array(v, float); return v / np.linalg.norm(v)
ARM = dict(AX=_n((0.30, -0.10, -0.67)), cuts=[0.205, 0.285, 0.328, 0.555, 0.645], kind="arm",
           ren={"Arm_L_Shoulder_Assembly": "{P}_Shoulder", "Arm_L_UpperArm_Core": "{P}_UpperArm_Core", "Arm_L_Elbow_Joint": "{P}_Elbow_Joint", "Arm_L_Forearm_Core": "{P}_Forearm_Core",
                "Arm_L_UPPER_PURPLE": "{P}_UPPER_PURPLE", "Arm_L_UPPER_GOLD": "{P}_UPPER_GOLD", "Arm_L_FOREARM_WHITE": "{P}_FOREARM_WHITE", "Arm_L_FOREARM_PURPLE": "{P}_FOREARM_PURPLE",
                "Arm_L_CUFF": "{P}_CUFF", "Arm_L_Hand": "{P}_Hand"})
LEG = dict(AX=_n((0.131, 0.065, -0.989)), cuts=[0.14, 0.40, 0.60, 0.86, 1.02], kind="leg",
           ren={"Arm_L_Shoulder_Assembly": "{P}_Hip_Cap", "Arm_L_UpperArm_Core": "{P}_Thigh_Core", "Arm_L_Elbow_Joint": "{P}_Knee_Joint", "Arm_L_Forearm_Core": "{P}_Shin_Core",
                "Arm_L_UPPER_PURPLE": "{P}_THIGH_PURPLE", "Arm_L_UPPER_GOLD": "{P}_THIGH_LIGHT", "Arm_L_FOREARM_WHITE": "{P}_SHIN_LIGHT", "Arm_L_FOREARM_PURPLE": "{P}_SHIN_PURPLE",
                "Arm_L_CUFF": "{P}_ANKLE_RING", "Arm_L_Hand": "{P}_Foot"})
BODY = dict(AX=_n((0, 0, -1)), kind="body", ren={})
CFG = {"torso": dict(BODY, label=2, mirror=False, P="Torso", cuts=[0.28, 0.48]), "head": dict(BODY, label=3, mirror=False, P="Head", cuts=[0.23]),
       "arm_l": dict(ARM, label=0, mirror=False, P="Arm_L"), "arm_r": dict(ARM, label=1, mirror=True, P="Arm_R"),
       "leg_l": dict(LEG, label=4, mirror=False, P="Leg_L"), "leg_r": dict(LEG, label=5, mirror=True, P="Leg_R")}
for _k in ("arm_r", "leg_r"): CFG[_k]["src"] = _k.replace("_r", "_l")
CFG["leg_l"]["hinge_k"] = 0.6; CFG["leg_r"]["hinge_k"] = 0.6; CFG["leg_l"]["ring_shell"] = True; CFG["leg_r"]["ring_shell"] = True; CFG["leg_l"]["stem"] = 0.2; CFG["leg_r"]["stem"] = 0.2
C = CFG[LIMB]; AX = C["AX"]; CUTS = C["cuts"]; MIRROR = C["mirror"]; LABEL = C["label"]
DIR = "build/p8" if LIMB == "arm_l" else f"build/p8/{LIMB}"
os.makedirs(DIR, exist_ok=True)
def rename(n):
    if n in C["ren"]: return C["ren"][n].format(P=C["P"])
    for k in sorted(C["ren"], key=len, reverse=True):
        if n.startswith(k): return C["ren"][k].format(P=C["P"]) + n[len(k):]
    return n
def cen_m(cen): c = np.array(cen, float); c[:, 0] *= -1 if MIRROR else 1; return c
def mirror_bm(bm):
    import bmesh
    if MIRROR:
        for v in bm.verts: v.co.x = -v.co.x
        bmesh.ops.reverse_faces(bm, faces=list(bm.faces))

def dir_of(limb): return "build/p8" if limb == "arm_l" else f"build/p8/{limb}"
def plate_ids(names, centers):
    """class indices that are armour (not dark mechanics). arm limbs keep the frozen Phase 8C rule; legs use hue/value of the class centre."""
    if C["kind"] == "arm": return {3, 4, 5, 6}
    out = set()
    for i, (n, c) in enumerate(zip(names, centers)):
        n = str(n); r, g, b = [float(x) for x in c]
        if n not in ("black", "grey") or max(r, g, b) > 0.6 or (r - g) > 0.08: out.add(i)
    return out
