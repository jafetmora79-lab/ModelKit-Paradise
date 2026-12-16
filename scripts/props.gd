class_name Props
extends RefCounted
## Bench props modelled in Blender (tools/blender/props.py), loaded from assets/props/*.glb.


static func spawn(parent: Node, name: String, pos := Vector3.ZERO, yaw_deg := 0.0) -> Node3D:
	var n := (load("res://assets/props/%s.glb" % name) as PackedScene).instantiate() as Node3D
	parent.add_child(n)
	n.position = pos
	n.rotation_degrees.y = yaw_deg
	return n


static func mesh_of(name: String) -> Mesh:
	var n := (load("res://assets/props/%s.glb" % name) as PackedScene).instantiate()
	var found := n.find_children("*", "MeshInstance3D", true, false)
	var mesh := (found[0] as MeshInstance3D).mesh
	n.free()
	return mesh


## The cutting mat slab is a 4 x 4 rounded square; push each quadrant outward so corners keep their radius.
static func stretched_mat(w: float, d: float) -> ArrayMesh:
	var src := mesh_of("cutting_mat")
	var out := ArrayMesh.new()
	for s in src.get_surface_count():
		var arr := src.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		for i in v.size():
			v[i].x += signf(v[i].x) * (w * 0.5 - 2.0)
			v[i].z += signf(v[i].z) * (d * 0.5 - 2.0)
		arr[Mesh.ARRAY_VERTEX] = v
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		out.surface_set_material(s, src.surface_get_material(s))
	return out
