"""blender -b -P preview_comp.py -- <master name> <labels.npy> <out prefix> [az offset]   four-view colour render of the master painted by component"""
import sys, os, math
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, os.path.join(HERE, ".."))
import bpy, numpy as np, mlib as M
from mathutils import Vector
a = sys.argv[sys.argv.index("--") + 1:]; master, npy, pre = a[0], a[1], os.path.abspath(a[2]); lab = np.load(npy)
mo = M.load_master(master); me = mo.data; import colorsys
g = {}
for i in np.unique(lab): g[int(i)] = np.nonzero(lab == i)[0].tolist()
pal = {k: colorsys.hsv_to_rgb((k * 0.381966) % 1.0, 0.5 + 0.4 * ((k % 3) / 2), 0.95 - 0.3 * ((k % 4) / 3)) for k in g}
M.paint_by_group(mo, g, pal); sc = M._scene(520)
co = np.array([v.co[:] for v in me.vertices]); ctr = (co.max(0) + co.min(0)) / 2; size = float((co.max(0) - co.min(0)).max()) * 1.1
for k, az in enumerate((0.6, 0.6 + math.pi / 2, 0.6 + math.pi, 0.6 + 1.5 * math.pi)):
    M.cam_view(ctr, size, az, 0.3); c = bpy.data.objects['cam']; c.location = Vector(ctr) + (c.location - Vector(ctr)).normalized() * size * 3
    sc.render.filepath = "%s_%d.png" % (pre, k); bpy.ops.render.render(write_still=True)
