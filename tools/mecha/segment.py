"""Humanoid mecha -> numbered armor-piece proposal (preview stage, nothing is cut here).

  blender -b -P tools/mecha/segment.py -- <in.glb> <outdir> <name>

1. weld; 2. split the body into modules by joint planes in body-height units (head, torso, pelvis, upper/lower arm, hand, thigh, shin, foot);
3. inside each module, flood faces across soft edges only (dihedral angle < CREASE) so patches follow real armor creases;
4. merge the smallest patch into the neighbour it shares the longest border with until the module has its target count.
Writes labels.npy (one label per source triangle), parts.json and ortho renders with the part numbers (front/back/side).
"""
import sys, os, json, heapq, math
import numpy as np
import bpy

argv = sys.argv[sys.argv.index("--") + 1:]
SRC, OUT, NAME = os.path.abspath(argv[0]), os.path.abspath(argv[1]), argv[2]
CREASE = math.radians(float(argv[3]) if len(argv) > 3 else 28.0)

# module -> target piece count (per side for the paired ones)
TARGET = {"head": 6, "torso": 12, "pelvis": 6, "arm_up": 4, "arm_low": 4, "hand": 1, "thigh": 4, "shin": 5, "foot": 3}

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)
obj = [o for o in bpy.context.scene.objects if o.type == "MESH"][0]
me = obj.data
me.calc_loop_triangles()
nv = len(me.vertices)
V = np.empty(nv * 3, np.float64)
me.vertices.foreach_get("co", V)
V = V.reshape(-1, 3)
M = np.array(obj.matrix_world)
V = V @ M[:3, :3].T + M[:3, 3]
nt = len(me.loop_triangles)
TV = np.empty(nt * 3, np.int64)
me.loop_triangles.foreach_get("vertices", TV)
TV = TV.reshape(-1, 3)

q = np.round(V / 1e-5).astype(np.int64)
_, inv = np.unique(q, axis=0, return_inverse=True)
inv = inv.ravel()
T = inv[TV]
P = np.zeros((inv.max() + 1, 3))
P[inv] = V
a, b, c = P[T[:, 0]], P[T[:, 1]], P[T[:, 2]]
fn = np.cross(b - a, c - a)
area = np.linalg.norm(fn, axis=1) * 0.5
fn /= np.maximum(np.linalg.norm(fn, axis=1, keepdims=True), 1e-20)
cen = (a + b + c) / 3.0

z0, z1 = P[:, 2].min(), P[:, 2].max()
H = z1 - z0
u = (cen[:, 2] - z0) / H                 # height 0..1
x = cen[:, 0]
side = np.where(x >= 0, 1, -1)

# ---------------------------------------------------------------- modules by joint planes
mod = np.empty(nt, dtype=object)
arm = (np.abs(x) > 0.163 * H) & (u > 0.40) & (u < 0.90)
# arm axis: shoulder -> hand, in |x|,u space
sh = np.array([0.175 * H, 0.83]); hd = np.array([0.36 * H, 0.50])
ax = hd - sh
t = ((np.abs(x) - sh[0]) * ax[0] / H + (u - sh[1]) * ax[1]) / (np.dot(ax / np.array([H, 1.0]), ax / np.array([H, 1.0])) * 1.0)
t = (np.abs(x) - sh[0]) / (hd[0] - sh[0])
for i in range(nt):
    if u[i] >= 0.90:
        mod[i] = "head"
    elif arm[i]:
        mod[i] = ("arm_up" if t[i] < 0.52 else ("arm_low" if t[i] < 0.90 else "hand")) + ("_R" if side[i] > 0 else "_L")
    elif u[i] >= 0.62:
        mod[i] = "torso"
    elif u[i] >= 0.44:
        mod[i] = "pelvis"
    elif u[i] >= 0.31:
        mod[i] = "thigh" + ("_R" if side[i] > 0 else "_L")
    elif u[i] >= 0.075:
        mod[i] = "shin" + ("_R" if side[i] > 0 else "_L")
    else:
        mod[i] = "foot" + ("_R" if side[i] > 0 else "_L")

