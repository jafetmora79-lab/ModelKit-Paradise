extends SceneTree
## Windowed screenshots of the Paint It Myself flow with real mouse events (needs a GPU; not headless):
##   godot --path . --resolution 1280x720 -s tests/paint_shots.gd -- lion C:/out/folder
var main: Node
var out := ""
var n := 0


func wait(s: float) -> void:
	await create_timer(s).timeout


func shot(tag: String) -> void:
	await process_frame
	await process_frame
	var img := root.get_viewport().get_texture().get_image()
	n += 1
	img.save_png("%s/%02d_%s.png" % [out, n, tag])
	print("shot ", tag)


func click(p: Vector2, down: bool, button := MOUSE_BUTTON_LEFT) -> void:
	var e := InputEventMouseButton.new()
	e.position = p
	e.global_position = p
	e.button_index = button
	e.pressed = down
	e.button_mask = (1 << (button - 1)) if down else 0
	Input.parse_input_event(e)


func move(p: Vector2, mask := 0, rel := Vector2.ZERO) -> void:
	var e := InputEventMouseMotion.new()
	e.position = p
	e.global_position = p
	e.relative = rel
	e.button_mask = mask
	Input.parse_input_event(e)


func key(k: Key) -> void:
	var e := InputEventKey.new()
	e.keycode = k
	e.physical_keycode = k
	e.pressed = true
	Input.parse_input_event(e)
	e.pressed = false
	Input.parse_input_event(e)


func _initialize() -> void:
	_run()


func _run() -> void:
	create_timer(500.0).timeout.connect(func(): quit(2))
	var a := OS.get_cmdline_user_args()
	var id: String = a[0] if a.size() > 0 else "lion"
	out = a[1] if a.size() > 1 else "C:/Users/Themo/Documents/_mkp_paint_backup/shots"
	DirAccess.make_dir_recursive_absolute(out)
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_%s.json" % id))
	KitDefs.selected = id
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await wait(1.5)
	var wb: Workbench = main.wf
	var kit: Kit = main.kit
	wb.choose_finish("unpainted")
	wb.take_lid()
	wb.take_manual()
	for i in wb.box.bag_state.size():
		wb.take_bag(i)
		wb.box.finish_tear(i)
		for j in wb.box._bag_proxies[i].size():
			wb.box.take_runner(i, j, true)
		await wait(0.5)
	for k in kit.parts:
		for gi in (kit._gates.get(k, []) as Array).size():
			if not kit.cut[k]:
				kit.clip_gate(k, gi)
	await wait(2.5)
	for pass_i in 80:
		var done_one := false
		var list: Array = wb._clusters().filter(func(o): return o.kind == "part")
		for x in list:
			for y in list:
				if x != y:
					var links: Array = wb.asm.between(x.get_meta("members"), y.get_meta("members"))
					if not links.is_empty():
						wb.merge(x, y, links[0])
						done_one = true
						break
			if done_one:
				break
		if not done_one:
			break
		await wait(0.45)
	await wait(1.0)
	await shot("mat_modules_built")
	wb.studio_transfer()
	await wait(2.5)
	await shot("booth_first_module")
	var hub: StationHub = main.hub
	var ss: StationPaintStudio = (hub.station as StationPaint).studio
	var cam := hub.rig.camera
	var c := cam.unproject_position(ss._unit.global_transform * ss._bounds.get_center())
	print("module screen centre ", c, " bounds ", ss._bounds.size, " mag ", ss._mag, " tray ", ss._tray_top, " d ", ss._tray_d)
	# spray with the mouse
	await wait(1.2)
	move(c)
	await process_frame
	click(c, true)
	for i in 40:
		move(c + Vector2(sin(i * 0.4) * 90.0, cos(i * 0.3) * 50.0))
		await process_frame
	click(c, false)
	await shot("booth_after_strokes")
	# rotate and tilt with the right button, then wait for the pick map
	click(c, true, MOUSE_BUTTON_RIGHT)
	for i in 20:
		move(c + Vector2(i * 6.0, i * 3.0), 2, Vector2(6, 3))
		await process_frame
	click(c, false, MOUSE_BUTTON_RIGHT)
	await wait(0.8)
	await shot("booth_rotated_tilted")
	key(KEY_F)
	await wait(1.0)
	await shot("booth_find_guide")
	# finish every module quickly and look at the tray
	for nme in wb.studio.module_names():
		wb.studio.coat(nme).fill_all()
	ss._load_module(ss.cur)
	ss._refresh_thumbs()
	hub.refresh_panel()
	await wait(1.5)
	await shot("booth_all_painted")
	ss._return()
	await wait(2.0)
	await shot("mat_painted_modules_returned")
	var m2 := 0
	for pass_i in 40:
		var done_one := false
		var list: Array = wb._clusters().filter(func(o): return o.kind == "part")
		for x in list:
			for y in list:
				if x != y:
					var links: Array = wb.asm.between(x.get_meta("members"), y.get_meta("members"))
					if not links.is_empty():
						wb.merge(x, y, links[0])
						done_one = true
						break
			if done_one:
				break
		if not done_one:
			break
		await wait(0.5)
		if pass_i == 3:
			await shot("final_assembly_midway")
	await wait(1.0)
	wb.display_model()
	await wait(2.5)
	await shot("finished_model")
	quit()
