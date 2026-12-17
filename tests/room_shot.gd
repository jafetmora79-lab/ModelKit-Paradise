extends SceneTree
## Screenshots of the hobby room (needs a window: xvfb-run godot --path . -s tests/room_shot.gd -- <out dir>)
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
	var P := PI
	var views := [["desk", Vector3(0, 0, 0), 110.0, P, 0.55], ["overview", Vector3(0, -20, 0), 300.0, P, 0.5], ["left", Vector3(-200, -20, -40), 260.0, P - 0.9, 0.35], ["right", Vector3(220, -20, -90), 280.0, P + 0.9, 0.35], ["mat", Vector3(0, 0, -2), 28.0, P, 0.95]]
	for v in views:
		rig.target = v[1]
		rig.distance = v[2]
		rig.yaw = v[3]
		rig.pitch = v[4]
		await create_timer(1.2).timeout
		root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, v[0]])
	quit()
