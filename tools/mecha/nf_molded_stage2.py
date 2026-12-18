"""Stage 2 (numpy only): clean cut walls. harmonic smoothing of every cut wall, then flat shared walls between the frame pairs.
  python -I tools/mecha/nf_molded_stage2.py <outdir> <phantom_orig.glb>"""
import sys, os, time, json, types, numpy as np
sys.modules.setdefault("bpy", types.ModuleType("bpy")); sys.modules.setdefault("bmesh", types.ModuleType("bmesh"))
mu = types.ModuleType("mathutils"); mu.Vector = lambda *a: a; sys.modules["mathutils"] = mu
mb = types.ModuleType("mathutils.bvhtree"); mb.BVHTree = object; sys.modules["mathutils.bvhtree"] = mb
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import nf_molded_lib as L
OUT, ORIG = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2]); GREY = np.array([0.9138, 0.1995]); T0 = time.time()
def log(*a): print("[%5.0fs]" % (time.time() - T0), *a, flush=True)
z = np.load(os.path.join(OUT, "stage1.npz")); names = sorted({k.split("__")[0] for k in z.files})
P = {n: z[n + "__P"].copy() for n in names}; U = {n: z[n + "__U"] for n in names}
shell_names = [n for n in names if "Armour" in n]
shell_pts = np.concatenate([P[n][L.cut_faces(P[n], U[n], GREY)].reshape(-1, 3) for n in shell_names])
shell_pts = shell_pts[::max(1, len(shell_pts) // 2500)]
_t = L.read_soups(ORIG, ["Torso_Frame_4"])["Torso_Frame_4"]                # the torso is not part of this proof: its shoulder wall stays as is
_tp = _t[0][L.cut_faces(_t[0], _t[2], GREY)].reshape(-1, 3); shell_pts = np.concatenate([shell_pts, _tp[::max(1, len(_tp) // 2500)]])
SMOOTH = False        # independent per-part smoothing breaks the exact fit between mating walls: off (see HANDOFF)
for n in names:
    if n in shell_names or not SMOOTH: continue                                    # shells keep their exact offset inner surface
    keep = [(q, 0.012) for q in shell_pts]                            # and so does every frame recess that mates with a shell
    P[n], _, nf, mv = L.smooth_part(P[n], np.zeros_like(P[n]), U[n], GREY, keep, np.cos(np.radians(70.0)))
    log("smoothed %-15s free verts %6d max move %.3f" % (n, nf, mv))
S = L.read_soups(ORIG, ["Arm_R_" + n for n in names]); rep = {}
for a, b in (("Upper_Frame_1", "Upper_Frame_2"), ("Fore_Frame_1", "Fore_Frame_2")):
    pa, ua, _ = S["Arm_R_" + a]; pb, ub, _ = S["Arm_R_" + b]                      # note: read_soups returns P, N, U
    pa, na, ua = S["Arm_R_" + a]; pb, nb, ub = S["Arm_R_" + b]
    ca = pa[L.cut_faces(pa, ua, GREY)].mean(1); cb = pb[L.cut_faces(pb, ub, GREY)].mean(1)
    d = np.concatenate([np.linalg.norm(ca[i:i + 1500, None] - cb[None], axis=2).min(1) for i in range(0, len(ca), 1500)])
    pts = ca[d < 0.012]
    P[a], P[b], nrm, cen = L.warp_flatten(P[a], U[a], P[b], U[b], pts, GREY)
    res = (pts - cen) @ nrm; rep[a + "|" + b] = dict(centre=[round(float(x), 4) for x in cen], contact_tris=int(len(pts)), plane_rms_before=round(float(np.sqrt((res ** 2).mean())), 4), normal=[round(float(x), 3) for x in nrm])
    log("flat wall", a, b, rep[a + "|" + b])
np.savez_compressed(os.path.join(OUT, "stage2.npz"), **{**{n + "__P": P[n] for n in names}, **{n + "__U": U[n] for n in names}})
json.dump(rep, open(os.path.join(OUT, "flatten.json"), "w"), indent=1); log("stage 2 saved")
