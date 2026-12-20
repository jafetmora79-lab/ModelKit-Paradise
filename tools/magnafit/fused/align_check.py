"""blender -b -P align_check.py -- <old blockout glb> <new blockout glb>   prints the extra Z turn (0/90/180/270) that makes the new kit coincide with the old one, and the residual"""
import sys, numpy as np, bpy
from mathutils import kdtree, Vector
a = sys.argv[sys.argv.index("--") + 1:]
def load(p):
    bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=p)
    pts = []
    for o in bpy.data.objects:
        if o.type == 'MESH': pts += [(o.matrix_world @ v.co)[:] for v in list(o.data.vertices)[::7]]
    return np.array(pts)
A = load(a[0]); B = load(a[1]); bb = lambda P: (P.min(0), P.max(0))
print("OLD bbox", [round(x, 3) for x in bb(A)[0]], [round(x, 3) for x in bb(A)[1]]); print("NEW bbox", [round(x, 3) for x in bb(B)[0]], [round(x, 3) for x in bb(B)[1]])
kd = kdtree.KDTree(len(A))
for i, p in enumerate(A): kd.insert(Vector(p), i)
kd.balance()
for r in (0, 90, 180, 270):
    t = np.radians(r); R = np.array([[np.cos(t), -np.sin(t), 0], [np.sin(t), np.cos(t), 0], [0, 0, 1]]); C = B @ R.T
    d = np.mean([kd.find(Vector(p))[2] for p in C[::5]]); print("ROT", r, "mean dist", round(float(d), 4))
