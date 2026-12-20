"""blender -b -P arm_extract.py -- <master name> <albedo.png> <fused dir> <out.npz>
Per-face data of the untouched master (read only): position, normal, area, mean albedo colour sampled at the UV centre, module label from the legacy registration (reference only)."""
import sys, os
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, os.path.join(HERE, "..")); sys.path.insert(0, os.path.join(HERE, "..", "fused"))
import bpy, numpy as np
import mlib as M
master, albedo, fdir, out = sys.argv[sys.argv.index("--") + 1:][:4]
mo = M.load_master(master); me = mo.data
img = bpy.data.images.load(os.path.abspath(albedo)); W, H = img.size
px = np.empty(W * H * 4, np.float32); img.pixels.foreach_get(px); px = px.reshape(H, W, 4)[..., :3]
nl = len(me.loops); uv = np.empty(nl * 2, np.float32); me.uv_layers.active.data.foreach_get("uv", uv); uv = uv.reshape(-1, 2)
ls = np.empty(len(me.polygons), np.int64); lt = np.empty(len(me.polygons), np.int64); me.polygons.foreach_get("loop_start", ls); me.polygons.foreach_get("loop_total", lt)
assert (lt == 3).all()
uvc = (uv[ls] + uv[ls + 1] + uv[ls + 2]) / 3.0
xi = np.clip((uvc[:, 0] % 1.0 * W).astype(int), 0, W - 1); yi = np.clip((uvc[:, 1] % 1.0 * H).astype(int), 0, H - 1)
rgb = px[yi, xi]                                              # linear-ish blender float; keep as is (image is sRGB; convert for clustering)
srgb = np.where(rgb <= 0.0031308, rgb * 12.92, 1.055 * np.power(np.clip(rgb, 1e-6, 1), 1 / 2.4) - 0.055)
nv = len(me.vertices); co = np.empty(nv * 3, np.float32); me.vertices.foreach_get("co", co); co = co.reshape(-1, 3)
lv = np.empty(nl, np.int64); me.loops.foreach_get("vertex_index", lv); tri = lv[np.stack([ls, ls + 1, ls + 2], 1)]
d = np.load(os.path.join(fdir, "mesh.npz")); lab = np.load(os.path.join(fdir, "labels.npy"))
np.savez(out, co=co, tri=tri, rgb=srgb.astype(np.float32), lab=lab, nrm=d["nrm"], cen=d["cen"], area=d["area"], uv=uvc)
print("ARM_EXTRACT", len(tri), "faces", "colour sample ok")
