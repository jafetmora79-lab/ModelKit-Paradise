extends SceneTree
## Which feature costs the GPU? Samples GPU ms at the bench with one feature switched off at a time (needs a window, run on a COPY):
##   godot --path <copy> --resolution 1920x1080 -s tests/perf_toggle.gd -- [station: bench|room]
func wait(s: float) -> void:
	await create_timer(s).timeout


func _initialize() -> void:
	_run()


func gpu_ms(secs: float) -> float:
	var vp := root.get_viewport_rid()
	var sum := 0.0
	var n := 0
	var t_end := Time.get_ticks_msec() + int(secs * 1000.0)
	while Time.get_ticks_msec() < t_end:
		await process_frame
		sum += RenderingServer.viewport_get_measured_render_time_gpu(vp)
		n += 1
	return sum / maxi(n, 1)


func _lights(main: Node, kind: String) -> Array:
	return main.find_children("*", kind, true, false)


func _run() -> void:
	var where: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "bench"
	KitDefs.selected = "wolf"
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_wolf.json"))
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await wait(1.5)
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	var wb: Workbench = main.wf
	wb.choose_finish("prepainted")
	wb.take_lid()
	for i in wb.box.bag_state.size():
		wb.take_bag(i)
		wb.box.finish_tear(i)
		for j in wb.box._bag_proxies[i].size():
			wb.box.take_runner(i, j, true)
		await wait(0.6)
	if where == "room":
		main.hub.to_bench()
		main.hub.show_room()
	await wait(1.5)
	var vp := root.get_viewport()
	print("TOGGLE baseline          %.2f ms" % await gpu_ms(2.5))
	var spots := _lights(main, "SpotLight3D")
	var omnis := _lights(main, "OmniLight3D")
	var dirs := _lights(main, "DirectionalLight3D")
	print("lights: spots %d omnis %d dirs %d" % [spots.size(), omnis.size(), dirs.size()])
	var sh := []
	for l in spots + omnis + dirs:
		sh.append([l, (l as Light3D).shadow_enabled])
		(l as Light3D).shadow_enabled = false
	print("TOGGLE no shadows        %.2f ms" % await gpu_ms(2.5))
	for p in sh:
		(p[0] as Light3D).shadow_enabled = p[1]
	for l in omnis:
		(l as Light3D).visible = false
	print("TOGGLE no omni lights    %.2f ms" % await gpu_ms(2.5))
	for l in omnis:
		(l as Light3D).visible = true
	for l in spots:
		(l as Light3D).visible = false
	print("TOGGLE no spot lights    %.2f ms" % await gpu_ms(2.5))
	for l in spots:
		(l as Light3D).visible = true
	var old := vp.msaa_3d
	vp.msaa_3d = Viewport.MSAA_DISABLED
	print("TOGGLE msaa off          %.2f ms (was %d)" % [await gpu_ms(2.5), old])
	vp.msaa_3d = old
	var trans := 0
	var hid := []
	for mi in main.find_children("*", "MeshInstance3D", true, false):
		var m := (mi as MeshInstance3D).get_active_material(0)
		if m is BaseMaterial3D and (m as BaseMaterial3D).transparency != BaseMaterial3D.TRANSPARENCY_DISABLED and mi.visible:
			hid.append(mi)
			mi.visible = false
			trans += 1
	print("TOGGLE hide %d transparent meshes %.2f ms" % [trans, await gpu_ms(2.5)])
	for mi in hid:
		mi.visible = true
	var env: Environment = main._env
	var tm := env.tonemap_mode
	var ssao := env.ssao_enabled
	env.ssao_enabled = false
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	print("TOGGLE no ssao/tonemap   %.2f ms (ssao was %s)" % [await gpu_ms(2.5), str(ssao)])
	env.ssao_enabled = ssao
	env.tonemap_mode = tm
	var scale_old := vp.scaling_3d_scale
	vp.scaling_3d_scale = 0.75
	print("TOGGLE render scale 0.75 %.2f ms" % await gpu_ms(2.5))
	vp.scaling_3d_scale = scale_old
	quit()
