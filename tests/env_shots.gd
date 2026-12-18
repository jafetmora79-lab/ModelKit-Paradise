extends SceneTree
## Windowed, isolated copy only (showcase save): photographs one built model in each 3D diorama through the real capture path
## (StationPhoto.take) and writes user://envshots/<name>.png.   godot --path <copy> --resolution 1280x720 -s tests/env_shots.gd
var main: Node


func wait(s: float) -> void:
	await create_timer(s).timeout


func _initialize() -> void:
	_run()


func _run() -> void:
	var kill := create_timer(170.0)
	kill.timeout.connect(func():
		print("ENV TIMEOUT")
		quit(1))
	KitDefs.selected = "wolf"
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await wait(2.0)
	var hub: StationHub = main.hub
	var col: Collection = main.col
	DirAccess.make_dir_recursive_absolute("user://envshots")
	hub.eco.followers = 100000
	var jobs := [
		["1_industrial_hangar", "Hangar 3D", "lion", "Combat", "Industrial", 1, []],
		["2_desert_wasteland", "Desert Wasteland", "bull", "Showcase", "Golden Hour", 1, [{"name": "Crates", "x": 11.0, "z": 3.0, "rot": 20, "scale": 1.0}, {"name": "Jerry cans", "x": -12.0, "z": 5.0, "rot": 30, "scale": 1.2}]],
		["3_jurassic_valley", "Jurassic Valley", "rex", "Combat", "Product Photography", 1, []],
		["4_frozen_frontier", "Frozen Frontier", "wolf", "Showcase", "Frozen", 1, []],
	]
	for j in jobs:
		var uid := ""
		for m in col.models:
			if m["kit"] == j[2]:
				uid = m["uid"]
		if uid == "":
			print("ENV no model for ", j[2])
			continue
		hub.go("photo", uid)
		await wait(1.5)
		var ph: StationPhoto = hub.station
		ph.section = "Camera"
		ph.prop_items = (j[6] as Array).duplicate(true)
		ph.apply_preset(j[4])
		var bi := -1
		for i in PhotoSet.BACKDROPS.size():
			if PhotoSet.BACKDROPS[i]["name"] == j[1]:
				bi = i
		ph.set_backdrop(bi)
		var pe := PoseEditor.new(hub, uid, func(): return ph._model.get_child(0))
		pe.set_pose(Articulation.preset(j[2], j[3]))
		ph.set_angle(int(j[5]))
		await wait(1.5)
		var t0 := Time.get_ticks_usec()
		for k in 30:
			await process_frame
		print("ENV ", j[0], " ~", snappedf((Time.get_ticks_usec() - t0) / 30000.0, 0.1), " ms/frame, model dims ", ph._dims())
		await ph.take()
		if ph.shot != null:
			ph.shot.save_png("user://envshots/%s.png" % j[0])
			print("ENV wrote ", j[0], " ", ph.shot.get_size())
		if is_instance_valid(ph._review):
			ph._review.queue_free()
	print("ENV done")
	quit()
