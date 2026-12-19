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
    (37, 37, "R37_Foot",          0.005, False, [], "proxy"),
    (48, 48, "R48_Toe_inner",     0.004, False, [37], "proxy"),
    (41, 41, "R41_Toe_outer",     0.004, False, [37, 48], "proxy"),
]

def build_all(o, isl, px, built):
    me = o.data
    for tid, sid, name, wall, fuse, nb, cm in SPEC:
        ys = [me.vertices[v].co.y for fi in isl[sid] for v in me.polygons[fi].vertices]; ymin = min(ys)
        ob, uvf = P.build_bar(o, isl, px, sid, "r%d" % tid, name, ymin + 0.012, ymin + 0.002, wall, ["r%d_outer_ref" % n for n in nb], fuse=fuse, cav_mode=cm, **({'exact': ['R33_Hip_cap', 'R14_Thigh_plate', 'R74_Hip_skirt', 'R95_Hip_block']} if tid == 16 else {}))
        built["R%d" % tid] = ob
    return built
