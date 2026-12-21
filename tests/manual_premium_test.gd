extends SceneTree
## Illustrated manual (headless):  godot --headless --path . -s tests/manual_premium_test.gd -- wolf
## Pages load one by one, every step page matches the kit, links resolve, navigation and zoom work, browsing never changes the
## build, the classic booklet stays available, and the route follows the chosen way of building.
var ok := true


func check(cond: bool, what: String) -> void:
	if not cond:
		ok = false
		printerr("FAIL: " + what)


func wait(s: float) -> void:
	await create_timer(s).timeout


func _initialize() -> void:
	_run()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var id: String = args[0] if args.size() > 0 else "wolf"
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_%s.json" % id))
	await process_frame
	KitDefs.selected = id
	var m: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	await wait(2.5)
	var wb: Workbench = m.wf
	var man: Manual = wb.manual
	check(not man.premium.is_empty(), "premium manifest loaded for %s" % id)
	wb.choose_finish("prepainted")
	wb.take_lid()
	wb.take_manual()
	check(man.premium_on(), "illustrated booklet active (pre-painted)")
	var kit: Kit = wb.kit
	# pages: every file loads, ids unique, every link resolves, every step page matches a module
	var ids := {}
	var files := 0
	var total_bytes := 0
	for pg in man.pages:
		check(not ids.has(pg["id"]), "unique page id " + String(pg["id"]))
		ids[pg["id"]] = true
		var b := FileAccess.get_file_as_bytes("res://assets/manuals/%s/%s" % [id, pg["file"]])
		total_bytes += b.size()
		var img := Image.new()
		check(not b.is_empty() and img.load_webp_from_buffer(b) == OK and img.get_width() >= 1000, "page loads " + String(pg["file"]))
		files += 1
	for pg in man.pages:
		for l in pg["links"]:
			check(ids.has(l["page"]), "link target exists " + String(l["page"]))
		if pg["t"] == "step":
			check(kit.steps()[int(pg["i"])].name == pg["module"], "step page module " + String(pg["module"]))
	var seen := {}
	for pg in man.pages:
		if pg["t"] == "step":
			for k in pg["parts"]:
				seen[k] = true
	check(seen.size() == kit.parts.size(), "every part is on a step page (%d of %d)" % [seen.size(), kit.parts.size()])
	# open: lands on the page of the current step; browsing elsewhere is remembered and changes nothing in the build
	wb.read_book()
	await wait(0.5)
	check(man.visible and man.index == man.current_page(), "opens at the current step page (%d vs %d)" % [man.index, man.current_page()])
	var placed_before := kit.placed_count()
	var gates_before := kit.cut.values().filter(func(v): return v).size()
	for i in man.pages.size():
		man.goto_page(i)
		await wait(0.03)
	man.goto_page(2)
	man.turn(1)
	man.turn(-1)
	check(man.index == 2, "browse with next / previous")
	man.goto_kind("inventory")
	check(String(man.pages[man.index]["kind"]) == "inventory", "index chip opens the part index")
	man.goto_step(kit.steps().size() - 1)
	check(man.pages[man.index]["t"] == "step" and int(man.pages[man.index]["i"]) == kit.steps().size() - 1, "step chip opens its page")
	check(kit.placed_count() == placed_before and kit.cut.values().filter(func(v): return v).size() == gates_before, "browsing does not change the build")
	# a part tile on the index opens the page where the part is installed
	man.goto_kind("inventory")
	var linked := man.pages[man.index]["links"] as Array
	check(linked.size() > 0, "inventory has clickable parts")
	# zoom and pan
	var pm: ManualPremium = man._pm
	pm.zoom_by(2.0)
	check(pm.zoom() > 1.9, "zoom in")
	pm.pan_by(Vector2(0.3, 0.0))
	pm.zoom_by(10.0)
	check(is_equal_approx(pm.zoom(), ManualPremium.ZOOM_MAX), "zoom is limited")
	man.zoom_fit()
	check(is_equal_approx(pm.zoom(), 1.0), "fit")
	# the booklet remembers where the reader is
	man.goto_page(3)
	man.close_book()
	wb.read_book()
	check(man.index == 3, "reopens at the page the reader left (%d)" % man.index)
	man.goto_page(man.current_page())
	man.close_book()
	# classic fallback
	man.toggle_classic()
	check(not man.premium_on() and man.pages.size() > 3, "classic booklet available (%d pages)" % man.pages.size())
	man.toggle_classic()
	check(man.premium_on(), "illustrated booklet comes back")
	# paint it myself: the booklet follows the route
	wb.choose_finish("unpainted")
	await wait(0.4)
	var route_ok := man.premium_on()
	check(route_ok, "illustrated booklet for paint it myself")
	if route_ok:
		var kinds := man.pages.map(func(p): return p["kind"])
		var studio_kit: bool = wb.studio != null
		check(kinds.has("station") == studio_kit and kinds.has("paint") == (not studio_kit), "paint route pages match the game (booth %s)" % studio_kit)
	print("MANUAL %s pages=%d bytes=%d %s" % [id, man.pages.size(), total_bytes, "PASS" if ok else "FAIL"])
	quit(0 if ok else 1)
