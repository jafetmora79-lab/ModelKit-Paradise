extends SceneTree
## Takes the five representative photographs through the real capture path (StationPhoto.take) and writes them to user://shots/.
## Needs a window (no --headless). Run in an isolated copy with the showcase save:
##   godot --path <copy> --resolution 960x540 -s tests/photo_shots.gd
var main: Node


func wait(s: float) -> void:
	await create_timer(s).timeout


func _initialize() -> void:
	_run()


func _run() -> void:
	var kill := create_timer(100.0)
	kill.timeout.connect(func():
		print("SHOTS TIMEOUT")
		quit(1))
	KitDefs.selected = "wolf"
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await wait(2.0)
	var hub: StationHub = main.hub
	var col: Collection = main.col
	var uid := ""
	for m in col.models:
		if m["kit"] == "wolf":
			uid = m["uid"]
	if uid == "":
		print("SHOTS no wolf in the save")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute("user://shots")
	hub.go("photo", uid)
	await wait(2.0)
	var ph: StationPhoto = hub.station
	ph.section = "Camera"
	var n := 0
	var steps := [
		["1_neutral_white", func(): ph.set_backdrop(0); ph.apply_preset("Product Photography")],
		["2_cyan_magenta", func(): ph.set_backdrop(0); ph.apply_preset("Cyberpunk")],
		["3_red_orange", func(): ph.set_backdrop(0); ph.apply_preset("Inferno")],
		["4_coloured_backdrop", func():
			ph.apply_preset("Product Photography")
			ph.bd_custom = Color(0.1, 0.35, 0.85)
			ph.set_backdrop(PhotoSet.BACKDROPS.size() - 1)],
		["5_posed", func():
			ph.set_backdrop(0)
			ph.apply_preset("Golden Hour")
			var pe := PoseEditor.new(hub, uid, func(): return ph._model.get_child(0))
			pe.set_pose(Articulation.preset("wolf", "Combat"))
			ph.set_angle(1)],
	]
	for s in steps:
		s[1].call()
		await wait(1.2)
		await ph.take()
		if ph.shot != null:
			ph.shot.save_png("user://shots/%s.png" % s[0])
			print("SHOTS wrote ", s[0], " ", ph.shot.get_size())
		else:
			print("SHOTS no image for ", s[0])
		if is_instance_valid(ph._review):
			ph._review.queue_free()
		n += 1
	print("SHOTS done ", n, " dir ", ProjectSettings.globalize_path("user://shots"))
	quit()
