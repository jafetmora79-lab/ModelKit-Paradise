"""Close-up of a connector: pegs on a shell (side=peg) or the matching sockets in its frame (side=socket).
  blender -b -P nf_molded_closeup.py -- <glb> <part> <origin x y z (glTF frame)> <axis x y z> <peg|socket> <out.png>"""
import bpy, sys
from mathutils import Vector
a = sys.argv[sys.argv.index('--') + 1:]; glb, part = a[0], a[1]; o = [float(x) for x in a[2:5]]; ax = [float(x) for x in a[5:8]]; side, out = a[8], a[9]
g2b = lambda v: Vector((v[0], -v[2], v[1]))
exec(open('C:/Users/Themo/Documents/ModelKit-Paradise/tools/mecha/nf_molded_pair.py').read().split("a, b = ob[A], ob[B]")[0].split("glb, camf, A, B, out = sys.argv[-5:]")[1].split("cams = json.load")[0]) if False else None
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=glb)
img = bpy.data.images.load('C:/Users/Themo/Documents/ModelKit-Paradise/assets/kits/phantom/phantom_albedo.png'); mat = bpy.data.materials.new('k'); mat.use_nodes = True
t = mat.node_tree.nodes.new('ShaderNodeTexImage'); t.image = img; mat.node_tree.links.new(t.outputs['Color'], mat.node_tree.nodes['Principled BSDF'].inputs['Base Color'])
mat.node_tree.nodes['Principled BSDF'].inputs['Roughness'].default_value = 0.42
for ob in list(bpy.data.objects):
    if ob.type == 'MESH':
        if ob.name != part: bpy.data.objects.remove(ob)
        else: mw = ob.matrix_world.copy(); ob.parent = None; ob.matrix_world = mw; ob.data.materials.clear(); ob.data.materials.append(mat)
O = g2b(o); A = g2b(ax).normalized(); up = Vector((0, 0, 1)); side_v = A.cross(up).normalized() if abs(A.dot(up)) < 0.95 else Vector((1, 0, 0))
sc = bpy.context.scene; sc.render.engine = 'BLENDER_EEVEE'; sc.render.resolution_x = 760; sc.render.resolution_y = 520; sc.view_settings.view_transform = 'Standard'
w = bpy.data.worlds.new('w'); sc.world = w; w.use_nodes = True; w.node_tree.nodes['Background'].inputs[0].default_value = (.2, .22, .26, 1)
for loc, e in (((2, -3, 3), 4), ((-3, 1, 1), 1.5)):
    l = bpy.data.lights.new('l', 'SUN'); l.energy = e; lo = bpy.data.objects.new('l', l); sc.collection.objects.link(lo); lo.rotation_euler = Vector(loc).to_track_quat('Z', 'Y').to_euler()
cam = bpy.data.objects.new('c', bpy.data.cameras.new('c')); sc.collection.objects.link(cam); sc.camera = cam; cam.data.lens = 85
sgn = 1 if side == 'peg' else -1                      # axis points from the shell into the frame: pegs stick out along +A, sockets open towards -A
cam.location = O + (A * sgn * 0.8 + side_v * 0.5 + up * 0.45).normalized() * 0.30
cam.rotation_euler = ((O + A * sgn * 0.02) - cam.location).to_track_quat('-Z', 'Y').to_euler()
sc.render.filepath = out; bpy.ops.render.render(write_still=True)
