import trimesh,sys,numpy as np
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
g=list(trimesh.load(sys.argv[1],force='scene').geometry.values())[0]
print(g.visual.material.__dict__.keys() if hasattr(g.visual.material,'__dict__') else '')
m=g.visual.material
for k in ('baseColorFactor','metallicFactor','roughnessFactor','doubleSided','alphaMode'): print(k,getattr(m,k,None))
v=np.round(g.vertices,5); _,inv=np.unique(v,axis=0,return_inverse=True); inv=inv.ravel()
F=inv[g.faces]; n=inv.max()+1
e=np.sort(np.vstack([F[:,[0,1]],F[:,[1,2]],F[:,[2,0]]]),axis=1)
u,c=np.unique(e,axis=0,return_counts=True)
print('edges',len(u),'boundary',(c==1).sum(),'nonmanifold>2',(c>2).sum())
A=coo_matrix((np.ones(len(u)),(u[:,0],u[:,1])),shape=(n,n))
k,lab=connected_components(A,directed=False)
fl=lab[F[:,0]]
bnd=u[c==1]; bl=lab[bnd[:,0]]
rows=[]
for i in range(k):
    cen=g.vertices[g.faces[fl==i]].mean((0,1))
    rows.append(((fl==i).sum(),(bl==i).sum(),cen.round(3)))
rows.sort(key=lambda r:-r[0])
closed=sum(1 for r in rows if r[1]==0)
print('components',k,'closed',closed)
for r in rows[:12]: print(r)
print('open comps',[ (r[0],r[1]) for r in rows if r[1]>0][:20])
