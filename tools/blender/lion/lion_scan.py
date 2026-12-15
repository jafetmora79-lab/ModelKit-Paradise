import bpy, bmesh, sys, json
from mathutils import Vector
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=sys.argv[-1])
objs=[o for o in bpy.data.objects if o.type=='MESH']
print("meshes",[(o.name,len(o.data.polygons)) for o in objs])
o=objs[0]
for im in bpy.data.images: print("img",im.name,im.size[:])
m=o.data
print("uv",[u.name for u in m.uv_layers],"mats",[x.name for x in m.materials],"hasnormals",m.has_custom_normals)
bm=bmesh.new(); bm.from_mesh(m)
bmesh.ops.remove_doubles(bm,verts=bm.verts,dist=1e-5)
# components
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
print("faces",len(bm.faces),"components",len(comps))
bb=[Vector(v) for v in o.bound_box]; print("bbox",min(v.x for v in bb),max(v.x for v in bb),min(v.y for v in bb),max(v.y for v in bb),min(v.z for v in bb),max(v.z for v in bb))
rows=[]
for fs in comps:
    vs={v for f in fs for v in f.verts}
    lo=Vector((min(v.co.x for v in vs),min(v.co.y for v in vs),min(v.co.z for v in vs)))
    hi=Vector((max(v.co.x for v in vs),max(v.co.y for v in vs),max(v.co.z for v in vs)))
    area=sum(f.calc_area() for f in fs)
    closed=all(len(e.link_faces)==2 for f in fs for e in f.edges)
    rows.append((len(fs),round(area,3),closed,[round(x,3) for x in lo],[round(x,3) for x in hi]))
rows.sort(reverse=True)
for r in rows[:60]: print(r)
print("small comps (<100 faces):",sum(1 for r in rows if r[0]<100))
