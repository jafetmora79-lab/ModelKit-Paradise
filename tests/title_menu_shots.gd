extends SceneTree
## Windowed screenshot + frame time of the title screen (needs a GPU):
##   godot --path . --resolution 1280x720 -s tests/title_menu_shots.gd -- C:/out/title_720.png
func _initialize() -> void:
	_run()


func _run() -> void:
	var out := "title.png"
	for a in OS.get_cmdline_user_args():
		out = a
	var eco := Economy.new()
	eco.save()
	var t := TitleScreen.make(eco)
	root.add_child(t)
	for i in 30:
		await process_frame
	var n := 180
	var t0 := Time.get_ticks_usec()
	for i in n:
		await process_frame
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0 / n
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(out)
	print("SHOT ", out, " size ", root.size, " avg frame ms ", snappedf(ms, 0.01), " renderer ", RenderingServer.get_current_rendering_method())
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Economy.SAVE_PATH))
	quit()