# ---------------------------------------------------------------- face adjacency through shared edges
e = np.concatenate([T[:, [0, 1]], T[:, [1, 2]], T[:, [2, 0]]])
fid = np.concatenate([np.arange(nt)] * 3)
lo = np.minimum(e[:, 0], e[:, 1]); hi = np.maximum(e[:, 0], e[:, 1])
key = lo.astype(np.int64) * (T.max() + 1) + hi
order = np.argsort(key, kind="stable")
ks = key[order]
same = ks[1:] == ks[:-1]
fa = fid[order][:-1][same]; fb = fid[order][1:][same]
ea = lo[order][:-1][same]; eb = hi[order][:-1][same]
elen = np.linalg.norm(P[ea] - P[eb], axis=1)
dot = np.clip(np.sum(fn[fa] * fn[fb], axis=1), -1, 1)
soft = np.arccos(dot) < CREASE
inmod = np.array([mod[i] for i in fa]) == np.array([mod[i] for i in fb])


# ---------------------------------------------------------------- seeded region growing, crease-aware
ang = np.arccos(dot)
w = np.linalg.norm(cen[fa] - cen[fb], axis=1) * (1.0 + 7.0 * ang / (math.pi / 2.0))      # crossing a crease costs up to 8x
w[~inmod] = np.inf
ok = np.isfinite(w)
ia = np.concatenate([fa[ok], fb[ok]]); ib = np.concatenate([fb[ok], fa[ok]]); iw = np.concatenate([w[ok], w[ok]])
o = np.argsort(ia, kind="stable")
ia, ib, iw = ia[o], ib[o], iw[o]
start = np.searchsorted(ia, np.arange(nt + 1))

rng = np.random.default_rng(11)
mods = sorted(set(mod.tolist()))
seeds = []          # face index per piece
for m in mods:
    target = TARGET[m[:-2] if m.endswith(("_R", "_L")) else m]
    idx = np.where(mod == m)[0]
    wt = area[idx]
    X = cen[idx]
    # k-means++ start, then area-weighted Lloyd steps
    cs = [X[rng.choice(len(idx), p=wt / wt.sum())]]
    for _ in range(target - 1):
        d2 = np.min(((X[:, None, :] - np.array(cs)[None]) ** 2).sum(2), axis=1)
        cs.append(X[rng.choice(len(idx), p=(d2 * wt) / (d2 * wt).sum())])
    cs = np.array(cs)
    for _ in range(14):
        asg = np.argmin(((X[:, None, :] - cs[None]) ** 2).sum(2), axis=1)
        for k in range(target):
            sel = asg == k
            if sel.any():
                cs[k] = (X[sel] * wt[sel, None]).sum(0) / wt[sel].sum()
    asg = np.argmin(((X[:, None, :] - cs[None]) ** 2).sum(2), axis=1)
    for k in range(target):
        dk = ((X - cs[k]) ** 2).sum(1)
        seeds.append(int(idx[np.argmin(dk)]))
K = len(seeds)
dist = np.full(nt, np.inf)
final = np.full(nt, -1, np.int64)
heap = []
for k, f in enumerate(seeds):
    dist[f] = 0.0
    final[f] = k
    heap.append((0.0, f, k))
heapq.heapify(heap)
while heap:
    d, f, k = heapq.heappop(heap)
    if d > dist[f]:
        continue
    for j in range(start[f], start[f + 1]):
        g = ib[j]
        nd = d + iw[j]
        if nd < dist[g]:
            dist[g] = nd
            final[g] = k
            heapq.heappush(heap, (nd, g, k))
left = np.where(final < 0)[0]
print("seeds", K, "unreached faces", len(left))
if len(left):                                   # disconnected shards: nearest labelled face of the same module
    done = np.where(final >= 0)[0]
    for m in mods:
        lm = left[mod[left] == m]
        dm = done[mod[done] == m]
        if len(lm) == 0 or len(dm) == 0:
            continue
        for i0 in range(0, len(lm), 2000):
            ch = lm[i0:i0 + 2000]
            d2 = ((cen[ch][:, None, :] - cen[dm][None]) ** 2).sum(2)
            final[ch] = final[dm[np.argmin(d2, axis=1)]]

