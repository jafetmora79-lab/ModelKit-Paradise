extends SceneTree
## Window / city view check on an isolated save: four presets from the normal bench camera and from the room (dolls-house) view.
##   godot --path . --rendering-method gl_compatibility --resolution 1280x720 -s tests/window_check.gd -- <out prefix>
func _initialize() -> void:
	_run()
func _run() -> void:
	await process_frame
	KitDefs.selected = "wolf"
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(1.5).timeout
	var room = main.bench_node.room
	var pre: String = OS.get_cmdline_user_args()[0]
	for view in ["organizer", "room"]:
		if view == "room": main.hub.show_room()
		else: main.hub.go("organizer")
		for p in ["day", "evening", "rain", "night"]:
			room.apply_preset(p)
			await create_timer(3.0).timeout
			root.get_viewport().get_texture().get_image().save_png("%s_%s_%s.png" % [pre, view, p])
	print("WINDOW_DONE")
	quit(0)
