"""Three-quarter proof of the retail box from the printed faces (offline, not the game renderer).
blender -b --factory-startup -P tools/humanoid/box_3q.py -- RETAIL_DIR OUT.png [W H D]"""
import bpy, math, sys, os
from mathutils import Vector
a = sys.argv[sys.argv.index("--") + 1:]; R = a[0]; out = a[1]
W, H, D = (float(x) for x in a[2:5]) if len(a) >= 5 else (18.36, 9.20, 12.96)
bpy.ops.wm.read_factory_settings(use_empty=True); SC = bpy.context.scene
def mat(name, path=None, col=(0.8, 0.8, 0.8, 1), rough=0.45):
    m = bpy.data.materials.new(name); m.use_nodes = True; b = m.node_tree.nodes["Principled BSDF"]; b.inputs["Roughness"].default_value = rough
    if path:
        t = m.node_tree.nodes.new("ShaderNodeTexImage"); t.image = bpy.data.images.load(os.path.abspath(path)); t.image.colorspace_settings.name = "sRGB"
        m.node_tree.links.new(t.outputs["Color"], b.inputs["Base Color"])
        b.inputs["Coat Weight"].default_value = 0.25; b.inputs["Coat Roughness"].default_value = 0.15
    else: b.inputs["Base Color"].default_value = col
    return m
# faces: +z lid (W x D), -y long side (W x H), +x short end (D x H); box centred on origin, x=W, y=D (depth), z=H
def quad(name, verts, material, flip=False):
    me = bpy.data.meshes.new(name); me.from_pydata(verts, [], [(0, 1, 2, 3)]); me.update()
    uv = me.uv_layers.new(); 
    for l, c in zip(me.loops, [(0, 0), (1, 0), (1, 1), (0, 1)]): uv.data[l.index].uv = c
    me.materials.append(material); o = bpy.data.objects.new(name, me); SC.collection.objects.link(o)
x, y, z = W / 2, D / 2, H / 2
quad("lid", [(-x, -y, z), (x, -y, z), (x, y, z), (-x, y, z)], mat("lid", R + "/cover.jpg"))
quad("side", [(-x, -y, -z), (x, -y, -z), (x, -y, z), (-x, -y, z)], mat("side", R + "/side.jpg"))
quad("end", [(x, -y, -z), (x, y, -z), (x, y, z), (x, -y, z)], mat("end", R + "/end.jpg"))
# plain card on hidden faces + a thin lid rim
board = mat("board", col=(0.80, 0.72, 0.58, 1), rough=0.8)
for n, vs in (("back", [(x, y, -z), (-x, y, -z), (-x, y, z), (x, y, z)]), ("left", [(-x, y, -z), (-x, -y, -z), (-x, -y, z), (-x, y, z)]), ("bottom", [(-x, y, -z), (x, y, -z), (x, -y, -z), (-x, -y, -z)])): quad(n, vs, board)
bpy.ops.mesh.primitive_plane_add(size=200, location=(0, 0, -z)); fl = bpy.context.object; fl.data.materials.append(mat("floor", col=(0.16, 0.19, 0.27, 1), rough=0.9))
SC.render.engine = "BLENDER_EEVEE"; SC.eevee.taa_render_samples = 64; SC.render.resolution_x = 1800; SC.render.resolution_y = 1200
SC.view_settings.view_transform = "AgX"; SC.view_settings.look = "AgX - Base Contrast"; SC.view_settings.exposure = 1.6
w = bpy.data.worlds.new("w"); SC.world = w; w.use_nodes = True; w.node_tree.nodes["Background"].inputs[0].default_value = (0.12, 0.15, 0.24, 1); w.node_tree.nodes["Background"].inputs[1].default_value = 0.8
def lamp(e, loc, col, sz):
    l = bpy.data.lights.new("l", "AREA"); l.energy = e; l.size = sz; l.color = col; o = bpy.data.objects.new("l", l); SC.collection.objects.link(o); o.location = loc
    o.rotation_euler = (-Vector(loc)).to_track_quat("-Z", "Y").to_euler()
lamp(2600, (-14, -22, 26), (1, 0.96, 0.9), 16); lamp(900, (26, -10, 12), (0.8, 0.88, 1), 14); lamp(500, (0, 20, 20), (0.7, 0.8, 1), 18)
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); SC.collection.objects.link(cam); SC.camera = cam; cam.data.lens = 60
cam.location = Vector((-1, -1, 0)).normalized() * 0  # placeholder
az, el, d = math.radians(-35), math.radians(30), 62
cam.location = Vector((math.sin(-az + math.pi) * 0, 0, 0))
cam.location = (math.sin(math.radians(32)) * math.cos(el) * d, -math.cos(math.radians(32)) * math.cos(el) * d, math.sin(el) * d)
cam.rotation_euler = (Vector((0, 0, 0)) - Vector(cam.location)).to_track_quat("-Z", "Y").to_euler()
SC.render.filepath = out; bpy.ops.render.render(write_still=True); print("RENDERED")
