import bpy, bmesh, sys, math, json, colorsys
from mathutils import Vector
from bpy_extras.object_utils import world_to_camera_view
from PIL import Image, ImageDraw
a=sys.argv[sys.argv.index('--')+1:]
glb,out=a[0],a[1]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=glb)
o=[x for x in bpy.data.objects if x.type=='MESH'][0]
bm=bmesh.new(); bm.from_mesh(o.data)
bmesh.ops.remove_doubles(bm,verts=bm.verts,dist=1e-5)
seen=set(); comps=[]
for f in bm.faces:
    if f.index in seen: continue
    st=[f]; seen.add(f.index); fs=[]
    while st:
        c=st.pop(); fs.append(c)
        for e in c.edges:
            for n in e.link_faces:
                if n.index not in seen: seen.add(n.index); st.append(n)
    comps.append(fs)
comps.sort(key=lambda c:-len(c))
bm.faces.ensure_lookup_table()
# colour per component via face materials
mats=[]
for i,fs in enumerate(comps):
    h=(i*0.381966)%1; r,g,b=colorsys.hsv_to_rgb(h,0.65,0.95)
    m=bpy.data.materials.new(f"c{i}"); m.use_nodes=True
    nt=m.node_tree; nt.nodes.clear(); em=nt.nodes.new('ShaderNodeEmission'); em.inputs['Color'].default_value=(r,g,b,1); outn=nt.nodes.new('ShaderNodeOutputMaterial'); nt.links.new(em.outputs[0],outn.inputs[0]); mats.append(m)
for i,fs in enumerate(comps):
    for f in fs: f.material_index=i
me=bpy.data.meshes.new("cc"); bm.to_mesh(me)
for m in mats: me.materials.append(m)
ob=bpy.data.objects.new("cc",me); bpy.context.scene.collection.objects.link(ob)
o.hide_render=True
cent=[]
for fs in comps:
    vs={v for f in fs for v in f.verts}
    cent.append(sum((v.co for v in vs),Vector())/len(vs))
sc=bpy.context.scene
sc.render.engine='CYCLES'; sc.cycles.samples=4; sc.cycles.device='CPU'; sc.view_settings.view_transform='Standard'
sc.render.resolution_x,sc.render.resolution_y=1400,700
sc.render.film_transparent=False
w=bpy.data.worlds.new("w"); w.use_nodes=True; w.node_tree.nodes['Background'].inputs[0].default_value=(0.06,0.07,0.09,1); sc.world=w
cam=bpy.data.objects.new("cam",bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera=cam
cam.data.type='ORTHO'
views={'side':((0,-3,0),0.0),'top':((0,0,3),0.0),'front':((-3,0,0),0.0),'back':((3,0,0),0.0)}
scale={'side':1.15,'top':1.15,'front':0.7,'back':0.7}
for name,(loc,_) in views.items():
    cam.location=Vector(loc); cam.data.ortho_scale=scale[name]
    up='Y' if name!='top' else 'Y'
    cam.rotation_euler=(Vector((0,0,0))-cam.location).to_track_quat('-Z','Y' if name=='top' else 'Z').to_euler()
    if name=='top':
        cam.rotation_euler=(0,0,0)
    sc.render.filepath=f"{out}_{name}.png"; bpy.ops.render.render(write_still=True)
    im=Image.open(f"{out}_{name}.png").convert("RGB"); d=ImageDraw.Draw(im)
    for i,c in enumerate(cent):
        if len(comps[i])<60: continue
        p=world_to_camera_view(sc,cam,c)
        d.text((p.x*im.width-6,(1-p.y)*im.height-5),str(i),fill=(0,0,0))
    im.save(f"{out}_{name}.png")
json.dump([{"id":i,"faces":len(fs),"c":[round(x,3) for x in cent[i]]} for i,fs in enumerate(comps)],open(out+"_comps.json","w"))
