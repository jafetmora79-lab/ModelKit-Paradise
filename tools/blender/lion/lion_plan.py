"""Phase 1 planner: classify welded components of the Sabertooth GLB into modules/parts (read-only on the source).
  python lion_plan.py -- lion.glb out_plan.json
"""
import bpy, bmesh, sys, json, numpy as np
from mathutils import Vector
from scipy.spatial import cKDTree
a=sys.argv[sys.argv.index('--')+1:]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=a[0])
o=[x for x in bpy.data.objects if x.type=='MESH'][0]
bm=bmesh.new(); bm.from_mesh(o.data)
bmesh.ops.remove_doubles(bm,verts=bm.verts,dist=1e-5)
bm.verts.ensure_lookup_table(); bm.faces.ensure_lookup_table()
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
N=len(comps)
info=[]
for i,fs in enumerate(comps):
    vs=list({v.index for f in fs for v in f.verts})
    P=np.array([bm.verts[j].co[:] for j in vs])
    area=sum(f.calc_area() for f in fs)
    closed=all(len(e.link_faces)==2 for f in fs for e in f.edges)
    info.append(dict(id=i,faces=len(fs),area=area,closed=closed,lo=P.min(0),hi=P.max(0),c=P.mean(0),P=P))
# contact graph: vertex pairs closer than eps between different components
allP=np.vstack([d['P'] for d in info]); owner=np.concatenate([[d['id']]*len(d['P']) for d in info])
T=cKDTree(allP); pairs=T.query_pairs(0.006,output_type='ndarray')
contact={}
for p,q in pairs:
    i,j=owner[p],owner[q]
    if i==j: continue
    k=(min(i,j),max(i,j)); contact.setdefault(k,[]).append((allP[p]+allP[q])/2)
adj={}
for (i,j),pts in contact.items():
    adj.setdefault(i,{})[j]=pts; adj.setdefault(j,{})[i]=pts

def zone(d):
    x,y,z=d['c']; lo,hi=d['lo'],d['hi']
    if d['id']==5: return 'Weapon'
    if x>0.13 and z>-0.1 and abs(y)<0.07 and hi[0]>0.3 or (d['id']==37): return 'Tail'
    if x>0.10 and z>-0.1 and abs(y)<0.05 and lo[0]>0.12 and d['id']!=1: return 'Tail'
    if x<-0.215 and z>-0.075: return 'Head'
    if z<-0.045 and x<-0.12: return 'Front Leg ' + ('R' if y>0 else 'L')
    if x>0.02 and z<-0.045 and abs(y)>0.07: return 'Hind Leg ' + ('R' if y>0 else 'L')
    return 'Chassis'
for d in info: d['module']=zone(d)
# fused / ambiguous islands that must go to the Region Painter
flags={}
for d in info:
    if d['faces']>=1000: flags[d['id']]='large fused island'
# mechanical ownership: tiny details (<90 faces) follow the neighbour they touch the most
for d in info:
    if d['faces']<90 and d['id'] in adj:
        nb=max(adj[d['id']].items(),key=lambda kv:len(kv[1]))[0]
        d['owner_part']=int(nb)
out=dict(components=[dict(id=d['id'],faces=d['faces'],area=round(d['area'],4),closed=d['closed'],module=d['module'],centroid=[round(float(v),3) for v in d['c']],lo=[round(float(v),3) for v in d['lo']],hi=[round(float(v),3) for v in d['hi']],owner_part=d.get('owner_part'),flag=flags.get(d['id'])) for d in info],
    contacts=[dict(a=int(i),b=int(j),n=len(p),p=[round(float(v),4) for v in np.mean(p,axis=0)]) for (i,j),p in sorted(contact.items())])
json.dump(out,open(a[1],'w'),indent=1)
from collections import Counter
print(Counter(d['module'] for d in info)); print({m:sum(d['faces'] for d in info if d['module']==m) for m in set(d['module'] for d in info)})
print("contacts",len(contact),"orphans",[d['id'] for d in info if d['id'] not in adj])
