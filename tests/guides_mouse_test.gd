extends SceneTree
## A player who only follows the tutorial's marker with the mouse, from the sealed box to the first cut part, and who also
## tries everything else on the way (isolated user dir only: it starts a new game; needs a window):
##   godot --path . --rendering-method gl_compatibility -s tests/guides_mouse_test.gd

var fails := 0
var main: Node
var at := Vector2.ZERO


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
	root.warp_mouse(p)
	root.push_input(e, true)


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


func click(p: Vector2) -> void:
	ev(p, null, 0)
	await wait(0.15)
	ev(p, true)
	ev(p, false)
	await wait(0.4)


func button(text: String) -> Vector2:
	for b in main.wf._row.get_children():
		if b is Button and (b as Button).text.begins_with(text):
			return (b as Button).get_global_rect().get_center()
	return Vector2.ZERO


func _initialize() -> void:
	create_timer(80.0).timeout.connect(func():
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
	for n in 6:
		if step() == "cut":
			await click(mark())
			await wait(0.6)
	check(not wb.quality.is_empty(), "clicking the marked gates frees a part (now %s)" % step())
	print("FAILS ", fails)
	quit(1 if fails > 0 else 0)
