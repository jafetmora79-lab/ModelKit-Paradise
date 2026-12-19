extends SceneTree
## Frame-time probe: boots the game (wolf), then samples the frame time while idle at the bench, cutting, and in the photo, cabinet,
## paint and shelf stations. Needs a real window and an ISOLATED copy of the project with the showcase save (tools/make_showcase_save.gd):
##   godot --path <copy> --resolution 1280x720 --disable-vsync -s tests/perf_probe.gd -- [Low|Medium|High|Ultra]
## Prints one line per scenario: avg / p95 / max frame ms, draw calls, primitives. Self-kills after 150 s.
var main: Node
var results := []


func wait(s: float) -> void:
	await create_timer(s).timeout


func _initialize() -> void:
	_run()


func sample(name: String, secs: float, each := Callable()) -> void:
	var times := []
	var t_end := Time.get_ticks_msec() + int(secs * 1000.0)
	var last := Time.get_ticks_usec()
	var dc := 0
	var pr := 0
	var gpu := 0.0
	var cpu := 0.0
	var ngpu := 0
	var phys := 0
	while Time.get_ticks_msec() < t_end:
		await process_frame
		var now := Time.get_ticks_usec()
		times.append(float(now - last) / 1000.0)
		last = now
		dc = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		pr = int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
		var vp := root.get_viewport_rid()
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp)
		cpu += RenderingServer.viewport_get_measured_render_time_cpu(vp)
		ngpu += 1
		phys = int(Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS))
		if each.is_valid():
			each.call(times.size())
	times = times.slice(3)                    # drop the frames right after a scene change
	times.sort()
	var n := times.size()
	if n == 0:
		print("PERF %-14s no frames" % name)
		return
	var sum := 0.0
	for t in times:
		sum += t
	var avg := sum / n
	print("PERF %-14s avg %6.2f ms (%5.1f fps)  p95 %6.2f  max %6.2f  draws %4d  prims %7d  gpu %5.2f cpu %5.2f ms  phys %d  vram %d MB  objs %d" % [name, avg, 1000.0 / avg, times[int(n * 0.95)], times[n - 1], dc, pr, gpu / maxi(ngpu, 1), cpu / maxi(ngpu, 1), phys, int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0), int(Performance.get_monitor(Performance.OBJECT_COUNT))])


func _run() -> void:
	var kill := create_timer(150.0)
	kill.timeout.connect(func():
		print("PERF TIMEOUT")
		quit(1))
	var args := OS.get_cmdline_user_args()
	var preset: String = args[0] if args.size() > 0 else ""
	KitDefs.selected = "wolf"
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_wolf.json"))
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await wait(1.5)
	if preset != "" and Graphics.PRESETS.has(preset):
		Graphics.preset(preset)
		Graphics.apply(root)
	print("PERF renderer ", RenderingServer.get_current_rendering_method(), " adapter ", RenderingServer.get_video_adapter_name(), " preset ", Graphics.s.get("preset", "?"))
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	var hub: StationHub = main.hub
	var wb: Workbench = main.wf
	var kit: Kit = main.kit
	# unbox, take every runner out, cut a few gates: the bench as it is while cutting
	wb.choose_finish("prepainted")
	wb.take_lid()
	wb.take_manual()
	for i in wb.box.bag_state.size():
		wb.take_bag(i)
		wb.box.finish_tear(i)
		for j in wb.box._bag_proxies[i].size():
			wb.box.take_runner(i, j, true)
		await wait(0.8)
	await wait(1.0)
	await sample("bench_idle", 4.0)
	wb.stream_start()
	main.stream.on_cut("probe#0", "perfect")
	await sample("streaming", 4.0)
	main.stream.end(false)
	var cuts := 0
	var key0 := ""
	if wb._station != null:
		key0 = (kit.runner_parts[wb._station.get_meta("rn")] as Array)[0]
	var cut_each := func(i: int):
		if i % 20 == 0 and key0 != "" and cuts < (kit._gates.get(key0, []) as Array).size():
			wb._cut({"part": key0, "idx": cuts})
			cuts += 1
	await sample("cutting", 4.0, cut_each)
	# the other stations, with a populated collection
	var col: Collection = main.col
	var i := 0
	for m in col.models:
		if i < 15:
			col.move(m["uid"], "cabinet", Collection.slot_id(i))
		i += 1
	hub.refresh_world()
	hub.to_bench()
	hub.show_room()
	await wait(1.5)
	await sample("room_overview", 4.0)
	hub.go("cabinet")
	await wait(1.5)
	await sample("cabinet", 4.0)
	var uid := ""
	for m in col.models:
		if m["kit"] == "wolf":
			uid = m["uid"]
	hub.go("photo", uid)
	await wait(2.0)
	await sample("photo", 4.0)
	hub.go("shelves")
	await wait(1.5)
	await sample("shelves", 3.0)
	hub.go("paint", uid)
	await wait(1.5)
	await sample("paint", 3.0)
	print("PERF done")
	quit()
