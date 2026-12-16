"""Physical contact analysis of a finished kit (assembled game GLB) - the single source of truth for what may connect to what.

  python3 -I tools/kitpipe/kit_contacts.py <kit id> [--write]      (numpy, scipy, trimesh; no bpy needed)

For every pair of parts it measures the real surface-to-surface distance of the assembled meshes (dense surface samples, KD-tree),
not bounding boxes or origins. A pair is a CONTACT when enough surface of each part lies within TOL of the other. The contact patch gives
the connection point (patch centre) and the mating normal. Everything else is reported, never invented:
  - connector markers (the pegs/axles the kit already has) are checked against the contact graph: a marker whose two parts do not touch is INVALID
  - parts with no contact at all are UNSUPPORTED (separation or grouping needs review)
  - the contact graph must connect the whole model through chassis-rooted chains, otherwise the missing links are listed
Output: work-free JSON on stdout, or scripts/<kit>_contacts.json with --write (read by Assembly at runtime).
"""
import sys, os, json, re
import numpy as np
import trimesh
from scipy.spatial import cKDTree

HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
TOL_FRAC = 0.004        # contact tolerance, fraction of the model diagonal (imported geometry noise, not a visible gap)
MIN_PTS = 6             # samples of each part within tolerance of the other for a real patch


def load_parts(kit, path=None):
    sc = trimesh.load(path or os.path.join(ROOT, "assets", "kits", kit, f"{kit}_blockout.glb"))
    parts = {}
    for node in sc.graph.nodes_geometry:
        tf, gname = sc.graph[node]
        g = sc.geometry[gname].copy(); g.apply_transform(tf)
        parts[node] = g
    return parts


def sample(g, spacing):
    n = max(int(g.area / (spacing * spacing)), 200)
    pts, _ = trimesh.sample.sample_surface(g, min(n, 40000), seed=7)
    return np.vstack([pts, g.vertices])


def analyse(kit, path=None):
    parts = load_parts(kit, path)
    allv = np.vstack([g.vertices for g in parts.values()])
    diag = float(np.linalg.norm(allv.max(0) - allv.min(0))); tol = TOL_FRAC * diag
    S = {k: sample(g, tol) for k, g in parts.items()}
    T = {k: cKDTree(v) for k, v in S.items()}
    keys = sorted(parts)
    contacts = []
    for i, a in enumerate(keys):
        for b in keys[i + 1:]:
            lo_a, hi_a = parts[a].bounds; lo_b, hi_b = parts[b].bounds
            if np.any(lo_a - tol > hi_b) or np.any(lo_b - tol > hi_a): continue
            da, _ = T[b].query(S[a], distance_upper_bound=tol * 3)
            db, _ = T[a].query(S[b], distance_upper_bound=tol * 3)
            na, nb = int((da <= tol).sum()), int((db <= tol).sum())
            gap = float(min(da.min(), db.min())) if min(da.min(), db.min()) < np.inf else None
            if na >= MIN_PTS and nb >= MIN_PTS:
                pa = S[a][da <= tol]; pb = S[b][db <= tol]; pts = np.vstack([pa, pb])
                c = pts.mean(0); ev, evec = np.linalg.eigh(np.cov((pts - c).T))
                contacts.append(dict(a=a, b=b, point=[round(float(x), 5) for x in c], normal=[round(float(x), 4) for x in evec[:, 0]],
                                     patch=round(float(np.sqrt(ev[2]) * 2), 4), samples=[na, nb], gap=round(gap, 5)))
    return parts, diag, tol, contacts


def kit_markers(kit):
    t = open(os.path.join(ROOT, "scripts", f"{kit}_kitdata.gd")).read()
    return json.loads(re.search(r'"""(.*?)"""', t, re.S).group(1))


def report(kit):
    parts, diag, tol, contacts = analyse(kit)
    kd = kit_markers(kit)
    pair = {(c["a"], c["b"]) for c in contacts} | {(c["b"], c["a"]) for c in contacts}
    adj = {k: set() for k in parts}
    for c in contacts: adj[c["a"]].add(c["b"]); adj[c["b"]].add(c["a"])
    markers = [m for m in kd["markers"] if m["a"] in parts and m["b"] in parts]
    bad = [m for m in markers if (m["a"], m["b"]) not in pair]
    # gap of each invalid marker = real minimum surface distance between its two parts
    for m in bad:
        d = cKDTree(sample(parts[m["b"]], tol)).query(sample(parts[m["a"]], tol))[0].min()
        m["real_gap"] = round(float(d), 4)
    marked = {(m["a"], m["b"]) for m in markers} | {(m["b"], m["a"]) for m in markers}
    comps, seen = [], set()
    for k in parts:
        if k in seen: continue
        st, comp = [k], [k]; seen.add(k)
        while st:
            u = st.pop()
            for v in adj[u]:
                if v not in seen: seen.add(v); st.append(v); comp.append(v)
        comps.append(sorted(comp))
    # equivalent limbs: connection signature per module (sorted degree sequence of the contact graph inside the module)
    mods = kd["modules"]; sig = {}
    for m in sorted(set(mods.values())):
        ps = [p for p in parts if mods.get(p) == m]
        sig[m] = sorted(len([q for q in adj[p] if mods.get(q) == m]) for p in ps)
    return dict(kit=kit, parts=len(parts), diag=round(diag, 3), tol=round(tol, 4), contacts=contacts, markers=len(markers), markers_without_contact=bad,
                contact_pairs_without_marker=[c for c in contacts if (c["a"], c["b"]) not in marked],
                unsupported=[k for k in parts if not adj[k]], components=comps, module_signature=sig)


