"""Regenerate scripts/articulation_data.gd entries for the given kits only (every other kit stays byte-identical).
python -I regen_articulation.py <dump.json> <kit> [kit ...]     (dump from tools/articulation/dump_parts.gd -- kit ...)"""
import sys, os, json
REPO = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".."))
sys.path.insert(0, os.path.join(REPO, "tools", "articulation"))
import gen_articulation as G, calibrate
dump = json.load(open(sys.argv[1])); kits = sys.argv[2:]
p = os.path.join(REPO, "scripts", "articulation_data.gd"); src = open(p, encoding="utf-8").read()
head, rest = src.split('JSON_TEXT := """', 1); body, tail = rest.rsplit('"""', 1); data = json.loads(body)
def counts(out):
    c = {}
    for j in out["joints"]: c.setdefault(j["module"], 0); c[j["module"]] += 1
    return c
def symmetric_build(k):
    for _ in range(4):
        out = G.build(k, dump[k]); c = counts(out); changed = False
        for m, n in c.items():
            if m.endswith(" L") and m[:-2] + " R" in c and c[m[:-2] + " R"] != n or m.endswith(" R") and m[:-2] + " L" in c and c[m[:-2] + " L"] != n:
                stem = m[:-2]; both = min(n, c.get(stem + " L" if m.endswith(" R") else stem + " R", n))
                if G.FORCE.get((k, stem)) != both: G.FORCE[(k, stem)] = both; changed = True
        if not changed: break
    return out
for k in kits:
    out = symmetric_build(k); pts = calibrate.load_points(os.path.join(REPO, "assets", "kits", k, k + "_blockout.glb"))
    calibrate.calibrate(k, out["joints"], pts, out["body"], verbose=False); data[k] = out
    print(k, len(out["joints"]), "joints,", len(out["body"]), "body parts")
open(p, "w", encoding="utf-8", newline="\n").write(head + 'JSON_TEXT := """' + json.dumps(data, separators=(",", ":")) + '"""' + tail)
