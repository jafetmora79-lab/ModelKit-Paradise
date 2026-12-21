extends SceneTree
## Relaxed Mode camera help: only when asked, can be switched off by itself, manual input takes over. Throwaway saves only.
##   godot --headless --path . -s tests/camera_help_test.gd
var ok := true


func check(c: bool, what: String) -> void:
	print(("ok   " if c else "FAIL ") + what)
	ok = ok and c


func wait(s: float) -> void:
	await create_timer(s).timeout


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	root.set_meta("title_seen", true)
	Economy.new().reset_all()
	var was := Relaxed.on()
	KitDefs.selected = "wolf"
	var m: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	for i in 6000:
		if m.get("wf") != null and m.wf.box != null and m.hub != null and not FrameBudget.loading:
			break
		await process_frame
	await wait(1.0)
	var wb: Workbench = m.wf
	wb.choose_finish("prepainted")
	await wait(0.5)

	Relaxed.set_on(false)
	var t0: Vector3 = wb.rig.target
	var d0: float = wb.rig.distance
	wb.frame_work()
	await wait(0.9)
	check(wb.rig.target.is_equal_approx(t0) and is_equal_approx(wb.rig.distance, d0), "outside Relaxed Mode nothing moves")

	Relaxed.set_on(true)
	Prefs.set_value("relaxed_camera", false)
	wb.frame_work()
	await wait(0.9)
	check(wb.rig.target.is_equal_approx(t0), "switched off by itself: nothing moves, Relaxed Mode stays on")

	Prefs.set_value("relaxed_camera", true)
	await wait(0.5)
	check(wb.rig.target.is_equal_approx(t0) and is_equal_approx(wb.rig.distance, d0), "switching it on does not move the camera")
	var yaw0: float = wb.rig.yaw
	wb.frame_work()
	await wait(0.9)
	check(not wb.rig.target.is_equal_approx(t0) or not is_equal_approx(wb.rig.distance, d0), "asked: the camera frames the work")
	check(absf(angle_difference(yaw0, wb.rig.yaw)) < 0.01, "the player's heading is kept")

	wb.rig.target = t0
	wb.frame_work()
	await wait(0.1)
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	wheel.position = Vector2(400, 300)
	wb.input(wheel)
	var after: Vector3 = wb.rig.target
	await wait(0.9)
	check(wb.rig.target.is_equal_approx(after), "the wheel takes the camera back mid-flight")

	Relaxed.set_on(was)
	print("CAMERA HELP " + ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
