extends SceneTree
## Plays the first build of a new game through code and checks the tutorial follows it, then the painting, photo booth and
## computer guides and the booth moving on by itself (isolated user dir only: it starts a new game):
##   godot --headless --path . -s tests/guides_test.gd [-- <screenshot dir>]     (screenshots need a window)

var fails := 0
var main: Node
var shots := ""


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func wait(s: float) -> void:
	await create_timer(s).timeout


func g() -> Guides:
	return main.get_node("Guides") as Guides


func at() -> String:
	return String(g()._step.get("key", "-"))


func expect(key: String, shot := "") -> void:
	await wait(0.4)
	check(g().visible and at() == key, "guide shows %s (is %s)" % [key, at()])
	if shot != "" and shots != "":
		await wait(1.2)
		root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [shots, shot])


func _initialize() -> void:
	_run()


func _run() -> void:
	create_timer(240.0).timeout.connect(func():
		print("TIMEOUT")
		quit(2))
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		shots = args[0]
	await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_wolf.json"))
	Guides.begin_new_game()
	root.set_meta("title_seen", true)
	root.set_meta("guides", true)
	Unwrap.enabled = true
	KitDefs.selected = "wolf"
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	var waited := 0.0
	while (main.get("hub") == null or FrameBudget.loading) and waited < 120.0:
		await wait(0.5)
		waited += 0.5
	await wait(1.5)
	var wb: Workbench = main.wf
	var kit: Kit = main.kit
	var hub: StationHub = main.hub

	await expect("first.finish", "01_finish")
	wb.choose_finish("unpainted")
	await wait(0.6)
	await expect("first.look", "01b_look")
	check(not g().lets("lid") and not g().lets("box"), "looking around: nothing on the bench can be taken")
	check(refused("Room") and refused("Quick unwrap") and refused("Go Live"), "looking around: the other buttons wait")
	check(not refused("Pause") and not refused("Bench view"), "the pause menu and the view always work")
	check(blocked(KEY_M) and blocked(KEY_C) and not blocked(KEY_ESCAPE), "looking around: the keys wait, Esc does not")
	main.rig.yaw += 0.6
	if wb.unwrap != null:
		await expect("first.unwrap", "02_unwrap")
	if wb.unwrap != null:
		wb.unwrap.seal.quick()
	waited = 0.0
	while wb.unwrap != null and waited < 20.0:
		await wait(0.5)
		waited += 0.5
	await expect("first.cover", "03_cover")
	check(g().lets("lid") and not g().lets("box") and not g().lets("nippers"), "only the cover can be taken")
	check(marker_on(wb._objs["box"]), "the marker is on the box")
	wb.take_lid().global_position = Vector3(-24, 6, 14)
	await expect("first.booklet", "03b_booklet")
	check(g().lets("manual") and not g().lets("bag", 0) and g().lets("lid"), "only the booklet (and the cover) can be taken")
	wb.take_manual()
	await wait(0.5)
	wb.read_book()
	await wait(1.5)
	if wb.booklet != null and wb.booklet.is_open():
		wb.booklet.close_book()
		wb._on_booklet_closed()
	elif wb.manual.visible:
		wb._look_back()
	await wait(1.0)
	await expect("first.bag", "03c_bag")
	check(g().lets("bag", 0) and not g().lets("manual") and not blocked(KEY_M), "now a bag can be taken; the booklet can still be read")
	wb.take_bag(0)
	await wait(0.4)
	if shots != "":
		root.get_viewport().get_texture().get_image().save_png("%s/03d_tear.png" % shots)
	wb.box.finish_tear(0)
	await expect("first.runner", "04_runner")
	check(g().lets("bag", 0) and (wb.box.bag_state.size() < 2 or not g().lets("bag", 1)), "only the opened bag can be used")
	wb.box.take_runner(0, 0, true)
	await wait(1.2)
	await expect("first.cut", "05_cut")
	check(g().lets("gate") and not g().lets("part") and not g().lets("bag", 0), "only gates can be cut")
	var rn: String = wb._station.get_meta("rn")
	var last: String = kit.runner_parts[rn].back()
	for key in kit.runner_parts[rn]:
		if key == last:
			await expect("first.cut", "05b_cut_more")
			check(g().lets("gate") and not g().lets("part"), "the rest of the runner is cut first")
		for gi in (kit._gates.get(key, []) as Array).size():
			wb._cut({"part": key, "idx": gi})
			await wait(0.4)
	await wait(1.5)
	check(at() in ["first.trim", "first.sand"], "runner empty: on to cleaning (is %s)" % at())
	if at() == "first.trim":
		for k in wb.quality:
			for r in wb.quality[k]:
				r["n"] = mini(int(r["n"]), 1)
		await wait(0.4)
	await expect("first.sand")
	g()._advance()
	wb.leave_mode()
	for i in range(1, wb.box.bag_state.size()):
		wb.take_bag(i)
		wb.box.finish_tear(i)
	for i in wb.box.bag_state.size():
		for j in wb.box._bag_proxies[i].size():
			wb.box.take_runner(i, j, true)
		await wait(0.8)
	wb.leave_mode()
	await expect("first.join")
	for k in kit.parts:
		for gi in (kit._gates.get(k, []) as Array).size():
			if not kit.cut[k]:
				kit.clip_gate(k, gi)
	await wait(2.5)
	await merge(wb, 1)
	await expect("first.helpers", "06_helpers")
	g()._advance()
	await expect("first.free", "07_free")
	check(g().lets("box") and g().lets("part") and g().lets("bag", 0), "the bench is free again")
	await merge(wb, 80)
	await expect("first.tobooth", "08_tobooth")
	wb.studio_transfer()
	await wait(0.6)
	hub.go("paint")
	await wait(1.5)
	await expect("paint.intro", "09_paint")
	check(click_blocked(root.get_visible_rect().size * 0.5), "the card is read first")
	g()._advance()
	await expect("paint.spray")
	check(not click_blocked(root.get_visible_rect().size * 0.5), "spraying is allowed")
	var st: StationPaintStudio = (hub._stations["paint"] as StationPaint).studio
	var first_cur := st.cur
	st._coat().fill_all()
	st._after_change(false)
	await wait(0.4)
	if shots != "":
		root.get_viewport().get_texture().get_image().save_png("%s/10_completed.png" % shots)
	check(is_instance_valid(st._banner), "a finished part says it is completed")
	await wait(2.0)
	check(st.cur != first_cur, "the booth moved on to the next part by itself (%s -> %s)" % [first_cur, st.cur])
	var guard := 0
	while not wb.studio.all_finished() and guard < 30:
		guard += 1
		st._coat().fill_all()
		st._after_change(false)
		await wait(2.0)
	await wait(0.5)
	var ok := hub.ui_root().find_child("AllPaintedOk", true, false) as Button
	check(ok != null, "all parts painted: the go-back popup is up")
	if shots != "":
		root.get_viewport().get_texture().get_image().save_png("%s/11_all_painted.png" % shots)
	if ok != null:
		ok.pressed.emit()
	await wait(1.5)
	check(hub.current == "" and wb.studio.stage == "final", "OK goes back to the bench for final assembly")
	check(hub.ui_root().find_child("AllPaintedOk", true, false) == null and st._cursor == null and st._stand == null, "the booth is cleared after leaving")
	await expect("first.display", "12_display")
	await merge(wb, 80)
	wb.display_model()
	await wait(1.5)
	await expect("first.end", "13_end")
	g()._advance()
	await wait(0.5)
	check(not g().visible, "the first-build tutorial ends")

	var uid := String(main.col.builds.get("wolf", ""))
	hub.go("photo", uid)
	await wait(2.0)
	await expect("photo.camera", "14_photo")
	g()._close()
	hub.go("computer")
	await wait(2.5)
	await expect("pc.home", "15_pc")
	press(g()._next)
	await expect("pc.market", "15b_market")
	check(g()._ring_rect.size.x > 60, "the marker is on the app's tile")
	press_at(g()._ring_rect.get_center())
	await expect("pc.supply")
	g()._close()
	hub.go("room")
	await wait(0.8)
	hub.go("computer")
	await wait(1.5)
	check(not g().visible, "a guide that was closed stays closed")
	hub.go("paint", uid)
	await wait(1.5)
	await expect("booth.demo" if KitDefs.Demo.on() else "booth.pick", "16_booth")
	g().replay()
	hub.go("computer")
	await wait(1.5)
	await expect("pc.home")
	print("FAILS ", fails)
	quit(1 if fails > 0 else 0)


