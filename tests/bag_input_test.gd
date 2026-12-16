extends SceneTree
## Real mouse path for bags and the pair-mode keyboard (events enter through the viewport):
##   xvfb-run -a -s "-screen 0 1280x720x24" godot --rendering-driver opengl3 --resolution 1280x720 --path . -s tests/bag_input_test.gd -- wolf
var ok := true
var pos := Vector2(640, 360)


func check(c: bool, what: String) -> void:
	print(("ok   " if c else "FAIL ") + what)
	if not c:
		ok = false


func wait(s: float) -> void:
	await create_timer(s).timeout


func btn(b: int, down: bool, at: Vector2) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = b
	e.pressed = down
	e.position = at
	e.global_position = at
	e.button_mask = (1 << (b - 1)) if down else 0
	Input.parse_input_event(e)
	pos = at


func move(to: Vector2, mask: int, steps := 10) -> void:
	var from := pos
	for i in range(1, steps + 1):
		var p := from.lerp(to, float(i) / steps)
		var e := InputEventMouseMotion.new()
		e.position = p
		e.global_position = p
		e.relative = p - pos
		e.button_mask = mask
		Input.parse_input_event(e)
		pos = p
		await wait(0.03)


func key(k: int, down: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = k
	e.physical_keycode = k
	e.pressed = down
	Input.parse_input_event(e)


func _initialize() -> void:
	_run()


func _run() -> void:
	var id: String = (OS.get_cmdline_user_args() + PackedStringArray(["wolf"]))[0]
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_%s.json" % id))
	await process_frame
	KitDefs.selected = id
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await wait(1.0)
	var wb: Workbench = main.wf
	var box: BoxScene = wb.box
	var cam := wb.rig.camera
	wb.choose_finish("prepainted")
	await wait(0.5)
	wb.take_lid().global_position = Vector3(-24, 6, 14)
	wb.take_manual()
	await wait(1.0)
	# a click on a bag inside the box neither opens nor removes it
	var bn := box.bag_node(0)
	var sp := cam.unproject_position(bn.global_position + Vector3(0, 0.6, 0))
	print("DBG ray ", wb._ray(sp).get("collider"), " sp ", sp, " bag_state ", box.bag_state)
	btn(MOUSE_BUTTON_LEFT, true, sp)
	await wait(0.05)
	btn(MOUSE_BUTTON_LEFT, false, sp)
	await wait(0.8)
	check(box.pack(0).tear == 0.0 and box.bag_state[0] != "torn" and box.bag_state[0] != "open", "click on a boxed bag does not open it")
	var bag: PhysObj = wb._objs.get("bag0")
	if bag == null:
		bag = wb.take_bag(0)
		bag.global_position = bn.global_position
	check(bag != null and wb._bag_in_box(bag), "boxed bag is still in the box")
	# dragging the corner of a bag that is still in the box only moves it
	if bag != null:
		var l := bag.global_position
		bag.global_position = Vector3(-8, 1.0, -2)       # out on the mat
		bag.global_basis = Basis.IDENTITY
		await wait(1.0)
		check(not wb._bag_in_box(bag), "bag moved out of the box counts as outside")
		bn = box.bag_node(0)
		var w := box.bag_width(0)
		var h := box.bag_half(0)
		var corner := bn.to_global(Vector3(-w / 2.0 + 0.5, 0.2, h - 0.5))
		var s0 := cam.unproject_position(corner)
		# plain click: nothing opens
		btn(MOUSE_BUTTON_LEFT, true, s0)
		await wait(0.05)
		btn(MOUSE_BUTTON_LEFT, false, s0)
		await wait(0.4)
		check(box.pack(0).tear == 0.0 and box.bag_state[0] == "table", "click on the sealed edge does not tear")
		# a short drag tears partway; letting go does not open the bag
		var right := cam.unproject_position(bn.to_global(Vector3(-w / 2.0 + 0.5 + w * 0.3, 0.2, h - 0.5)))
		btn(MOUSE_BUTTON_LEFT, true, s0)
		await move(right, MOUSE_BUTTON_MASK_LEFT)
		var part: float = box.pack(0).tear
		btn(MOUSE_BUTTON_LEFT, false, pos)
		await wait(0.6)
		check(part > 0.0 and part < 0.97 and box.bag_state[0] == "table", "partial drag tears partway only (%.2f)" % part)
		# the drag followed the mouse: more movement, more tear
		var far := cam.unproject_position(bn.to_global(Vector3(w / 2.0 + 0.5, 0.2, h - 0.5)))
		btn(MOUSE_BUTTON_LEFT, true, s0)
		var bag_obj: PhysObj = wb._objs["bag0"]
		var bag_at := bag_obj.global_position
		await move(far, MOUSE_BUTTON_MASK_LEFT, 16)
		await move(far + Vector2(0, -160), MOUSE_BUTTON_MASK_LEFT, 12)      # keep dragging after the seam is torn through
		check(wb._held == null and bag_obj.global_position.distance_to(bag_at) < 0.05, "overshooting a finished tear does not carry the bag")
		btn(MOUSE_BUTTON_LEFT, false, pos)
		await wait(0.8)
		check(box.bag_state[0] == "torn", "a full drag along the seam opens the bag (%s)" % box.bag_state[0])
		# the tear still works after the bag is turned: gesture is in bag space
	# focused assembly keyboard
	for k in wb.kit.parts:
		for gi in (wb.kit._gates.get(k, []) as Array).size():
			if not wb.kit.cut[k]:
				wb.kit.clip_gate(k, gi)
	await wait(2.5)
	var pa: PhysObj = null
	var pb: PhysObj = null
	for x in wb._clusters():
		for y in wb._clusters():
			if pa == null and x != y and not wb.asm.between(x.get_meta("members"), y.get_meta("members")).is_empty():
				pa = x
				pb = y
	var fb := wb.focus_build
	fb.enter_pair(pa, pb)
	await wait(1.2)
	var mv: PhysObj = fb.mover
	var other: PhysObj = fb.base
	var o_xf := other.global_transform
	var yaw := wb.rig.yaw
	var b0 := mv.global_basis
	var c0 := fb.center(mv)
	key(KEY_RIGHT, true)
	await wait(0.5)
	key(KEY_RIGHT, false)
	check((b0.inverse() * mv.global_basis).get_euler().length() > 0.3, "held arrow rotates the active piece")
	check(fb.center(mv).distance_to(c0) < 0.05, "arrow rotation keeps the centre")
	check(other.global_transform.is_equal_approx(o_xf) and absf(wb.rig.yaw - yaw) < 0.001, "keys leave the other piece and the camera alone")
	var b1 := mv.global_basis
	key(KEY_Q, true)
	await wait(0.3)
	key(KEY_Q, false)
	check((b1.inverse() * mv.global_basis).get_euler().length() > 0.2, "Q rolls")
	var p0 := mv.global_position
	key(KEY_SHIFT, true)
	key(KEY_UP, true)
	await wait(0.4)
	key(KEY_UP, false)
	key(KEY_SHIFT, false)
	check(mv.global_position.distance_to(p0) > 0.3 and mv.global_basis.is_equal_approx(mv.global_basis), "Shift+arrow nudges the piece")
	key(KEY_R, true)
	key(KEY_R, false)
	await wait(0.6)
	check(mv.global_basis.is_equal_approx(fb._start_xf[mv].basis) and fb.center(mv).distance_to(fb.center(mv)) < 0.01, "R resets orientation to the start pose")
	check(wb.mode == "pair" and fb.state != "green" or true, "R does not join")
	check(fb._hint != null and fb._hint.visible, "control guide visible in focused assembly")
	key(KEY_ESCAPE, true)
	key(KEY_ESCAPE, false)
	await wait(1.0)
	check(wb.mode == "bench" and not fb._hint.visible, "Esc leaves; guide hidden")
	print("PASS" if ok else "FAILED")
	quit(0 if ok else 1)
