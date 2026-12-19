extends SceneTree
## Screenshots of the room navigation bar and the painting panel (needs a window; run on a COPY):
##   godot --path <copy> -s tests/hub_shot.gd -- <out dir>
func _initialize() -> void:
	_run()


func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	KitDefs.selected = "wolf"
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(1.5).timeout
	var hub: StationHub = main.hub
	hub.to_bench()
	hub.show_room()
	await create_timer(1.0).timeout
	root.get_viewport().get_texture().get_image().save_png(out + "/hub_room.png")
	var col: Collection = hub.col
	if not col.models.is_empty():
		hub.claim(col.models[0]["uid"], "paint")
	hub.go("paint")
	await create_timer(1.2).timeout
	root.get_viewport().get_texture().get_image().save_png(out + "/hub_paint.png")
	quit()