def merge_map(kit):
    """Existing small-part merges (scripts/part_merge.gd MAP) for this kit."""
    t = open(os.path.join(ROOT, "scripts", "part_merge.gd")).read()
    m = re.search(r'"%s": \{(.*?)\n\t\},' % kit, t, re.S)
    return dict(re.findall(r'"(\w+)": "(\w+)"', m.group(1))) if m else {}


def resolve(kit):
    """Contact graph after (a) the existing tiny-part merges and (b) permanent attachment of parts that touch nothing.
    A part with no contact is investigated, never bridged: it is fused into the part of its own module that is closest in REAL surface
    distance (it floats there in the source model too), and listed for review. A part with no candidate stays unresolved."""
    parts, diag, tol, contacts = analyse(kit)
    kd = kit_markers(kit); mods = kd["modules"]
    mm = merge_map(kit)
    root = lambda k: root(mm[k]) if k in mm else k
    graph = {}
    for c in contacts:
        a, b = root(c["a"]), root(c["b"])
        if a != b: graph.setdefault(a, set()).add(b); graph.setdefault(b, set()).add(a)
    live = [k for k in parts if k not in mm]
    absorb = {}
    for k in live:
        if graph.get(k): continue
        same = [q for q in live if q != k and mods.get(q) == mods.get(k)] or [q for q in live if q != k]
        tk = cKDTree(sample(parts[k], tol))
        best = min(((float(cKDTree(sample(parts[q], tol)).query(tk.data)[0].min()), q) for q in same), default=None)
        absorb[k] = dict(parent=best[1], gap=round(best[0], 4), review=True) if best else None
    # components of the contact graph that stay separate from the chassis are listed as unresolved
    comps, seen = [], set()
    for k in live:
        if k in seen or k in absorb: continue
        st, comp = [k], [k]; seen.add(k)
        while st:
            u = st.pop()
            for v in graph.get(u, ()):
                if v not in seen: seen.add(v); st.append(v); comp.append(v)
        comps.append(sorted(comp))
    return parts, diag, tol, contacts, mm, absorb, graph, comps, kd


def plan_steps(kd, graph, mm, absorb, pair_patch):
    """Placement order for each manual step, from verified contacts only.
    A part is placed when it touches something already built (or placed earlier in this step). If nothing of a step touches the build yet,
    the step starts a separate sub-assembly from its best-connected part (valid: its members touch each other). A part that touches nothing
    available yet is DEFERRED to the earliest step in which one of its real contact partners exists - never forced in. Returns (plan, issues)."""
    root = lambda k: root(absorb[k]["parent"]) if absorb.get(k) else (root(mm[k]) if k in mm else k)
    steps = [dict(module=st["module"], order=[]) for st in kd["steps"]]
    todo = [list(dict.fromkeys(root(p) for p in st["parts"])) for st in kd["steps"]]
    placed_at = {}; deferred = []
    for idx, st in enumerate(steps):
        here = set(); pend = list(todo[idx])
        while pend:
            avail = set(placed_at) | here
            ready = [p for p in pend if graph.get(p, set()) & avail]
            if not ready:
                grp = [p for p in pend if graph.get(p, set()) & set(pend)]            # a sub-assembly whose members touch each other
                if grp:
                    p = max(grp, key=lambda p: len(graph.get(p, set()) & set(pend)))
                    st["order"].append([p, None]); here.add(p); placed_at[p] = idx; pend.remove(p); continue
                break
            p = max(ready, key=lambda p: max((pair_patch.get((p, q), 0) for q in graph.get(p, ()) if q in avail), default=0))
            q = max((q for q in graph.get(p, ()) if q in avail), key=lambda q: pair_patch.get((p, q), 0))
            st["order"].append([p, q]); here.add(p); placed_at[p] = idx; pend.remove(p)
        deferred += [(idx, p) for p in pend]
    issues = []
    for _ in range(len(deferred) + 1):                  # deferred parts join the first later step where a real partner exists
        rest = []
        for idx, p in deferred:
            partners = [q for q in graph.get(p, ()) if q in placed_at]
            if partners:
                at = max(placed_at[q] for q in partners)             # right after the latest partner it needs
                q = max(partners, key=lambda q: (placed_at[q], pair_patch.get((p, q), 0)))
                steps[at]["order"].append([p, q]); placed_at[p] = at
                steps[at].setdefault("deferred_in", []).append(p)
            else:
                rest.append((idx, p))
        if len(rest) == len(deferred): break
        deferred = rest
    for idx, p in deferred:
        issues.append(dict(step=steps[idx]["module"], part=p, reason="no verified contact with any other part that can be built before it"))
    return steps, issues


