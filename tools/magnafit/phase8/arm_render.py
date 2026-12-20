"""blender -b -P arm_render.py -- <master name> <albedo> <master.npz> <labels.npz> <out prefix> [mode: tex|label|both]
labels.npz: arm (face ids into master), lab (int label per arm face), colors (n_labels x 3 rgb 0..1, optional).
Renders the left arm (shoulder .. fingertips) from fixed views with Workbench."""
import sys, os
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, os.path.join(HERE, "..")); sys.path.insert(0, os.path.join(HERE, "..", "fused"))
import bpy, numpy as np
import mlib as M
from mathutils import Vector
master, albedo, mnpz, lnpz, pre = sys.argv[sys.argv.index("--") + 1:][:5]
mode = sys.argv[sys.argv.index("--") + 6] if len(sys.argv) > sys.argv.index("--") + 6 else "both"
mo = M.load_master(master); me = mo.data
bpy.data.objects.remove(mo); z = np.load(mnpz); L = np.load(lnpz); arm = L["arm"]; lab = L["lab"]
tri = z["tri"][arm]; co = z["co"]
uvl = np.empty(len(me.loops) * 2, np.float32); me.uv_layers.active.data.foreach_get("uv", uvl); uvl = uvl.reshape(-1, 2)
ls = np.empty(len(me.polygons), np.int64); me.polygons.foreach_get("loop_start", ls)
used = np.unique(tri); remap = -np.ones(len(co), int); remap[used] = np.arange(len(used))
mesh = bpy.data.meshes.new("arm"); mesh.from_pydata([tuple(c) for c in co[used]], [], [tuple(remap[t]) for t in tri]); mesh.update()
uvl_new = mesh.uv_layers.new(name="UVMap"); u = np.stack([uvl[ls[arm]], uvl[ls[arm] + 1], uvl[ls[arm] + 2]], 1).reshape(-1, 2)
uvl_new.data.foreach_set("uv", u.reshape(-1))
ob = bpy.data.objects.new("arm", mesh); bpy.context.scene.collection.objects.link(ob)
for p in mesh.polygons: p.use_smooth = True
img = bpy.data.images.load(os.path.abspath(albedo)); m = bpy.data.materials.new("kit"); m.use_nodes = True
tn = m.node_tree.nodes.new("ShaderNodeTexImage"); tn.image = img; m.node_tree.links.new(tn.outputs[0], m.node_tree.nodes["Principled BSDF"].inputs[0]); mesh.materials.append(m)
cols = L["colors"] if "colors" in L.files else np.array([[0.5, 0.5, 0.5]] * (lab.max() + 1))
ca = mesh.color_attributes.new("lab", 'FLOAT_COLOR', 'CORNER'); ca.data.foreach_set("color", np.repeat(np.concatenate([cols[lab % len(cols)], np.ones((len(lab), 1))], 1), 3, axis=0).reshape(-1))
mesh.color_attributes.active_color = ca; mesh.color_attributes.render_color_index = mesh.color_attributes.find('lab')
pts = co[used]; lo, hi = pts.min(0), pts.max(0); c = (lo + hi) / 2; r = float(np.linalg.norm(hi - lo))
sc = bpy.context.scene; sc.render.engine = 'BLENDER_WORKBENCH'; sc.render.resolution_x = sc.render.resolution_y = int(os.environ.get("RES", 900))
sh = sc.display.shading; sh.light = 'STUDIO'; sh.show_backface_culling = False; sh.show_cavity = False
sc.world = bpy.data.worlds.new("w"); sc.world.color = (0.92, 0.92, 0.94)
cam = bpy.data.objects.new("c", bpy.data.cameras.new("c")); sc.collection.objects.link(cam); sc.camera = cam; cam.data.type = 'ORTHO'
axis = Vector((0.30, -0.10, -0.67)).normalized()
views = {"front": Vector((0, -1, 0)), "back": Vector((0, 1, 0)), "outer": Vector((-1, 0, 0)), "inner": Vector((1, 0, 0))}
only = os.environ.get("VIEWS"); 
if only: views = {k: v for k, v in views.items() if k in only.split(",")}
from mathutils import Matrix
for ct, tag in (("TEXTURE", "tex"), ("VERTEX", "lab")):
    if mode not in (tag, "both"): continue
    sh.color_type = ct
    for n, d in views.items():
        d = d.normalized(); up = (axis - d * axis.dot(d)).normalized(); xc = up.cross(d).normalized()
        cam.matrix_world = Matrix(((xc.x, up.x, d.x, 0), (xc.y, up.y, d.y, 0), (xc.z, up.z, d.z, 0), (0, 0, 0, 1)))
        P = [(Vector(p) - Vector(c)) for p in pts[::7]]; ext = max(max(abs(q.dot(xc)) for q in P), max(abs(q.dot(up)) for q in P)) * 2.15
        cam.location = Vector(c) + d * r * 3; cam.data.ortho_scale = ext
        sc.render.filepath = os.path.abspath(f"{pre}_{tag}_{n}.png"); bpy.ops.render.render(write_still=True)
print("ARM_RENDER", len(arm), "faces, size", round(r, 3), "centre", [round(float(x), 3) for x in c])
