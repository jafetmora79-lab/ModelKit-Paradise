extends SceneTree
## A player who only follows the tutorial's marker with the mouse, from the sealed box to the first joined parts, and who also
## tries everything else on the way (isolated user dir only: it starts a new game; needs a window):
##   godot --path . --rendering-method gl_compatibility -s tests/guides_mouse_test.gd [-- <screenshot dir> [quiet]]
## "quiet" leaves the real mouse pointer alone; the nippers follow that pointer, so the marked cuts are then made by code.

var fails := 0
var main: Node
var at := Vector2.ZERO
var quiet := "quiet" in OS.get_cmdline_user_args()


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func wait(s: float) -> void:
	await create_timer(s).timeout


func g() -> Guides:
	return main.get_node("Guides") as Guides


func step() -> String:
	return String(g()._step.get("id", "-"))


func mark() -> Vector2:
	return g()._ring_rect.get_center()


func ev(p: Vector2, down: Variant = null, mask := 1) -> void:
	var e: InputEventMouse
	if down == null:
		e = InputEventMouseMotion.new()
		e.relative = p - at
		e.button_mask = mask
	else:
		e = InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT if mask == 1 else MOUSE_BUTTON_RIGHT
		e.pressed = down
	e.position = p
	e.global_position = p
	at = p
	if not quiet:
		root.warp_mouse(p)
	root.push_input(e, true)


## What is carried follows the real pointer, which "quiet" leaves alone: carry it to where the test points instead.
var _carried: Object
var _carry_from := Vector3.ZERO

func _physics_process(_dt: float) -> bool:
	if not quiet or main == null or main.get("wf") == null:
		return false
	var wb: Workbench = main.wf
	if wb._held != _carried:
		_carried = wb._held
		_carry_from = wb._hold_offset
	if _carried != null:
		wb._hold_offset = wb._on_plane(at, wb._hold_h) + _carry_from - wb._on_plane(root.get_mouse_position(), wb._hold_h)
	return false


func drag(a: Vector2, b: Vector2, mask := 1) -> void:
	ev(a, null, 0)
	await wait(0.1)
	ev(a, true, mask)
	for i in 24:
		ev(a.lerp(b, (i + 1) / 24.0), null, mask)
		await wait(0.02)
	await wait(0.25)
	ev(b, false, mask)
	await wait(1.0)


## The booklet can land on top of a part: the card then asks to drag it aside.
func uncover() -> void:
	if "booklet lies on top" in g()._text.text:
		await shot("t4_covered")
		await drag(mark(), Vector2(880, 560))
		check(not "booklet lies on top" in g()._text.text, "dragging the booklet aside uncovers the part")


func click(p: Vector2) -> void:
	ev(p, null, 0)
	await wait(0.15)
	ev(p, true)
	ev(p, false)
	await wait(0.4)


