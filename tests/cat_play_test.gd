extends SceneTree
## The cat awake on the desk while the player builds: it plays with unused pieces only and never loses one (scratch user folder, headless):
##   godot --headless --path . -s tests/cat_play_test.gd
var fails := 0


func check(c: bool, what: String) -> void:
	print(("PASS  " if c else "FAIL  ") + what)
	fails += 0 if c else 1


func wait(s: float) -> void:
	await create_timer(s).timeout


func _initialize() -> void:
	create_timer(100.0, true, false, true).timeout.connect(func():
		print("FAIL  timeout")
		quit(1))
	await process_frame
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS       # a headless window is 64 x 64: give it a real view
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE
	root.content_scale_size = Vector2i(1280, 720)
	KitDefs.selected = "wolf"
	Profile.mode = Profile.CAREER
	root.set_meta("title_seen", true)
	PetData.save_pet({"decided": true, "adopted": true, "enabled": true, "name": "Pixel"})
	var m: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	current_scene = m
	while m.get("wf") == null or m.hub == null or RoomCat.get_in(m) == null or FrameBudget.loading:
		await process_frame
	await wait(1.0)
	var cat := RoomCat.get_in(m)
	cat.auto = false
	var wb: Workbench = m.wf
	var kit: Kit = m.kit
	wb.choose_finish("prepainted")
	wb.take_lid()
	wb.take_manual()
	for i in wb.box.bag_state.size():
		wb.take_bag(i)
		wb.box.finish_tear(i)
		for j in wb.box._bag_proxies[i].size():
			wb.box.take_runner(i, j, true)
		await wait(0.4)
	await wait(0.8)
	for k in (kit.runner_parts[wb._station.get_meta("rn")] as Array).slice(0, 3):
		for gi in (kit._gates[k] as Array).size():
			kit.clip_gate(k, gi)
		await wait(0.1)
	wb.leave_mode()
	await wait(1.5)
	var ps: Array = wb._objs.values().filter(func(o): return o.kind == "part")
	for i in ps.size():
		ps[i].global_position = m.hub.room.to_global(Vector3(50 - i * 5, 5, -28 + i * 13))
		ps[i].sleeping = false
	check(cat.nap(), "on the desk")
	cat._sit_up()
	check(not ps.any(func(o): return cat._idle_piece(o)), "pieces only just handled are left alone")
	await wait(5.5)
	ps[0].set_held(true)
	check(not cat._idle_piece(ps[0]), "a held piece is left alone")
	ps[0].set_held(false)
	ps[0]._released_t = -10.0
	var t0 := Time.get_ticks_usec()
	check(cat.play() and cat._toy != null, "goes for an unused piece")
	if cat._toy == null:
		quit(1)
		return
	print("       choosing took %.1f ms" % ((Time.get_ticks_usec() - t0) / 1000.0))
	var toy := cat._toy
	var was := toy.global_position
	while not cat.path.is_empty():
		await process_frame
	await wait(5.0)
	check(was.distance_to(toy.global_position) > 0.2, "the paw moves it (%.2f)" % was.distance_to(toy.global_position))
	cat._bats = 9
	toy.set_held(true)
	await process_frame
	await process_frame
	check(cat._toy == null, "lets go at once when the player takes the piece")
	toy.set_held(false)
	# left to itself for a few minutes of game time
	cat.auto = true
	Engine.time_scale = 5.0
	var did := {}
	var lids: MeshInstance3D = cat.actor.find_child("Lids", true, false)
	var blinks := 0
	var shut := false
	var until := Time.get_ticks_msec() + 40000
	while Time.get_ticks_msec() < until:
		await process_frame
		var what := "play" if cat._toy != null else ("wash" if cat._groom_left > 0.0 else ("walk" if not cat.path.is_empty() else String(cat.pose)))
		did[what] = int(did.get(what, 0)) + 1
		var s := lids.get_blend_shape_value(3) > 0.5
		blinks += 1 if s and not shut else 0
		shut = s
		if cat.pose == &"Sleep" or cat.perch != "desk":
			cat.nap()
			cat._sit_up()
	Engine.time_scale = 1.0
	print("       in 200 s: ", did, " blinks ", blinks)
	check(did.has("play") and did.has("wash") and blinks > 10, "plays, washes and blinks on its own")
	check(ps.all(func(o): return is_instance_valid(o) and Workbench.MAT.grow(12.0).has_point(Vector2(o.global_position.x, o.global_position.z)) and o.global_position.y > -0.5), "every piece is still on the desk")
	print("PASS" if fails == 0 else "FAIL")
	quit(fails)
