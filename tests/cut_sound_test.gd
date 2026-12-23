extends SceneTree
## Cutting mode: a piece cut off the held runner is heard when it reaches the mat, once, and not at the cut (headless, scratch user folder):
##   godot --headless --path . -s tests/cut_sound_test.gd -- wolf
var fails := 0


func check(cond: bool, what: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + what)
	fails += 0 if cond else 1


func wait(s: float) -> void:
	await create_timer(s).timeout


func _initialize() -> void:
	create_timer(100.0).timeout.connect(func():
		print("FAIL  timeout")
		quit(1))
	await process_frame
	KitDefs.selected = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "wolf"
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_%s.json" % KitDefs.selected))
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await wait(1.2)
	var wb: Workbench = main.wf
	var kit: Kit = main.kit
	wb.choose_finish("prepainted")
	wb.take_lid()
	wb.take_manual()
	for i in wb.box.bag_state.size():
		wb.take_bag(i)
		wb.box.finish_tear(i)
		for j in wb.box._bag_proxies[i].size():
			wb.box.take_runner(i, j, true)
		await wait(0.6)
	await wait(1.0)
	check(wb.mode == "cut" and wb._station != null, "cutting mode started")
	var n := 0
	for k in kit.runner_parts[wb._station.get_meta("rn")]:
		if n >= 3:
			break
		n += 1
		for gi in (kit._gates[k] as Array).size():
			wb._cut_f = 0.16
			wb._cut_at = ((kit._gates[k] as Array)[gi]["part"] as Node3D).global_position
			wb._cut({"part": k, "idx": gi})
			if kit.gates_left(k) > 1:
				await wait(0.35)
		var t0 := Time.get_ticks_msec()
		while not wb._objs.has("p:" + k) and Time.get_ticks_msec() - t0 < 1500:
			await physics_frame
		if not wb._objs.has("p:" + k):
			check(false, k + " comes free")
			continue
		var o: PhysObj = wb._objs["p:" + k]
		var top := o.global_position.y
		var free := Time.get_ticks_msec()
		var heard := []
		o.landed.connect(func(_o, _s): heard.append([Time.get_ticks_msec() - free, o.global_position.y]))
		await wait(1.0)
		check(heard.size() >= 1 and heard[0][0] > 150 and heard[0][1] < top - 0.5, "%s is heard landing after its fall (%s ms, height %.2f)" % [k, heard.map(func(h): return h[0]), top])
	print("PASS" if fails == 0 else "FAIL")
	quit(fails)
