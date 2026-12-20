"""python tools/magnafit/fused/stage3_recipe.py <kit> <master name> <work dir> <out recipe.json>
Recipe for build_pilot/export_production from the component face partition: components (face partition file + index), connections = every pair of components that share a surface border."""
import sys, os, json
import numpy as np
kit, master, W, out = sys.argv[1:5]; W = os.path.abspath(W)
Z = np.load(os.path.join(W, "mesh.npz")); fa, fb = Z["fa"], Z["fb"]; comp = np.load(os.path.join(W, "comp.npy")); S2 = json.load(open(os.path.join(W, "stage2.json"))); S1 = json.load(open(os.path.join(W, "stage1.json")))
names = S2["names"]; assert (comp >= 0).all()
o = comp[fa] != comp[fb]; pr = {}
for a, b in zip(comp[fa[o]], comp[fb[o]]):
    k = (int(min(a, b)), int(max(a, b))); pr[k] = pr.get(k, 0) + 1
conns = [[names[a], names[b]] for (a, b), c in sorted(pr.items(), key=lambda kv: -kv[1]) if c >= 3]
root = max(range(len(names)), key=lambda i: (names[i].startswith(("abdomen", "mid")), S2["comps"][names[i]]["faces"]))
R = dict(master=master, forward=S1["forward"], roots=[names[root]], cap_mode="flat", rim_flatten=os.path.join(W, "comp.npy"), comment="fused-shell master, face-ownership partition (tools/magnafit/fused)",
         components={n: dict(cat="B", faces_npy=os.path.join(W, "comp.npy"), idx=i) for i, n in enumerate(names)}, connections=conns)
json.dump(R, open(out, "w"), indent=1); print("RECIPE", len(names), "components", len(conns), "connections")
