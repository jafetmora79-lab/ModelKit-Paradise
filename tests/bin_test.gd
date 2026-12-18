extends SceneTree
## Automatic waste bin: closed by default, opens while a disposable is carried near the chute, closes after, never takes parts.
## Optional: -- shot  saves work/bin_*.png views.
var fails := 0
func check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		fails += 1
func _initialize() -> void:
	_run()
func wait(s: float) -> void:
	await create_timer(s).timeout
func shot(main: Node, name: String) -> void:
	await wait(0.3)
	main.get_viewport().get_texture().get_image().save_png("C:/Users/Themo/Documents/ModelKit-Paradise/work/bin_shots/%s.png" % name)
func _run() -> void:
	await process_frame
	KitDefs.selected = "wolf"
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await wait(1.5)
	var wb: Workbench = main.wf
	var bin: WasteBin = wb.waste_bin
	check(bin != null and bin.lid != null, "bin loaded with a separate lid")
	check(bin.open_amount == 0.0, "lid closed by default")
	# hysteresis: a brief pass does not flutter the lid
	for i in 5:
		bin.update(0.016, true, true, true)
	check(bin.open_amount < 0.3, "no instant snap open")
	for i in 60:
		bin.update(0.016, true, true, true)
	check(bin.open_amount > 0.99, "opens when waste is carried near")
	bin.update(0.016, true, false, true)
	bin.update(0.016, true, false, true)
	check(bin.open_amount > 0.99, "stays open through a brief move away")
	bin.disposed()
	for i in 200:
		bin.update(0.016, false, false, false)
	check(bin.open_amount == 0.0, "closes by itself after disposal")
	# usable things are refused
	var part: PhysObj = null
	var run: PhysObj = null
	for o in wb._objs.values():
		if o.kind == "part" and part == null:
			part = o
		if o.kind == "runner" and run == null:
			run = o
	if part != null:
		check(not wb._disposable(part), "a component is never disposable")
	if run != null:
		check(wb._disposable(run) == wb._runner_empty(run.get_meta("rn")), "a runner is only disposable once it is empty (%s)" % run.uid)
	if run == null:
		wb.choose_finish("prepainted")
		await wait(0.5)
		wb.take_lid()
		for i in wb.box.bag_state.size():
			wb.take_bag(i)
			wb.box.finish_tear(i)
			for j in wb.box._bag_proxies[i].size():
				wb.box.take_runner(i, j, true)
			break
		await wait(1.0)
		for o in wb._objs.values():
			if o.kind == "runner" and o.has_meta("rn") and run == null:
				run = o
	check(run != null, "a runner could be taken out for the pad test")
	if run != null:
		var rn: String = run.get_meta("rn")
		wb._pad_t = 0.0
		wb._tick_pads(0.0)
		var had_pad := run.get_node_or_null("Pad") != null
		check(had_pad == wb._runner_empty(rn), "pick pad exists exactly while the runner is empty")
		for k in wb.kit.runner_parts[rn]:
			wb.kit.cut[k] = true
		wb._pad_t = 0.0
		wb._tick_pads(0.0)
		check(run.get_node_or_null("Pad") != null, "an emptied runner gets a big pick pad")
		for k in wb.kit.runner_parts[rn]:
			wb.kit.cut[k] = false
		wb._pad_t = 0.0
		wb._tick_pads(0.0)
		check(run.get_node_or_null("Pad") == null, "the pad goes when pieces are back")
	var box: PhysObj = wb._objs.get("box")
	if box != null:
		check(not wb._disposable(box), "an unopened kit box is never disposable")
	if OS.get_cmdline_user_args().has("shot"):
		main.hub.show_room()
		await wait(1.0)
		for i in 60:
			bin.update(0.016, true, true, true)
		var room: Node3D = main.bench_node.room
		print("BINPOS ", bin.global_position, " chair ", room.placed["office_chair"].global_position, " desk ", room.placed.get("workbench_body", room).global_position, " rig ", main.hub.rig.global_position)
		var c := bin.global_position + Vector3(0, 8, 0)
		var cam := Camera3D.new()
		cam.near = 0.3
		cam.far = 600.0
		main.add_child(cam)
		for v in [[Vector3(0, 14, -34), "a"], [Vector3(-22, 20, -40), "b"], [Vector3(0, 40, -30), "c"]]:
			cam.global_position = c + v[0]
			cam.look_at(c, Vector3.UP)
			cam.make_current()
			await shot(main, v[1])
	print("bin_test: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
	quit(0 if fails == 0 else 1)
