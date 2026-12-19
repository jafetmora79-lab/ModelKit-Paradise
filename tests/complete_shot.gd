extends SceneTree
## One screenshot of the completion card (needs a window): godot --path <copy> -s tests/complete_shot.gd -- <out.png>
func _initialize() -> void:
	_run()


func _run() -> void:
	var def: Dictionary = KitDefs.get_def("wolf")
	var q := {"rating": "A", "score": 88, "cutting": 91, "perfect": 14, "good": 6, "corrected": 2, "rough": 1, "residue": 0, "close": 3, "damage": 0, "blemish": 0}
	var s := CompleteScreen.make(def, 68, 1260, q, [["Customize and paint", func(): pass], ["Photography mode", func(): pass], ["Display it in the cabinet", func(): pass], ["Continue at the bench", func(): pass]])
	var bg := ColorRect.new()
	bg.color = Color(0.2, 0.22, 0.27)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	root.add_child(s)
	await create_timer(1.5).timeout
	root.get_viewport().get_texture().get_image().save_png(OS.get_cmdline_user_args()[0])
	quit()
