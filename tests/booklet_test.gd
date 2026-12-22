extends SceneTree
## Illustrated booklets (headless):  godot --headless --path . -s tests/booklet_test.gd -- rex lion eclipse     (no kit: all 20)
## Per kit: the booklet matches the kit as built (part numbers, modules), every page of pages.zip loads, links resolve, it opens at
## the step being built, turning / zoom / part clicks work, reading changes nothing in the build, and a mismatch falls back.
var ok := true


func check(cond: bool, what: String) -> void:
	if not cond:
		ok = false
		printerr("FAIL: " + what)


func _initialize() -> void:
	_run()


func _kit(id: String) -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_%s.json" % id))
	KitDefs.selected = id
	root.set_meta("title_seen", true)
	var m: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	await create_timer(2.5).timeout
	var wb: Workbench = m.wf
	var b := wb.booklet
	check(b.usable(), "%s: booklet usable (%s)" % [id, b.problem])
	if not b.usable():
		m.queue_free()
		await process_frame
		return
	wb.choose_finish("prepainted")
	wb.take_lid()
	wb.take_manual()
	# every page loads from the archive, links point at real pages
	var n := int(b.meta["pages"])
	var rd = b.reader if b.reader != null else null
	b.open_book(1)
	rd = b.reader
	check(b.is_open() and rd.pages[0].texture != null, "%s: cover shows" % id)
	for p in range(1, n + 1):
		var t = rd._texture(b.paths[p - 1])
		check(t != null and t.get_width() > 500, "%s: page %d loads" % [id, p])
	for pg in b.links:
		for l in b.links[pg]:
			check(int(l[5]) >= 0 and int(l[5]) <= n, "%s: link target on page %s" % [id, pg])
	b.close_book()
	# opens at the step being built; reading does not touch the build
	var placed := wb.kit.placed_count()
	var cut_before := wb.kit.cut.values().filter(func(v): return v).size()
	wb.read_book()
	await process_frame
	check(b.is_open(), "%s: M opens the booklet" % id)
	check(b.page == (b.page_of_step(0) if b.page_of_step(0) % 2 == 0 else b.page_of_step(0) - 1) or b.page == b.page_of_step(0), "%s: opens at step 1 page %d (on %d)" % [id, b.page_of_step(0), b.page])
	rd.go(rd.page + 2)
	rd._zoom(2.0, rd.size * 0.5)
	check(rd.zoom > 1.9, "%s: zoom" % id)
	rd._action("Fit")
	rd._action("Index")
	check(rd.page == 2, "%s: Index goes to the part index" % id)
	var someone: String = String(wb.def["numbers"][wb.kit.parts.keys()[0]])
	wb._locate_part(someone)
	wb._locate_part("Z99")
	check(wb.kit.placed_count() == placed and wb.kit.cut.values().filter(func(v): return v).size() == cut_before, "%s: reading changes nothing" % id)
	var key := wb.input(InputEventKey.new())
	check(key, "%s: bench input is swallowed while reading" % id)
	rd._action("Close")
	check(not b.is_open(), "%s: closed" % id)
	# a booklet that no longer matches the kit is not shown
	var other: Dictionary = wb.def.duplicate(true)
	other["numbers"][wb.kit.parts.keys()[0]] = "Z98"
	check(b.setup(wb.kit, other) != "", "%s: other part numbers fall back to the classic booklet" % id)
	check(b.setup(wb.kit, wb.def) == "", "%s: matches again with the real numbers" % id)
	m.queue_free()
	await process_frame
	print("BOOKLET %s pages=%d" % [id, n])


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var ids: Array = args if args.size() > 0 else KitDefs.IDS
	for id in ids:
		await _kit(String(id))
	print("BOOKLETS ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
