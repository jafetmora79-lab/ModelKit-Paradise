extends SceneTree
## Screenshots of the window under each preset (needs a window). Run only against a COPY of the project, it clears the wolf build:
##   godot --path <copy> -s tests/window_shot.gd -- <out dir>
func _initialize() -> void:
	_run()


func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	KitDefs.selected = "wolf"
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_wolf.json"))
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(2.0).timeout
	var rig: OrbitCamera = main.rig
	for c in main.find_children("*", "CanvasLayer", true, false):
		(c as CanvasLayer).visible = false
	main._hud.visible = false
	var room: HobbyRoom = main.bench_node.room
	rig.target = room.to_global(Vector3(0, 70, 95))
	rig.distance = 160.0 / Workbench.KIT_SCALE * 0.8
	rig.yaw = PI
	rig.pitch = 0.05
	for p in ["day", "rain", "night", "evening", "rain"]:
		room.apply_preset(p, main._env, main.bench_node.fill_light, main.bench_node.lamp_spot)
		await create_timer(0.8 if p == "rain" and out.ends_with("mid") else 2.4).timeout
		root.get_viewport().get_texture().get_image().save_png("%s/win_%s.png" % [out, p])
	quit()
