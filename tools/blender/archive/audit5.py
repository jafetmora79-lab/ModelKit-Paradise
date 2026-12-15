import trimesh,numpy as np
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
g=list(trimesh.load('glb/rhino.glb',force='scene').geometry.values())[0]
V=g.vertices*100  # gltf: x long, y up, z lateral
v=np.round(g.vertices,5); _,inv=np.unique(v,axis=0,return_inverse=True); inv=inv.ravel()
F=inv[g.faces]; n=inv.max()+1
e=np.vstack([F[:,[0,1]],F[:,[1,2]]])
k,lab=connected_components(coo_matrix((np.ones(len(e)),(e[:,0],e[:,1])),shape=(n,n)),directed=False)
fl=lab[F[:,0]]
rows=[]
for i in range(k):
    P=V[g.faces[fl==i]].reshape(-1,3); lo,hi=P.min(0),P.max(0)
    rows.append(((fl==i).sum(),lo.round(0),hi.round(0)))
rows.sort(key=lambda r:-r[0])
print('x=long(nose=?) y=up z=lateral; faces lo hi')
for r in rows: print(r[0],r[1].astype(int).tolist(),r[2].astype(int).tolist())
