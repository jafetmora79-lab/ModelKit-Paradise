"""NEURAL FRAME stage 1: per-face analysis data for a Meshy humanoid (nothing is modified or exported).

  blender -b -P tools/mecha/nf_analyze.py -- <in.glb> <outdir> [proxy_tris=20000]
  (or: python -I tools/mecha/nf_analyze.py <in.glb> <outdir>   with the pip bpy module)

Writes <outdir>/analysis.npz:
  full mesh (source triangle order = glTF primitive order): T (welded vertex ids), P (welded positions),
    col (mean albedo sRGB of 5 samples inside the face), relief (normal-map tilt 1-nz, 0 = flat), area, cen, nrm, f2p
  proxy (ANALYSIS ONLY, never output): PV, PF  -- a COLLAPSE-decimated copy of the welded mesh
  f2p: for each full face, the proxy face nearest to its centroid (labels are transferred back with this)
"""
import sys, os
import numpy as np
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
SRC, OUT = os.path.abspath(argv[0]), os.path.abspath(argv[1])
NPROXY = int(argv[2]) if len(argv) > 2 else 20000
os.makedirs(OUT, exist_ok=True)
open(os.path.join(OUT, ".gdignore"), "w").close()                 # keep Godot from importing work files (.blend!)

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)
obj = [o for o in bpy.context.scene.objects if o.type == "MESH"][0]
me = obj.data
assert len(me.polygons) == sum(1 for p in me.polygons if p.loop_total == 3), "expected an all-triangle mesh"
nt = len(me.polygons)
nv = len(me.vertices)
V = np.empty(nv * 3); me.vertices.foreach_get("co", V)
M = np.array(obj.matrix_world)
V = V.reshape(-1, 3) @ M[:3, :3].T + M[:3, 3]
LV = np.empty(nt * 3, np.int64); me.polygons.foreach_get("vertices", LV); LV = LV.reshape(-1, 3)
UV = np.empty(len(me.loops) * 2); me.uv_layers.active.data.foreach_get("uv", UV); UV = UV.reshape(-1, 3, 2)

# images by role (Base Color / Normal Map)
alb = nmap = None
for n in me.materials[0].node_tree.nodes:
    if n.type == "TEX_IMAGE":
        for o in n.outputs:
            for l in o.links:
                if l.to_socket.name == "Base Color": alb = n.image
                if l.to_node.type == "NORMAL_MAP": nmap = n.image
def pix(im):
    a = np.empty(im.size[0] * im.size[1] * 4, np.float32); im.pixels.foreach_get(a)
    return a.reshape(im.size[1], im.size[0], 4)
A, N = pix(alb), pix(nmap)

def sample(img, uv):
    h, w = img.shape[:2]
    x = np.clip((uv[:, 0] % 1.0) * w, 0, w - 1).astype(np.int64)
    y = np.clip((uv[:, 1] % 1.0) * h, 0, h - 1).astype(np.int64)
    return img[y, x, :3]
c = UV.mean(1)
pts = [c] + [0.55 * c + 0.45 * UV[:, k] for k in range(3)] + [0.8 * c + 0.2 * UV[:, 0]]
col = np.mean([sample(A, p) for p in pts], 0)
nz = np.mean([sample(N, p)[:, 2] * 2 - 1 for p in pts], 0)
relief = 1.0 - np.clip(nz, -1, 1)

# weld (Meshy splits vertices at UV seams)
q = np.round(V / 1e-5).astype(np.int64)
_, inv = np.unique(q, axis=0, return_inverse=True); inv = inv.ravel()
T = inv[LV]
P = np.zeros((inv.max() + 1, 3)); P[inv] = V
a, b, cc = P[T[:, 0]], P[T[:, 1]], P[T[:, 2]]
fn = np.cross(b - a, cc - a); area = np.linalg.norm(fn, axis=1) * 0.5
nrm = fn / np.maximum(area[:, None] * 2, 1e-20)
cen = (a + b + cc) / 3

# analysis proxy
pm = bpy.data.meshes.new("proxy")
pm.from_pydata(P.tolist(), [], T.tolist()); pm.update()
po = bpy.data.objects.new("proxy", pm); bpy.context.collection.objects.link(po)
md = po.modifiers.new("dec", "DECIMATE"); md.decimate_type = "COLLAPSE"; md.ratio = min(1.0, NPROXY / nt); md.use_collapse_triangulate = True
dg = bpy.context.evaluated_depsgraph_get()
pme = bpy.data.meshes.new_from_object(po.evaluated_get(dg))
PV = np.empty(len(pme.vertices) * 3); pme.vertices.foreach_get("co", PV); PV = PV.reshape(-1, 3)
PF = np.empty(len(pme.polygons) * 3, np.int64); pme.polygons.foreach_get("vertices", PF); PF = PF.reshape(-1, 3)
bvh = BVHTree.FromPolygons([tuple(v) for v in PV], [tuple(f) for f in PF])
f2p = np.array([bvh.find_nearest(Vector(p))[2] for p in cen], np.int64)
print("full tris %d  welded verts %d  proxy tris %d  unmapped proxy faces %d" % (nt, len(P), len(PF), len(PF) - len(np.unique(f2p))))
np.savez_compressed(os.path.join(OUT, "analysis.npz"), T=T, P=P, col=col, relief=relief, area=area, cen=cen, nrm=nrm,
                    PV=PV, PF=PF, f2p=f2p)
