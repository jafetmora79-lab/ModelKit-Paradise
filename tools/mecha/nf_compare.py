"""NEURAL FRAME check (c): reassembled pieces vs the original GLB, same cameras, light and texture (Workbench).

  blender -b -P tools/mecha/nf_compare.py -- <pieces.blend> <in.glb> <out.png> [view_px=640]
Sheet rows: original / assembled / |difference| x4 (red where > 32/255). Prints and writes <out>.json with per-view
mean abs difference (0-255) and the share of pixels differing by more than 8 and 32 levels. Reads only.
"""
import sys, os, json
import numpy as np
import bpy
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
SANITY = "--sanity" in argv; argv = [a for a in argv if a != "--sanity"]     # self-test: one piece moved 1 cm must show up
BLEND, GLB, OUTP = (os.path.abspath(a) for a in argv[:3])
PX = int(argv[3]) if len(argv) > 3 else 640

bpy.ops.wm.open_mainfile(filepath=BLEND)
pieces = [o for o in bpy.data.objects if o.type == "MESH"]
for o in [o for o in bpy.data.objects if o.type != "MESH"]: bpy.data.objects.remove(o)
for p in pieces: p.location = (0, 0, 0)
if SANITY: max(pieces, key=lambda o: len(o.data.polygons)).location.x = 0.01
bpy.ops.import_scene.gltf(filepath=GLB)
orig = [o for o in bpy.context.selected_objects if o.type == "MESH"][0]
for p in pieces:
    if not all(im.has_data for im in bpy.data.images if im.users): p.data.materials[0] = orig.data.materials[0]

sc = bpy.context.scene
sc.render.engine = "BLENDER_WORKBENCH"
sc.display.shading.light = "STUDIO"; sc.display.shading.color_type = "TEXTURE"; sc.display.shading.show_cavity = False
sc.view_settings.view_transform = "Standard"
sc.render.resolution_x, sc.render.resolution_y = PX, int(PX * 1.25)
w = bpy.data.worlds.new("w"); sc.world = w; w.color = (0.30, 0.31, 0.33)
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam
v = np.array([x.co[:] for x in orig.data.vertices]); H = np.ptp(v[:, 2]); zc = (v[:, 2].min() + v[:, 2].max()) / 2
cam.data.type = "ORTHO"; cam.data.ortho_scale = H * 1.06

def shot(path):
    sc.render.filepath = path; bpy.ops.render.render(write_still=True)
    im = bpy.data.images.load(path); a = np.empty(im.size[0] * im.size[1] * 4, np.float32); im.pixels.foreach_get(a)
    out = a.reshape(im.size[1], im.size[0], 4)[:, :, :3].copy(); bpy.data.images.remove(im); os.remove(path); return out

rows = [[], [], []]; stats = {}
for vn, d in (("front", Vector((0, -1, 0))), ("back", Vector((0, 1, 0))), ("right", Vector((-1, 0, 0))), ("left", Vector((1, 0, 0)))):
    cam.location = d * 6 + Vector((0, 0, zc)); cam.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
    for o in pieces: o.hide_render = True
    orig.hide_render = False; a = shot(OUTP + ".o.png")
    orig.hide_render = True
    for o in pieces: o.hide_render = False
    b = shot(OUTP + ".a.png")
    df = np.abs(a - b).max(2) * 255
    fg = (np.abs(a - np.array([0.30, 0.31, 0.33])).max(2) > 0.02) | (np.abs(b - np.array([0.30, 0.31, 0.33])).max(2) > 0.02)
    stats[vn] = dict(mean_abs=round(float(df[fg].mean()), 2), over8=round(float((df[fg] > 8).mean()), 4), over32=round(float((df[fg] > 32).mean()), 4))
    heat = np.clip(np.repeat((df / 255 * 4)[..., None], 3, 2), 0, 1); heat[df > 32] = [1, 0, 0]
    rows[0].append(a); rows[1].append(b); rows[2].append(heat)
    print(vn, stats[vn], flush=True)
sheet = np.concatenate([np.concatenate(r, 1) for r in rows[::-1]], 0)   # Blender rows start at the bottom
sheet = np.concatenate([sheet, np.ones(sheet.shape[:2] + (1,), np.float32)], 2)
out = bpy.data.images.new("sheet", sheet.shape[1], sheet.shape[0]); out.pixels.foreach_set(sheet.astype(np.float32).ravel())
out.filepath_raw = OUTP; out.file_format = "PNG"; out.save()
json.dump(stats, open(OUTP + ".json", "w"), indent=1)
print("wrote", OUTP)
