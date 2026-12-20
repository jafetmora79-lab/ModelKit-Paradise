"""Feasibility probe for fused-shell masters whose production kit already has cut components (read-only, writes only the json).
blender -b -P feasibility.py -- <master name in source/meshy> <assembled blockout glb> <out.json>
1. register production parts onto the master (uniform scale + one of the 24 axis rotations + translation) by face-centroid correspondence
2. per part: faces, faces that coincide with a master face (original geometry) vs added faces (caps, pegs, sockets), open boundary loops, loop planarity
3. master coverage: share of master faces owned by exactly one part / by none (cut away) / by several (duplicates)"""
import sys, os, json, math, itertools
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import mlib as M, bpy, bmesh, numpy as np
from mathutils import Vector, kdtree
name, glb, out = sys.argv[sys.argv.index("--")+1:][:3]
mo = M.load_master(name); me = mo.data; me.calc_loop_triangles()
mc = np.array([p.center[:] for p in me.polygons]); mn = len(mc)
# production parts
before = set(bpy.data.objects)
bpy.ops.import_scene.gltf(filepath=glb)
parts = [o for o in bpy.data.objects if o not in before and o.type == 'MESH']
pc = []; pown = []; pinfo = {}
for o in parts:
    o.data.transform(o.matrix_world); o.matrix_world.identity()
    c = np.array([p.center[:] for p in o.data.polygons]); pc.append(c); pown += [o.name] * len(c)
pc = np.vstack(pc); pown = np.array(pown)
def ext(a): return a.max(0) - a.min(0)
em, ep = ext(mc), ext(pc); diag = float(np.linalg.norm(ep))
rots = []
for perm in itertools.permutations(range(3)):
    for sg in itertools.product((1, -1), repeat=3):
        R = np.zeros((3, 3))
        for i in range(3): R[i, perm[i]] = sg[i]
        if round(np.linalg.det(R)) == 1: rots.append(R)
rng = np.random.default_rng(1); samp = rng.choice(mn, size=min(1500, mn), replace=False)
kdp = kdtree.KDTree(len(pc))
for i, c in enumerate(pc): kdp.insert(Vector(c), i)
kdp.balance()
best = None
for R in rots:
    t = mc @ R.T; et = ext(t)
    if np.max(np.abs(et / ep - et[0] / ep[0] if False else et / ep - (et / ep).mean())) > 0.12: continue     # extents must scale uniformly
    s = float((ep / et).mean()); t2 = t * s; sh = (pc.min(0) + pc.max(0)) / 2 - (t2.min(0) + t2.max(0)) / 2; t2 = t2 + sh
    d = np.array([kdp.find(Vector(t2[i]))[2] for i in samp])
    score = float((d < 0.002 * diag).mean()); mean_d = float(d.mean())
    if best is None or score > best[0]: best = (score, R, s, sh, mean_d)
score, R, s, sh, mean_d = best
T = (mc @ R.T) * s + sh
kdm = kdtree.KDTree(mn)
for i, c in enumerate(T): kdm.insert(Vector(c), i)
kdm.balance()
el = np.array([(me.vertices[e.vertices[0]].co - me.vertices[e.vertices[1]].co).length for e in list(me.edges)[::50]]); tol = float(np.median(el)) * s * 0.1
owner = np.full(mn, -1); owners_count = np.zeros(mn, int); added = {}; matched = {}
for o in parts:
    me_p = o.data; n_m = 0; n_a = 0; sizes = []
    for p in me_p.polygons:
        co, idx, d = kdm.find(Vector(p.center))
        if d < tol and abs(len(p.vertices) - len(me.polygons[idx].vertices)) <= 1:
            n_m += 1; owners_count[idx] += 1; owner[idx] = parts.index(o)
        else: n_a += 1
    matched[o.name] = n_m; added[o.name] = n_a
