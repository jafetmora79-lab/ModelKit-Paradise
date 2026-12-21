extends SceneTree
## In-game screenshots of the illustrated manual (needs a window, not --headless):
##   godot --rendering-method gl_compatibility --resolution 1920x1080 --path . -s tests/manual_shots.gd -- <kit> <out dir>
## Opens the booklet on the bench like a player and saves the cover, inventory, an exploded assembly page, the painting page of
## the Paint It Myself route, a zoomed detail and the final inspection.


func wait(s: float) -> void:
	await create_timer(s).timeout


func _initialize() -> void:
	_run()


func _shot(name: String, dir: String) -> void:
	await wait(0.5)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(dir.path_join(name + ".png"))


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var id: String = args[0] if args.size() > 0 else "wolf"
	var dir: String = args[1] if args.size() > 1 else "user://shots"
	DirAccess.make_dir_recursive_absolute(dir)
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_%s.json" % id))
	await process_frame
	KitDefs.selected = id
	root.set_meta("title_seen", true)          # straight to the bench, no title menu
	var m: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	await wait(3.0)
	var wb: Workbench = m.wf
	var man: Manual = wb.manual
	wb.choose_finish("prepainted")
	wb.take_lid()
	wb.take_manual()
	await wait(0.5)
	var bk := wb._objs["manual"] as PhysObj
	(wb._objs["box"] as PhysObj).visible = false        # the box is out of the picture
	bk.global_position = Vector3(0.0, 0.4, 6.0)          # the booklet on the free part of the mat
	bk.linear_velocity = Vector3.ZERO
	await wait(0.8)
	wb.read_book()
	await wait(2.0)
	await _shot("%s_1_open_at_current_step" % id, dir)
	man.goto_page(0)
	await _shot("%s_2_cover" % id, dir)
	man.goto_page(1)
	await _shot("%s_3_inventory" % id, dir)
	var best := -1
	var most := 0
	for i in man.pages.size():
		if man.pages[i]["t"] == "step" and (man.pages[i]["parts"] as Array).size() > most and int(man.pages[i]["i"]) > 0:
			most = (man.pages[i]["parts"] as Array).size()
			best = i
	man.goto_page(best)
	await _shot("%s_4_exploded_assembly" % id, dir)
	if man._pm != null:
		man._pm.zoom_to(2.6, man._pm._stage.size * Vector2(0.3, 0.55))
	await _shot("%s_5_zoomed_detail" % id, dir)
	man.zoom_fit()
	man.goto_kind("inspect")
	await _shot("%s_6_final_inspection" % id, dir)
	wb.choose_finish("unpainted")
	await wait(0.5)
	var k := "station" if man.has_kind("station") else "paint"
	man.goto_kind(k)
	await _shot("%s_7_painting_%s" % [id, k], dir)
	if man.has_kind("final"):
		man.goto_kind("final")
		await _shot("%s_8_final_assembly" % id, dir)
	print("SHOTS done ", id)
	quit()
