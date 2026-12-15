import bpy, bmesh, sys, json, colorsys, math, numpy as np
from mathutils import Vector
from bpy_extras.object_utils import world_to_camera_view
from PIL import Image, ImageDraw
a=sys.argv[sys.argv.index('--')+1:]
glb,planf,out=a
plan=json.load(open(planf)); C={c['id']:c for c in plan['components']}
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=glb)
o=[x for x in bpy.data.objects if x.type=='MESH'][0]
bm=bmesh.new(); bm.from_mesh(o.data); bmesh.ops.remove_doubles(bm,verts=bm.verts,dist=1e-5)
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
MODS=['Chassis','Head','Front Leg L','Front Leg R','Hind Leg L','Hind Leg R','Tail','Weapon']
HUE={'Chassis':0.0,'Head':0.08,'Front Leg L':0.33,'Front Leg R':0.5,'Hind Leg L':0.6,'Hind Leg R':0.75,'Tail':0.9,'Weapon':0.15}
SAT={'Chassis':0.0}
# parts: merge tiny details into owner
part_of={}
for c in plan['components']:
    t=c['id']
    hop=0
    while C[t].get('owner_part') is not None and C[t]['faces']<90 and hop<6: t=C[t]['owner_part']; hop+=1
    while C[t]['faces']<90 and C[t].get('owner_part') is not None: t=C[t]['owner_part']; break
    part_of[c['id']]=t
parts={}
for cid,p in part_of.items(): parts.setdefault(p,[]).append(cid)
# module centres
mc={m:np.mean([C[p]['centroid'] for p in parts if C[p]['module']==m],axis=0) for m in MODS}
ctr=np.array([0,0,0.0])
def off(m):
    if m=='Chassis': return np.zeros(3)
    d=mc[m]-np.array(mc['Chassis'])
    d=np.array([d[0],d[1]*1.0,d[2]])
    n=np.linalg.norm(d)+1e-6
    return d/n*0.13
# connector graph: root = biggest part of module; chassis root = comp 1
root={}
for m in MODS:
    ps=[p for p in parts if C[p]['module']==m]; root[m]=max(ps,key=lambda p:C[p]['faces'])
ctype={'Head':'ball','Front Leg L':'ball','Front Leg R':'ball','Hind Leg L':'ball','Hind Leg R':'ball','Tail':'ball','Weapon':'keyed'}
contacts={}
for k in plan['contacts']:
    pa,pb=part_of[k['a']],part_of[k['b']]
    if pa==pb: continue
    key=(min(pa,pb),max(pa,pb)); contacts.setdefault(key,[]).append(k)
def cpt(pa,pb):
    ks=contacts.get((min(pa,pb),max(pa,pb)))
    if not ks: return None
    w=sum(k['n'] for k in ks); return np.sum([np.array(k['p'])*k['n'] for k in ks],axis=0)/w
conn=[]  # child,parent,type,pos
for m in MODS:
    if m=='Chassis': continue
    r=root[m]; # module root to chassis part with most contact
    best=None
    for (pa,pb),ks in contacts.items():
        if r in (pa,pb):
            q=pb if pa==r else pa
            if C[q]['module']=='Chassis':
                n=sum(k['n'] for k in ks)
                if best is None or n>best[0]: best=(n,q)
    if best is None:  # nearest chassis part
        q=min([p for p in parts if C[p]['module']=='Chassis'],key=lambda p:np.linalg.norm(np.array(C[p]['centroid'])-np.array(C[r]['centroid'])))
        pos=(np.array(C[q]['centroid'])+np.array(C[r]['centroid']))/2
    else: q=best[1]; pos=cpt(r,q)
    conn.append((r,q,ctype[m],pos,'module'))
# inside modules: BFS from root over contacts
for m in MODS:
    ps=[p for p in parts if C[p]['module']==m]; done={root[m]}; q=[root[m]]
    while q:
        u=q.pop(0)
        for (pa,pb) in contacts:
            if u in (pa,pb):
                v=pb if pa==u else pa
                if v in ps and v not in done:
                    done.add(v); q.append(v)
                    ext=np.array(C[v]['hi'])-np.array(C[v]['lo']); flat=sorted(ext)[0]/max(ext)
                    t='tabs' if flat<0.22 else ('hinge' if (m.endswith(('L','R')) and 'Leg' in m and C[v]['faces']>300) else 'peg')
                    conn.append((v,u,t,cpt(u,v),'part'))
    for v in ps:   # not touching anything in-module: attach to nearest
        if v not in done:
            u=min(done,key=lambda p:np.linalg.norm(np.array(C[p]['centroid'])-np.array(C[v]['centroid'])))
            conn.append((v,u,'peg',(np.array(C[u]['centroid'])+np.array(C[v]['centroid']))/2,'part-floating')); done.add(v)
