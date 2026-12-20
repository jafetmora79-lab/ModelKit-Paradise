extends SceneTree
## Organizer check with an isolated save (run with APPDATA pointing at an empty folder, windowed for the screenshot):
##   godot --path . --rendering-method gl_compatibility --resolution 1280x720 -s tests/organizer_check.gd -- <out.png>
## 1) no tools owned -> nothing stored on the organizer  2) all tools owned -> everything stored, clippers away/back  3) screenshot of the fully stocked organizer
var fails := 0
func check(c: bool, what: String) -> void:
	print(("ok   " if c else "FAIL ") + what)
	if not c: fails += 1
func stored(hub) -> Array:
	var out := []
	var r = hub.get("_stations")["organizer"]._root
	if r != null:
		for ch in r.get_children():
			if String(ch.name).begins_with("Stored_"): out.append(String(ch.name))
	return out
func _initialize() -> void:
	_run()
func _run() -> void:
	await process_frame
	KitDefs.selected = "wolf"
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(1.2).timeout
	var hub = main.hub
	var st = hub._stations["organizer"]
	hub.col.tools.clear(); hub.nippers_away = false
	st.lay_out_tools()
	check(stored(hub).is_empty(), "unowned tools stay hidden (nothing stored: %s)" % [stored(hub)])
	for id in PaintShop.TOOLS: hub.col.tools.append(id)
	hub.nippers_away = false
	st.lay_out_tools()
	var s1 := stored(hub)
	check(s1.size() == 4 and not s1.has("Stored_nippers"), "all 4 shop tools stored, working clippers in hand (%s)" % [s1])
	hub.nippers_away = true
	st.lay_out_tools()
	check(stored(hub).has("Stored_nippers"), "clippers put away appear in their compartment")
	hub.nippers_away = false
	st.lay_out_tools()
	check(not stored(hub).has("Stored_nippers"), "clippers retrieved leave the compartment")
	hub.nippers_away = true
	st.lay_out_tools()
	hub.go("organizer")
	await create_timer(2.0).timeout
	var img := root.get_viewport().get_texture().get_image()
	var a := OS.get_cmdline_user_args()
	if a.size() > 0: img.save_png(a[0])
	var a2 := OS.get_cmdline_user_args()
	if a2.size() > 1:          # shop thumbnails: the computer's "Tools and paints" app, Sanding category
		hub.go("computer", "supply")
		await create_timer(1.5).timeout
		root.get_viewport().get_texture().get_image().save_png(a2[1])
	print("ORGANIZER_DONE fails=", fails)
	quit(1 if fails > 0 else 0)
