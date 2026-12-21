"""Review renders for the Azure Emperor.  blender -b --factory-startup -P tools/dragon/sheets.py -- OUTDIR
Original textured master (4K texture) against the installed kit (2K texture) in one camera and light; exploded
colour-coded view; loose parts with their pegs and sockets.  compose.py turns the frames into sheets."""
import bpy, sys, math, os, json, colorsys
from mathutils import Vector, Matrix
out = sys.argv[sys.argv.index("--") + 1]; os.makedirs(out, exist_ok=True)
K = "assets/kits/azure_emperor/azure_emperor"
bpy.ops.wm.read_factory_settings(use_empty=True); SC = bpy.context.scene
def load(path):
    before = set(bpy.data.objects); bpy.ops.import_scene.gltf(filepath=os.path.abspath(path))
    new = [o for o in bpy.data.objects if o not in before]; meshes = [o for o in new if o.type == "MESH"]
    for o in meshes: m = o.matrix_world.copy(); o.parent = None; o.matrix_world = m
    for o in new:
        if o.type != "MESH": bpy.data.objects.remove(o)
    return meshes
orig = load("source/dragon/textured.glb"); kit = load(K + "_blockout.glb")
bpy.context.view_layer.update()
def bounds(objs):
    pts = [o.matrix_world @ Vector(c) for o in objs for c in o.bound_box]
    return Vector(min(p[i] for p in pts) for i in range(3)), Vector(max(p[i] for p in pts) for i in range(3))
for o in orig: o.matrix_world = Matrix.Rotation(math.pi / 2, 4, "Z") @ Matrix.Scale(6.3, 4) @ o.matrix_world
bpy.context.view_layer.update()
a, b = bounds(orig); c, d = bounds(kit)
for o in orig: o.matrix_world = Matrix.Translation((c + d) / 2 - (a + b) / 2) @ o.matrix_world
img = bpy.data.images.load(os.path.abspath(K + "_albedo.png"))
mat = bpy.data.materials.new("kit"); mat.use_nodes = True; tn = mat.node_tree.nodes.new("ShaderNodeTexImage"); tn.image = img
mat.node_tree.links.new(tn.outputs["Color"], mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"]); mat.node_tree.nodes.active = tn
for o in kit:
    o.data.materials.clear(); o.data.materials.append(mat)
    for p in o.data.polygons: p.material_index = 0
SC.render.engine = "BLENDER_WORKBENCH"; SH = SC.display.shading; SH.light = "STUDIO"; SH.color_type = "TEXTURE"; SH.show_cavity = False
SC.view_settings.view_transform = "Standard"; SC.render.film_transparent = True
cam = bpy.data.cameras.new("c"); cam.type = "ORTHO"; co = bpy.data.objects.new("c", cam); SC.collection.objects.link(co); SC.camera = co
centre = (c + d) / 2; size = d - c
def shot(name, direction, width, at, res, up="Y"):
    v = Vector(direction).normalized(); co.location = at + v * 60
    co.rotation_euler = (-v).to_track_quat("-Z", "Y").to_euler()
    cam.ortho_scale = width; cam.clip_end = 500; SC.render.resolution_x, SC.render.resolution_y = res
    SC.render.filepath = os.path.abspath(os.path.join(out, name + ".png")); bpy.ops.render.render(write_still=True)
def show(objs):
    for o in orig + kit: o.hide_render = o not in objs
W = max(size.x, size.z * 1.6) * 1.08
VIEWS = {"left": ((0, -1, 0), W, (900, 560)), "right": ((0, 1, 0), W, (900, 560)), "front": ((1, 0, 0), max(size.y, size.z) * 1.08, (560, 560)),
         "back": ((-1, 0, 0), max(size.y, size.z) * 1.08, (560, 560)), "top": ((0, 0.001, 1), W, (900, 360)), "quarter": ((0.7, -0.65, 0.32), W * 0.95, (900, 620))}
head = bounds([o for o in kit if o.name.startswith("Head")])
for who, objs in (("orig", orig), ("kit", kit)):
    show(objs)
    for n, (dr, w, res) in VIEWS.items(): shot(f"{who}_{n}", dr, w, centre, res)
    shot(f"{who}_head", (0.55, -0.8, 0.2), (head[1] - head[0]).length * 0.8, (head[0] + head[1]) / 2, (900, 700))
# ---- exploded and loose parts, colour coded
SH.color_type = "OBJECT"; SH.show_cavity = True; show(kit)
kit.sort(key=lambda o: o.name)
for i, o in enumerate(kit): o.color = (*colorsys.hsv_to_rgb((i * 0.381) % 1.0, 0.6, 0.95 if i % 2 else 0.7), 1)
home = {o: o.matrix_world.copy() for o in kit}
for o in kit:
    lo, hi = bounds([o]); v = (lo + hi) / 2 - centre
    o.matrix_world = Matrix.Translation(Vector((v.x * 0.45, v.y * 2.2, v.z * 0.9))) @ home[o]
bpy.context.view_layer.update(); lo, hi = bounds(kit)
shot("exploded", (0.35, -0.9, 0.28), max((hi - lo).x, (hi - lo).z * 1.6) * 1.05, (lo + hi) / 2, (1800, 1150))
for o in kit: o.matrix_world = home[o]
# ---- loose parts seen into their joints: aim at each connector along its axis
R = json.load(open("source/dragon/report.json")); J = {j["child"]: j for j in R["joints"]}
SH.color_type = "SINGLE"; SH.single_color = (0.55, 0.58, 0.64)
def bl(p): return Vector((p[0], p[1], p[2]))                 # report axes are source Blender coordinates
ROT = Matrix.Rotation(math.pi / 2, 4, "Z")
for name in ("Body_2", "Neck_2", "Tail_1", "Leg_FL_Upper", "Leg_FL_Paw", "Head_Horn_R", "Head_Skull", "Blades_Body_2", "Hips", "Chest_Core"):
    o = next(x for x in kit if x.name == name); show([o]); lo, hi = bounds([o]); at = (lo + hi) / 2; w = (hi - lo).length * 1.05
    j = J.get(name)
    if j and j["peg"]:                                        # the peg side of this part
        v = ROT @ bl(j["peg"]["axis"]); shot("peg_" + name, tuple(v + Vector((0.45, -0.35, 0.3))), w, at, (420, 420))
    kids = [k for k in R["joints"] if k["parent"] == name and k["peg"]]
    if kids:                                                  # the socket side: facing its first child
        v = -(ROT @ bl(kids[0]["peg"]["axis"])); shot("socket_" + name, tuple(v + Vector((0.35, -0.3, 0.25))), w, at, (420, 420))
print("RENDERED")
