extends SceneTree
## Screenshots of the UI (needs a window): xvfb-run godot --path . -s tests/ui_shot.gd -- <out dir>
func _wait(t: float) -> void:
	await create_timer(t, true).timeout


func _shot(out: String, name: String) -> void:
	await _wait(0.8)
	root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])


func _initialize() -> void:
	_run()


func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	KitDefs.selected = ""
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _shot(out, "ui_title")
	root.set_meta("title_seen", true)
	main.queue_free()
	await _wait(0.2)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _shot(out, "ui_shop")
	main.queue_free()
	await _wait(0.2)
	KitDefs.selected = "wolf"
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_wolf.json"))
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.5)
	await _shot(out, "ui_bench")
	main._pause.open_menu()
	main._pause._sound.toggle()
	await _shot(out, "ui_pause")
	quit()
