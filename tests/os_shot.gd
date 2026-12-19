extends SceneTree
## Screenshots of the HobbyOS screens (needs a window; run on a COPY of the project):
##   godot --path <copy> -s tests/os_shot.gd -- <out dir> [WxH]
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
	hub.go("computer")
	await create_timer(1.6).timeout
	var pc: StationComputer = hub.station
	for id in ["", "market", "supply", "modelgram", "collection", "commissions"]:
		pc.os.open(id)
		pc.os.refresh()
		await create_timer(0.8).timeout
		pc.screen.get_texture().get_image().save_png("%s/os_%s.png" % [out, id if id != "" else "desktop"])
	quit()
