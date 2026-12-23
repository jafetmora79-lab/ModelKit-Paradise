extends SceneTree
## The cat finds its way round the mat into the emptied box wherever it stands, and to pieces along every edge (scratch user folder):
##   godot --headless --path . -s tests/cat_box_test.gd
var fails := 0
var m: Node
var cat: RoomCat
var on_mat := 0


func check(c: bool, what: String) -> void:
	print(("PASS  " if c else "FAIL  ") + what)
	fails += 0 if c else 1


func wait(s: float) -> void:
	await create_timer(s).timeout


func until(cond: Callable, secs: float) -> bool:
	var t := 0.0
	while t < secs and not cond.call():
		await process_frame
		t += root.get_process_delta_time()
		var p := cat.actor.position
		if not cat.actor.jumping and p.y > -5.0 and RoomCat.MAT_CM.has_point(Vector2(p.x, p.z)):
			on_mat += 1
	return cond.call()


func _initialize() -> void:
	create_timer(100.0, true, false, true).timeout.connect(func():
		print("FAIL  timeout")
		quit(1))
	await process_frame
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE
	root.content_scale_size = Vector2i(1280, 720)
	KitDefs.selected = "wolf"
	Profile.mode = Profile.CAREER
	root.set_meta("title_seen", true)
	PetData.save_pet({"decided": true, "adopted": true, "enabled": true, "name": "Pixel"})
	m = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	current_scene = m
	while m.get("wf") == null or m.hub == null or RoomCat.get_in(m) == null or FrameBudget.loading:
		await process_frame
	await wait(1.0)
	cat = RoomCat.get_in(m)
	cat.auto = false
	var wb: Workbench = m.wf
	var room: Node3D = m.hub.room
	wb.choose_finish("prepainted")
	var lid := wb.take_lid()
	lid.freeze = true
	lid.global_position = Vector3(0, 0.2, -8)
	var manual := wb.take_manual()
	manual.freeze = true
	manual.global_position = Vector3(6, 0.2, -16)
	for i in wb.box.bags_def.size():
		var bag := wb.take_bag(i)
		bag.freeze = true
		bag.global_position = Vector3(-8 + i * 4.0, 0.2, -12)
		wb.box.bag_state[i] = "gone"
		bag.visible = false
	for uid in ["tray", "nippers"]:                 # off the right end, so that the box can stand there
		(wb._objs[uid] as PhysObj).freeze = true
		(wb._objs[uid] as PhysObj).global_position = Vector3(-10 if uid == "tray" else 14, 0.2, -10)
	await wait(0.5)
	Engine.time_scale = 4.0
	var o: PhysObj = wb._objs["box"]
	var done := 0
	var y := room.to_local(o.global_position).y
	for at in [Vector2(-90, 0), Vector2(-88, -28), Vector2(0, 37), Vector2(76, 5), Vector2(76, 22)]:
		o.freeze = true
		o.global_transform = Transform3D(Basis.IDENTITY.scaled(o.global_basis.get_scale()), room.to_global(Vector3(at.x, y, at.y)))
		for k in 3:
			await physics_frame
		await process_frame
		cat._place("desk_take", &"Idle")
		cat.perch = "desk"
		cat.actor.position = Vector3(87, 0, -30)
		if not cat.box_ready():
			print("       box at ", at, " not usable: place ", cat._box_place_ok())
			continue
		var t0 := Time.get_ticks_usec()
		var found := cat._takeoff()
		var ms := (Time.get_ticks_usec() - t0) / 1000.0
		if not found:
			print("       box at ", at, ": no way there (%.0f ms)" % ms)
			continue
		cat.goal = "boxjump"
		var hops := cat._hops.size()
		var got := await until(func(): return cat.perch == "box" and cat.pose == &"Sleep", 60.0)
		if not got:
			print("       stopped at ", cat.actor.position, " aiming for ", cat._hop, " box floor ", cat._box_floor(), " perch ", cat.perch, " ready ", cat.box_ready(), " moved ", cat._box_moved())
		done += 1 if got else 0
		check(got, "gets into the box at %s (%d corners, %.0f ms) and sleeps" % [at, hops, ms])
		cat.ask_out()
		check(await until(func(): return not cat.holds_box(), 20.0) and RoomCat.off_mat(Vector2(cat.actor.position.x, cat.actor.position.z)), "and out again beside the mat")
	check(done >= 4, "used it in %d of 5 places round the mat" % done)
	check(on_mat == 0, "never walked onto the mat (%d frames)" % on_mat)
	print("PASS" if fails == 0 else "FAIL")
	quit(fails)
