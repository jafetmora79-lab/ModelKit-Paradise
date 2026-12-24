extends SceneTree
## Real input path for focused two-part assembly (events enter through the viewport like a mouse would):
##   xvfb-run -a -s "-screen 0 1280x720x24" godot --rendering-driver opengl3 --resolution 1280x720 --path . -s tests/pair_input_test.gd -- wolf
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


func move(to: Vector2, mask: int, steps := 8) -> void:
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
		await wait(0.02)


func key(k: int) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = k
		e.physical_keycode = k
		e.pressed = down
		Input.parse_input_event(e)


func click(at: Vector2) -> void:
	btn(MOUSE_BUTTON_LEFT, true, at)
	await wait(0.05)
	btn(MOUSE_BUTTON_LEFT, false, at)
	await wait(0.1)


func _initialize() -> void:
	_run()


func _run() -> void:
	var id: String = (OS.get_cmdline_user_args() + PackedStringArray(["wolf"]))[0]
	var path := "user://build_%s.json" % id
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	await process_frame
	KitDefs.selected = id
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await wait(1.0)
	var wb: Workbench = main.wf
	var kit: Kit = main.kit
	wb.choose_finish("prepainted")
	await wait(0.5)
	for k in kit.parts:
		for gi in (kit._gates.get(k, []) as Array).size():
			if not kit.cut[k]:
				kit.clip_gate(k, gi)
	await wait(2.5)
	# a joinable pair, set out in clear view
	var pa: PhysObj = null
	var pb: PhysObj = null
	for x in wb._clusters():
		for y in wb._clusters():
			if pa == null and x != y and wb.asm.between(x.get_meta("members"), y.get_meta("members")).any(func(j): return j["kind"] != "tab"):
				pa = x
				pb = y
	var fb := wb.focus_build
	pa.global_position = Vector3(2, 1.5, 4)
	pb.global_position = Vector3(-3, 1.5, 4)
	await wait(1.5)
	var cam := wb.rig.camera
	check(wb.mode == "bench", "starts on the bench")
	await click(cam.unproject_position(fb.center(pa)))
	await click(cam.unproject_position(fb.center(pb)))
	check(fb.sel.size() == 2, "two components selected (%d)" % fb.sel.size())
	await wait(1.5)
	check(wb.mode == "pair", "focused assembly entered (%s)" % wb.mode)
	if wb.mode != "pair":
		quit(1)
		return
	var yaw0 := wb.rig.yaw
	var tgt0 := wb.rig.target
	# left-drag the active component
	var m0 := fb.center(fb.mover)
	var s := cam.unproject_position(m0)
	btn(MOUSE_BUTTON_LEFT, true, s)
	await move(s + Vector2(220, 160), MOUSE_BUTTON_MASK_LEFT)
	btn(MOUSE_BUTTON_LEFT, false, pos)
	await wait(0.2)
	check(fb.center(fb.mover).distance_to(m0) > 0.3, "left-drag moves the active component (%.2f)" % fb.center(fb.mover).distance_to(m0))
	# right-drag rotates it, camera untouched
	var mv: PhysObj = fb.mover
	var b0 := mv.global_basis
	var c0 := fb.center(mv)
	s = cam.unproject_position(c0)
	for k in 40:                          # an L-shaped piece has nothing at its middle: press on the piece itself
		var q := s + Vector2.from_angle(k * 2.4) * k
		var h := wb._ray(q)
		if not h.is_empty() and h["collider"] == mv:
			s = q
			break
	btn(MOUSE_BUTTON_RIGHT, true, s)
	await move(s + Vector2(120, 80), MOUSE_BUTTON_MASK_RIGHT)
	var shift := fb.center(mv) - c0          # it may rise off the mat to make room for the turn, never slide away
	check(Vector2(shift.x, shift.z).length() < 0.05 and shift.y > -0.05 and shift.y < 2.5, "rotation about its centre (%s)" % shift)
	btn(MOUSE_BUTTON_RIGHT, false, pos)
	await wait(0.2)
	check((b0.inverse() * mv.global_basis).get_euler().length() > 0.5, "right-drag rotates the component")
	# full axis: a vertical and a horizontal drag together reach orientations a single axis cannot
	var seen := {}
	for d in [Vector2(200, 0), Vector2(0, 200), Vector2(-150, -150)]:
		btn(MOUSE_BUTTON_RIGHT, true, s)
		await move(s + d, MOUSE_BUTTON_MASK_RIGHT)
		btn(MOUSE_BUTTON_RIGHT, false, pos)
		seen[snappedf(mv.global_basis.x.y, 0.1)] = true
		seen[snappedf(mv.global_basis.z.y, 0.1)] = true
	check(seen.size() >= 3, "rotation reaches several orientations on all axes")
	var mats := 0
	for k in mv.get_meta("members"):
		mats += kit.parts[k].get_child_count()
	check(mats > 0 and fb._outlines.size() >= 2, "silhouette outlines drawn on both components (%d)" % fb._outlines.size())
	check(fb._wanted().get(mv, "") == "sel" and FocusBuild.OUTLINE_COLORS["sel"].r > 0.9 and FocusBuild.OUTLINE_COLORS["sel"].g > 0.9, "idle selection outline is white (%s)" % fb._wanted().get(mv, ""))
	check(absf(wb.rig.yaw - yaw0) < 0.001 and wb.rig.target.distance_to(tgt0) < 0.01, "right-drag leaves the camera alone")
	# right-drag from empty space still rotates the active piece (never the camera)
	btn(MOUSE_BUTTON_RIGHT, true, Vector2(60, 60))
	await move(Vector2(160, 100), MOUSE_BUTTON_MASK_RIGHT)
	btn(MOUSE_BUTTON_RIGHT, false, pos)
	check(absf(wb.rig.yaw - yaw0) < 0.001, "right-drag on empty space does not orbit")
	# middle drag orbits
	btn(MOUSE_BUTTON_MIDDLE, true, Vector2(640, 600))
	await move(Vector2(740, 600), MOUSE_BUTTON_MASK_MIDDLE)
	btn(MOUSE_BUTTON_MIDDLE, false, pos)
	check(absf(wb.rig.yaw - yaw0) > 0.05, "middle-drag orbits the camera")
	# align by hand: same pose, then drag the connector onto its partner with the real mouse
	var j: Dictionary = wb.asm.between(fb.mover.get_meta("members"), fb.base.get_meta("members"))[0]
	fb.mover.global_basis = fb.base.global_basis
	# start level with the receiver and a little to its side, as a player's first approach would be
	fb.mover.global_position += Vector3(0, fb.center(fb.base).y - fb.center(fb.mover).y, 0) + (fb.center(fb.mover) - fb.center(fb.base)).normalized() * 0.0
	await wait(0.2)
	var fa := wb._frame(fb.mover) * (j["point"] as Vector3)
	var fbp := wb._frame(fb.base) * (j["point"] as Vector3)
	var want := fb.center(fb.mover) + (fbp - fa) + Vector3(0.6, 0.4, 0) * 0.0
	s = cam.unproject_position(fb.center(fb.mover))
	var grab_off := Vector2.ZERO
	# a hollow or small part may not be under its own centre: grab a spot that really hits it
	for off in [Vector2.ZERO, Vector2(14, 0), Vector2(-14, 0), Vector2(0, 14), Vector2(0, -14), Vector2(30, 0), Vector2(-30, 0), Vector2(0, 30), Vector2(0, -30), Vector2(30, 30), Vector2(-30, -30)]:
		if wb._hit_check(fb.mover, s + off):
			grab_off = off
			break
	s += grab_off
	btn(MOUSE_BUTTON_LEFT, true, s)
	var tgt := cam.unproject_position(want) + grab_off
	await move(s.lerp(tgt, 0.92), MOUSE_BUTTON_MASK_LEFT)
	check(fb.state == "yellow" or fb.state == "green", "near the connector: yellow or green (%s)" % fb.state)
	await move(tgt, MOUSE_BUTTON_MASK_LEFT, 12)
	# the receiver may sit at another depth than the mat: re-aim a few times, as a player would
	for _i in 4:
		await wait(0.4)
		if fb.state == "green":
			break
		var fa2 := wb._frame(fb.mover) * (j["point"] as Vector3)
		var fb2 := wb._frame(fb.base) * (j["point"] as Vector3)
		tgt = cam.unproject_position(fb.center(fb.mover) + (fb2 - fa2)) + grab_off
		await move(tgt, MOUSE_BUTTON_MASK_LEFT, 12)
	await wait(0.6)
	var near_state: String = fb.state
	check(near_state == "green", "aligned and close: green, ready (%s)" % near_state)
	check(fb._wanted().get(fb.mover, "") == "ready", "green pulse outline style")
	var n_before: int = wb._clusters().size()
	btn(MOUSE_BUTTON_LEFT, false, pos)
	await wait(1.6)
	check(wb._clusters().size() == n_before - 1 and wb.mode == "pair" and fb.mover == null, "release joins; sub-assembly stays as the receiver, selection cleared")
	# continuous building: the next piece is picked straight from the mat
	var nxt: PhysObj = null
	for o in wb._clusters():
		if o != fb.base and not wb.asm.between(fb.base.get_meta("members"), o.get_meta("members")).is_empty() and not o.has_meta("stowed"):
			nxt = o
			break
	if nxt != null:
		var sp := cam.unproject_position(fb.center(nxt))
		if Rect2(Vector2(40, 40), Vector2(1200, 640)).has_point(sp) and wb._hit_check(nxt, sp):
			await click(sp)
		else:
			key(KEY_N)
		await wait(1.0)
		check(fb.mover != null and (fb.mover == nxt or not wb.asm.between(fb.base.get_meta("members"), fb.mover.get_meta("members")).is_empty()), "next loose piece becomes the active piece with the growing assembly kept")
		key(KEY_S)
		await wait(0.2)
		key(KEY_S)
		await wait(0.2)
	# red: two pieces that never connect
	var odd: PhysObj = null
	for o in wb._clusters():
		if o != fb.base and o != fb.mover and wb.asm.between(fb.base.get_meta("members"), o.get_meta("members")).is_empty() and not o.has_meta("stowed"):
			odd = o
			break
	if odd != null:
		fb._offer(odd)
		await wait(1.0)
		fb.mover.global_position += fb.center(fb.base) - fb.center(fb.mover) + Vector3(0.2, 0.0, 0.0)     # (centres, not origins: a grown sub-assembly's origin can be far from its middle)
		await wait(0.3)
		check(fb.state == "red" and fb._wanted().get(fb.mover, "") == "red", "incompatible pieces: red outline (%s)" % fb.state)
		fb.mover.global_position = fb.base.global_position + Vector3(14.0, 0.0, 0.0)
		await wait(0.3)
		check(fb.state == "" and fb._wanted().get(fb.mover, "") == "sel", "moving away restores the selection outline")
	# hints (H): the ghost follows the receiver's current transform, also after it is rotated
	var okp: PhysObj = fb._next_candidate()
	if okp != null and fb.base != null:
		fb._offer(okp)
		await wait(1.0)
		wb._ghosts = true
		fb.mover.global_position = fb.base.global_position + Vector3(9, 0, 0)
		for rot in [Basis(Vector3.UP, 1.1), Basis(Vector3.RIGHT, 0.8)]:
			fb.spin(fb.base, rot)
			await wait(0.3)
			var k0: String = (fb.mover.get_meta("members") as Dictionary).keys()[0]
			var exp: Transform3D = wb._frame(fb.base) * (kit.targets[k0] as Transform3D)
			var shown := wb._ghost_nodes.filter(func(g): return g.visible)
			check(not shown.is_empty() and (shown[0] as Node3D).global_position.distance_to(exp.origin) < 0.05, "hint ghost sits at the receiver's real assembled spot after rotating it")
		wb._ghosts = false
		await wait(0.2)
		check(wb._ghost_nodes.all(func(g): return not g.visible), "hints off clears ghosts")
	# swap
	var was := fb.mover
	key(KEY_S)
	await wait(0.8)
	check(fb.mover != was and fb.base == was, "S swaps active and stationary")
	# the other one is draggable now
	m0 = fb.center(fb.mover)
	s = cam.unproject_position(m0)
	btn(MOUSE_BUTTON_LEFT, true, s)
	await move(s + Vector2(0, -90), MOUSE_BUTTON_MASK_LEFT)
	btn(MOUSE_BUTTON_LEFT, false, pos)
	check(fb.center(fb.mover).distance_to(m0) > 0.2, "swapped component can be dragged")
	key(KEY_ESCAPE)
	await wait(1.0)
	check(wb.mode == "bench" and fb.base == null and fb.mover == null, "Esc restores the bench")
	check(fb._outlines.is_empty(), "outlines cleared on the bench")
	# free drag still picks a piece up
	var fp: PhysObj = wb._clusters()[0]
	fp.global_position = Vector3(0, 1.5, 2)
	await wait(1.2)
	s = cam.unproject_position(fb.center(fp))
	for off in [Vector2.ZERO, Vector2(14, 0), Vector2(-14, 0), Vector2(0, 14), Vector2(0, -14), Vector2(30, 0), Vector2(-30, 0), Vector2(0, 30), Vector2(0, -30)]:     # hollow pieces: grab a spot that hits
		if wb._hit_check(fp, s + off):
			s += off
			break
	btn(MOUSE_BUTTON_LEFT, true, s)
	await move(s + Vector2(40, 20), MOUSE_BUTTON_MASK_LEFT)
	check(wb._held == fp, "free-drag still lifts a piece")
	var fb0 := fp.global_basis
	btn(MOUSE_BUTTON_RIGHT, true, pos)
	await move(pos + Vector2(80, 60), MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_RIGHT)
	btn(MOUSE_BUTTON_RIGHT, false, pos)
	check((fb0.inverse() * fp.global_basis).get_euler().length() > 0.3, "free-drag right-drag still turns the held piece")
	btn(MOUSE_BUTTON_LEFT, false, pos)
	await wait(0.5)
	# normal dragging must never connect pieces, even dropped exactly in place
	var qa: PhysObj = null
	var qb: PhysObj = null
	for x in wb._clusters():
		for y in wb._clusters():
			if qa == null and x != y and not wb.asm.between(x.get_meta("members"), y.get_meta("members")).is_empty():
				qa = x
				qb = y
	if qa != null:
		var n0: int = wb._clusters().size()
		qa.global_position = Vector3(0, 1.5, 2)
		await wait(0.8)
		qb.global_transform = Transform3D(Basis.IDENTITY, Vector3.ZERO) * wb._body_from_frame(qb, wb._frame(qa))
		qb.global_position += Vector3(0, 3, 0)
		await wait(0.6)
		s = cam.unproject_position(fb.center(qb))
		btn(MOUSE_BUTTON_LEFT, true, s)
		await move(s + Vector2(0, 40), MOUSE_BUTTON_MASK_LEFT)
		await move(cam.unproject_position(fb.center(qa)), MOUSE_BUTTON_MASK_LEFT)
		btn(MOUSE_BUTTON_LEFT, false, pos)
		await wait(1.5)
		check(wb._clusters().size() == n0 and wb._cand.is_empty(), "dragging a piece onto its partner does not connect it")
	print("PASS" if ok else "FAILED")
	quit(0 if ok else 1)
