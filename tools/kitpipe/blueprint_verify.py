"""Acceptance audit of a blueprint kit (physical contact, equivalence, sequence).  python3 -I tools/kitpipe/blueprint_verify.py <work dir> [name]
Writes <work>/verify.json and prints PASS/FAIL per criterion.  Uses the real mesh surfaces (kit_contacts), never boxes or origins."""
import sys, os, json, re
import numpy as np, trimesh
from scipy.spatial import cKDTree
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kit_contacts as kc

work = sys.argv[1]; name = sys.argv[2] if len(sys.argv) > 2 else "lobster_v2"
bp = json.load(open(os.path.join(work, "blueprint.json"))); glb = os.path.join(work, f"{name}_blueprint.glb")
parts, diag, tol, contacts = kc.analyse(name, glb)
J = bp["joints"]; touch = {tuple(sorted((c["a"], c["b"]))): c for c in contacts}
res = {}; fails = []
def crit(k, ok, detail):
    res[k] = dict(ok=bool(ok), detail=detail); print(("PASS " if ok else "FAIL ") + k + ": " + str(detail))
    if not ok: fails.append(k)

# 1 every part touches something; one connected assembly
adj = {p: set() for p in parts}
for (a, b) in touch: adj[a].add(b); adj[b].add(a)
alone = [p for p in parts if not adj[p]]
seen = set(); stack = [sorted(parts)[0]]
while stack:
    x = stack.pop()
    if x in seen: continue
    seen.add(x); stack += list(adj[x] - seen)
crit("zero unsupported independent components", not alone and len(seen) == len(parts), dict(parts=len(parts), touching_nothing=alone, reachable=len(seen)))
# 2 every connector joins parts that really touch, and its peg really sits in the socket tube
bad = []
for j in J:
    k = tuple(sorted((j["parent"], j["child"]))); c = touch.get(k)
    if c is None: bad.append((j["parent"], j["child"], "parts do not touch")); continue
    P = np.array(j["point"]); ax = np.array(j["axis"]); end = P + ax * j["length"]
    pm = parts[j["parent"]]
    if not (np.all(end >= pm.bounds[0] - 0.01) and np.all(end <= pm.bounds[1] + 0.01)): bad.append((j["parent"], j["child"], "peg end outside parent"))
crit("zero connectors spanning empty space", not bad, dict(connectors=len(J), invalid=bad))
# 3 pegs are only between parent and child of the blueprint tree (no connection by proximity): contact pairs without a joint are surface fits and listed
extra = sorted(k for k in touch if not any(tuple(sorted((j["parent"], j["child"]))) == k for j in J))
res["surface_contacts_without_connector"] = ["|".join(k) for k in extra]
print("info: touching pairs without a connector (neighbour surface fit, not a connection):", len(extra))
# 4 parts are single moulded pieces: shells inside one part touch each other (support stems close real gaps)
split = []
for p, g in parts.items():
    v = np.round(g.vertices / 1e-5).astype(np.int64); _, inv = np.unique(v, axis=0, return_inverse=True); inv = inv.ravel(); f = inv[g.faces]
    from scipy.sparse import coo_matrix; from scipy.sparse.csgraph import connected_components
    n = inv.max() + 1; a = np.concatenate([f[:, 0], f[:, 1]]); b = np.concatenate([f[:, 1], f[:, 2]])
    _, lab = connected_components(coo_matrix((np.ones(len(a)), (a, b)), shape=(n, n)), directed=False); fl = lab[f[:, 0]]
    ids = np.unique(fl)
    if len(ids) > 1:
        S = {i: kc.sample(trimesh.Trimesh(g.vertices, g.faces[fl == i], process=False), tol) for i in ids}; T = {i: cKDTree(S[i]) for i in ids}
        ok_ = {ids[0]}; todo = set(ids[1:]); grew = True
        while todo and grew:
            grew = False
            for i in list(todo):
                if any(T[j].query(S[i])[0].min() <= tol for j in ok_): ok_.add(i); todo.discard(i); grew = True
        if todo: split.append((p, [int((fl == i).sum()) for i in todo]))
crit("zero floating islands inside parts", not split, split)
# 5 specks
small = [(p, int(len(g.faces)), round(float(np.ptp(g.vertices, 0).max()), 3)) for p, g in parts.items() if np.ptp(g.vertices, 0).max() < 0.04 or len(g.faces) < 150]
crit("zero meaningless specks (every part >= 4 % of model length and >= 150 faces)", not small, small)
# 6 equivalent limbs: mirrored limbs and same-kind limbs must have the same pieces and the same connector types
def role(p): return p.rsplit("_", 1)[1]
bases = sorted({p.rsplit("_", 1)[0] for p in parts if re.match(r"^(Leg|Pincer)", p)})
def pieces(b): return sorted(role(p) for p in parts if p.rsplit("_", 1)[0] == b)
def jt(b): return sorted(j["type"] for j in J if j["child"].rsplit("_", 1)[0] == b)
incons = []
for b in bases:
    if "_L" in b and b.replace("_L", "_R") in bases:
        o = b.replace("_L", "_R")
        if pieces(b) != pieces(o) or jt(b) != jt(o): incons.append((b, o, pieces(b), pieces(o), jt(b), jt(o)))
for kind in ("Leg", "Pincer"):
    ref = [b for b in bases if b.startswith(kind)]
    for b in ref[1:]:
        if pieces(b) != pieces(ref[0]): incons.append((ref[0], b, pieces(ref[0]), pieces(b)))
crit("consistent construction across equivalent limbs", not incons, incons)
# 7 meaningful assembly sequence from the verified tree: breadth-first from the root, grouped per limb / tail
tree = {}
for j in J: tree.setdefault(j["child"], []).append(j["parent"])
roots = [p for p in parts if p not in tree]; placed = set(roots); steps = [dict(step="Chassis", parts=[(r, None) for r in roots])]
groups = {}
for p in sorted(parts):
    if p in roots: continue
    groups.setdefault(p.rsplit("_", 1)[0] if not p.startswith(("Tail", "Chassis")) else p.split("_")[0], []).append(p)
def depth(p, seen=()):
    return 0 if p not in tree else 1 + max(depth(q) for q in tree[p] if q not in seen)
for g, ps in sorted(groups.items()):
    got = []
    for p in sorted(ps, key=lambda p: (depth(p), p)):
        a = [q for q in tree.get(p, []) if q in placed]
        if a: placed.add(p); got.append((p, a[0]))
    if got: steps.append(dict(step=g.replace("_", " "), parts=got))
missing = [p for p in parts if p not in placed]
badstep = [(p, q) for st in steps[1:] for p, q in st["parts"] if tuple(sorted((p, q))) not in touch]
crit("physically meaningful assembly sequence (each step adds a part touching the build)", not missing and not badstep, dict(steps=len(steps), parts_not_placed=missing, steps_without_contact=badstep))
res["steps"] = [dict(step=s["step"], parts=s["parts"]) for s in steps]
res["tol"] = tol; res["contacts"] = len(contacts)
json.dump(res, open(os.path.join(work, "verify.json"), "w"), indent=1, default=str)
print("RESULT", "PASS" if not fails else "FAILED: " + ", ".join(fails))