# boundary loops of each part, after welding vertices by position (the glTF importer splits them along UV seams)
for o in parts:
    me_p = o.data; flag = [False] * len(me_p.polygons)
    for p in me_p.polygons:
        co, idx, d = kdm.find(Vector(p.center)); flag[p.index] = bool(d < tol and abs(len(p.vertices) - len(me.polygons[idx].vertices)) <= 1)
    bm = bmesh.new(); bm.from_mesh(me_p); bm.faces.ensure_lookup_table()
    lay = bm.faces.layers.int.new("orig")
    for f in bm.faces: f[lay] = 1 if flag[f.index] else 0
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-5 * diag)
    bm.faces.ensure_lookup_table(); bm.edges.ensure_lookup_table()
    open_e = [e for e in bm.edges if e.is_boundary]; seen = set(); loops = []
    for e in open_e:
        if e in seen: continue
        st = [e]; vs = set(); seen.add(e)
        while st:
            x = st.pop()
            for v in x.verts:
                vs.add(v)
                for f in v.link_edges:
                    if f.is_boundary and f not in seen: seen.add(f); st.append(f)
        pts = np.array([v.co[:] for v in vs])
        if len(pts) >= 4:
            ctr = pts.mean(0); u, sv, vt = np.linalg.svd(pts - ctr); loops.append((len(pts), float(sv[2] / max(sv[0], 1e-12))))
        else: loops.append((len(pts), 0.0))
    # loose islands (face connectivity): the big one carries the original surface; islands with no original face are connector solids
    fseen = set(); islands = []
    for f0 in bm.faces:
        if f0 in fseen: continue
        st = [f0]; fseen.add(f0); grp = []
        while st:
            f = st.pop(); grp.append(f)
            for e in f.edges:
                for g in e.link_faces:
                    if g not in fseen: fseen.add(g); st.append(g)
        islands.append(grp)
    conn = [g for g in islands if not any(f[lay] for f in g)]; conn_faces = sum(len(g) for g in conn)
    tot = len(bm.faces); orig_n = sum(1 for f in bm.faces if f[lay]); nonman = sum(1 for e in bm.edges if len(e.link_faces) > 2)
    big = max(islands, key=len); cap_like = tot - orig_n - conn_faces
    pinfo[o.name] = dict(faces=tot, original=orig_n, original_pct=round(100 * orig_n / max(tot, 1), 1), connector_islands=len(conn), connector_faces=conn_faces, cap_or_cut_faces=cap_like,
                         open_edges=len(open_e), loops=len(loops), loops_ge8=sum(1 for l in loops if l[0] >= 8), planar_loops=sum(1 for l in loops if l[0] >= 8 and l[1] < 0.02), islands=len(islands), nonmanifold=nonman)
    bm.free()
res = dict(master=name, master_faces=mn, part_faces=int(len(pc)), registration=dict(score=round(score, 4), scale=round(s, 5), mean_dist_over_diag=round(mean_d / diag, 6), tol=round(tol, 6)),
           master_owned_once=int((owners_count == 1).sum()), master_owned_none=int((owners_count == 0).sum()), master_owned_multi=int((owners_count > 1).sum()),
           parts=len(parts), added_total=int(sum(v['faces'] - v['original'] for v in pinfo.values())), parts_detail=pinfo)
json.dump(res, open(out, "w"), indent=1)
print("FEAS", name, "score", round(score, 3), "owned once %.1f%%" % (100 * res["master_owned_once"] / mn), "none %.1f%%" % (100 * res["master_owned_none"] / mn), "multi %.2f%%" % (100 * res["master_owned_multi"] / mn), "added %.1f%%" % (100 * res["added_total"] / len(pc)))

# ---- stage 2: the partition of the MASTER by face ownership (what option 1+2 would hand to the MagnaFit cap/prune rules)
bm = bmesh.new(); bm.from_mesh(me); bm.faces.ensure_lookup_table()
ow = owner.copy()
# unowned faces take the majority owner of their edge neighbours, repeated until none is left
for _ in range(12):
    todo = [i for i in range(mn) if ow[i] < 0]
    if not todo: break
    upd = {}
    for i in todo:
        cnt = {}
        for e in bm.faces[i].edges:
            for g in e.link_faces:
                if g.index != i and ow[g.index] >= 0: cnt[ow[g.index]] = cnt.get(ow[g.index], 0) + 1
        if cnt: upd[i] = max(cnt, key=cnt.get)
    for i, v in upd.items(): ow[i] = v
