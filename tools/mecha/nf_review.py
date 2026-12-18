"""NEURAL FRAME review sheet: every piece in its own colour with its number, front / back / right / left (Workbench, cheap).

  blender -b -P tools/mecha/nf_review.py -- <in.glb> <analysis_dir> <out.png> [view_px=640] [--joints]
  (or python -I tools/mecha/nf_review.py ... with the pip bpy module)
Reads labels_full.npy and parts.json from analysis_dir (labels = one int per source triangle, glTF order).
--joints also draws the skeleton.json joints as red balls. Nothing is modified; the GLB is only read.
"""
import sys, os, json, math
import numpy as np
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
flags = [a for a in argv if a.startswith("--")]; argv = [a for a in argv if not a.startswith("--")]
SRC, ADIR, OUTP = os.path.abspath(argv[0]), os.path.abspath(argv[1]), os.path.abspath(argv[2])
PX = int(argv[3]) if len(argv) > 3 else 640
lab = np.load(os.path.join(ADIR, "labels_full.npy")).astype(np.int64)
rep = json.load(open(os.path.join(ADIR, "parts.json")))
NL = int(lab.max()) + 1

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)
obj = [o for o in bpy.context.scene.objects if o.type == "MESH"][0]
me = obj.data
assert len(me.polygons) == len(lab)
me.materials.clear()
def mat(name, rgb):
    m = bpy.data.materials.new(name); m.diffuse_color = (*rgb, 1.0); return m
import colorsys
for r in range(NL):
    h = (r * 0.618034) % 1.0; s = 0.55 + 0.35 * ((r * 7) % 3) / 2; v = 0.95 - 0.25 * ((r * 5) % 2)
    me.materials.append(mat("L%d" % r, colorsys.hsv_to_rgb(h, s, v)))
me.polygons.foreach_set("material_index", lab.astype(np.int32))
me.update()

M = np.array(obj.matrix_world)
V = np.empty(len(me.vertices) * 3); me.vertices.foreach_get("co", V); V = V.reshape(-1, 3) @ M[:3, :3].T + M[:3, 3]
F = np.empty(len(me.polygons) * 3, np.int64); me.polygons.foreach_get("vertices", F); F = F.reshape(-1, 3)
C = V[F].mean(1); Nn = np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]]); Nn /= np.maximum(np.linalg.norm(Nn, axis=1, keepdims=True), 1e-20)
bvh = BVHTree.FromPolygons([tuple(v) for v in V], [tuple(f) for f in F])
zmid = (V[:, 2].min() + V[:, 2].max()) / 2; H = V[:, 2].max() - V[:, 2].min()

sc = bpy.context.scene
sc.render.engine = "BLENDER_WORKBENCH"
sc.display.shading.light = "STUDIO"; sc.display.shading.color_type = "MATERIAL"
sc.display.shading.show_cavity = True
sc.render.resolution_x, sc.render.resolution_y = PX, int(PX * 1.25)
sc.render.film_transparent = False
w = bpy.data.worlds.new("w"); sc.world = w; w.color = (0.12, 0.12, 0.13)
sc.view_settings.view_transform = "Standard"
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam
cam.data.type = "ORTHO"; cam.data.ortho_scale = H * 1.06

white, black, red = mat("disc", (1, 1, 1)), mat("txt", (0, 0, 0)), mat("joint", (1, 0, 0))
if "--joints" in flags and os.path.exists(os.path.join(ADIR, "skeleton.json")):
    sk = json.load(open(os.path.join(ADIR, "skeleton.json")))
    pts = [sk["neck"], sk["waist"]] + [sk[s][j] for s in ("R", "L") for j in ("shoulder", "elbow", "wrist", "hand_tip", "hip", "knee", "ankle")]
    for p in pts:
        bpy.ops.mesh.primitive_uv_sphere_add(radius=0.018, location=p); bpy.context.object.data.materials.append(red)

VIEWS = [("front", Vector((0, -1, 0))), ("back", Vector((0, 1, 0))), ("right", Vector((-1, 0, 0))), ("left", Vector((1, 0, 0)))]
tmp = []
for vn, dirv in VIEWS:                                # dirv = from the model towards the camera
    cam.location = dirv * 6 + Vector((0, 0, zmid))
    cam.rotation_euler = (-dirv).to_track_quat("-Z", "Y").to_euler()
    added = []
    d = np.array(dirv[:])
    placed = []
    for r in range(NL):
        f = np.nonzero((lab == r) & (Nn @ d > 0.35))[0]
        if len(f) < 5: continue
        sel = f[np.linspace(0, len(f) - 1, min(40, len(f))).astype(int)]
        vis = []
        for i in sel:
            p = Vector(C[i]); o = p + dirv * 3.0
            hit = bvh.ray_cast(o, -dirv, 3.1)
            if hit[2] is not None and lab[hit[2]] == r: vis.append(C[i])
        if len(vis) < max(3, 0.25 * len(sel)): continue
        pos = np.mean(vis, 0)
        # nudge apart from numbers already placed in this view (in the image plane)
        for _ in range(8):
            clash = [q for q in placed if np.linalg.norm((q - pos) - ((q - pos) @ d) * d) < 0.045]
            if not clash: break
            q = clash[0]; off = (pos - q) - ((pos - q) @ d) * d
            off = off / np.linalg.norm(off) if np.linalg.norm(off) > 1e-6 else np.cross(d, [0, 0, 1.0])
            pos = pos + off * 0.02
        placed.append(pos)
        base = Vector(pos) + dirv * 1.5
        bpy.ops.mesh.primitive_circle_add(vertices=20, radius=0.022, fill_type="NGON", location=base)
        disc = bpy.context.object; disc.rotation_euler = cam.rotation_euler; disc.data.materials.append(white)
        cu = bpy.data.curves.new("t%d" % r, "FONT"); cu.body = str(r + 1); cu.size = 0.026; cu.align_x = "CENTER"; cu.align_y = "CENTER"
        cu.materials.append(black)
        to = bpy.data.objects.new("t%d" % r, cu); sc.collection.objects.link(to)
        to.location = base + dirv * 0.01; to.rotation_euler = cam.rotation_euler
        added += [disc, to]
    sc.render.filepath = OUTP + ".%s.png" % vn
    bpy.ops.render.render(write_still=True); tmp.append(sc.render.filepath)
    for o in added: bpy.data.objects.remove(o)

ims = [bpy.data.images.load(p) for p in tmp]
w_, h_ = ims[0].size
sheet = np.zeros((h_, w_ * len(ims), 4), np.float32)
for k, im in enumerate(ims):
    a = np.empty(w_ * h_ * 4, np.float32); im.pixels.foreach_get(a); sheet[:, k * w_:(k + 1) * w_] = a.reshape(h_, w_, 4)
out = bpy.data.images.new("sheet", w_ * len(ims), h_); out.pixels.foreach_set(sheet.ravel())
out.filepath_raw = OUTP; out.file_format = "PNG"; out.save()
for p in tmp: os.remove(p)
print("wrote", OUTP, "pieces", NL)
