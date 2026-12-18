extends SceneTree
## Renders short posing animations (frames as PNG in user://gif/<kit>/) through the photo station, no interface in the picture.
## Windowed run, isolated copy with the showcase save:  godot --path <copy> --resolution 960x540 -s tests/pose_gifs.gd -- wolf rex cheetah
var main: Node


func wait(s: float) -> void:
	await create_timer(s).timeout


func _initialize() -> void:
	_run()


func _angles(kit: String, t: float) -> Dictionary:
	var pose := {}
	var k := 0
	for j in Articulation.joints(kit):
		var ax: Array = j["axes"]
		var ph := 0.0
		var kind := String(j["kind"])
		var id := String(j["id"])
		if kind == "tail":
			ph = float(id.substr(id.rfind(":") + 1).to_int()) * 0.7
		elif String(j["side"]) == "R":
			ph = PI
		elif kind == "knee" or kind == "ankle" or kind == "elbow":
			ph = 0.9
		var a := []
		for i in ax.size():
			var lo := float(ax[i]["min"])
			var hi := float(ax[i]["max"])
			var v := sin(t + ph + float(i) * 1.6)
			if kind == "jaw":
				a.append(lo * (0.5 + 0.5 * sin(t * 2.0)) * 0.85)
			else:
				a.append((v * hi if v > 0.0 else -v * lo) * 0.8)
		pose[id] = a
		k += 1
	return pose


func _run() -> void:
	var kill := create_timer(170.0)
	kill.timeout.connect(func():
		print("GIF TIMEOUT")
		quit(1))
	var kits := OS.get_cmdline_user_args()
	KitDefs.selected = "wolf"
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await wait(2.0)
	var hub: StationHub = main.hub
	var col: Collection = main.col
	for kit in kits:
		var uid := ""
		for m in col.models:
			if m["kit"] == kit:
				uid = m["uid"]
		if uid == "":
			print("GIF no ", kit)
			continue
		hub.go("photo", uid)
		await wait(1.5)
		var ph: StationPhoto = hub.station
		ph.apply_preset("Product Photography")
		ph.set_angle(1)
		await wait(1.5)
		var pe := PoseEditor.new(hub, uid, func(): return ph._model.get_child(0))
		var dir := "user://gif/" + String(kit)
		DirAccess.make_dir_recursive_absolute(dir)
		hub.set_chrome(false)
		ph._guide.visible = false
		var n := 36
		for f in n:
			pe.set_pose(_angles(String(kit), TAU * float(f) / float(n)), false)
			await process_frame
			await process_frame
			await RenderingServer.frame_post_draw
			var img := hub.get_viewport().get_texture().get_image()
			var r := ph.frame_rect()
			var k := float(img.get_width()) / hub.get_viewport().get_visible_rect().size.x
			img = img.get_region(Rect2i(Vector2i(r.position * k), Vector2i(r.size * k)))
			img.convert(Image.FORMAT_RGB8)
			img.save_png("%s/f%02d.png" % [dir, f])
		hub.set_chrome(true)
		ph._guide.visible = true
		pe.set_pose({})
		print("GIF done ", kit)
	print("GIF finished ", ProjectSettings.globalize_path("user://gif"))
	quit()
