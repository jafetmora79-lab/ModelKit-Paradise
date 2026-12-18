"""NEURAL FRAME check render: cut pieces with their ORIGINAL texture, exploded (modules apart, pieces apart within a module).

  blender -b -P tools/mecha/nf_explode.py -- <pieces.blend> <in.glb> <out.png> [view_px=700] [explode=1.0] [--numbers]
Views: front, back, right. Reads only; the .blend and GLB are not modified.
"""
import sys, os, json, math
import numpy as np
import bpy
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
flags = [a for a in argv if a.startswith("--")]; argv = [a for a in argv if not a.startswith("--")]
BLEND, GLB, OUTP = (os.path.abspath(a) for a in argv[:3])
PX = int(argv[3]) if len(argv) > 3 else 700
EX = float(argv[4]) if len(argv) > 4 else 1.0

bpy.ops.wm.open_mainfile(filepath=BLEND)
pieces = [o for o in bpy.data.objects if o.type == "MESH"]
if not all(im.has_data for im in bpy.data.images):           # texture not packed: take it from the GLB again
    bpy.ops.import_scene.gltf(filepath=GLB)
    src = [o for o in bpy.context.selected_objects if o.type == "MESH"][0]; mat = src.data.materials[0]
    for p in pieces: p.data.materials[0] = mat
    bpy.data.objects.remove(src)

def stats(o):
    v = np.empty(len(o.data.vertices) * 3); o.data.vertices.foreach_get("co", v); v = v.reshape(-1, 3)
    n = np.empty(len(o.data.polygons) * 3); o.data.polygons.foreach_get("normal", n); n = n.reshape(-1, 3)
    a = np.empty(len(o.data.polygons)); o.data.polygons.foreach_get("area", a)
    orig = np.empty(len(o.data.polygons), np.int32); o.data.attributes["nf_orig"].data.foreach_get("value", orig)
    nn = (n * (a * orig)[:, None]).sum(0); nn /= max(np.linalg.norm(nn), 1e-9)
    return v.mean(0), nn, v
info = {p.name: stats(p) for p in pieces}
import re                                                     # "38_shin_R" (cut) or "Leg_R_Shin_Armour_2" (connected)
mod = {p.name: p.name.split("_", 1)[1] if p.name[0].isdigit() else re.sub(r"_(Armour|Frame)_\d+$", "", p.name) for p in pieces}
allv = np.concatenate([info[p.name][2] for p in pieces]); H = np.ptp(allv[:, 2]); zmid = (allv[:, 2].min() + allv[:, 2].max()) / 2
C0 = np.array([0, 0, np.percentile(allv[:, 2], 50)])
mc = {}
for m in set(mod.values()):
    mc[m] = np.mean([info[n][0] for n in info if mod[n] == m], 0)
for p in pieces:
    c, nn, _ = info[p.name]; m = mod[p.name]
    off = (mc[m] - C0) * 0.45 + (c - mc[m]) * 0.7 + nn * 0.05
    p.location = Vector(off * EX)

sc = bpy.context.scene
for o in [o for o in bpy.data.objects if o.type != "MESH"]: bpy.data.objects.remove(o)
sc.render.engine = "BLENDER_WORKBENCH"
sc.display.shading.light = "STUDIO"; sc.display.shading.color_type = "TEXTURE"; sc.display.shading.show_cavity = False
sc.view_settings.view_transform = "Standard"
w = bpy.data.worlds.new("w"); sc.world = w; w.color = (0.30, 0.31, 0.33)
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam
cam.data.type = "ORTHO"
ext = np.concatenate([info[p.name][2] + np.array(p.location) for p in pieces])
span = max(np.ptp(ext[:, 0]), np.ptp(ext[:, 1]), np.ptp(ext[:, 2]) / 1.25)
cam.data.ortho_scale = max(np.ptp(ext[:, 2]), np.ptp(ext[:, 0]) * 1.25) * 1.04
sc.render.resolution_x, sc.render.resolution_y = PX, int(PX * 1.25)
zc = (ext[:, 2].min() + ext[:, 2].max()) / 2
tmp = []
txt = bpy.data.materials.new("t"); txt.diffuse_color = (1, 1, 0.2, 1)
for vn, d in (("front", Vector((0, -1, 0))), ("back", Vector((0, 1, 0))), ("right", Vector((-1, 0, 0)))):
    cam.location = d * 8 + Vector((0, 0, zc)); cam.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
    added = []
    if "--numbers" in flags:
        for p in pieces:
            c, nn, _ = info[p.name]
            if np.dot(nn, d[:]) < 0.2: continue
            cu = bpy.data.curves.new("n", "FONT"); cu.body = p.name.split("_")[0].lstrip("0"); cu.size = 0.035
            cu.align_x = "CENTER"; cu.align_y = "CENTER"; cu.materials.append(txt)
            t = bpy.data.objects.new("n", cu); sc.collection.objects.link(t)
            t.location = Vector(c) + p.location + d * 1.5; t.rotation_euler = cam.rotation_euler; added.append(t)
    sc.render.filepath = OUTP + ".%s.png" % vn; bpy.ops.render.render(write_still=True); tmp.append(sc.render.filepath)
    for o in added: bpy.data.objects.remove(o)
ims = [bpy.data.images.load(p) for p in tmp]
w_, h_ = ims[0].size
sheet = np.zeros((h_, w_ * len(ims), 4), np.float32)
for k, im in enumerate(ims):
    a = np.empty(w_ * h_ * 4, np.float32); im.pixels.foreach_get(a); sheet[:, k * w_:(k + 1) * w_] = a.reshape(h_, w_, 4)
out = bpy.data.images.new("sheet", w_ * len(ims), h_); out.pixels.foreach_set(sheet.ravel())
out.filepath_raw = OUTP; out.file_format = "PNG"; out.save()
for p in tmp: os.remove(p)
print("wrote", OUTP)
