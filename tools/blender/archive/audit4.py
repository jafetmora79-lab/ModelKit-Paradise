import bpy,bmesh,sys
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=sys.argv[sys.argv.index('--')+1])
o=[o for o in bpy.data.objects if o.type=='MESH'][0]
me=o.data
print('custom normals',me.has_custom_normals,'verts',len(me.vertices),'polys',len(me.polygons),'smooth',sum(p.use_smooth for p in me.polygons))
print('mats',[m.name for m in me.materials],'uv',[u.name for u in me.uv_layers],'attrs',[a.name for a in me.attributes])
m=me.materials[0]
for n in m.node_tree.nodes: print(n.type,n.name)
print(o.matrix_world)
