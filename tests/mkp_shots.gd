extends SceneTree
## Real-game screenshots for the retail box + HobbyOS integration (needs a window; run on an isolated save):
##   godot --path . --rendering-method gl_compatibility --resolution 1280x720 -s tests/mkp_shots.gd -- <out dir>
func _initialize() -> void:
	_run()
func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	await process_frame
	# 1) the 20 physical boxes as they stand in storage (same builder as the shelves), front and lying views
	var stage := Node3D.new(); root.add_child(stage)
	var env := WorldEnvironment.new(); var e := Environment.new(); e.background_mode = Environment.BG_COLOR; e.background_color = Color(0.82, 0.82, 0.84); e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; e.ambient_light_color = Color(1, 1, 1); e.ambient_light_energy = 0.6; env.environment = e; stage.add_child(env)
	var sun := DirectionalLight3D.new(); sun.rotation_degrees = Vector3(-35, -25, 0); stage.add_child(sun)
	var ids: Array = KitDefs.IDS
	for i in ids.size():
		var b := BoxArt.build(stage, ids[i]); stage.add_child(b)
		var o := BoxArt.outer(ids[i])
		b.position = Vector3((i % 5 - 2) * 21.0, 0, (i / 5 - 1.5) * 17.0)
		b.rotation.y = PI          # cover side toward the camera
		b.rotation.x = 0
	var cam := Camera3D.new(); stage.add_child(cam); cam.current = true
	cam.position = Vector3(0, 78, 62); cam.look_at(Vector3(0, 0, -2)); cam.fov = 40
	await create_timer(1.0).timeout
	root.get_viewport().get_texture().get_image().save_png(out + "/boxes_all20.png")
	for k in [["phantom", "boxes_phantom"], ["ironcrest", "boxes_ironcrest"], ["lion", "boxes_lion"]]:
		var idx := ids.find(k[0]); var p: Vector3 = Vector3((idx % 5 - 2) * 21.0, 0, (idx / 5 - 1.5) * 17.0)
		cam.position = p + Vector3(0, 16, 24); cam.look_at(p + Vector3(0, 5, 0)); cam.fov = 40
		await create_timer(0.4).timeout
		root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, k[1]])
	stage.queue_free(); await process_frame
	# 2) the game: seated PC, desktop, every app, model cards
	KitDefs.selected = "wolf"
	var main: Node = load("res://scenes/main.tscn").instantiate(); root.add_child(main)
	await create_timer(1.5).timeout
	var hub: StationHub = main.hub
	hub.to_bench(); hub.show_room(); hub.go("computer")
	await create_timer(1.8).timeout
	var pc: StationComputer = hub.station
	root.get_viewport().get_texture().get_image().save_png(out + "/pc_seated.png")
	for id in ["", "market", "supply", "live", "commissions", "settings", "collection"]:
		pc.os.open(id); pc.os.refresh(); await create_timer(0.8).timeout
		pc.screen.get_texture().get_image().save_png("%s/os_%s.png" % [out, id if id != "" else "desktop"])
	for kit in ["phantom", "ironjaw"]:
		(pc.os.apps["market"] as AppMarket).detail = kit; pc.os.open("market"); pc.os.refresh(); await create_timer(0.8).timeout
		pc.screen.get_texture().get_image().save_png("%s/os_market_%s.png" % [out, kit])
	print("MKP_SHOTS_DONE"); quit(0)
