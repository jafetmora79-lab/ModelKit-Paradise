"""Contact sheet of separated parts seen from their mating side. blender -b -P nf_molded_sheet.py -- <glb> <cams.json> <out.png> [closeup_part]"""
import bpy, sys, json, math
from mathutils import Vector
glb, camf, out = sys.argv[-3:]
cams = json.load(open(camf))
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=glb)
objs = {o.name: o for o in bpy.data.objects if o.type == 'MESH'}
for o in list(objs.values()):
    if o.name not in cams: nm = o.name; bpy.data.objects.remove(o); del objs[nm]
    else:
        mw = o.matrix_world.copy(); o.parent = None; o.matrix_world = mw

_img = bpy.data.images.load(sys.argv[0].rsplit('tools', 1)[0].replace('\\', '/') + 'assets/kits/phantom/phantom_albedo.png') if False else None
import os
_alb = os.path.join(os.environ.get('NF_ROOT', 'C:/Users/Themo/Documents/ModelKit-Paradise'), 'assets/kits/phantom/phantom_albedo.png')
_img = bpy.data.images.load(_alb); _mat = bpy.data.materials.new('k'); _mat.use_nodes = True
_t = _mat.node_tree.nodes.new('ShaderNodeTexImage'); _t.image = _img
_mat.node_tree.links.new(_t.outputs['Color'], _mat.node_tree.nodes['Principled BSDF'].inputs['Base Color'])
_mat.node_tree.nodes['Principled BSDF'].inputs['Roughness'].default_value = 0.5
for _o in bpy.data.objects:
    if _o.type == 'MESH': _o.data.materials.clear(); _o.data.materials.append(_mat)
sc = bpy.context.scene; sc.render.engine = 'BLENDER_EEVEE'; sc.render.resolution_x = 360; sc.render.resolution_y = 360
sc.view_settings.view_transform = 'Standard'
w = bpy.data.worlds.new('w'); sc.world = w; w.use_nodes = True; w.node_tree.nodes['Background'].inputs[0].default_value = (.2, .22, .26, 1)
l = bpy.data.lights.new('l', 'SUN'); l.energy = 3.5; lo = bpy.data.objects.new('l', l); sc.collection.objects.link(lo)
cam = bpy.data.objects.new('c', bpy.data.cameras.new('c')); sc.collection.objects.link(cam); sc.camera = cam; cam.data.lens = 70
import os
tmp = os.path.dirname(out)
for k, (n, c) in enumerate(sorted(cams.items())):
    for m in objs.values(): m.hide_render = (m.name != n)
    g2b = lambda v: Vector((v[0], -v[2], v[1]))              # glTF (Y up) -> Blender (Z up)
    d = g2b(c['dir']); ctr = g2b(c['c']); r = c['size'] * 2.0
    cam.location = ctr + d * r; cam.rotation_euler = (ctr - cam.location).to_track_quat('-Z', 'Y').to_euler()
    lo.rotation_euler = (cam.location - ctr).to_track_quat('Z', 'Y').to_euler(); lo.rotation_euler.x += 0.35; lo.rotation_euler.y += 0.3
    sc.render.filepath = '%s/_s%02d.png' % (tmp, k); bpy.ops.render.render(write_still=True)
