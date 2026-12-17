extends SceneTree
## UI design system: theme, HUD, title screen, shop, pause menu (open pauses the tree, Esc closes), rank table.
##   godot --headless --path . -s tests/ui_test.gd
var ok := true


func check(c: bool, what: String) -> void:
	print(("ok   " if c else "FAIL ") + what)
	if not c:
		ok = false


func _initialize() -> void:
	_run()


func _run() -> void:
	var t := UiStyle.make_theme()
	check(t.has_stylebox("hover", "Button") and t.has_stylebox("disabled", "Button") and t.has_stylebox("pressed", "KitCard"), "theme has hover/pressed/disabled button states and card variations")
	check(UiStyle.icon("coin").get_width() == 20, "procedural icons")
	var eco := Economy.new()
	check(eco.rank_name() == "Beginner", "rank starts at Beginner")
	eco.kits_built = 10
	check(eco.rank_name() == "Experienced Builder" and eco.reputation() == 100, "rank follows reputation (%s)" % eco.rank_name())
	var hud := PlayerHud.make("Wolf Mech")
	root.add_child(hud)
	hud.update(eco, 5, 27)
	check(hud._money.text == "$100" and hud._count.text == "5 / 27 parts", "HUD shows money and progress")
	var title := TitleScreen.make(eco)
	root.add_child(title)
	await process_frame
	check(title._root.get_child_count() >= 3, "title screen builds")
	title.queue_free()
	var pm := PauseMenu.make()
	root.add_child(pm)
	await process_frame
	pm.open_menu()
	check(pm.open and paused, "pause menu pauses the game")
	var ev := InputEventKey.new()
	ev.keycode = KEY_ESCAPE
	ev.pressed = true
	pm._input(ev)
	check(not pm.open and not paused, "Esc closes it and unpauses")
	# the shop and the bench with the real scene
	root.set_meta("title_seen", true)
	KitDefs.selected = ""
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(0.6).timeout
	check(main._menu_grid != null and main._menu_grid.get_child_count() == KitDefs.IDS.size(), "shop shows %d kit cards" % KitDefs.IDS.size())
	var variations := {}
	for c in main._menu_grid.get_children():
		variations[(c as Button).theme_type_variation] = true
	check(variations.has("KitCardOwned"), "owned kits use the owned card style (%s)" % str(variations.keys()))
	main.queue_free()
	await process_frame
	KitDefs.selected = "wolf"
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_wolf.json"))
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(1.0).timeout
	check(main._player_hud != null and main._pause != null, "bench has the HUD and the pause menu")
	check(main.wf.pause_requested.get_connections().size() >= 1, "Esc on the bare bench is wired to the pause menu")
	print("PASS" if ok else "FAILED")
	quit()
