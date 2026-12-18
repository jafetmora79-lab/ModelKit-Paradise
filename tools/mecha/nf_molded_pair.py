"""One armour piece lifted off its frame, seen at an angle. blender -b -P nf_molded_pair.py -- <glb> <cams.json> <A> <B> <out.png> [lift=0.35]"""
import bpy, sys, json, math
from mathutils import Vector
glb, camf, A, B, out = sys.argv[-5:]
lift = 0.75
cams = json.load(open(camf)); g2b = lambda v: Vector((v[0], -v[2], v[1]))
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=glb)
ob = {o.name: o for o in bpy.data.objects if o.type == 'MESH'}
for n, o in list(ob.items()):
    if n not in (A, B): bpy.data.objects.remove(o)
    else: mw = o.matrix_world.copy(); o.parent = None; o.matrix_world = mw

_img = bpy.data.images.load(sys.argv[0].rsplit('tools', 1)[0].replace('\\', '/') + 'assets/kits/phantom/phantom_albedo.png') if False else None
import os
_alb = os.path.join(os.environ.get('NF_ROOT', 'C:/Users/Themo/Documents/ModelKit-Paradise'), 'assets/kits/phantom/phantom_albedo.png')
_img = bpy.data.images.load(_alb); _mat = bpy.data.materials.new('k'); _mat.use_nodes = True
_t = _mat.node_tree.nodes.new('ShaderNodeTexImage'); _t.image = _img
_mat.node_tree.links.new(_t.outputs['Color'], _mat.node_tree.nodes['Principled BSDF'].inputs['Base Color'])
_mat.node_tree.nodes['Principled BSDF'].inputs['Roughness'].default_value = 0.5
for _o in bpy.data.objects:
    if _o.type == 'MESH': _o.data.materials.clear(); _o.data.materials.append(_mat)
a, b = ob[A], ob[B]; ca = cams[A]; d = g2b(ca['dir']); ctr = g2b(ca['c'])
a.location += d * ca['size'] * lift
sc = bpy.context.scene; sc.render.engine = 'BLENDER_EEVEE'; sc.render.resolution_x = 760; sc.render.resolution_y = 560; sc.view_settings.view_transform = 'Standard'
w = bpy.data.worlds.new('w'); sc.world = w; w.use_nodes = True; w.node_tree.nodes['Background'].inputs[0].default_value = (.2, .22, .26, 1)
for loc, e in (((2, -3, 3), 4), ((-3, 1, 1), 1.5)):
    l = bpy.data.lights.new('l', 'SUN'); l.energy = e; lo = bpy.data.objects.new('l', l); sc.collection.objects.link(lo)
    lo.rotation_euler = (Vector(loc)).to_track_quat('Z', 'Y').to_euler()
cam = bpy.data.objects.new('c', bpy.data.cameras.new('c')); sc.collection.objects.link(cam); sc.camera = cam; cam.data.lens = 60
up = Vector((0, 0, 1)); side = d.cross(up).normalized()
cam.location = ctr + (d * 0.8 + side * 0.9 + up * 0.5).normalized() * ca['size'] * 2.4
cam.rotation_euler = ((ctr + d * ca['size'] * lift * 0.5) - cam.location).to_track_quat('-Z', 'Y').to_euler()
bpy.ops.render.render(write_still=True) if False else None
sc.render.filepath = out; bpy.ops.render.render(write_still=True)
