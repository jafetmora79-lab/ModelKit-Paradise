extends SceneTree
## Which parts of the scene own the draw calls at the bench (windowed, run on a COPY): godot --path <copy> -s tests/draw_audit.gd
func _initialize() -> void:
	_run()


func _run() -> void:
	KitDefs.selected = "wolf"
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(3.0).timeout
	var cam: Camera3D = main.rig.camera
	var planes := cam.get_frustum()
	var per := {}
	var total := 0
	for mi in main.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if not m.is_visible_in_tree() or m.mesh == null:
			continue
		var aabb: AABB = m.global_transform * m.get_aabb()
		var inside := true
		for p in planes:
			var pl := p as Plane
			var far := Vector3(aabb.position.x + (aabb.size.x if pl.normal.x < 0 else 0.0), aabb.position.y + (aabb.size.y if pl.normal.y < 0 else 0.0), aabb.position.z + (aabb.size.z if pl.normal.z < 0 else 0.0))
			if pl.distance_to(far) > 0.0:
				inside = false
				break
		if not inside:
			continue
		var top := m
		var n: Node = m
		while n.get_parent() != null and n.get_parent() != main.bench_node.room and n.get_parent() != main.bench_node and n.get_parent() != main:
			n = n.get_parent()
		var key := String(n.name)
		var s := m.mesh.get_surface_count()
		per[key] = int(per.get(key, 0)) + s
		total += s
	var keys := per.keys()
	keys.sort_custom(func(a, b): return per[a] > per[b])
	print("DRAW total surfaces in frustum ", total)
	for k in keys.slice(0, 25):
		print("DRAW ", k, " ", per[k])
	quit()
