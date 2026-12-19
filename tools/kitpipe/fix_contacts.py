"""Make every module of a kit one physically connected sub-assembly. Parts move to the module they really touch, joints that do not touch are replaced by joints to the touching part, the manual steps are rewritten.
python -I fix_contacts.py <repo> <kit> <matrix.json> <points.json | -> <moves.json {"Part": "Module", ...}> <drop_modules,comma> <roots.json {"Module": "RootPart"}> <out kitdata.gd>
With points.json = "-" it only plans and writes <out>.pairs.json (pairs needing contact points)."""
import json, re, sys
from collections import deque
repo, kit, mpath, ppath, movep, drop, rootp, out = sys.argv[1:9]
src = open(f"{repo}/scripts/{kit}_kitdata.gd", encoding="utf-8").read(); kd = json.loads(re.search(r'"""(.*)"""', src, re.S).group(1))
M = json.load(open(mpath)); moves = json.load(open(movep)); roots = json.load(open(rootp)); TOL = 0.05
d = lambda a, b: M.get(a + "|" + b, M.get(b + "|" + a, 9))
mod = dict(kd["modules"]); mod.update(moves); drops = set(x for x in drop.split(",") if x)
changed = set(moves.values()); keep = []; log = {"dropped": [], "added": []}
for m in kd["markers"]:
    a, b = m["a"], m["b"]
    same = mod[a] == mod[b]; moved = a in moves or b in moves; far = d(a, b) > TOL
    if (far and not m.get("geometry")) or (moved and not same and not m.get("geometry")) or (far and m.get("geometry") and same): log["dropped"].append((a, b)); continue
    keep.append(m)
newm = []; adj = {}
for m in keep:
    if mod[m["a"]] == mod[m["b"]]: adj.setdefault(m["a"], set()).add(m["b"]); adj.setdefault(m["b"], set()).add(m["a"])
need = []; order = {}
for M_ in changed:
    root = roots[M_]; parts = [p for p in mod if mod[p] == M_]; seen = {root: 0}; q = deque([root])
    while True:
        while q:
            x = q.popleft()
            for y in sorted(adj.get(x, ())):
                if y not in seen: seen[y] = seen[x] + 1; q.append(y)
        rest = [p for p in parts if p not in seen]
        if not rest: break
        cand = sorted((d(p, n), p, n) for p in rest for n in seen if d(p, n) <= TOL)
        if not cand: print("UNREACHABLE in", M_, rest); break
        _, p, n = cand[0]; need.append((p, n)); adj.setdefault(p, set()).add(n); adj.setdefault(n, set()).add(p); seen[p] = seen[n] + 1; q.append(p)
    order[M_] = seen
json.dump([list(x) for x in need], open(out + ".pairs.json", "w"))
if ppath == "-": print("PLAN: moves", len(moves), "dropped", len(log["dropped"]), "new joints", len(need)); sys.exit(0)
pts = json.load(open(ppath))
for p, n in need:
    q_ = pts[p + "|" + n]; keep.append(dict(a=p, b=n, type="peg", valid=False, geometry=False, d=q_["d"], r=0.05, p=q_["p"])); log["added"].append((p, n, q_["gap"]))
kd["markers"] = keep; kd["modules"] = mod; kd["assembly_order"] = [m for m in kd["assembly_order"] if m not in drops]
TYPE = {"peg": "round peg", "axle": "axle pin", "keyed": "keyed pin - line up the key", "tabs": "two tabs"}
steps = []
for s in kd["steps"]:
    m = s["module"]
    if m in drops: continue
    if m in changed:
        ps = [p for p in mod if mod[p] == m]; by = {}
        for p in sorted(ps, key=lambda p: kd["numbers"][p]): by.setdefault(kd["numbers"][p][0], []).append(kd["numbers"][p])
        lines = [f"Clip {', '.join(v)} from runner {k}." for k, v in by.items()]; seen = order[m]; inner = [x for x in keep if mod[x["a"]] == m and mod[x["b"]] == m]
        for x in sorted(inner, key=lambda x: (max(seen.get(x["a"], 99), seen.get(x["b"], 99)), kd["numbers"][x["a"]])):
            lines.append(f"Plug {kd['numbers'][x['a']]} into {kd['numbers'][x['b']]} ({TYPE.get(x['type'], x['type'])})." if x.get("geometry") else f"Seat {kd['numbers'][x['a']]} flush on {kd['numbers'][x['b']]} (surface fit, no pin).")
        lines += [t for t in s["text"] if t.startswith("Fit the finished") or t.startswith("Seat the finished")]
        s = dict(s, parts=ps, text=lines)
    steps.append(s)
kd["steps"] = steps
open(out, "w", encoding="utf-8").write(src[:src.index('"""') + 3] + json.dumps(kd, separators=(",", ":")) + '"""')
print("WROTE", out, "dropped", len(log["dropped"]), "added", len(log["added"]), "modules", {m: sum(1 for p in mod if mod[p] == m) for m in kd["assembly_order"]})
