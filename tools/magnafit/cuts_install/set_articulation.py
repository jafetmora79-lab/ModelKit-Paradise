"""python -I set_articulation.py <kit_id> : re-assign the joint part lists of a humanoid kit to its planar-cut pieces (pivots, axes and limits stay)
in tools/mecha/kits/<id>_articulation.json and in scripts/articulation_data.gd."""
import sys, os, json, re
kit = sys.argv[1]; ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
kd = json.loads(re.search(r'JSON_TEXT := """(.*)"""', open(os.path.join(ROOT, "scripts", f"{kit}_kitdata.gd")).read(), re.S).group(1)); parts = list(kd["numbers"])
RULES = [("waist", r"^Torso_Chest"), ("h_neck", r"^Head"), ("h_shoulder", r"^Arm_[LR]_(Shoulder|UpperArm)"), ("h_elbow", r"^Arm_[LR]_Forearm"), ("wrist", r"^Arm_[LR]_Hand"),
         ("h_hip", r"^Leg_[LR]_Thigh"), ("h_knee", r"^Leg_[LR]_(Knee|Shin)"), ("h_ankle", r"^Leg_[LR]_(Ankle|Foot)")]
def update(j):
    used = set()
    for jt in j["joints"]:
        rx = next(r for k, r in RULES if k == jt["kind"]); side = jt["id"].split(" ")[1][0] if jt["id"].startswith(("Arm", "Leg")) else None
        jt["parts"] = [p for p in parts if re.search(rx, p) and (side is None or p.split("_")[1] == side)]; used |= set(jt["parts"])
    j["body"] = [p for p in parts if p not in used]; assert all(j["joints"][i]["parts"] for i in range(len(j["joints"]))), [x["id"] for x in j["joints"] if not x["parts"]]
    return j
pj = os.path.join(ROOT, "tools", "mecha", "kits", f"{kit}_articulation.json"); j = update(json.load(open(pj))); json.dump(j, open(pj, "w"), indent=1)
pg = os.path.join(ROOT, "scripts", "articulation_data.gd"); t = open(pg).read(); m = re.search(r'JSON_TEXT := """(.*)"""', t, re.S); D = json.loads(m.group(1)); D[kit] = j
open(pg, "w").write(t[:m.start(1)] + json.dumps(D, separators=(",", ":")) + t[m.end(1):]); print("articulation", kit, {x["id"]: len(x["parts"]) for x in j["joints"][:8]}, "body", j["body"])