func key(k: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = k
		e.physical_keycode = k
		e.pressed = down
		root.push_input(e, true)
		await wait(0.08)


func shot(name: String) -> void:
	var a := OS.get_cmdline_user_args()
	print("CARD ", name, " [", g()._title.text, "] ", g()._text.text.replace("\n", " / "))
	if a.size() > 0:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("%s/%s.png" % [a[0], name])


func marked_gate(wb: Workbench) -> Dictionary:
	var best := {}
	var least := 30.0
	for key in wb.kit.runner_parts[wb._station.get_meta("rn")]:
		for gi in (wb.kit._gates.get(key, []) as Array).size():
			var seg: Array = [] if wb.kit._gates[key][gi]["cut"] or wb.kit.cut[key] else wb._gate_segment(wb.kit._gates[key][gi])
			if seg.size() == 2:
				var d: float = main.rig.camera.unproject_position((seg[0] as Vector3).lerp(seg[1], 0.7)).distance_to(mark())
				if d < least:
					least = d
					best = {"part": key, "idx": gi}
	return best if not best.is_empty() else {"part": wb.kit.runner_parts.values()[0][0], "idx": 0}


func button(text: String) -> Vector2:
	for b in main.wf._row.get_children():
		if b is Button and (b as Button).text.begins_with(text):
			return (b as Button).get_global_rect().get_center()
	return Vector2.ZERO


func _initialize() -> void:
	create_timer(150.0).timeout.connect(func():
		print("TIMEOUT at ", step())
		quit(2))
	await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_wolf.json"))
	Guides.begin_new_game()
	root.set_meta("title_seen", true)
	root.set_meta("guides", true)
	Unwrap.enabled = true
	KitDefs.selected = "wolf"
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	while main.get("hub") == null or FrameBudget.loading:
		await wait(0.3)
	await wait(1.0)
	var wb: Workbench = main.wf
	var hub: StationHub = main.hub
	wb.choose_finish("prepainted")
	await wait(0.5)
	check(step() == "look", "look (%s)" % step())
	await click(button("Room"))
	check(hub.current == "" and g()._warn_left > 0.0, "Room is refused and the card says why")
	await click(button("Quick unwrap"))
	check(wb.unwrap.seal.phase == 0, "unwrapping waits for its step")
	await drag(Vector2(900, 400), Vector2(1100, 400), 2)
	check(step() == "unwrap", "turning the view ends the step (%s)" % step())
	await click(mark())
	check(wb.unwrap.seal.phase > 0, "the marker is on Flip box")
	await wait(1.6)
	check(g()._ring_rect.size == Vector2.ZERO, "no stray marker while cutting the film")
	await click(button("Quick unwrap"))
	while wb.unwrap != null:
		await wait(0.3)
	await wait(1.0)
	check(step() == "cover", "cover (%s)" % step())
	var box: Node3D = wb._objs["box"]
	var was := box.global_position
	await drag(main.rig.camera.unproject_position(was + Vector3(0, 2.0, -wb.box.lid_size().z / 2.0)), Vector2(500, 500))
	check(wb.lid_on and box.global_position.distance_to(was) < 0.5, "the box cannot be dragged away by its side")
	var nip: Node3D = wb._objs["nippers"]
	was = nip.global_position
	await drag(main.rig.camera.unproject_position(was), Vector2(700, 500))
	check(nip.global_position.distance_to(was) < 0.5, "the nippers stay where they are")
	await drag(mark(), Vector2(1050, 330))
	check(not wb.lid_on and step() == "booklet", "the marked cover comes off (%s)" % step())
	await drag(mark(), Vector2(560, 440))
	check(wb.manual_out and step() == "booklet", "the marked booklet comes out")
	await click(mark())
	await wait(0.8)
	check(wb.booklet.is_open(), "the marker is on Manual")
	if wb.booklet.is_open():
		var page: int = wb.booklet.page
		await drag(Vector2(1150, 300), Vector2(500, 300))
		check(wb.booklet.page == page + 2, "a page turns by dragging in the game (%d -> %d)" % [page, wb.booklet.page])
		await click(wb.booklet.reader.controls.get_child(7).get_global_rect().get_center())
	await wait(0.8)
	check(step() == "bag", "bag (%s)" % step())
	await drag(mark(), Vector2(720, 520))
	check(wb.box.bag_state.has("table"), "the marked bag comes out")
	await wait(0.8)
	var from := mark()
	var i: int = Guides._loose_bag(wb)
	check(i >= 0, "the bag lies free")
	if i >= 0:
		var node: Node3D = wb.box.bag_node(i)
		var far: Vector2 = main.rig.camera.unproject_position(node.to_global(Vector3(wb.box.bag_width(i) * 0.75, 0, wb.box.bag_half(i))))
		await drag(from, far)
	check(wb.box.bag_state.has("torn") and step() == "runner", "tearing from the marked corner opens it (%s)" % step())
	var torn: int = wb.box.bag_state.find("torn")
	if torn >= 0:
		var node: Node3D = wb.box.bag_node(torn)
		await drag(mark(), main.rig.camera.unproject_position(node.to_global(Vector3(0, 0, 9))))
	await wait(1.0)
	check(wb.mode == "cut" and step() == "cut", "the runner slides out (%s)" % step())
	await shot("t1_cut")
	var rn: String = wb._station.get_meta("rn") if is_instance_valid(wb._station) else ""
	for n in 60:
		if step() != "cut":
			break
		if n == 1:
			check(not g().lets("part"), "parts wait until the runner is empty")
		if quiet:
			wb._cut(marked_gate(wb))
		else:
			await click(mark())
		await wait(0.35)
	check(rn != "" and wb._runner_empty(rn), "the marked gates empty the whole runner (now %s)" % step())
	await wait(1.5)
	await shot("t2_after_cut")
	for n in 20:
		if step() != "trim":
			break
		await click(mark())
		check(wb.mode == "bench" and wb.focus_build.sel.size() <= 1, "trimming never opens the joining view")
		await key(KEY_V)
		await wait(0.3)
	check(step() == "sand", "trimmed (%s)" % step())
	if step() == "sand" and not g()._step.has("done"):
		g()._advance()
	await wait(0.5)
	check(step() == "join", "join (%s)" % step())
	await shot("t3_join_start")
	# the first runner may hold no two parts that fit: then more come out, the short way
	for i2 in wb.box.bag_state.size():
		if not g()._fitting(wb).is_empty():
			break
		if wb.box.bag_state[i2] == "box":
			wb.take_bag(i2)
			await wait(0.5)
		if wb.box.bag_state[i2] == "table":
			wb.box.finish_tear(i2)
		for j2 in wb.box._bag_proxies[i2].size():
			if not (wb.box.bag_out[i2] as Array).has(j2):
				wb.box.take_runner(i2, j2, true)
		await wait(1.0)
		wb.leave_mode()
		for r2 in wb.kit.runner_parts:
			if wb._objs.has("r:" + r2) and g()._fitting(wb).is_empty():
				for k in wb.kit.runner_parts[r2]:
					for gi in (wb.kit._gates.get(k, []) as Array).size():
						if not wb.kit.cut[k]:
							wb.kit.clip_gate(k, gi)
				await wait(1.5)
	wb.leave_mode()
	await wait(1.0)
	var fb: FocusBuild = wb.focus_build
	await uncover()
	check(g()._ring_tag == "1" and g()._ring_more.size() == 1, "both parts are marked, 1 and 2")
	await shot("t4_join_1_and_2")
	await click(mark())
	check(fb.sel.size() == 1 and g()._ring_tag == "2", "part 1 selected, now part 2 is marked")
	await uncover()
	await shot("t5_join_click_2")
	await click(mark())
	await wait(1.5)
	check(wb.mode == "pair", "clicking the second marked part opens the close-up (%s)" % wb.mode)
	check(wb._ghosts and wb._ghost_nodes.any(func(n): return n.visible), "a see-through copy shows where part 2 goes")
	print("TURN needed ", fb._frame_error())
	await shot("t6_closeup")
	var turns := 0
	while wb.mode == "pair" and fb._usable(fb.mover) and fb._frame_error() > 10.0 and turns < 60:
		var best := Vector2.ZERO
		var least := fb._frame_error()
		var cam := main.rig.camera.global_basis as Basis
		var need := (wb._frame(fb.base).basis.orthonormalized() * wb._frame(fb.mover).basis.orthonormalized().inverse()).get_rotation_quaternion()
		for dx in [-90, -30, 0, 30, 90]:
			for dy in [-90, -30, 0, 30, 90]:
				var q := (Basis(cam.y.normalized(), dx * 0.012) * Basis(cam.x.normalized(), dy * 0.012)).get_rotation_quaternion()
				var e := rad_to_deg((need * q.inverse()).get_angle())
				e = minf(e, 360.0 - e)
				if e < least:
					least = e
					best = Vector2(dx, dy)
		if best == Vector2.ZERO:
			best = Vector2(40, 0)
		await drag(Vector2(640, 500), Vector2(640, 500) + best, 2)
		turns += 1
	print("TURNS ", turns, " left ", fb._frame_error())
	await shot("t7_turned")
	if wb.mode == "pair" and fb._usable(fb.mover):
		var from2: Vector2 = main.rig.camera.unproject_position(fb.center(fb.mover))
		var goal: Vector3 = wb._body_from_frame(fb.mover, wb._frame(fb.base)) * wb._bounds_of(fb.mover).get_center()
		var to2: Vector2 = main.rig.camera.unproject_position(goal)
		ev(from2, null, 0)
		await wait(0.1)
		ev(from2, true)
		for n in 40:
			ev(from2.lerp(to2, (n + 1) / 40.0))
			await wait(0.03)
		await wait(1.0)
		print("STATE ", fb.state)
		await shot("t8_green")
		ev(to2, false)
	await wait(1.5)
	check(Guides._largest(wb) >= 2 and step() == "helpers", "the two parts are joined with the mouse (%s)" % step())
	check(not wb._ghost_nodes.any(func(n): return n.visible), "the see-through copy is gone")
	await shot("t9_joined")
	await click(g()._next.get_global_rect().get_center())
	await wait(0.5)
	check(step() == "free", "keep building (%s)" % step())
	await key(KEY_ESCAPE)
	await wait(9.5)
	await shot("t10_free")
	print("FAILS ", fails)
	quit(1 if fails > 0 else 0)
