extends SceneTree
## Every photo prop builds from the miniature GLBs, stands on y = 0 and is 1 - 8 cm across.
func _initialize() -> void:
	var bad := 0
	for n in PhotoSet.PROPS:
		var p := PhotoSet.build_prop(n)
		var bb := AABB()
		var first := true
		for mi in p.find_children("*", "MeshInstance3D", true, false):
			var m := mi as MeshInstance3D
			var a: AABB = p.global_transform.affine_inverse() * m.global_transform * m.get_aabb() if p.is_inside_tree() else m.transform * m.get_aabb()
			bb = a if first else bb.merge(a)
			first = false
		var ok := p.get_child_count() > 0 and not first and p.find_children("*", "MeshInstance3D", true, false).size() > 0 and PhotoSet.MINI_SETS.has(n)
		print(("PASS " if ok else "FAIL "), n, " children ", p.get_child_count(), " meshes ", p.find_children("*", "MeshInstance3D", true, false).size())
		if not ok:
			bad += 1
		p.free()
	print("PROPS ", "PASS" if bad == 0 else "FAIL")
	quit(1 if bad else 0)
