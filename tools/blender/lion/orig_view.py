import bpy, sys, math
from mathutils import Vector
a=sys.argv[sys.argv.index('--')+1:]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=a[0])
o=[x for x in bpy.data.objects if x.type=='MESH'][0]
m=o.data.materials[0]; nt=m.node_tree
bsdf=[n for n in nt.nodes if n.type=='BSDF_PRINCIPLED'][0]
src=bsdf.inputs['Base Color'].links[0].from_socket
for l in list(nt.nodes): pass
em=nt.nodes.new('ShaderNodeEmission'); nt.links.new(src,em.inputs['Color'])
out=[n for n in nt.nodes if n.type=='OUTPUT_MATERIAL'][0]; nt.links.new(em.outputs[0],out.inputs['Surface'])
sc=bpy.context.scene; sc.render.engine='CYCLES'; sc.cycles.samples=16; sc.cycles.device='CPU'; sc.view_settings.view_transform='Standard'
sc.render.resolution_x,sc.render.resolution_y=1400,800
w=bpy.data.worlds.new("w"); w.use_nodes=True; w.node_tree.nodes['Background'].inputs[0].default_value=(0.12,0.13,0.16,1); sc.world=w
cam=bpy.data.objects.new("cam",bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera=cam
for name,loc,ortho in [("side",(0,-3,0),1.15),("q",(-1.3,-1.6,0.7),None),("qb",(1.3,-1.6,0.7),None)]:
    cam.location=Vector(loc)
    if ortho: cam.data.type='ORTHO'; cam.data.ortho_scale=ortho
    else: cam.data.type='PERSP'; cam.data.lens=50
    tgt=Vector((0,0,0.0)); cam.rotation_euler=(tgt-cam.location).to_track_quat('-Z','Y').to_euler()
    sc.render.filepath=f"{a[1]}_{name}.png"; bpy.ops.render.render(write_still=True)