func blocked(key: Key) -> bool:
	var e := InputEventKey.new()
	e.keycode = key
	e.pressed = true
	return g().blocks(e)


func click_blocked(at_pos: Vector2) -> bool:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	e.position = at_pos
	var no := g().blocks(e)
	g()._ate = false
	return no


func refused(text: String) -> bool:
	for b in main.wf._row.get_children():
		if b is Button and (b as Button).text.begins_with(text):
			var was: bool = b.visible
			b.visible = true
			var no := click_blocked((b as Button).get_global_rect().get_center())
			b.visible = was
			return no
	return true


func marker_on(o: Node3D) -> bool:
	return g()._ring_rect.size.x > 0 and g()._ring_rect.get_center().distance_to(main.rig.camera.unproject_position(o.global_position)) < 220.0


## A real click through the window, so the order of the input handlers counts.
func press_at(p: Vector2) -> void:
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = p
		e.global_position = p
		root.push_input(e, true)


func press(b: Button) -> void:
	press_at(b.get_global_rect().get_center())


func merge(wb: Workbench, limit: int) -> void:
	var n := 0
	while n < limit:
		var done_one := false
		var list: Array = wb._clusters()
		for a in list:
			for b in list:
				if a != b and not done_one:
					var links: Array = wb.asm.between(a.get_meta("members"), b.get_meta("members"))
					if not links.is_empty():
						wb.merge(a, b, links[0])
						done_one = true
		if not done_one:
			break
		n += 1
		await wait(0.5)
