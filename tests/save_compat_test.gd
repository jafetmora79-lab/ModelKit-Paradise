extends SceneTree
## Existing saves still load (run on a COPY of real saves in the isolated user dir):
##   copy save.json collection.json build_*.json into %APPDATA%\ModelKitParadise_IntegrationReview, then
##   godot --headless --path . -s tests/save_compat_test.gd
var fails := 0
var main: Node


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func wait(s: float) -> void:
	await create_timer(s).timeout


func _initialize() -> void:
	_run()


func _run() -> void:
	create_timer(200.0).timeout.connect(func():
		print("TIMEOUT")
		quit(2))
	check(Economy.has_save(), "a save.json exists in the isolated folder")
	var eco := Economy.new()
	eco.load_save()
	print("INFO money ", eco.money, " followers ", eco.followers, " kits_built ", eco.kits_built, " owned ", eco.owned)
	var money := eco.money
	var owned := eco.owned.duplicate()
	var col := Collection.open(eco)
	print("INFO collection models ", col.models.size(), " active ", col.active_kit)
	var dir := DirAccess.open("user://")
	var builds: Array = []
	for f in dir.get_files():
		if f.begins_with("build_") and f.ends_with(".json"):
			builds.append(f.trim_prefix("build_").trim_suffix(".json"))
	check(builds.size() > 0, "unfinished builds found: %s" % str(builds))
	root.set_meta("title_seen", true)
	for id in builds:
		KitDefs.selected = id
		var legacy := KitDefs.uses_legacy(id)
		main = load("res://scenes/main.tscn").instantiate()
		root.add_child(main)
		await wait(1.0)
		var wb: Workbench = main.wf
		check(wb != null and main.kit != null and main.kit.parts.size() > 0, "%s: build loads (%d parts, legacy fallback %s, finish '%s')" % [id, main.kit.parts.size(), str(legacy), wb.finish])
		main.queue_free()
		await wait(0.5)
	var eco2 := Economy.new()
	eco2.load_save()
	check(eco2.money == money and eco2.owned == owned, "money and owned kits unchanged after loading every build")
	print("FAILS ", fails)
	quit(1 if fails > 0 else 0)
