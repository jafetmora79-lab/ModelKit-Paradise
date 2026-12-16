extends SceneTree
## Lists each kit's smallest parts by relative size (candidates for merging into a parent part).
##   godot --headless --path . -s tests/part_sizes.gd
func _initialize() -> void:
	for id in KitDefs.IDS:
		var sc: Node3D = (load("res://assets/kits/%s/%s_blockout.glb" % [id, id]) as PackedScene).instantiate()
		var rows := []
		var all := AABB()
		var first := true
		var stack := [sc]
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			for c in n.get_children():
				stack.append(c)
			if n is MeshInstance3D:
				var mi := n as MeshInstance3D
				var tf := _rel(mi, sc)
				var b: AABB = tf * mi.get_aabb()
				all = b if first else all.merge(b)
				first = false
				rows.append([String(mi.name), b.size, b.size.x * b.size.y * b.size.z, mi.mesh.get_faces().size() / 3])
		var vols := rows.map(func(r): return r[2])
		vols.sort()
		var med: float = vols[vols.size() / 2]
		var diag := all.size.length()
		rows.sort_custom(func(a, b): return a[2] < b[2])
		print("== %s parts %d diag %.2f median vol %.4f" % [id, rows.size(), diag, med])
		for r in rows.slice(0, 8):
			var mx := maxf((r[1] as Vector3).x, maxf((r[1] as Vector3).y, (r[1] as Vector3).z))
			print("   %-24s maxdim/diag %.3f  vol/median %.4f  tris %d" % [r[0], mx / diag, r[2] / med, r[3]])
	quit()


func _rel(n: Node3D, root: Node3D) -> Transform3D:
	var t := Transform3D.IDENTITY
	var cur: Node = n
	while cur != root and cur != null:
		t = (cur as Node3D).transform * t
		cur = cur.get_parent()
	return t
