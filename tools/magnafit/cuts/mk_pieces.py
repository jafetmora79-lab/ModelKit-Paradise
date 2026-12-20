"""python -I mk_pieces.py <fulldir>  -> <fulldir>/render/pieces.json (install graph: req/host/group)."""
import json, sys, os
d = sys.argv[1]; R = json.load(open(os.path.join(d, "report.json"))); order = R["order"]; par = R["report"]["pieces"]; S = set(order)
def expand(n):
    if n == "root": return []
    out = [x for x in (n, n + "_A", n + "_B") if x in S]
    if not out and n.endswith("_A") and n[:-2] + "_B" in S: out = [n, n[:-2] + "_B"]
    if not out and n.endswith("_B") and n[:-2] + "_A" in S: out = [n[:-2] + "_A", n]
    return out
P = {}
for n in order:
    req = [x for x in expand(par[n]["parent"]) if x != n]
    P[n] = dict(host=req[:1], req=req, group=n.split("_")[0] if n.startswith(("Torso", "Head")) else "_".join(n.split("_")[:2]))
for n in order:
    if n.endswith("_B") and n[:-2] + "_A" in S and n[:-2] + "_A" not in P[n]["req"]: P[n]["req"].append(n[:-2] + "_A")
os.makedirs(os.path.join(d, "render"), exist_ok=True); json.dump(P, open(os.path.join(d, "render", "pieces.json"), "w"), indent=1)
print("PIECES", len(P), "roots", [k for k, v in P.items() if not v["req"]])
