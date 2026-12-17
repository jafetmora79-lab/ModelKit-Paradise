extends SceneTree
## Physical building regressions: cut parts stay where the runner released them, a held part is not moved by zooming,
## the pair-assembly camera is a close-up, and none of it depends on the room furniture.
##   godot --headless --path . -s tests/regression_test.gd -- wolf [noroom]
var ok := true


func check(c: bool, what: String) -> void:
	print(("ok   " if c else "FAIL ") + what)
	if not c:
		ok = false


func wait(s: float) -> void:
	await create_timer(s).timeout


func _initialize() -> void:
	_run()


func _wheel(at: Vector2, up: bool) -> void:
	var w := InputEventMouseButton.new()
	w.button_index = MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN
	w.pressed = true
	w.position = at
	w.global_position = at
	Input.parse_input_event(w)


func _button(at: Vector2, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.position = at
	e.global_position = at
	Input.parse_input_event(e)


func _move(at: Vector2, rel: Vector2) -> void:
	var m := InputEventMouseMotion.new()
	m.position = at
	m.global_position = at
	m.relative = rel
	Input.parse_input_event(m)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var id: String = (args + PackedStringArray(["wolf"]))[0]
	var noroom := args.has("noroom")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_%s.json" % id))
	await process_frame
	KitDefs.selected = id
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await wait(0.6)
	if noroom and main.bench_node != null and (main.bench_node as Workshop).room != null:
		(main.bench_node as Workshop).room.queue_free()          # the furniture is gone: gameplay must not care
		(main.bench_node as Workshop).room = null
	print("INFO room %s" % ("removed" if noroom else "present"))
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
		if wb._station != null:
			break
	await wait(1.0)
	var st: PhysObj = wb._station
	var rn: String = st.get_meta("rn")
	var keys: Array = kit.runner_parts[rn]
	# 1. cutting: each part detaches from where it hangs on the runner and is not sorted anywhere
	var before := {}
	for k in keys:
		before[k] = (kit.parts[k] as Node3D).global_position
	var cut_keys: Array = []
	for k in keys:
		for gi in (kit._gates.get(k, []) as Array).size():
			wb._cut({"part": k, "idx": gi})
			await wait(0.45)
		cut_keys.append(k)
		if cut_keys.size() >= 4:
			break
	await wait(3.0)
	var worst := 0.0
	var lowest := 1e9
	for k in cut_keys:
		var o: PhysObj = wb._objs.get("p:" + k)
		if o == null:
			continue
		var d := Vector2(o.global_position.x - before[k].x, o.global_position.z - before[k].z).length()
		worst = maxf(worst, d)
		lowest = minf(lowest, o.global_position.y)
	check(cut_keys.size() > 0 and worst < 4.5, "cut parts rest near where they hung on the runner (max sideways move %.2f cm, no sorting)" % worst)
	check(lowest > 0.0 and lowest < 3.0, "cut parts rest on the desk surface (lowest y %.2f)" % lowest)
	var runner_gone := true
	wb.leave_mode(false)
	await wait(1.2)
	# 2. holding a part and zooming must not move it
	var p0: PhysObj = null
	for k in cut_keys:
		if wb._objs.has("p:" + k):
			p0 = wb._objs["p:" + k]
			break
	var cam := wb.rig.camera
	var sp := cam.unproject_position(p0.global_position)
	_button(sp, true)
	await wait(0.2)
	var mp := sp
	for i in 5:
		mp = sp + Vector2(18.0 * (i + 1), 6.0 * (i + 1))
		_move(mp, Vector2(18, 6))
		await wait(0.2)
	await wait(0.3)
	check(wb._held == p0, "the part is in hand")
	var held_at := p0.global_position
	for z in 3:
		_wheel(mp, true)
		await wait(0.5)
	var shifted := p0.global_position.distance_to(held_at)
	check(shifted < 0.15, "zooming in with a part in hand does not move it (%.3f cm)" % shifted)
	Input.warp_mouse(mp + Vector2(40, 0))
	await wait(0.6)
	var follow := p0.global_position.distance_to(held_at)
	check(follow > 0.05, "the part follows the cursor again after zooming (%.2f cm)" % follow)
	_button(mp, false)
	await wait(2.0)
	# 3. pair assembly: close-up framing of both pieces
	var ps := []
	for k in cut_keys:
		if wb._objs.has("p:" + k):
			ps.append(wb._objs["p:" + k])
	if ps.size() >= 2:
		wb.focus_build.enter_pair(ps[0], ps[1])
		await wait(2.5)
		var d := wb.rig.distance
		check(d <= 16.0, "pair camera is a close-up (distance %.1f)" % d)
		var vr := root.get_visible_rect()
		var ua := wb.rig.camera.unproject_position(ps[0].global_position)
		var ub := wb.rig.camera.unproject_position(ps[1].global_position)
		check(vr.grow(-2).has_point(ua) and vr.grow(-2).has_point(ub), "both pieces are in view")
		print("INFO pair distance %.2f" % d)
		# 4. zoom in the middle of a drag: the piece does not jump
		var mover: PhysObj = wb.focus_build.mover
		var s2 := wb.rig.camera.unproject_position(wb.focus_build.center(mover))
		_button(s2, true)
		await wait(0.2)
		var m2 := s2 + Vector2(6, 4)
		_move(m2, Vector2(6, 4))
		await wait(0.4)
		var c_before: Vector3 = wb.focus_build.center(mover)
		_wheel(m2, true)
		await wait(0.5)
		var jump: float = wb.focus_build.center(mover).distance_to(c_before)
		check(jump < 0.5, "zooming during a pair drag does not move the piece (%.3f cm)" % jump)
		_button(m2, false)
	print("PASS" if ok else "FAILED")
	quit(0 if ok else 1)
