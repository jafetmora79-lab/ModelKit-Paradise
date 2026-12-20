"""blender -b body_all.blend -P validate_body.py -- <pieces.json> <report.json>
Per piece: loose components merged by overlap/contact (physically connected within itself?), boundary edges, self-intersections of shells;
per assembly step: contact with the already installed prerequisites; unrelated piece pairs that interpenetrate."""
import sys, os, json, bpy, bmesh
from mathutils.bvhtree import BVHTree
info = json.load(open(sys.argv[sys.argv.index("--") + 1])); rep_path = sys.argv[sys.argv.index("--") + 2]
O = {o.name: o for o in bpy.data.objects if o.type == 'MESH' and o.name in info}
def tri_bm(o):
    bm = bmesh.new(); bm.from_mesh(o.data); bmesh.ops.triangulate(bm, faces=bm.faces); bm.faces.ensure_lookup_table(); return bm
def tree(bm): return BVHTree.FromBMesh(bm)
rep = {}; T = {}; BM = {}
for n, o in O.items():
    bm = tri_bm(o); BM[n] = bm; T[n] = tree(bm)
    seen = set(); comps = []
    for f in bm.faces:
        if f.index in seen: continue
        st = [f]; seen.add(f.index); c = []
        while st:
            x = st.pop(); c.append(x.index)
            for e in x.edges:
                for y in e.link_faces:
                    if y.index not in seen: seen.add(y.index); st.append(y)
        comps.append(c)
    parent = list(range(len(comps)))
    def fd(i):
        while parent[i] != i: parent[i] = parent[parent[i]]; i = parent[i]
        return i
    if len(comps) > 1:
        ct = [BVHTree.FromPolygons([tuple(v.co) for v in bm.verts], [tuple(v.index for v in bm.faces[i].verts) for i in c]) for c in comps]
        vs = [[bm.faces[i].verts[0].co for i in c[:200]] for c in comps]
        for i in range(len(comps)):
            for j in range(len(comps)):
                if i != j and fd(i) != fd(j) and (len(ct[i].overlap(ct[j])) > 0 or any((lambda r: r[0] is not None and r[3] < 0.0015)(ct[j].find_nearest(p)) for p in vs[i])): parent[fd(i)] = fd(j)
    merged = len({fd(i) for i in range(len(comps))})
    rep[n] = dict(loose_components=len(comps), connected_groups=merged, boundary_edges=sum(e.is_boundary for e in bm.edges), faces=len(bm.faces))
    if len(bm.faces) < 20000 and ("Core" not in n and "Joint" not in n):
        pr = [(a, b) for a, b in T[n].overlap(T[n]) if a < b and not ({v.index for v in bm.faces[a].verts} & {v.index for v in bm.faces[b].verts})]
        rep[n]["self_intersections"] = len(pr)
# assembly steps
order = list(info); done = set(); steps = []
for _ in range(10):
    for n in order:
        if n in done or any(r not in done for r in info[n]["req"]): continue
        done.add(n); r = info[n].get("host") or info[n]["req"]
        if r:
            md = min(min((lambda q: q[3] if q[0] is not None else 9)(T[q].find_nearest(v.co)) for v in list(BM[n].verts)[::max(1, len(BM[n].verts) // 1500)]) for q in r)
        else: md = None
        rep[n]["contact_gap_mm"] = None if md is None else round(md * 1000, 2); steps.append(n)
rel = {n: set(info[n]["req"]) for n in info}
for n in info:
    for r in info[n]["req"]: rel[r].add(n)
inter = []
names = list(O)
for i, a in enumerate(names):
    for b in names[i + 1:]:
        if b in rel[a] or a in rel[b]: continue
        k = len(T[a].overlap(T[b]))
        if k > 20: inter.append((a, b, k))
inter.sort(key=lambda t: -t[2])
out = dict(pieces=rep, unrelated_overlaps=inter[:25], assembly_steps=len(steps), unreachable=[n for n in info if n not in done])
json.dump(out, open(rep_path, "w"), indent=1)
bad = {n: r for n, r in rep.items() if r["connected_groups"] > 1}
print("VALIDATE pieces", len(rep), "not connected within themselves:", {n: (r["loose_components"], r["connected_groups"]) for n, r in bad.items()})
print("VALIDATE open shells (boundary edges, expected for plates):", sum(1 for r in rep.values() if r["boundary_edges"]), "pieces; cores/joints/feet with boundary edges:", [n for n, r in rep.items() if r["boundary_edges"] and ("Core" in n or "Joint" in n or "Foot" in n)])
print("VALIDATE self-intersecting shells:", {n: r["self_intersections"] for n, r in rep.items() if r.get("self_intersections", 0) > 0})
print("VALIDATE floating (contact gap > 2 mm at install):", {n: r["contact_gap_mm"] for n, r in rep.items() if r.get("contact_gap_mm") not in (None,) and r["contact_gap_mm"] > 2})
print("VALIDATE unrelated overlaps:", inter[:10], "unreachable:", out["unreachable"])
