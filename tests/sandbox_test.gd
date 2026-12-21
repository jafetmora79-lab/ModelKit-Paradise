extends SceneTree
## Game modes and save profiles. Needs an isolated save folder (it erases both games).
##   godot --headless --path . -s tests/sandbox_test.gd
var ok := true


func _initialize() -> void:
	_run()


func check(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	ok = ok and cond


func files(mode: String) -> Dictionary:           # the other game's files, byte for byte
	var out := {}
	for f in ["save.json", "collection.json"] + KitDefs.IDS.map(func(i): return "build_%s.json" % i):
		var p: String = Profile.path(f, mode)
		if FileAccess.file_exists(p):
			out[f] = FileAccess.get_file_as_string(p)
	return out


func boot(id: String) -> Node:
	KitDefs.selected = id
	var m: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	for i in 4000:
		if m.get("wf") != null and m.wf.box != null and m.hub != null and not FrameBudget.loading:
			break
		await process_frame
	await create_timer(0.6).timeout
	return m


func _run() -> void:
	await process_frame
	root.set_meta("title_seen", true)
	for mode in [Profile.CAREER, Profile.SANDBOX]:
		Profile.mode = mode
		Economy.new().reset_all()
	Profile.mode = Profile.CAREER
	# an established Career game: money, a second kit, an unfinished build
	var eco := Economy.new()
	eco.money = 777
	eco.followers = 12
	eco.owned = ["wolf", "rhino"]
	eco.save()
	var col := Collection.open(eco)
	col.save()
	var m: Node = await boot("wolf")
	m.wf.choose_finish("prepainted")
	m.wf.take_lid()
	m.wf.save()
	col = m.col
	col.save()
	m.free()
	var career := files(Profile.CAREER)
	check(career.has("save.json") and career.has("build_wolf.json"), "Career save written at the old location")
	check(not Profile.has_save(Profile.SANDBOX), "no Sandbox save yet")

	Profile.mode = Profile.SANDBOX
	var sb := Economy.new()
	sb.load_save()
	sb.save()
	check(KitDefs.IDS.all(func(i): return sb.has_kit(i)), "every kit is available")
	var had := sb.money
	check(sb.afford(100000) and sb.meets(100000) and sb.money == had, "no prices, no follower gates, no fake balance")
	var sc := Collection.open(sb)
	check(PaintShop.PAINTS.keys().all(func(p): return sc.paints.has(p)), "every paint")
	check(PaintShop.TOOLS.keys().all(func(t): return sc.tools.has(t)) and Supplies.ITEMS.keys().all(func(t): return Supplies.owns(sc, t)), "every tool and supply")
	check(KitDefs.IDS.all(func(i): return sc.can_start(i) == ""), "any kit can go to the bench without buying a box")
	check(Commissions.tick(sc, sb).is_empty() and Progress.tick(sc, sb).is_empty(), "no commissions, no economy notices")

	for id in ["ironcrest", "wolf"]:
		m = await boot(id)
		check(m.wf.lid_on, "%s: a fresh Sandbox box, not the Career build" % id)
		m.wf.choose_finish("prepainted")
		m.wf.take_lid()
		m.wf.save()
		check(FileAccess.file_exists(Profile.build(id)) and Profile.build(id).begins_with("user://sandbox/"), "%s: unfinished project saved in Sandbox" % id)
		m.free()
		m = await boot(id)
		check(not m.wf.lid_on, "%s: Sandbox project reloads" % id)
		# streaming pays nothing here
		var money: int = m.economy.money
		m.stream.start(id, 30, 8, 0, [])
		m.stream.on_join("a|b")
		m.stream.on_step("1")
		check(m.economy.money == money and m.economy.followers == 0, "%s: streaming earns nothing in Sandbox" % id)
		m.stream.end()
		m.free()
	# a second copy after finishing
	sc = Collection.open(sb)
	var f := FileAccess.open(Profile.build("wolf"), FileAccess.WRITE)
	f.store_string(JSON.stringify({"v": 3, "kit_id": "wolf", "done": true, "celebrated": true, "finish": "prepainted"}))
	f.close()
	sc.register_build("wolf", "prepainted", false)
	check(sc.start("wolf") == "" and not FileAccess.file_exists(Profile.build("wolf")) and sc.models.size() == 1, "duplicate builds keep the finished model")
	check(files(Profile.CAREER) == career, "Career files untouched by all of it")

	Profile.mode = Profile.CAREER
	eco = Economy.new()
	eco.load_save()
	check(eco.money == 777 and eco.followers == 12 and eco.owned == ["wolf", "rhino"] and not eco.has_kit("lion"), "Career progress as it was")
	var sandbox := files(Profile.SANDBOX)
	eco.reset_all()
	check(files(Profile.SANDBOX) == sandbox and not Profile.has_save(Profile.CAREER), "erasing Career leaves Sandbox alone")
	print("SANDBOX " + ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
