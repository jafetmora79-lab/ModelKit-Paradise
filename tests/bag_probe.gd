extends SceneTree
## Run only in a renamed copy. This resets the Wolf build.
## godot --windowed --resolution 1920x1080 -s tests/bag_probe.gd -- Medium [audit]
func _initialize() -> void:
	_run()


func _sample(name: String, secs: float, each: Callable) -> void:
	var ts := []
	var end := Time.get_ticks_msec() + int(secs * 1000.0)
	var last := Time.get_ticks_usec()
	var proc := 0.0
	var phys := 0.0
	var gpu := 0.0
	var cpu := 0.0
	var draws := 0.0
	var shadows := 0.0
	var cost := 0.0
	while Time.get_ticks_msec() < end:
		await process_frame
		var now := Time.get_ticks_usec()
		ts.append((now - last) / 1000.0)
		last = now
		proc += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
		phys += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid())
		cpu += RenderingServer.viewport_get_measured_render_time_cpu(root.get_viewport_rid())
		draws += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		shadows += root.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
		var start := Time.get_ticks_usec()
		each.call(ts.size())
		cost += (Time.get_ticks_usec() - start) * 0.001

	ts.sort()
	var n := ts.size()
	print("BAG %-10s p50 %5.1f p95 %5.1f max %6.1f ms | process %.2f physics %.2f gpu %.2f ms | cpu %.2f draws %d sh %d callback %.3f" % [name, ts[n / 2], ts[int(n * 0.95)], ts[n - 1], proc / n, phys / n, gpu / n, cpu / n, draws / n, shadows / n, cost / n])


func _run() -> void:
	if ProjectSettings.get_setting("application/config/name") == "Kit Builder":
		push_error("Rename the test copy before running this probe")
		quit(1)
		return
	root.set_meta("title_seen", true)
	KitDefs.selected = "wolf"
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_wolf.json"))
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(3.0).timeout
	var wb: Workbench = main.wf
	main.hub.to_bench()
	var args := OS.get_cmdline_user_args()
	Graphics.preset(args[0] if not args.is_empty() else "Medium")
	Graphics.apply(root)
	print("CAP ", Engine.max_fps)
	print("VSYNC ", DisplayServer.window_get_vsync_mode())
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	wb.choose_finish("prepainted")
	wb.take_lid()
	wb.take_manual()
	await create_timer(2.0).timeout
	print("INFO ", root.size, " ", Graphics.s.preset, RenderingServer.get_video_adapter_name())
	for l in main.find_children("*", "Light3D", true, false):
		if l.shadow_enabled and l.is_visible_in_tree():
			print("LIGHT ", l.get_path())
	await _sample("idle", 2.0, func(_i): pass)
	var bags := []
	for i in 3:
		var nb := wb.take_bag(i)
		nb.global_position = Vector3(-14.0 + i * 12.0, 1.0, 2.0)
		bags.append(nb)
	await create_timer(1.5).timeout
	print("BAG count ", bags.size(), " states ", wb.box.bag_state)
	if bags.is_empty():
		quit()
		return
	var b: PhysObj = bags[0]
	wb._press = {"at": root.get_mouse_position()}
	wb._pick_up(b)
	var p0 := b.global_position
	await _sample("carry", 3.0, func(i): wb._hold_offset = p0 - wb._on_plane(root.get_mouse_position(), wb._hold_h) + Vector3(sin(i * 0.1) * 8.0, 2.0, cos(i * 0.1) * 4.0))
	if args.has("audit"):
		main.bench_node.lamp_spot.shadow_enabled = false
		await _sample("noLampMap", 2.0, func(i): wb._hold_offset = p0 - wb._on_plane(root.get_mouse_position(), wb._hold_h) + Vector3(sin(i * 0.1) * 8.0, 2.0, cos(i * 0.1) * 4.0))
		main.bench_node.lamp_spot.shadow_enabled = true
	wb._left_up(InputEventMouseButton.new())
	await _sample("settle", 2.0, func(_i): pass)
	var pk: BagPack = wb.box.pack(0)
	if pk != null:
		await _sample("tear", 2.0, func(i):
			pk.side = -1
			pk.grab = 0.6
			pk.stretch = 0.3
			pk.tear = float(i % 100) / 100.0
			pk.pull = Vector3(2, 1, 1)
			pk.refresh())
	else:
		print("BAG no pack for 0")
	var j: Dictionary = wb.asm.joints[0]
	for k in [j.a, j.b]:
		wb._on_part_cut(k)
	var a: PhysObj = wb._objs["p:" + j.a]
	var c: PhysObj = wb._objs["p:" + j.b]
	wb.focus_build.enter_pair(a, c)
	await create_timer(1.0).timeout
	var orig := c.global_position
	var fb := wb.focus_build
	fb._drag = true
	fb._plane = fb.center(c)
	fb._mouse = wb.rig.camera.unproject_position(fb._plane)
	await _sample("pair", 4.0, func(i):
		fb._mouse = wb.rig.camera.unproject_position(orig.lerp(a.global_position, 0.55 + 0.45 * sin(i * 0.08))))
	fb._drag = false
	var start := Time.get_ticks_usec()
	fb.joint = j
	fb._join()
	print("JOIN setup ", (Time.get_ticks_usec() - start) * 0.001," ms")
	await _sample("merged", 2.0, func(i): pass)
	quit()
