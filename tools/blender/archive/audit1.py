import trimesh,sys,numpy as np
s=trimesh.load(sys.argv[1],force='scene')
for n,g in s.geometry.items():
    print(n,len(g.faces),len(g.vertices),type(g.visual).__name__, g.bounds.tolist())
    m=g.visual.material
    print(m, getattr(m,'baseColorTexture',None) and m.baseColorTexture.size, getattr(m,'normalTexture',None))
    cc=trimesh.graph.connected_components(g.face_adjacency,nodes=np.arange(len(g.faces)),min_len=1)
    print('components',len(cc), sorted([len(c) for c in cc])[-10:])
    g2=g.copy(); g2.merge_vertices()
    cc=trimesh.graph.connected_components(g2.face_adjacency,nodes=np.arange(len(g2.faces)),min_len=1)
    print('components after merge',len(cc), sorted([len(c) for c in cc])[-10:])
