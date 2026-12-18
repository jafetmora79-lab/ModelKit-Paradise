extends SceneTree
## Takes the five representative photographs through the real capture path (StationPhoto.take) and writes them to user://envshots/.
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
		print("ENV TIMEOUT")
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
		print("ENV no wolf in the save")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute("user://envshots")
	hub.go("photo", uid)
	await wait(2.0)
	var ph: StationPhoto = hub.station
	ph.section = "Camera"
	var n := 0
	hub.eco.followers = 100000
	var di := 0
	var ii := 0
	for i in PhotoSet.BACKDROPS.size():
		if PhotoSet.BACKDROPS[i]["name"] == "Desert Frontier":
			di = i
		if PhotoSet.BACKDROPS[i]["name"] == "Industrial Hangar":
			ii = i
	var desert := [{"name": "Rocks", "x": 9.0, "z": 5.0, "rot": 20, "scale": 1.6}, {"name": "Cactus", "x": -10.0, "z": 6.0, "rot": 0, "scale": 1.5},
		{"name": "Crates", "x": 6.0, "z": -4.0, "rot": -20, "scale": 1.2}, {"name": "Sandbags", "x": -7.0, "z": -3.0, "rot": 10, "scale": 1.3},
		{"name": "Antenna", "x": 15.0, "z": 12.0, "rot": 0, "scale": 1.6}, {"name": "Jerry cans", "x": -4.0, "z": -6.0, "rot": 30, "scale": 1.3}]
	var industrial := [{"name": "Barrels", "x": 9.0, "z": 4.0, "rot": 10, "scale": 1.4}, {"name": "Pallet", "x": -9.0, "z": 5.0, "rot": 0, "scale": 1.5},
		{"name": "Crates", "x": 7.0, "z": -5.0, "rot": 15, "scale": 1.2}, {"name": "Barrier", "x": -12.0, "z": -3.0, "rot": 0, "scale": 1.2},
		{"name": "Cones", "x": 3.0, "z": -7.0, "rot": 0, "scale": 1.4}, {"name": "Tyres", "x": -5.0, "z": -7.0, "rot": 0, "scale": 1.3}, {"name": "Light bars", "x": 14.0, "z": 9.0, "rot": 0, "scale": 1.6}]
	var steps := [
		["desert", func():
			ph.prop_items = desert.duplicate(true)
			ph.apply_preset("Golden Hour")
			ph.set_backdrop(di)],
		["industrial", func():
			ph.prop_items = industrial.duplicate(true)
			ph.apply_preset("Product Photography")
			ph.set_backdrop(ii)],
	]
	for s in steps:
		s[1].call()
		await wait(1.2)
		await ph.take()
		if ph.shot != null:
			ph.shot.save_png("user://envshots/%s.png" % s[0])
			print("ENV wrote ", s[0], " ", ph.shot.get_size())
		else:
			print("ENV no image for ", s[0])
		if is_instance_valid(ph._review):
			ph._review.queue_free()
		n += 1
	print("ENV done ", n, " dir ", ProjectSettings.globalize_path("user://envshots"))
	quit()
