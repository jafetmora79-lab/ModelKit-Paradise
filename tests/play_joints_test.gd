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


## One screen position per joint that can be taken from where the camera stands (the first found well inside the piece).
func spots() -> Dictionary:
	var was := Vector3.INF                        # the camera glides in: wait until it has arrived
	while root.get_camera_3d().unproject_position(st.model.global_position).distance_to(Vector2(was.x, was.y)) > 0.2:
		var p := root.get_camera_3d().unproject_position(st.model.global_position)
		was = Vector3(p.x, p.y, 0.0)
		await wait(0.2)
	var out := {}
	for y in range(60, 600, 8):
		for x in range(40, 960, 8):
			var jid := String(st.hit(Vector2(x, y)).get("joint", ""))
			if jid == "" or out.has(jid):
				continue
			if [Vector2(5, 0), Vector2(-5, 0), Vector2(0, 5), Vector2(0, -5)].all(func(d): return String(st.hit(Vector2(x, y) + d).get("joint", "")) == jid):
				out[jid] = Vector2(x, y)
	return out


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
				var end := float(j["axes"][i]["max" if s > 0.0 else "min"])
				var touches := false                  # it ends at its limit, or before that because it touches another piece
				for on: float in [2.0, 4.0, 7.0, 11.0, 14.0]:
					a[i] = got + on * s
					touches = touches or PoseGuard.contact(kit, {id: a}, id) > PoseGuard._allowed(kit, id)
				check(is_equal_approx(got, end) or (absf(got) < absf(end) and touches), "%s: %s axis %d stops at %.0f of %.0f" % [kit, id, i, got, end])
				check(PoseGuard.contact(kit, st.pose, id) <= PoseGuard._allowed(kit, id), "%s: %s axis %d stays out of the other pieces" % [kit, id, i])
				check(moved(rest, state()) == want, "%s: %s moves exactly its own %d pieces" % [kit, id, want.size()])
	st.reset_pose()
	check(moved(rest, state()).is_empty() and (rec["pose"] as Dictionary).is_empty(), kit + ": reset restores the model exactly")
	# by mouse: drag, release, click, turn the model
	var can: Dictionary = await spots()
	print("%s: %d of %d joints can be taken without turning the model" % [kit, can.size(), Articulation.joints(kit).size()])
	check(can.size() >= 2, kit + ": pieces can be taken")
	var jid: String = can.keys()[0]              # one piece to drag (a cannon, blade, head or tail when there is one) ...
	for want in ["Top Mount:turn", "Pod L:pod", "Pod R:pod", "Blade L:fold", "Wing R:fold", "Head:neck", "Tail:1"]:
		if can.has(want):
			jid = want
			break
	var other := ""                              # ... and another to click
	for c in ["Tail:1"] + can.keys():
		if can.has(c) and c != jid and other == "":
			other = c
	var at: Vector2 = can[jid]
	mouse(at)
	await process_frame
	await process_frame
	check(st._hover == jid, kit + ": hovering lights " + jid)
	button(at, true)
	for k in 10:
		mouse(at + Vector2(9.0, 7.0) * (k + 1), Vector2(9, 7))
	var turned := 0.0
	for v in st.pose.get(jid, []):
		turned = maxf(turned, absf(float(v)))
	check(turned > 3.0, "%s: dragging moves %s (%.0f deg)" % [kit, jid, turned])
	check(moved(rest, state()) == Articulation.carried(kit, jid), kit + ": and nothing else")
	button(at + Vector2(90, 70), false)
	check(not (rec["pose"] as Dictionary).is_empty(), kit + ": the pose is kept on the model")
	var before := state()
	at = (await spots()).get(other, Vector2.INF)
	check(at != Vector2.INF, kit + ": %s can be taken" % other)
	button(at, true)
	button(at, false)
	await process_frame
	await wait(0.25)
	check(moved(before, state()) == Articulation.carried(kit, other), kit + ": a click runs " + other + " through its movement")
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
	if st._tight:                                 # too big for its place in the cabinet: made smaller, to test the keeping of a pose
		st.set_joint(jid, [float(Articulation.joint(kit, jid)["axes"][0]["max"]) * 0.1, 0.0])
		st._keep()
		check(not st._tight, kit + ": a small movement fits the cabinet")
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
	st.pose = {other: [float(Articulation.joint(kit, other)["axes"][0]["max"]), 0.0]}
	rec["pose"] = st.pose.duplicate(true)
	hub.back()
	await wait(0.4)
	check(rec["pose"].has(jid) and rec["loc"] == "cabinet", kit + ": a pose that does not fit goes back to the earlier one")
	hub.go("photo", rec["uid"])
	await wait(0.6)
	var ph: StationPhoto = hub.station
	check(((ph._model.get_child(0) as Node3D).get_meta("pose") as Dictionary).size() == pose.size(), kit + ": the photo tent shows the pose")
	# picture mode: the same joints, dragged on the model itself
	await wait(1.2)
	var body := ph._model.get_child(0) as Node3D
	var tried := 0
	var done := false
	for y in range(80, 620, 14):
		for x in range(120, 900, 14):
			if done or tried >= 5:
				continue
			var p := Vector2(x, y)
			var id := PoseEditor.pick(body, kit, hub.rig.camera, p)
			if id == "" or hub.over_panel(p) or PoseEditor.pick(body, kit, hub.rig.camera, p + Vector2(6, 6)) != id:
				continue
			tried += 1
			var from := Articulation.angles_of(rec["pose"], Articulation.joint(kit, id))
			for way: float in [1.0, -1.0]:
				button(p, true)
				for k in 8:
					mouse(p + Vector2(8.0, 6.0) * (k + 1) * way, Vector2(8, 6) * way)
				button(p + Vector2(64, 48) * way, false)
				var to := Articulation.angles_of(rec["pose"], Articulation.joint(kit, id))
				for i in to.size():
					done = done or absf(float(to[i]) - float(from[i])) > 2.0
				if done:
					break
	check(done, kit + ": a piece can be dragged in picture mode")
	check(PoseEditor.last_joint != "" and ph.section == "Pose", kit + ": the pose panel follows the dragged piece")
	hub.to_bench()
	await wait(0.4)
