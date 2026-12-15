extends SceneTree
## xvfb-run godot --rendering-method gl_compatibility --resolution 1100x700 --path . -s tests/studio_test.gd -- <outprefix>
var main: Node
func _initialize() -> void:
	KitDefs.selected = "rhino"
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred(OS.get_cmdline_user_args())

func _run(a: PackedStringArray) -> void:
	for i in 30: await process_frame
	var kit: Kit = main.get("kit")
	kit.auto_place_all()
	for i in 200: await process_frame
	print("complete ", kit.is_complete())
	kit.set_paint_enabled(true)
	kit.debug_finish_coat()
	for i in 20: await process_frame
	var st: Studio = main.get("studio")
	main.economy.followers = 30
	st.open(true)
	st._set_backdrop(2)
	st._set_filter(1)
	for i in 90: await process_frame
	root.get_viewport().get_texture().get_image().save_png(a[0] + "_studio.png")
	st._shoot()
	for i in 20: await process_frame
	root.get_viewport().get_texture().get_image().save_png(a[0] + "_result.png")
	st._post()
	for i in 40: await process_frame
	root.get_viewport().get_texture().get_image().save_png(a[0] + "_feed.png")
	print("posts ", main.economy.posts.size(), " ", main.economy.posts[0].get("stars"))
	quit()
