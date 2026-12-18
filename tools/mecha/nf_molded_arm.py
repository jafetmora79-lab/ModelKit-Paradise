"""Molded-plastic proof of concept for the Phantom right arm (10 parts). Blender + numpy, no Meshy.
  blender -b -P tools/mecha/nf_molded_arm.py -- <phantom_blockout.glb (unsmoothed original)> <outdir> [stage]
Stage 1: armour pieces become thin molded shells (distance-field layer around the original outer skin, exact boolean), the leftover
         core goes to the frame it sits on, so shell and frame mate exactly. Original outer faces are untouched."""
import sys, os, time, json, numpy as np, bpy
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import nf_molded_lib as L
SRC, OUT = os.path.abspath(sys.argv[sys.argv.index("--") + 1]), os.path.abspath(sys.argv[sys.argv.index("--") + 2])
os.makedirs(OUT, exist_ok=True); T0 = time.time()
def log(*a): print("[%5.0fs]" % (time.time() - T0), *a, flush=True)
GREY = np.array([0.9138, 0.1995]); THICK = 0.03
ARM = ["Upper_Frame_1", "Upper_Frame_2", "Upper_Armour_1", "Upper_Armour_2", "Upper_Armour_3", "Fore_Frame_1", "Fore_Frame_2", "Fore_Armour_1", "Fore_Armour_2", "Hand"]
SHELL_ON = {"Upper_Armour_1": "Upper_Frame_1", "Upper_Armour_2": "Upper_Frame_2", "Upper_Armour_3": "Upper_Frame_1",
            "Fore_Armour_1": "Fore_Frame_1", "Fore_Armour_2": "Fore_Frame_2"}      # armour -> frame that receives its core (marker parent)
bpy.ops.wm.read_factory_settings(use_empty=True)
S = L.read_soups(SRC, ["Arm_R_" + n for n in ARM])
obj = {}
for n in ARM:
    P, N, U = S["Arm_R_" + n]; obj[n] = L.clean_obj(L.mesh_from(n, P, U)); log("loaded", n, "vol %.4f" % L.volume(obj[n]))
skin = {n: (S["Arm_R_" + n][0], S["Arm_R_" + n][2]) for n in ARM}
res = {}
for a, f in SHELL_ON.items():
    P, U = skin[a]; same = (np.abs(U - U[:, :1]).max(axis=(1, 2)) < 1e-5) & (np.abs(U[:, 0] - GREY).max(1) < 2e-4)
    Pl = L.skin_layer(P[~same], THICK); lay = L.mesh_from("lay", Pl, np.tile(GREY, (len(Pl), 3, 1)), healing=False)
    shell = L.clean_obj(L.booln(obj[a], lay, "INTERSECT")); core = L.clean_obj(L.booln(obj[a], lay, "DIFFERENCE"))
    obj[f] = L.clean_obj(L.booln(obj[f], core, "UNION"))
    log("%-15s shell %.4f core %.4f -> %s now %.4f, nm %d" % (a, L.volume(shell), L.volume(core), f, L.volume(obj[f]), L.nonmanifold(obj[f])))
    obj[a] = shell
out = {}
for n in ARM:
    P, U = L.soup_of(obj[n]); out[n + "__P"] = P; out[n + "__U"] = U
np.savez_compressed(os.path.join(OUT, "stage1.npz"), **out); log("stage 1 saved")
