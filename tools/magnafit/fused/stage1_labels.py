"""Stage 1 (read-only on the master): label every master face with the module of the existing production part that owns it, clean the labels.
blender -b -P stage1_labels.py -- <kit> <master name> <out dir>"""
import sys, os, json, re
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import fusedlib as F, bpy, numpy as np
import mlib as M
from mathutils import Vector, kdtree
kit, master, out = sys.argv[sys.argv.index("--") + 1:][:3]; out = os.path.abspath(out); os.makedirs(out, exist_ok=True)
REPO = F.REPO
kdp = os.path.join(REPO, "scripts", kit + "_legacy_kitdata.gd")
if not os.path.exists(kdp): kdp = os.path.join(REPO, "scripts", kit + "_kitdata.gd")
kd = json.loads(open(kdp).read().split('"""')[1])
glb = os.path.join(REPO, "assets", "kits", kit + "_legacy", kit + "_legacy_blockout.glb")
if not os.path.exists(glb): glb = os.path.join(REPO, "assets", "kits", kit, kit + "_blockout.glb")
mo = M.load_master(master); me = mo.data
before = set(bpy.data.objects); bpy.ops.import_scene.gltf(filepath=glb)
parts = [o for o in bpy.data.objects if o not in before and o.type == 'MESH']
for o in parts: o.data.transform(o.matrix_world); o.matrix_world.identity()
R, s, sh, score, diag = F.register(mo, parts)
mods = sorted(set(kd["modules"].values())); mid = {m: i for i, m in enumerate(mods)}
cen, area = F.poly_arrays(me); T = (cen @ R.T) * s + sh
kdt = kdtree.KDTree(len(T))
for i, c in enumerate(T): kdt.insert(Vector(c), i)
kdt.balance()
lab = np.full(len(T), -1); import re as _re
for o in parts:
    m = kd["modules"].get(_re.sub(r"\.\d+$", "", o.name))
    if m is None: continue
    for p in o.data.polygons:
        co, idx, d = kdt.find(Vector(p.center))
        if d < 0.002 * diag: lab[idx] = mid[m]
fa, fb, inv, el = F.welded_adjacency(me)
nrm = np.empty(len(me.polygons) * 3); me.polygons.foreach_get('normal', nrm); nrm = nrm.reshape(-1, 3)
print("unlabelled %.2f%%" % (100 * (lab < 0).mean()), "registration", round(score, 3), "scale", round(s, 5))
lab0 = lab.copy(); lab = F.clean_labels(lab, fa, fb, len(mods), area)
if (lab < 0).any():            # shells that touch nothing labelled (floating Meshy pieces): nearest labelled face decides
    ok_ = np.nonzero(lab >= 0)[0]; kd2 = kdtree.KDTree(len(ok_))
    for j, i in enumerate(ok_): kd2.insert(Vector(cen[i]), j)
    kd2.balance(); un_ = np.nonzero(lab < 0)[0]; print("ISOLATED faces assigned by proximity", len(un_))
    for i in un_: lab[i] = lab[ok_[kd2.find(Vector(cen[i]))[1]]]
print("changed by cleanup %.2f%%" % (100 * (lab != lab0).mean()))
GF = {"+x": (1, 0, 0), "-x": (-1, 0, 0), "+z": (0, 0, 1), "-z": (0, 0, -1)}[kd["forward_in_game"]]      # game axes -> Blender (x, -z, y)
fb_ = np.array([GF[0], -GF[2], GF[1]], float); fm = R.T @ fb_; um = R.T @ np.array([0, 0, 1.0]); ax_ = int(np.argmax(np.abs(fm))); fwd = ("+" if fm[ax_] > 0 else "-") + "xyz"[ax_]
print("MASTER forward", fwd, [round(x, 2) for x in fm], "up", [round(x, 2) for x in um])
np.savez(os.path.join(out, "mesh.npz"), cen=cen, area=area, fa=fa, fb=fb, el=el, nrm=nrm, lab=lab, fwd=np.array(fm), up=np.array(um))
np.save(os.path.join(out, "labels.npy"), lab); np.savez(os.path.join(out, "reg.npz"), R=R, s=s, sh=sh, diag=diag)
json.dump(dict(forward=fwd, game_forward=kd['forward_in_game'], scale_kd=kd['scale'], modules=mods, R=R.tolist(), s=s, sh=sh.tolist(), score=score, area_share={m: round(float(area[lab == mid[m]].sum() / area.sum()), 4) for m in mods}), open(os.path.join(out, "stage1.json"), "w"), indent=1)
# colour preview
pal = {i: c for i, c in enumerate([(0.9,0.3,0.3),(0.3,0.5,0.95),(0.3,0.8,0.4),(0.95,0.8,0.2),(0.7,0.4,0.9),(0.2,0.8,0.8),(0.9,0.55,0.2),(0.6,0.6,0.6)])}
M.paint_by_group(mo, {i: np.nonzero(lab == i)[0].tolist() for i in range(len(mods))}, pal)
sc = M._scene(480); import math
co = np.array([v.co[:] for v in me.vertices]); ctr = (co.max(0) + co.min(0)) / 2; size = float((co.max(0) - co.min(0)).max()) * 1.15
for k, az in enumerate((0.6, 0.6 + math.pi / 2, 0.6 + math.pi, 0.6 + 1.5 * math.pi)):
    M.cam_view(ctr, size, az, 0.35)
    bpy.data.objects['cam'].location = Vector(ctr) + (bpy.data.objects['cam'].location - Vector(ctr)).normalized() * size * 3; sc.render.filepath = os.path.join(out, "labels_%d.png" % k); bpy.ops.render.render(write_still=True)
print("MODS", mods)
