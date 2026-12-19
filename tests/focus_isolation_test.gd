extends SceneTree
## Focused assembly must never relocate unrelated bench objects.
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func wait(seconds: float) -> void:
	await create_timer(seconds).timeout

func run() -> void:
	root.set_meta("title_seen", true)
	KitDefs.selected = "wolf"
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await wait(2.0)
	var wb: Workbench = main.wf
	var keys: Array = wb.kit.parts.keys()
	for i in 2:
		wb._on_part_cut(keys[i])
	var a: PhysObj = wb._objs["p:" + keys[0]]
	var b: PhysObj = wb._objs["p:" + keys[1]]
	for i in 2:
		var p: PhysObj = [a, b][i]
		p.set_held(true)
		p.global_position = Vector3(-4 + i * 8, 4, 0)
		p.rest()
	await wait(1.0)
	var before := {}
	for o in wb._objs.values():
		if o != a and o != b:
			before[o] = o.global_transform
	var hulls := {}
	for piece in [a, b]:
		for shape in wb._shapes_of(piece):
			hulls[shape] = shape.shape
			if shape.shape is ConvexPolygonShape3D and shape.shape.points.size() > 26:
				printerr("Dense loose shape would slow the periodic floor check")
				failures += 1
	wb.focus_build.enter_pair(a, b)
	for shape in hulls:
		if shape.shape is ConvexPolygonShape3D and shape.shape.points.size() > 26:
			printerr("Dense shape still active during pair drag")
			failures += 1
	await wait(1.2)
	var screen := wb.rig.camera.unproject_position(wb.focus_build.center(a))
	if wb.focus_build._hit(screen) != a:
		printerr("Focused piece is not pickable")
		failures += 1
	for o in before:
		if is_instance_valid(o) and o.global_position.distance_to((before[o] as Transform3D).origin) > 1.0:
			printerr("Unexpected movement: ", o.uid, " from ", (before[o] as Transform3D).origin, " to ", o.global_position)
			failures += 1
	wb.leave_mode()
	for shape in hulls:
		if shape.shape != hulls[shape]:
			printerr("Original collision shape was not restored")
			failures += 1
	await wait(1.0)
	for o in before:
		if is_instance_valid(o) and o.global_position.distance_to((before[o] as Transform3D).origin) > 1.0:
			printerr("Unexpected movement after exit: ", o.uid)
			failures += 1
	print("FOCUS ISOLATION ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)