unresolved = int((ow < 0).sum())
def analyse(ow):
    key = lambda v: tuple(np.round(np.array(v.co[:]) * 1e5).astype(np.int64))
    edges_of = {}
    for e in bm.edges:
        fs = e.link_faces
        if len(fs) == 2 and ow[fs[0].index] != ow[fs[1].index] and ow[fs[0].index] >= 0 and ow[fs[1].index] >= 0:
            a, b = sorted((int(ow[fs[0].index]), int(ow[fs[1].index]))); edges_of.setdefault((a, b), []).append((key(e.verts[0]), key(e.verts[1])))
    loops_info = []; per_part = {}
    for (a, b), el in edges_of.items():
        adj = {}
        for u, v in el: adj.setdefault(u, []).append(v); adj.setdefault(v, []).append(u)
        seen = set()
        for u0 in adj:
            if u0 in seen: continue
            comp = []; st = [u0]; seen.add(u0)
            while st:
                x = st.pop(); comp.append(x)
                for y in adj[x]:
                    if y not in seen: seen.add(y); st.append(y)
            if len(comp) < 6: continue
            pts = np.array(comp, float) / 1e5; ctr = pts.mean(0); u_, sv, vt = np.linalg.svd(pts - ctr)
            loops_info.append(dict(a=int(a), b=int(b), verts=len(comp), planarity=round(float(sv[2] / max(sv[0], 1e-12)), 4)))
            per_part.setdefault(a, []).append(len(comp)); per_part.setdefault(b, []).append(len(comp))
    sizes = np.bincount(ow[ow >= 0], minlength=len(parts)); planar = [l for l in loops_info if l["planarity"] < 0.12]
    return dict(boundary_loops=len(loops_info), planar_loops_pct=round(100 * len(planar) / max(len(loops_info), 1), 1), median_planarity=round(float(np.median([l["planarity"] for l in loops_info])), 4) if loops_info else None,
                median_loop_verts=int(np.median([l["verts"] for l in loops_info])) if loops_info else None, part_pairs=len(edges_of), loops_per_pair_med=round(len(loops_info) / max(len(edges_of), 1), 2),
                loops_per_pair_max=max([sum(1 for l in loops_info if (l["a"], l["b"]) == k) for k in edges_of] or [0]),
                parts_gt_3_loops=sum(1 for v in per_part.values() if len(v) > 3), part_faces_min=int(sizes.min()), part_faces_median=int(np.median(sizes)))
def clean(ow, min_faces):
    ow = ow.copy(); moved = 0
    for _ in range(6):
        seen = np.zeros(mn, bool); changed = 0
        for i in range(mn):
            if seen[i] or ow[i] < 0: continue
            comp = [i]; seen[i] = True; st = [i]
            while st:
                x = st.pop()
                for e in bm.faces[x].edges:
                    for g in e.link_faces:
                        if not seen[g.index] and ow[g.index] == ow[i]: seen[g.index] = True; comp.append(g.index); st.append(g.index)
            if len(comp) < min_faces:
                cnt = {}
                for x in comp:
                    for e in bm.faces[x].edges:
                        for g in e.link_faces:
                            if ow[g.index] != ow[i] and ow[g.index] >= 0: cnt[ow[g.index]] = cnt.get(ow[g.index], 0) + 1
                if cnt:
                    new = max(cnt, key=cnt.get)
                    for x in comp: ow[x] = new
                    changed += len(comp)
        moved += changed
        if not changed: break
    return ow, moved
res2 = dict(unresolved_after_fill=unresolved, raw=analyse(ow))
for mf in (30, 120):
    c, moved = clean(ow, mf); r = analyse(c); r["faces_reassigned"] = int(moved); r["share_of_master_pct"] = round(100 * moved / mn, 2); res2["clean_min%d" % mf] = r
res["partition"] = res2; json.dump(res, open(out, "w"), indent=1)
print("PARTITION", name, json.dumps(res2))