def full_report(kit):
    parts, diag, tol, contacts, mm, absorb, graph, comps, kd = resolve(kit)
    patch = {}
    for c in contacts:
        patch[(c["a"], c["b"])] = patch[(c["b"], c["a"])] = max(patch.get((c["a"], c["b"]), 0), c["patch"])
    root = lambda k: root(absorb[k]["parent"]) if absorb.get(k) else (root(mm[k]) if k in mm else k)
    rpatch = {}
    for (a, b), v in patch.items():
        ra, rb = root(a), root(b)
        if ra != rb: rpatch[(ra, rb)] = max(rpatch.get((ra, rb), 0), v)
    rgraph = {}
    for (a, b) in rpatch: rgraph.setdefault(a, set()).add(b)
    plan, issues = plan_steps(kd, rgraph, mm, absorb, rpatch)
    live = [k for k in parts if k not in mm and not absorb.get(k)]
    seen, groups = set(), []
    for k in live:
        if k in seen: continue
        st, comp = [k], [k]; seen.add(k)
        while st:
            u = st.pop()
            for v in rgraph.get(u, ()):
                if v not in seen: seen.add(v); st.append(v); comp.append(v)
        groups.append(sorted(comp))
    return dict(kit=kit, tol=tol, contacts=contacts, absorb={k: v for k, v in absorb.items() if v}, unresolved_parts=[k for k, v in absorb.items() if not v],
                disconnected_components=[g for g in groups if len(g) != len(live)], sequence_issues=issues, plan=plan)


def write_data(kit, r, f):
    """scripts/verified_graph_data.gd: one const per kit (JSON text), the file the game reads (kept in sync with every kit written so far)."""
    path = os.path.join(ROOT, "scripts", "verified_graph_data.gd")
    data = {}
    if os.path.exists(path):
        for k, txt in re.findall(r'"(\w+)": """(.*?)"""', open(path).read(), re.S): data[k] = txt
    data[kit] = json.dumps(dict(tol=r["tol"], contacts=[dict(a=c["a"], b=c["b"], point=c["point"], normal=c["normal"], patch=c["patch"]) for c in r["contacts"]],
                                absorb=f["absorb"], plan=f["plan"]), separators=(",", ":"))
    body = ",\n".join('\t"%s": """%s"""' % (k, v) for k, v in sorted(data.items()))
    open(path, "w").write("class_name VerifiedGraphData\nextends RefCounted\n## Generated by tools/kitpipe/kit_contacts.py --write - do not edit by hand.\n## Verified physical contact graph per kit (real surface contact in the assembled model), part absorptions and manual placement order.\n\nconst DATA := {\n%s\n}\n" % body)
    print("wrote", path)


if __name__ == "__main__":
    kit = sys.argv[1]
    r = report(kit)
    f = full_report(kit)
    if "--write" in sys.argv:
        write_data(kit, r, f)
    s = r
    print(f"{kit}: {s['parts']} parts, {len(s['contacts'])} real contact pairs (tol {s['tol']}), {s['markers']} markers")
    print(f"  markers whose parts DO NOT touch: {len(s['markers_without_contact'])}")
    for m in s["markers_without_contact"][:60]: print(f"    {m['a']} -> {m['b']} ({m['type']}) real gap {m['real_gap']}")
    print(f"  touching pairs with no marker: {len(s['contact_pairs_without_marker'])}")
    print(f"  parts touching nothing: {s['unsupported']}")
    print(f"  contact-graph components: {len(s['components'])} sizes {[len(c) for c in s['components']]}")
    print(f"  resolved by permanent attachment (REVIEW): {f['absorb']}")
    print(f"  unresolved parts: {f['unresolved_parts']}   still-disconnected groups: {f['disconnected_components']}")
    print(f"  manual steps that add a part touching nothing built: {len(f['sequence_issues'])}")
    for i in f["sequence_issues"][:30]: print("    ", i)
    print("  module signatures:", {m: v for m, v in s['module_signature'].items()})
