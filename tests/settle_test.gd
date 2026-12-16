extends SceneTree
## Physics stability: cut every part, let them fall, then measure gap to the mat, resting angle, drift and sleep.
##   godot --headless --path . -s tests/settle_test.gd -- wolf [30]
var ok := true


func check(c: bool, what: String) -> void:
	print(("ok   " if c else "FAIL ") + what)
	if not c:
		ok = false


func wait(s: float) -> void:
	await create_timer(s).timeout


func _initialize() -> void:
	_run()


func lowest(o: PhysObj) -> float:
	var low := 1e9
	for c in o.get_children():
		if c is MeshInstance3D:
			var mi := c as MeshInstance3D
			var faces := mi.mesh.get_faces()
			var xf := mi.global_transform
			for i in range(0, faces.size(), 3):
				low = minf(low, (xf * faces[i]).y)
	return low


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var id: String = args[0] if args.size() > 0 else "wolf"
	var secs: float = float(args[1]) if args.size() > 1 else 30.0
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_%s.json" % id))
	await process_frame
	KitDefs.selected = id
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await wait(0.6)
	var wb: Workbench = main.wf
	var kit: Kit = main.kit
	wb.choose_finish("prepainted")
	for k in kit.parts:
		for gi in (kit._gates.get(k, []) as Array).size():
			if not kit.cut[k]:
				kit.clip_gate(k, gi)
	await wait(6.0)
	var parts: Array = wb._clusters()
	var worst_gap := -1e9
	var worst_pen := 0.0
	var upright := 0
	for o in parts:
		var g := lowest(o) - Workbench.FLOOR_Y
		print("GAP %.3f %s sz %s mass %.3f %s" % [g, o.uid, wb._bounds_of(o).size, o.mass, o.get_children().filter(func(c): return c is CollisionShape3D).map(func(c): return c.shape.get_class() + str(c.shape.size if c.shape is BoxShape3D else ""))])
		worst_gap = maxf(worst_gap, g)
		worst_pen = minf(worst_pen, g)
		var dims: Vector3 = wb._bounds_of(o).size
		var thin: float = minf(dims.x, minf(dims.y, dims.z))
		if thin < 0.5 and dims.length() > 1.5:
			var bb := AABB()
			var first := true
			for c in o.get_children():
				if c is MeshInstance3D:
					var a: AABB = (c as MeshInstance3D).global_transform * (c as MeshInstance3D).get_aabb()
					bb = a if first else bb.merge(a)
					first = false
			if bb.size.y > thin * 3.0 and bb.size.y > 1.0:
				upright += 1
				print("EDGE ", o.uid, " dims ", dims, " bb ", bb.size, " gap %.3f" % (lowest(o) - Workbench.FLOOR_Y), " touching ", o.get_colliding_bodies().map(func(b): return b.name), " rot ", o.rotation_degrees)
	print("INFO parts %d  worst gap %.3f  deepest penetration %.3f  thin parts standing on edge %d" % [parts.size(), worst_gap, worst_pen, upright])
	var before := {}
	for o in parts:
		before[o] = o.global_position
	var awake0 := parts.filter(func(o): return not o.sleeping).size()
	await wait(secs)
	for o in parts:
		if o.global_position.distance_to(before[o]) > 0.02:
			print("DBG mover ", o.uid, " d=%.3f" % o.global_position.distance_to(before[o]), " v=%.4f w=%.4f" % [o.linear_velocity.length(), o.angular_velocity.length()], " sleeping ", o.sleeping, " size ", wb._bounds_of(o).size, " shapes ", o.get_children().filter(func(c): return c is CollisionShape3D).map(func(c): return c.shape.get_class()))
	var drift := 0.0
	var fast := 0
	for o in parts:
		drift = maxf(drift, o.global_position.distance_to(before[o]))
		if o.linear_velocity.length() > 0.05:
			fast += 1
	var asleep := parts.filter(func(o): return o.sleeping).size()
	print("INFO after %.0f s: max drift %.3f, moving %d, asleep %d of %d (awake before %d)" % [secs, drift, fast, asleep, parts.size(), awake0])
	check(worst_gap < 0.12, "no part floats above the mat (worst gap %.3f)" % worst_gap)
	check(worst_pen > -0.15, "no part sunk into the mat (%.3f)" % worst_pen)
	check(drift < 0.05 and fast == 0, "untouched parts do not drift")
	check(asleep >= parts.size() * 0.9, "settled parts sleep")
	print("PASS" if ok else "FAILED")
	quit(0 if ok else 1)
