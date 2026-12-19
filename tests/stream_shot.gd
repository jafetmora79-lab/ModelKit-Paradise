extends SceneTree
## Screenshots of the stream HUD and the gear (needs a window; run on a COPY: godot --path . -s tests/stream_shot.gd -- <out dir>)
func _initialize() -> void:
	_run()


func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	KitDefs.selected = "wolf"
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_wolf.json"))
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(1.5).timeout
	var wb: Workbench = main.wf
	wb.choose_finish("prepainted")
	await create_timer(0.8).timeout
	wb.stream_start()
	var sm: StreamManager = main.stream
	sm.s["t"] = 754.0
	for i in 7:
		sm.on_cut("g%d#0" % i, "perfect")
	for i in 4:
		sm.on_join("j%d" % i)
	sm.on_step("0", "Legs")
	await create_timer(0.6).timeout
	root.get_viewport().get_texture().get_image().save_png("%s/stream_bench.png" % out)
	var rig: OrbitCamera = main.rig
	rig.target = Vector3(44.0, 4.0, 16.0)
	rig.distance = 30.0
	rig.yaw = PI + 0.9
	rig.pitch = 0.35
	await create_timer(1.2).timeout
	root.get_viewport().get_texture().get_image().save_png("%s/stream_gear.png" % out)
	quit()
