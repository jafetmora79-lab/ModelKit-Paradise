"""python -I mk_samples.py <conndir> : synthetic pilot.json/connectors.json (6 sample joints) for render_pilot.py; keeps planes.json."""
import json, sys, os
d = sys.argv[1]; A = json.load(open(os.path.join(d, "connectors_applied.json")))["applied"]
if not os.path.exists(os.path.join(d, "planes.json")): os.replace(os.path.join(d, "connectors.json"), os.path.join(d, "planes.json"))
want = [a for a in A if any(k in a["plus_piece"] + a["minus_piece"] for k in ("Chest_A", "Knee", "Hand", "Head_Head", "Ankle"))]
seen = set(); sel = []
for a in want:
    k = a["plus_piece"].split("_")[0] + a["plus_piece"].split("_")[1][:1] + a["minus_piece"][-6:]
    if len(sel) < 6 and (a["plus_piece"], a["minus_piece"]) not in seen: sel.append(a); seen.add((a["plus_piece"], a["minus_piece"]))
json.dump([dict(pair=[a["plus_piece"], a["minus_piece"]], clearance=a["clearance"], peg_radius=a["peg_radius"], peg_length=a["peg_length"]) for a in sel], open(os.path.join(d, "pilot.json"), "w"))
json.dump([dict(pieces=[a["plus_piece"], a["minus_piece"]], plane_normal=[-x for x in a["direction_into_minus_piece"]], mount_point=a["mount_point"]) for a in sel], open(os.path.join(d, "connectors.json"), "w"))
print("SAMPLES", len(sel))
