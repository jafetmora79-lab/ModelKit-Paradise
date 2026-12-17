extends SceneTree
## Unified mat: runner centred, detached parts stay where they land, collision of held parts.
##   godot --headless --path . -s tests/mat_test.gd -- wolf
var ok := true


func check(c: bool, what: String) -> void:
	print(("ok   " if c else "FAIL ") + what)
	if not c:
		ok = false


func wait(s: float) -> void:
	await create_timer(s).timeout


func _initialize() -> void:
	_run()


func _run() -> void:
	var id: String = (OS.get_cmdline_user_args() + PackedStringArray(["wolf"]))[0]
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_%s.json" % id))
	await process_frame
	KitDefs.selected = id
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await wait(0.6)
	var wb: Workbench = main.wf
	var kit: Kit = main.kit
	wb.choose_finish("prepainted")
	wb.take_lid().global_position = Vector3(-24, 6, 14)
	wb.take_manual()
	for i in 2:
		wb.take_bag(i)
		wb.box.finish_tear(i)
		for j in wb.box._bag_proxies[i].size():
			wb.box.take_runner(i, j, true)
		await wait(1.2)
	var st: PhysObj = wb._station
	check(st != null and wb.mode == "cut", "extracting a runner starts cutting")
	await wait(1.0)
	var mid := Workbench.MAT.get_center()
	check(Vector2(st.global_position.x, st.global_position.z).distance_to(mid) < 4.5, "runner sits at the middle of the mat (%s vs %s)" % [st.global_position, mid])
	var rn: String = st.get_meta("rn")
	var keys: Array = kit.runner_parts[rn]
	for k in keys:
		for gi in (kit._gates.get(k, []) as Array).size():
			wb._cut({"part": k, "idx": gi})
			await wait(0.45)
	var early: Dictionary = {}
	for k in keys:
		if wb._objs.has("p:" + k):
			early[k] = (wb._objs["p:" + k] as PhysObj).global_position
	await wait(2.0)
	var first: Dictionary = {}
	for k in keys:
		var o: PhysObj = wb._objs.get("p:" + k)
		if o != null:
			first[k] = o.global_position
	await wait(4.0)
	var moved := 0.0
	for k in first:
		moved = maxf(moved, (wb._objs["p:" + k] as PhysObj).global_position.distance_to(first[k]))
	var early_move := 0.0
	for k in early:
		early_move = maxf(early_move, (wb._objs["p:" + k] as PhysObj).global_position.distance_to(early[k]))
	print("INFO drift since the last cut: %.2f" % early_move)
	check(first.size() > 0 and moved < 0.3, "detached parts stay where they settled (max drift %.2f)" % moved)
	var far := 0.0
	for k in first:
		far = maxf(far, Vector2((first[k] as Vector3).x, (first[k] as Vector3).z).distance_to(mid))
	check(far < 14.0, "parts did not scatter far from the runner (%.1f)" % far)
	# held-part collision
	var p: PhysObj = wb._objs["p:" + keys[0]]
	var f0 := p.global_transform
	wb.focus_build._take(p)
	wb.slide_move(p, Vector3(0, -6, 0))
	check(p.global_position.y > 0.0, "held piece cannot be pushed through the table (y=%.2f)" % p.global_position.y)
	p.global_position = Vector3(0, 3, -(Workbench.HALF_Z - 1.0))
	wb.slide_move(p, Vector3(0, 0, -12))
	check(p.global_position.z > -(Workbench.HALF_Z + 2.0), "held piece stops at the desk wall (z=%.2f)" % p.global_position.z)
	var lamp: Vector3 = wb.main.get_node("Workshop").get_meta("lamp_at", Vector3.ZERO)
	check(lamp != Vector3.ZERO, "lamp has a collider position")
	p.global_position = lamp + Vector3(-12, 3, 0)
	wb.slide_move(p, Vector3(24, 0, 0))
	check(absf(p.global_position.x - lamp.x) > 0.5 or p.global_position.x < lamp.x, "held piece cannot cross the lamp (x=%.2f lamp %.2f)" % [p.global_position.x, lamp.x])
	print("PASS" if ok else "FAILED")
	quit(0 if ok else 1)
