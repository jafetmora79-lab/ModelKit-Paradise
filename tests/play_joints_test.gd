extends SceneTree
## Hands-on station: every joint of every hand-checked kit stays in its limits and moves only its own pieces and what they carry, reset
## restores the model exactly, and the pose reaches the record, the cabinet and the photo tent. Uses real mouse events. Headless.
##   godot --headless --path . -s tests/play_joints_test.gd [-- lion]
var fails := 0
var main: Node
var hub: StationHub
var st: StationPlay


func check(ok: bool, what: String) -> void:
	if not ok:
		fails += 1
	print(("ok   " if ok else "FAIL ") + what)


func wait(s: float) -> void:
	await create_timer(s).timeout


func _initialize() -> void:
	_run()


func state() -> Dictionary:
	var out := {}
	for mi in ModelView.parts(st.model):
		out[String(mi.name)] = (mi as MeshInstance3D).global_transform
	return out


func moved(a: Dictionary, b: Dictionary) -> Dictionary:
	var out := {}
	for k in a:
		if not (a[k] as Transform3D).is_equal_approx(b[k]):
			out[k] = true
	return out


func mouse(pos: Vector2, rel := Vector2.ZERO) -> void:
	var m := InputEventMouseMotion.new()
	m.position = pos
	m.global_position = pos
	m.relative = rel
	root.push_input(m, true)


func button(pos: Vector2, down: bool) -> void:
	var b := InputEventMouseButton.new()
	b.button_index = MOUSE_BUTTON_LEFT
	b.pressed = down
	b.position = pos
	b.global_position = pos
	root.push_input(b, true)


## A screen position where the joint can be taken, or INF.
func spot(jid: String) -> Vector2:
	for y in range(60, 600, 5):
		for x in range(40, 960, 5):
			var inside := true
			for d in [Vector2.ZERO, Vector2(4, 0), Vector2(-4, 0), Vector2(0, 4), Vector2(0, -4)]:
				inside = inside and String(st.hit(Vector2(x, y) + d).get("joint", "")) == jid
			if inside:
				return Vector2(x, y)
	return Vector2.INF


func _run() -> void:
	create_timer(110.0).timeout.connect(func():
		print("FAIL  timeout")
		quit(1))
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS       # a headless window is 64 x 64: give it a real view
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE
	root.content_scale_size = Vector2i(1280, 720)
	var args := OS.get_cmdline_user_args()
	var kits: Array = Array(args) if args.size() > 0 else ArticulationTuned.KITS.keys()
	KitDefs.selected = "wolf"
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	while main.hub == null or FrameBudget.loading:
		await process_frame
	await wait(0.5)
	hub = main.hub
	var mine: Array = main.col.models.duplicate(true)
	for kit in kits:
		main.col.models.clear()
		await _kit(kit)
	main.col.models = mine                   # whatever save this ran on is left as it was
	main.col.save()
	print("play_joints_test: %d kits, %d failures" % [kits.size(), fails])
	print("PASS" if fails == 0 else "FAIL")
	quit(fails)


func _kit(kit: String) -> void:
	var rec: Dictionary = main.col.add_model(kit, "factory", "storage")
	main.col.move(rec["uid"], "cabinet", "B2")
	hub.go("cabinet", "B2")
	await wait(0.8)
	hub.go("play", rec["uid"])
	await wait(0.9)
	st = hub.station
	check(st is StationPlay and st.kit == kit, kit + ": opens on the stand")
	var rest := state()
	# limits, and only the right pieces
	for j in Articulation.joints(kit):
		var id := String(j["id"])
		var want := Articulation.carried(kit, id)
		for i in (j["axes"] as Array).size():
			for s in [-1.0, 1.0]:
				st.pose = {}
				var a := [0.0, 0.0]
				a[i] = 999.0 * s
				st.set_joint(id, a)
				var got := float(st.pose[id][i])
				check(is_equal_approx(got, float(j["axes"][i]["max" if s > 0.0 else "min"])), "%s: %s axis %d stops at %.0f" % [kit, id, i, got])
				check(moved(rest, state()) == want, "%s: %s moves exactly its own %d pieces" % [kit, id, want.size()])
	st.reset_pose()
	check(moved(rest, state()).is_empty() and (rec["pose"] as Dictionary).is_empty(), kit + ": reset restores the model exactly")
	# by mouse: drag, release, click, turn the model
	var jid := "Top Mount:turn"
	var at := spot(jid)
	check(at != Vector2.INF, kit + ": the cannon can be taken")
	mouse(at)
	await process_frame
	await process_frame
	check(st._hover == jid, kit + ": hovering lights the cannon")
	button(at, true)
	for k in 10:
		mouse(at + Vector2(12.0 * (k + 1), 0), Vector2(12, 0))
	var turned := absf(float(st.pose.get(jid, [0.0])[0]))
	check(turned > 10.0, kit + ": dragging turns the cannon (%.0f deg)" % turned)
	check(moved(rest, state()) == Articulation.carried(kit, jid), kit + ": and nothing else")
	button(at + Vector2(120, 0), false)
	check(not (rec["pose"] as Dictionary).is_empty(), kit + ": the pose is kept on the model")
	var before := state()
	at = spot("Tail:1")
	check(at != Vector2.INF, kit + ": the tail can be taken")
	button(at, true)
	button(at, false)
	await process_frame
	await wait(0.25)
	check(moved(before, state()) == Articulation.carried(kit, "Tail:1"), kit + ": a click runs the tail through its movement")
	for k in 300:
		if st._anim.is_empty():
			break
		await process_frame
		if k % 10 == 0:
			await wait(0.1)
	check(moved(before, state()).is_empty(), kit + ": and it ends where it was")
	button(Vector2(30, 200), true)
	mouse(Vector2(80, 200), Vector2(50, 0))
	mouse(Vector2(130, 200), Vector2(50, 0))
	button(Vector2(130, 200), false)
	check(absf(st._spin.rotation.y) > 0.2, kit + ": dragging empty space turns the model")
	# saved, shown in the cabinet and in the tent, bench put back
	var pose: Dictionary = (rec["pose"] as Dictionary).duplicate(true)
	var hid := st._hidden.duplicate()
	hub.back()
	await wait(0.9)
	check(hub.current == "cabinet", kit + ": back returns to the cabinet")
	check(hid.all(func(n): return not is_instance_valid(n) or n.visible), kit + ": the bench is as it was")
	check(Collection.open(main.economy).model(rec["uid"]).get("pose", {}).size() == pose.size(), kit + ": the pose is in the save file")
	var shown := (hub.room.display_slots()[Collection.slot_index("B2")] as Node3D).find_child("Model_" + kit, true, false)
	var stood: Node3D = shown.get_child(0)
	check((stood.get_meta("pose") as Dictionary).size() == pose.size(), kit + ": the cabinet shows the pose")
	# a pose that is too big goes back as it was
	hub.go("play", rec["uid"])
	await wait(0.4)
	st._tight = true
	st.pose = {"Tail:1": [30.0, 0.0]}
	rec["pose"] = st.pose.duplicate(true)
	hub.back()
	await wait(0.4)
	check(rec["pose"].has(jid) and rec["loc"] == "cabinet", kit + ": a pose that does not fit goes back to the earlier one")
	hub.go("photo", rec["uid"])
	await wait(0.6)
	var ph: StationPhoto = hub.station
	check(((ph._model.get_child(0) as Node3D).get_meta("pose") as Dictionary).size() == pose.size(), kit + ": the photo tent shows the pose")
	hub.to_bench()
	await wait(0.4)
