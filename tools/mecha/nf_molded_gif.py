"""Assembly frames of the Phantom right arm (same sequence as before) + assembled stills.
  blender -b -P nf_molded_gif.py -- <glb> <connectors.json or ""> <outdir> <kitdata.gd> [prefix]"""
import bpy, json, re, sys, math, os
from mathutils import Vector
glb, conf, out, kd = sys.argv[-5:-1] + [None] if False else sys.argv[-4:]
root = 'C:/Users/Themo/Documents/ModelKit-Paradise'
d = json.loads(re.search(r'"""(\{.*\})"""', open(kd, encoding='utf8').read(), re.S).group(1)); mk = {m['a']: m for m in d['markers']}
g2b = lambda v: Vector((v[0], -v[2], v[1]))
axes = {}
if conf and os.path.exists(conf):
    for c in json.load(open(conf)): axes.setdefault('Arm_R_' + c['child'], []).append(g2b(c['axis']).normalized())
order = ['Upper_Frame_1', 'Upper_Frame_2', 'Upper_Armour_1', 'Upper_Armour_2', 'Upper_Armour_3', 'Fore_Frame_1', 'Fore_Armour_1', 'Fore_Frame_2', 'Fore_Armour_2', 'Hand']
order = ['Arm_R_' + n for n in order]
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=glb)
img = bpy.data.images.load(root + '/assets/kits/phantom/phantom_albedo.png'); mat = bpy.data.materials.new('k'); mat.use_nodes = True
bsdf = mat.node_tree.nodes['Principled BSDF']; tex = mat.node_tree.nodes.new('ShaderNodeTexImage'); tex.image = img
mat.node_tree.links.new(tex.outputs['Color'], bsdf.inputs['Base Color']); bsdf.inputs['Roughness'].default_value = 0.42
objs = {}
for o in list(bpy.data.objects):
    if o.type == 'MESH' and o.name in order:
        mw = o.matrix_world.copy(); o.parent = None; o.matrix_world = mw; o.data.materials.clear(); o.data.materials.append(mat); objs[o.name] = o
    elif o.type == 'MESH': bpy.data.objects.remove(o)
cen = lambda o: sum((o.matrix_world @ Vector(c) for c in o.bound_box), Vector()) / 8
pts = [o.matrix_world @ Vector(c) for o in objs.values() for c in o.bound_box]
lo = Vector([min(p[i] for p in pts) for i in range(3)]); hi = Vector([max(p[i] for p in pts) for i in range(3)]); C = (lo + hi) / 2; size = (hi - lo).length
home = {n: o.location.copy() for n, o in objs.items()}; off = {}
for n in order:
    if n in axes: dv = -sum(axes[n], Vector()).normalized()
    else:
        m = mk[n.replace('Arm_R_', 'Arm_R_')]; dv = Vector(m['d']).normalized(); par = objs.get(m['b'])
        away = (cen(objs[n]) - cen(par)) if par else Vector((0, 0, 1))
        if n == order[0]: away = Vector((0, 0, 1))
        if dv.dot(away) < 0: dv = -dv
    off[n] = dv * size * 0.45
sc = bpy.context.scene; sc.render.engine = 'BLENDER_EEVEE'; sc.render.resolution_x = 520; sc.render.resolution_y = 600; sc.view_settings.view_transform = 'Standard'
w = bpy.data.worlds.new('w'); sc.world = w; w.use_nodes = True; bg = w.node_tree.nodes['Background']; bg.inputs[0].default_value = (0.16, 0.18, 0.22, 1); bg.inputs[1].default_value = 1.0
def light(loc, e):
    l = bpy.data.lights.new('l', 'AREA'); l.energy = e; l.size = 4; o = bpy.data.objects.new('l', l); o.location = loc; sc.collection.objects.link(o)
    o.rotation_euler = (C - Vector(loc)).to_track_quat('-Z', 'Y').to_euler()
side = 1 if C.x > 0 else -1
light(C + Vector((side * 2, -2.5, 2)) * size, 900 * size * size); light(C + Vector((-side * 2, -1, 0.5)) * size, 300 * size * size)
cam = bpy.data.objects.new('c', bpy.data.cameras.new('c')); sc.collection.objects.link(cam); sc.camera = cam; cam.data.lens = 60
def setcam(a):
    r = size * 2.1; cam.location = C + Vector((math.sin(a) * r, -math.cos(a) * r, size * 0.2)); cam.rotation_euler = (C - cam.location).to_track_quat('-Z', 'Y').to_euler()
a0 = side * 0.6; f = 0
def shot():
    global f; sc.render.filepath = '%s/%03d.png' % (out, f); bpy.ops.render.render(write_still=True); f += 1
for o in objs.values(): o.hide_render = True
setcam(a0); N = 6
for n in order:
    o = objs[n]; o.hide_render = False
    for i in range(N):
        k = 1 - (i + 1) / N; k = k * k; o.location = home[n] + off[n] * k; shot()
    shot()
for i in range(24): setcam(a0 + 2 * math.pi * (i + 1) / 24); shot()
