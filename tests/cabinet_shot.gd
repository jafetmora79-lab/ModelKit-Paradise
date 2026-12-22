extends SceneTree
## Screenshots of the display cabinet filled with every kit (needs a window):
##   godot --path . --rendering-method gl_compatibility --resolution 1600x900 -s tests/cabinet_shot.gd -- <out dir>
func _initialize() -> void:
	_run()


func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	KitDefs.selected = "wolf"
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(2.0).timeout
	var room: HobbyRoom = main.bench_node.room
	var show := ["chibi_phantom", "chibi_eclipse", "phantom", "eclipse", "seraph", "reaper", "ronin", "ravager", "bastion", "wolf", "rex"]   # the real game places models by collection slot; here the first slots show the newest kits next to the older ones
	var slots := room.display_slots()
	for m in slots:
		for c in (m as Node3D).get_children():
			c.free()
	for i in show.size():
		room._stand_model(slots[i] as Node3D, show[i])
		var model := (slots[i] as Node3D).get_child(0) as Node3D
		var bb := AABB()
		var first := true
		for mi in model.find_children("*", "MeshInstance3D", true, false):
			var b: AABB = (mi as MeshInstance3D).global_transform * (mi as MeshInstance3D).get_aabb()
			bb = b if first else bb.merge(b)
			first = false
		print("FIT ", show[i], " size ", bb.size.snapped(Vector3.ONE * 0.01))
	await create_timer(1.0).timeout
	var rig: OrbitCamera = main.rig
	for c in main.find_children("*", "CanvasLayer", true, false):
		(c as CanvasLayer).visible = false
	main._hud.visible = false
	var centre := Vector3.ZERO
	var n := 0
	for s in room.display_slots():
		centre += (s as Node3D).global_position * Workbench.KIT_SCALE
		n += 1
	centre /= maxf(n, 1)
	print("SLOTS ", n, " centre ", centre)
	var views := [["cabinet", centre, 95.0, PI, 0.12], ["cabinet_wide", centre, 150.0, PI, 0.2]]
	for v in views:
		rig.target = v[1]
		rig.distance = v[2]
		rig.yaw = v[3]
		rig.pitch = v[4]
		await create_timer(1.2).timeout
		root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, v[0]])
	quit()
