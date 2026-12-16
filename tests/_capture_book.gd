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
	var sp := "user://build_%s.json" % KitDefs.selected
	if FileAccess.file_exists(sp):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(sp))
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _w(1.5)
	var wf = main.wf
	wf.box.open_lid(false)
	wf.box.take_booklet(false)
	await _w(1.0)
	wf.manual.open_book(0, false)
	await _w(2.5)
	await _shot("book_cover")
	wf.manual.goto_page(1)
	await _w(2.5)
	await _shot("book_info")
	wf.manual.goto_page(wf.manual.page_for_step(0))
	await _w(0.15)
	await _shot("book_turn")
	await _w(3.0)
	await _shot("book_step1")
	wf.manual.goto_page(wf.manual.page_for_step(3))
	await _w(3.0)
	await _shot("book_step4")
	quit()
