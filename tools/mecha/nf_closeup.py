"""NEURAL FRAME check render: one joint taken apart. The child is shown apart: the child's pins end-on and at 45 degrees,
then the parent's sockets, side by side, original texture.
  python -I tools/mecha/nf_closeup.py <conn_dir> <in.glb> <out.png> <child> [<child> ...]   (needs the bpy module)
Reads only."""
import sys, os, json
import numpy as np
import bpy
from mathutils import Vector

D, GLB, OUTP = (os.path.abspath(a) for a in sys.argv[1:4]); CHILDREN = sys.argv[4:]
R = json.load(open(os.path.join(D, "report.json"))); J = {j["child"]: j for j in R["joints"]}
bpy.ops.wm.open_mainfile(filepath=os.path.join(D, "parts.blend"))
bpy.ops.import_scene.gltf(filepath=GLB)
src = [o for o in bpy.context.selected_objects if o.type == "MESH"][0]; mat = src.data.materials[0]; bpy.data.objects.remove(src)
sc = bpy.context.scene
for o in [o for o in bpy.data.objects if o.type != "MESH"]: bpy.data.objects.remove(o)
sc.render.engine = "BLENDER_WORKBENCH"
sc.display.shading.light = "STUDIO"; sc.display.shading.color_type = "TEXTURE"; sc.display.shading.show_cavity = False
sc.view_settings.view_transform = "Standard"
w = bpy.data.worlds.new("w"); sc.world = w; w.color = (0.30, 0.31, 0.33)
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam
cam.data.type = "ORTHO"; sc.render.resolution_x = sc.render.resolution_y = 700
ims = []
for child in CHILDREN:
    j = J[child]; g = j["peg"]; ax = Vector(g["axis"]).normalized()
    for o in bpy.data.objects:
        if o.type == "MESH" and o.data.materials: o.data.materials[0] = mat
    q = Vector(g["point"]); side = ax.orthogonal().normalized()
    # pins stick out of the child along +axis into the parent: child seen end-on and at 45 degrees, then the parent's sockets
    for k, (show, d) in enumerate(((child, ax), (child, (ax + side).normalized()), (j["parent"], -ax))):
        for o in bpy.data.objects:
            if o.type == "MESH": o.hide_render = o.name != show
        cam.location = q + d * 3; cam.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler(); cam.data.ortho_scale = max(0.09, g["radius"] * 14)
        sc.render.filepath = OUTP + ".%s.%d.png" % (child, k); bpy.ops.render.render(write_still=True); ims.append(sc.render.filepath)
L = [bpy.data.images.load(p) for p in ims]; w_, h_ = L[0].size
sheet = np.zeros((h_, w_ * len(L), 4), np.float32)
for k, im in enumerate(L):
    a = np.empty(w_ * h_ * 4, np.float32); im.pixels.foreach_get(a); sheet[:, k * w_:(k + 1) * w_] = a.reshape(h_, w_, 4)
out = bpy.data.images.new("sheet", w_ * len(L), h_); out.pixels.foreach_set(sheet.ravel()); out.filepath_raw = OUTP; out.file_format = "PNG"; out.save()
for p in ims: os.remove(p)
print("wrote", OUTP)
