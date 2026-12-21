extends SceneTree
## Save protection. Destroys and damages saves on purpose: run only with an isolated save folder.
##   godot --headless --path . -s tests/save_recovery_test.gd
var ok := true


func _initialize() -> void:
	_run()


func check(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	ok = ok and cond


func damage(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func aside(path: String) -> int:
	return Array(DirAccess.get_files_at(path.get_base_dir())).filter(func(n): return n.begins_with(path.get_file() + ".corrupt-")).size()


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
	for mode in [Profile.SANDBOX, Profile.CAREER]:
		Profile.mode = mode
		Economy.new().reset_all()

	var p := "user://unit.json"
	SafeSave.remove(p)
	check(SafeSave.read(p).is_empty() and not SafeSave.exists(p), "nothing saved yet")
	SafeSave.write(p, {"n": 1})
	SafeSave.write(p, {"n": 2})
	check(int(SafeSave.read(p)["n"]) == 2 and FileAccess.file_exists(p + ".bak"), "previous good save kept as .bak")
	var had := aside(p)
	damage(p, "{\"n\": 3, \"trunc")
	check(int(SafeSave.read(p)["n"]) == 1 and aside(p) == had + 1, "truncated file: set aside, previous one used")
	damage(p + ".tmp", "{\"n\": 4}")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	check(int(SafeSave.read(p)["n"]) == 4, "stopped between the two renames: the new save is used")
	damage(p, "")
	damage(p + ".tmp", "{\"n\":")
	SafeSave.remove(p + ".none")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(p + ".bak"))
	had = aside(p)
	await create_timer(1.1).timeout
	check(SafeSave.read(p).is_empty() and aside(p) >= had + 1, "nothing readable: the damaged file is kept, not overwritten")
	SafeSave.write(p, {"n": 5})
	SafeSave.write(p, {"n": 6})
	SafeSave.remove(p)
	check(not SafeSave.exists(p), "a deliberate delete takes the backups with it")

	# a damaged progress file does not erase progress
	var eco := Economy.new()
	eco.money = 640
	eco.owned = ["wolf", "rhino"]
	eco.save()
	eco.money = 650
	eco.save()
	damage(Profile.path("save.json"), "\u0001garbage")
	eco = Economy.new()
	eco.load_save()
	check(eco.money == 640 and eco.has_kit("rhino"), "economy: recovered from backup")
	check(not SafeSave.notes.is_empty(), "and the player is told: %s" % str(SafeSave.notes))
	damage(Profile.path("save.json"), "{\"unrelated\": 1}")
	eco = Economy.new()
	eco.load_save()
	check(eco.money == 650 or eco.money == 640, "a file without the expected fields is rejected")
	var col := Collection.open(eco)
	col.add_model("wolf", "prepainted", "storage")
	col.save()
	col.add_model("rhino", "prepainted", "storage")
	col.save()
	damage(Profile.path("collection.json"), "{\"models\": [")
	col = Collection.open(eco)
	check(col.models.size() == 1, "collection: recovered, not emptied (%d)" % col.models.size())
	check(not Profile.has_save(Profile.SANDBOX), "none of this reached Sandbox")

	# streaming, then the game closes
	Economy.new().reset_all()
	var m: Node = await boot("wolf")
	m.wf.choose_finish("prepainted")
	m.wf.take_lid()
	m.wf.stream_start()
	m.stream.on_join("a|b")
	var money: int = m.economy.money
	m.save_all()
	m.free()
	m = await boot("wolf")
	check(m.stream.is_live() and m.stream.is_paused() and m.economy.money == money, "restart during a stream: paused, money as it was")
	m.stream.resume()
	m.stream.on_join("a|b")
	check(m.economy.money == money, "the same join is not paid again")
	m.stream.end()

	# the game closes right as the model is finished
	m.stream.reset_session()
	m.wf.done = true
	m.wf._celebrated = true
	money = m.economy.money
	m.wf._stream_finish()
	var paid: int = m.economy.money
	check(paid > money, "finishing without a stream pays once ($%d)" % (paid - money))
	m.free()                                  # no close notification: as abrupt as it gets
	m = await boot("wolf")
	m.wf._stream_finish()
	var other := 20 if Achievements.earned(m.col).has("first_build") else 0      # the one-time First Build reward may land here
	check(m.economy.money == paid + other and m.wf._offline_pay > 0, "and not again after a restart")

	# interrupted build file
	var build := Profile.build("wolf")
	m.wf.save()
	m.wf.save()
	m.free()
	damage(build, "{\"v\": 3, \"kit_id\": \"wo")
	m = await boot("wolf")
	check(not m.wf.lid_on, "damaged build file: the previous save of the build is used")
	m.free()
	print("SAVE RECOVERY " + ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
