"""Remove loose shards from an installed kit: separate pieces of at most MAX triangles that hang on nothing (left over from an old cut).
  python -I tools/magnafit/drop_shards.py <kit> <Part> [<Part> ...] [--write]
Only the index list of the affected part gets shorter; no vertex, normal, UV or other triangle changes. Rebuild paint maps and bags afterwards."""
import json, struct, sys
import numpy as np
kit = sys.argv[1]; MAX = 4
for suffix in ("blockout", "parts_flat"):
    path = f"assets/kits/{kit}/{kit}_{suffix}.glb"; b = bytearray(open(path, "rb").read()); n = struct.unpack("<I", b[12:16])[0]; j = json.loads(b[20:20 + n]); base = 28 + n; cut = 0
    def acc(i):
        a = j["accessors"][i]; v = j["bufferViews"][a["bufferView"]]; k = {"SCALAR": 1, "VEC3": 3}[a["type"]]; dt = {5126: "<f4", 5123: "<u2", 5125: "<u4"}[a["componentType"]]
        assert "byteStride" not in v; o = base + v.get("byteOffset", 0) + a.get("byteOffset", 0); return np.frombuffer(b, dt, a["count"] * k, o).reshape(-1, k), o, dt
    for node in j["nodes"]:
        if "mesh" not in node or node["name"] not in sys.argv[2:]: continue
        prims = j["meshes"][node["mesh"]]["primitives"]; P = []; F = []; at = 0
        for pr in prims: p = acc(pr["attributes"]["POSITION"])[0]; i = acc(pr["indices"])[0].reshape(-1, 3).astype(int); P.append(p); F.append(i + at); at += len(p)
        P = np.concatenate(P); inv = np.unique(P.round(5), axis=0, return_inverse=True)[1].ravel(); T = [inv[f] for f in F]; tri = np.concatenate(T)
        lab = np.arange(len(tri)); edge = {}
        def find(x):
            while lab[x] != x: lab[x] = lab[lab[x]]; x = lab[x]
            return x
        for t, (x, y, z) in enumerate(tri):
            for e in ((x, y), (y, z), (z, x)):
                e = (min(e), max(e)); lab[find(t)] = find(edge.setdefault(e, t))
        roots = np.array([find(t) for t in range(len(tri))]); size = np.bincount(roots, minlength=len(tri)); bad = size[roots] <= MAX
        if not bad.any() or bad.all(): continue
        at = 0; empty = []
        for pr, f in zip(prims, F):
            k = bad[at:at + len(f)]; at += len(f)
            if not k.any(): continue
            if k.all(): empty.append(pr); cut += len(k); print(suffix, node["name"], "dropped a whole surface of", len(k)); continue      # glTF allows no empty surface
            idx, o, dt = acc(pr["indices"]); keep = idx.reshape(-1, 3)[~k].astype(dt); raw = keep.tobytes(); print(suffix, node["name"], "dropped", int(k.sum()), "of", len(k)); cut += int(k.sum())
            b[o:o + len(raw)] = raw; a = j["accessors"][pr["indices"]]; a["count"] = keep.size; a.pop("min", None); a.pop("max", None)
        for pr in empty: prims.remove(pr)
    if cut and "--write" in sys.argv:
        t = json.dumps(j, separators=(",", ":")).encode(); t += b" " * (-len(t) % 4); body = bytes(b[base:])
        open(path, "wb").write(struct.pack("<4sII", b"glTF", 2, 28 + len(t) + len(body)) + struct.pack("<I4s", len(t), b"JSON") + t + struct.pack("<I4s", len(body), b"BIN\0") + body)