json.dump(dict(parts={str(p):dict(module=C[p]['module'],comps=parts[p],faces=sum(C[c]['faces'] for c in parts[p])) for p in parts},
  connectors=[dict(child=c,parent=p,type=t,pos=[round(float(x),4) for x in pos],kind=k) for c,p,t,pos,k in conn]),open(out+"_layout.json","w"),indent=1)
# ---- render exploded preview
bmm=bpy.data.meshes.new("x"); 
bm2=bmesh.new()
mats=[]; 
plist=sorted(parts)
for pi,p in enumerate(plist):
    m=C[p]['module']
    mt=bpy.data.materials.new(m); mt.use_nodes=True; nt=mt.node_tree; nt.nodes.clear()
    em=nt.nodes.new('ShaderNodeEmission'); outn=nt.nodes.new('ShaderNodeOutputMaterial'); nt.links.new(em.outputs[0],outn.inputs[0])
    r,g,b=colorsys.hsv_to_rgb((HUE[m]+0.025*((pi*7)%5-2))%1,(0.0 if m=='Chassis' else 0.8)+0.1*((pi*3)%3),0.45+0.12*((pi*5)%5)); em.inputs['Color'].default_value=(r,g,b,1); mats.append(mt)
shade={}
for p in parts:
    for cid in parts[p]:
        for f in comps[cid]: pass
vmap={}
for cid,fs in enumerate(comps):
    p=part_of[cid]; m=C[p]['module']; mi=plist.index(p)
    pc=np.array(C[p]['centroid'])-np.array(mc[m]); n=np.linalg.norm(pc)+1e-6
    o_=off(m)+ (pc/n)*0.02 if m!='Chassis' else pc/n*0.015
    for f in fs:
        nv=[bm2.verts.new(v.co+Vector(o_)) for v in f.verts]
        try: nf=bm2.faces.new(nv); nf.material_index=mi
        except: pass
bm2.to_mesh(bmm)
for mt in mats: bmm.materials.append(mt)
ob=bpy.data.objects.new("x",bmm); bpy.context.scene.collection.objects.link(ob); o.hide_render=True
CC={'ball':(1,1,1),'hinge':(0.2,1,0.2),'keyed':(1,0.2,1),'tabs':(0.2,0.8,1),'peg':(1,1,0.2)}
spheres=[]
for c,p,t,pos,k in conn:
    if pos is None: continue
    m=C[c]['module']; o_=Vector(off(m)) if k=='module' else Vector(off(m))
    s=bpy.data.objects.new("s",bpy.data.meshes.new("s")); 
    b=bmesh.new(); bmesh.ops.create_uvsphere(b,u_segments=10,v_segments=6,radius=0.009 if k!='module' else 0.014); b.to_mesh(s.data)
    s.location=Vector(pos)+o_; bpy.context.scene.collection.objects.link(s)
    mt=bpy.data.materials.new("c"); mt.use_nodes=True; nt=mt.node_tree; nt.nodes.clear(); em=nt.nodes.new('ShaderNodeEmission'); em.inputs['Color'].default_value=(*CC[t],1); outn=nt.nodes.new('ShaderNodeOutputMaterial'); nt.links.new(em.outputs[0],outn.inputs[0]); s.data.materials.append(mt)
    s.show_in_front=True
sc=bpy.context.scene; sc.render.engine='CYCLES'; sc.cycles.samples=4; sc.cycles.device='CPU'; sc.view_settings.view_transform='Standard'
sc.render.resolution_x,sc.render.resolution_y=1500,800
w=bpy.data.worlds.new("w"); w.use_nodes=True; w.node_tree.nodes['Background'].inputs[0].default_value=(0.05,0.055,0.07,1); sc.world=w
cam=bpy.data.objects.new("cam",bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera=cam
for name,loc,ortho in [("side",(0,-3,0.0),1.5),("q",(-1.5,-2.0,1.0),None)]:
    cam.location=Vector(loc)
    if ortho: cam.data.type='ORTHO'; cam.data.ortho_scale=ortho
    else: cam.data.type='PERSP'; cam.data.lens=45
    cam.rotation_euler=(Vector((0.02,0,0.0))-cam.location).to_track_quat('-Z','Y').to_euler()
    sc.render.filepath=f"{out}_{name}.png"; bpy.ops.render.render(write_still=True)
    im=Image.open(f"{out}_{name}.png").convert("RGB"); d=ImageDraw.Draw(im)
    for m in MODS:
        p=world_to_camera_view(sc,cam,Vector(mc[m])+Vector(off(m)))
        d.text((p.x*im.width-20,(1-p.y)*im.height-6),m,fill=(255,255,255))
    im.save(f"{out}_{name}.png")
print(len(parts),"parts",len(conn),"connectors")
