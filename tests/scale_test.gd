extends SceneTree
## Physical sizes of the bench, every kit on it, and loading a save made before the 1.5x scale.
##   godot --headless --path . -s tests/scale_test.gd
const K := Workbench.KIT_SCALE
var ok := true
var main: Node


func check(c: bool, what: String) -> void:
	if not c:
		ok = false
		print("FAIL ", what)


func wait(s: float) -> void:
	await create_timer(s).timeout


func boot(id: String) -> void:
	if main != null:
		main.queue_free()
		await process_frame
	KitDefs.selected = id
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await wait(0.6)


func span(o: Node3D) -> AABB:
	var bb := AABB()
	var first := true
	for n in o.find_children("*", "MeshInstance3D", true, false):
		var m := n as MeshInstance3D
		if not m.is_visible_in_tree():
			continue
		var a: AABB = m.global_transform * m.get_aabb()
		bb = a if first else bb.merge(a)
		first = false
	return bb


func _initialize() -> void:
	_run()


func _run() -> void:
	var saves := {}
	for id in KitDefs.IDS:
		var p := "user://build_%s.json" % id
		if FileAccess.file_exists(p):
			saves[p] = FileAccess.get_file_as_string(p)
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	await process_frame
	check(is_equal_approx(Workbench.MAT.size.x * K, 120.0) and is_equal_approx(Workbench.MAT.size.y * K, 70.0), "mat is 120 x 70 cm")
	var mat := Rect2(Workbench.MAT)
	for id in KitDefs.IDS:
		await boot(id)
		var wf: Workbench = main.wf
		wf.choose_finish("prepainted")
		await wait(0.3)
		var box: Node3D = wf._objs["box"]
		var d: float = wf.box.box_d
		var home := wf._box_home()
		var turned := absf(home.basis.x.x) < 0.5
		var size := Vector2(d if turned else wf.box.box_w, wf.box.box_w if turned else d)
		var foot := Rect2(Vector2(box.global_position.x, box.global_position.z) - size / 2.0, size)
		check(not foot.grow(-0.05).intersects(mat), "%s box is off the mat %s" % [id, str(foot)])
		check(Rect2(-Workbench.HALF_X, -Workbench.HALF_Z, Workbench.HALF_X * 2, Workbench.HALF_Z * 2).grow(0.05).encloses(foot), "%s box is on the desk %s" % [id, str(foot)])
		var nip: PhysObj = wf._objs["nippers"]
		var tray: PhysObj = wf._objs["tray"]
		for o in [nip, tray]:
			check(not mat.has_point(Vector2(o.global_position.x, o.global_position.z)), "%s %s off the mat" % [id, o.uid])
		var org := span(main.bench_node.room.placed["tool_organizer"])
		check(not org.intersects(span(tray)) and not org.intersects(span(box)) and org.position.y > -0.3, "%s organizer clear of tray and box" % id)
		var widest := 0.0
		for rn in wf.kit.runner_nodes:
			var r := span(wf.kit.runner_nodes[rn])
			widest = maxf(widest, maxf(r.size.x, r.size.z))
		var whole := AABB()
		var first := true
		for k in wf.kit.parts:
			var a: AABB = (wf.kit.targets[k] as Transform3D) * (wf.kit.parts[k] as MeshInstance3D).get_aabb()
			whole = a if first else whole.merge(a)
			first = false
		print("%-12s box %.0f x %.0f cm  model %s cm" % [id, wf.box.box_w * K, d * K, str((whole.size * K).round())])
	# a save from before the change: tray and nippers on their old spots, a part far out on the old wide bench
	await boot("wolf")
	var wb: Workbench = main.wf
	wb.choose_finish("prepainted")
	await wait(0.3)
	wb.save()
	var p := "user://build_wolf.json"
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(p))
	check(d.has("kit_scale"), "new saves are marked")
	d["kit_scale"] = 1.5                              # as saved by the previous build
	var objs: Dictionary = d["objs"]
	objs["tray"][0] = -49.0
	objs["tray"][2] = 9.0
	objs["nippers"][0] = -47.0
	objs["nippers"][2] = -13.0
	objs["box"][0] = 0.0
	objs["box"][2] = 19.3
	await boot("wolf")                                # booting saves again, so write the old save after it and load directly
	var f := FileAccess.open(p, FileAccess.WRITE)
	f.store_string(JSON.stringify(d))
	f.close()
	wb = main.wf
	wb.load_save()
	var tray_at: Vector3 = wb._objs["tray"].global_position
	var nip_at: Vector3 = wb._objs["nippers"].global_position
	check(Vector2(tray_at.x, tray_at.z).distance_to(Workbench.TRAY_HOME) < 0.5, "old tray spot moves off the mat %s" % str(tray_at))
	check(Vector2(nip_at.x, nip_at.z).distance_to(Vector2(Workbench.NIPPER_HOME.x, Workbench.NIPPER_HOME.z)) < 0.5, "old nipper spot moves off the mat %s" % str(nip_at))
	check(wb._objs["box"].global_position.distance_to(wb._box_home().origin) < 0.5, "a box left on its old spot moves to the new one")
	main.queue_free()
	await process_frame
	for id in KitDefs.IDS:
		var path := "user://build_%s.json" % id
		if saves.has(path):
			FileAccess.open(path, FileAccess.WRITE).store_string(saves[path])
		elif FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("PASS" if ok else "FAILED")
	quit()
