extends SceneTree
var main: Node3D
func _w(s): await create_timer(s).timeout
func _initialize() -> void:
	_run()
func _shot(n: String) -> void:
	await process_frame
	await process_frame
	root.get_texture().get_image().save_png(OS.get_environment("SHOTDIR") + "/" + n + ".png")
func _run() -> void:
	KitDefs.selected = OS.get_environment("KIT") if OS.get_environment("KIT") != "" else "wolf"
	for f in ["build_"]:
		var sp := "user://%s%s.json" % [f, KitDefs.selected]
		if FileAccess.file_exists(sp):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(sp))
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _w(1.5)
	var wf = main.wf
	var box: BoxScene = wf.box
	wf.go_view("box", true)
	await _w(1.0)
	main.rig.go(box.global_position + Vector3(0, 0, 0), 15.0, PI, 0.9)
	await _w(2.0)
	await _shot("box_closed")
	main.rig.go(box.global_position + Vector3(0, 0, 0), 9.0, PI, 1.35)
	await _w(1.5)
	await _shot("box_cover_top")
	box.open_lid(true)
	await _w(2.0)
	await _shot("box_open")
	box.take_booklet(false)
	await _w(0.5)
	if wf.manual.visible:
		wf.toggle_manual()
	await _w(0.3)
	main.rig.go(box.global_position, 14.0, PI, 1.2)
	await _w(1.5)
	if wf.manual.visible:
		wf.toggle_manual()
	await _w(0.8)
	await _shot("box_bags")
	box.remove_bag(0, false)
	await _w(0.5)
	box.tear_bag(0, true)
	await _w(0.75)
	await _shot("bag_tearing")
	await _w(2.0)
	quit()
