import bpy,bmesh,sys
bpy.ops.wm.open_mainfile(filepath=sys.argv[sys.argv.index('--')+1])
for o in sorted(bpy.data.objects,key=lambda o:o.name):
    if o.type!='MESH': continue
    bm=bmesh.new(); bm.from_mesh(o.data)
    b=sum(1 for e in bm.edges if e.is_boundary); nm=sum(1 for e in bm.edges if len(e.link_faces)>2)
    try: v=bm.calc_volume(signed=True)
    except Exception: v=float('nan')
    # inconsistent winding: edges where the two faces traverse in the same direction
    bad=0
    for e in bm.edges:
        if len(e.link_faces)==2:
            l=[l for f in e.link_faces for l in f.loops if l.edge==e]
            if l[0].vert==l[1].vert: bad+=1
    if b or nm or bad or v<0: print('%-26s faces %6d boundary %4d nonmanifold %3d flipped-edges %4d signed vol %.3f'%(o.name,len(bm.faces),b,nm,bad,v))
    bm.free()
