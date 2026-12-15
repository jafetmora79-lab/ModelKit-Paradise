import trimesh,sys,numpy as np
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
for f in sys.argv[1:]:
    g=list(trimesh.load(f,force='scene').geometry.values())[0]
    v=np.round(g.vertices,5); _,inv=np.unique(v,axis=0,return_inverse=True); inv=inv.ravel()
    F=inv[g.faces]; n=inv.max()+1
    e=np.vstack([F[:,[0,1]],F[:,[1,2]]])
    A=coo_matrix((np.ones(len(e)),(e[:,0],e[:,1])),shape=(n,n))
    k,lab=connected_components(A,directed=False)
    fl=lab[F[:,0]]; sizes=np.bincount(fl)
    print(f,'verts',len(g.vertices),'welded',n,'components',k,'sizes',sorted(sizes)[::-1][:25])
    uvs=g.visual.uv; print('uv range',uvs.min(0),uvs.max(0))
