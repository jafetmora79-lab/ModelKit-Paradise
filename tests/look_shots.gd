extends SceneTree
## Lighting comparison shots (bench with cut parts, close mat, cabinet, photo tent, kit shelves, room overview) to user://look/<tag>/.
## Needs a window and an ISOLATED copy with the showcase save:
##   godot --path <copy> --resolution 1280x720 -s tests/look_shots.gd -- <tag> [Low|Medium|High|Ultra]
var main: Node


func wait(s: float) -> void:
	await create_timer(s).timeout


func _initialize() -> void:
	_run()


func shot(path: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(path)
	print("LOOK ", path.get_file())


func _run() -> void:
	var kill := create_timer(120.0)
	kill.timeout.connect(func():
		print("LOOK TIMEOUT")
		quit(1))
	var args := OS.get_cmdline_user_args()
	var tag: String = args[0] if args.size() > 0 else "base"
	var preset: String = args[1] if args.size() > 1 else ""
	var out := "user://look/" + tag
	DirAccess.make_dir_recursive_absolute(out)
	KitDefs.selected = "wolf"
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_wolf.json"))
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await wait(1.5)
	if preset != "" and Graphics.PRESETS.has(preset):
		Graphics.preset(preset)
		Graphics.apply(root)
	var hub: StationHub = main.hub
	var wb: Workbench = main.wf
	var kit: Kit = main.kit
	var rig: OrbitCamera = main.rig
	wb.choose_finish("prepainted")
	wb.take_lid()
	wb.take_manual()
	for i in wb.box.bag_state.size():
		wb.take_bag(i)
		wb.box.finish_tear(i)
		for j in wb.box._bag_proxies[i].size():
			wb.box.take_runner(i, j, true)
		await wait(0.8)
	await wait(1.0)
	if wb._station != null:
		var key0: String = (kit.runner_parts[wb._station.get_meta("rn")] as Array)[0]
		for gi in (kit._gates.get(key0, []) as Array).size():
			wb._cut({"part": key0, "idx": gi})
			await wait(0.4)
	await wait(1.5)
	for c in main.find_children("*", "CanvasLayer", true, false):
		(c as CanvasLayer).visible = false
	var P := PI
	var views := [["bench_wide", Vector3(0, 0, 0), 60.0, P, 0.7], ["bench_close", Vector3(0, 0, 0), 24.0, P, 0.95], ["mat_low", Vector3(0, 0, 2), 14.0, P + 0.4, 0.55]]
	for v in views:
		rig.target = v[1]
		rig.distance = v[2]
		rig.yaw = v[3]
		rig.pitch = v[4]
		await wait(1.2)
		await shot("%s/%s.png" % [out, v[0]])
	var col: Collection = main.col
	var i := 0
	for m in col.models:
		if i < 15:
			col.move(m["uid"], "cabinet", Collection.slot_id(i))
		i += 1
	hub.refresh_world()
	hub.go("cabinet")
	await wait(2.0)
	await shot(out + "/cabinet.png")
	var sl: Array = hub.room.display_slots()
	for k in [0, 1, 3]:
		var mk: Node3D = sl[k]
		var cab: Node3D = mk.get_parent()
		print("LOOK slot ", k, " ", mk.name, " local ", mk.position, " parentscale ", cab.global_transform.basis.get_scale(), " global ", mk.global_position)
		var f := cab.find_child("Shade_floor_%02d" % (k + 1), false, false) as Node3D
		var bk := cab.find_child("Shade_back_%02d" % (k + 1), false, false) as Node3D
		print("LOOK shade floor ", f.position if f else "none", " back ", bk.position if bk else "none")
	for c in (sl[0] as Node3D).get_parent().get_children():
		if c is MeshInstance3D and (c as MeshInstance3D).mesh != null and not String(c.name).begins_with("Shade") and not String(c.name).begins_with("Comp"):
			var bb: AABB = (c as MeshInstance3D).get_aabb()
			if bb.size.y < 3.0 and bb.size.x > 20.0:
				print("LOOK shelf ", c.name, " pos ", (c as Node3D).position, " aabb ", bb)
	var uid := ""
	for m in col.models:
		if m["kit"] == "wolf":
			uid = m["uid"]
	hub.go("photo", uid)
	await wait(2.5)
	await shot(out + "/photo.png")
	hub.go("shelves")
	await wait(2.0)
	await shot(out + "/shelves.png")
	hub.to_bench()
	await wait(1.5)
	rig.target = Vector3(0, -20, 0)
	rig.distance = 300.0
	rig.yaw = P
	rig.pitch = 0.5
	await wait(1.5)
	await shot(out + "/room.png")
	print("LOOK done ", ProjectSettings.globalize_path(out))
	quit()
