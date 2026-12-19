"""Rear left leg (master shells 33, 16, 14, 74, 95, 3, 37, 48, 41). Same recipe as the front leg (part_leg2.build_bar): original exterior kept,
inner (low y) end flat-cut and opened into a hollow shell, trimmed to clear the parts built before it. Right rear leg = mirror (mirror_legs.py).
Not included: shell 3 (the fused lower-leg cluster: knee hub, guard, shin and ankle pushed into one open, self-intersecting shell; it cannot be split without manual work), 70 (orange arch) and 56 (rear body panel) sit up on the body, not in the leg."""
import numpy as np
import v2lib as L
import part_leg2 as P

# (tag-id, shell, name, wall, fuse, neighbours built earlier (by island id), cavity mode)
SPEC = [
    (33, 33, "R33_Hip_cap",       0.004, False, [], "proxy"),
    (14, 14, "R14_Thigh_plate",   0.005, True,  [33], "none"),
    (74, 74, "R74_Hip_skirt",     0.005, False, [33, 14], "proxy"),
    (95, 95, "R95_Hip_block",     0.004, False, [33, 74], "proxy"),
    (16, 16, "R16_Hip_housing",   0.005, True,  [33, 14, 74, 95], "none"),
    (3000, "G", "R54_Knee_guard",  0.005, False, [33, 74, 95, 16], "proxy"),
    (37, 37, "R37_Foot",          0.005, False, [], "proxy"),
    (48, 48, "R48_Toe_inner",     0.004, False, [37], "proxy"),
    (41, 41, "R41_Toe_outer",     0.004, False, [37, 48], "proxy"),
]

def _remainder_faces(o, isl):
    g = set(_guard_faces(o, isl)); return [f for f in isl[3] if f not in g]

def _guard_faces(o, isl):
    """shell 3 is two edge-connected pieces: a clean closed block (the olive rear knee guard, 112 faces) and the 742-face fused remainder."""
    import numpy as np
    from collections import defaultdict
    me = o.data; fs = isl[3]; pos = lambda v: tuple(np.round(me.vertices[v].co[:], 5)); emap = defaultdict(list)
    for f in fs:
        vs = [pos(v) for v in me.polygons[f].vertices]
        for i in range(len(vs)): emap[frozenset((vs[i], vs[(i + 1) % len(vs)]))].append(f)
    par = {f: f for f in fs}
    def find(x):
        while par[x] != x: par[x] = par[par[x]]; x = par[x]
        return x
    for e, l in emap.items():
        if len(l) == 2: par[find(l[0])] = find(l[1])
    cc = defaultdict(list)
    for f in fs: cc[find(f)].append(f)
    return min(cc.values(), key=len)

def build_all(o, isl, px, built):
    me = o.data
    isl.append(_guard_faces(o, isl)); GID = len(isl) - 1
    for tid, sid, name, wall, fuse, nb, cm in SPEC:
        if sid == 'G': sid = GID
        ys = [me.vertices[v].co.y for fi in isl[sid] for v in me.polygons[fi].vertices]; ymin = min(ys)
        ob, uvf = P.build_bar(o, isl, px, sid, "r%d" % tid, name, ymin + 0.012, ymin + 0.002, wall, ["r%d_outer_ref" % n for n in nb], fuse=fuse, cav_mode=cm, **({'exact': ['R33_Hip_cap', 'R14_Thigh_plate', 'R74_Hip_skirt', 'R95_Hip_block']} if tid == 16 else ({'exact': ['R33_Hip_cap'], 'clr': 0.0009} if tid == 3000 else {})))
        built["R%d" % tid] = ob
    ob = L.extract(o, _remainder_faces(o, isl), 'R03_Lower_leg_AS_IS')   # NOT manufactured: original fused shell, kept so the model is complete
    built['R3'] = ob
    return built