uniq = np.unique(final)
print("pieces", len(uniq))
# number the pieces by module then by height
info = []
for p in uniq:
    m = np.where(final == p)[0]
    info.append({"p": int(p), "module": str(mod[m[0]]), "faces": int(len(m)), "area": float(area[m].sum()), "centroid": (cen[m] * area[m, None]).sum(0) / area[m].sum()})
mod_order = ["head", "torso", "pelvis", "arm_up_R", "arm_low_R", "hand_R", "arm_up_L", "arm_low_L", "hand_L", "thigh_R", "shin_R", "foot_R", "thigh_L", "shin_L", "foot_L"]
info.sort(key=lambda d: (mod_order.index(d["module"]), -d["centroid"][2]))
num = {d["p"]: i + 1 for i, d in enumerate(info)}
piece = np.array([num[int(p)] for p in final])
np.save(f"{OUT}/{NAME}_labels.npy", piece)
rep = [{"n": num[d["p"]], "module": d["module"], "faces": d["faces"], "area": round(d["area"], 5), "centroid": [round(float(v), 4) for v in d["centroid"]]} for d in info]
json.dump({"pieces": len(rep), "height": float(H), "zmid": float((z0 + z1) / 2.0), "parts": rep}, open(f"{OUT}/{NAME}_parts.json", "w"), indent=1)
print("modules", {m: sum(1 for d in rep if d["module"] == m) for m in mod_order})
tiny = [d for d in rep if d["faces"] < 400]
print("pieces under 400 faces:", [(d["n"], d["module"], d["faces"]) for d in tiny])

# ---------------------------------------------------------------- coloured preview, one colour per piece
rng = np.random.default_rng(7)
pal = np.array([colorsys for colorsys in []]) if False else None
import colorsys
cols = []
for i in range(len(rep)):
    h = (i * 0.61803398875) % 1.0
    cols.append(colorsys.hsv_to_rgb(h, 0.55 + 0.35 * ((i % 3) / 2), 0.95 - 0.25 * ((i % 2))))
cols = np.array(cols)
fc = cols[piece - 1]
# write corner colours on the Blender mesh (triangle order = loop_triangles)
attr = me.color_attributes.new("piece", "FLOAT_COLOR", "CORNER")
cc = np.ones((len(me.loops), 4), np.float32)
lt = np.empty(nt * 3, np.int64)
me.loop_triangles.foreach_get("loops", lt)
cc[lt.reshape(-1, 3).ravel(), :3] = np.repeat(fc, 3, axis=0)
attr.data.foreach_set("color", cc.ravel())
me.color_attributes.active_color = attr
me.materials.clear()
sc = bpy.context.scene
sc.render.engine = "BLENDER_WORKBENCH"
sc.display.shading.light = "FLAT"
sc.display.shading.color_type = "VERTEX"
sc.display.shading.show_cavity = False
sc.render.resolution_x = 1100
sc.render.resolution_y = 1400
sc.render.film_transparent = False
sc.world = bpy.data.worlds.new("w")
sc.world.color = (0.92, 0.93, 0.95)
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
sc.collection.objects.link(cam)
cam.data.type = "ORTHO"
cam.data.ortho_scale = H * 1.08
sc.camera = cam
mid = np.array([0.0, 0.0, (z0 + z1) / 2.0])
views = {"front": (np.array([0, -10, 0.0]), (math.pi / 2, 0, 0)), "back": (np.array([0, 10, 0.0]), (math.pi / 2, 0, math.pi)), "side": (np.array([10, 0, 0.0]), (math.pi / 2, 0, math.pi / 2))}
for vn, (off, rot) in views.items():
    cam.location = tuple(mid + off)
    cam.rotation_euler = rot
    sc.render.filepath = os.path.abspath(f"{OUT}/{NAME}_{vn}_raw.png")
    bpy.ops.render.render(write_still=True)
print("done")
