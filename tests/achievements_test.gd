extends SceneTree
## Achievements: awarded once, survive a reload, no back pay for old saves, none in Sandbox. Isolated save folder only.
##   godot --headless --path . -s tests/achievements_test.gd
var ok := true


func _initialize() -> void:
	_run()


func check(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	ok = ok and cond


func fresh() -> Array:
	Economy.new().reset_all()
	var eco := Economy.new()
	return [eco, Collection.open(eco)]


func _run() -> void:
	await process_frame
	var ids := Achievements.LIST.map(func(a): return a[0])
	check(ids.size() == ids.filter(func(i): return ids.count(i) == 1).size(), "ids are unique")
	check(Achievements.HUMANOIDS.size() + Achievements.DINOSAURS.size() + Achievements.animals().size() + Achievements.MYTHIC.size() == KitDefs.IDS.size()
		and (Achievements.HUMANOIDS + Achievements.DINOSAURS).all(func(k): return KitDefs.IDS.has(k)), "families cover the kits")
	var p := fresh()
	var eco: Economy = p[0]
	var col: Collection = p[1]
	check(Achievements.tick(col, eco).is_empty() and Achievements.earned(col).is_empty(), "nothing earned on a new save")
	col.add_model("wolf", "prepainted", "storage")
	var money := eco.money
	var msgs := Achievements.tick(col, eco)
	check(msgs.size() == 1 and eco.money == money + 20, "first build: %s" % str(msgs))
	for i in 3:
		Achievements.tick(col, eco)
	eco.save()
	eco = Economy.new()
	eco.load_save()
	col = Collection.open(eco)
	Achievements.tick(col, eco)
	check(eco.money == money + 20 and Achievements.earned(col).has("first_build"), "awarded once, kept after reload")
	for k in Achievements.DINOSAURS:
		col.add_model(k, "prepainted", "storage")
	Achievements.tick(col, eco)
	check(Achievements.earned(col).has("dinosaurs") and Achievements.earned(col).has("family_first") and not Achievements.earned(col).has("animals"), "family completion")

	p = fresh()                                     # an established save from before this feature
	eco = p[0]
	col = p[1]
	col.add_model("wolf", "prepainted", "storage")
	eco.followers = 120
	money = eco.money
	msgs = Achievements.tick(col, eco)
	check(eco.money == money and eco.followers == 120 and Achievements.earned(col).has("followers_100") and msgs.size() == 1, "old progress recorded without back pay: %s" % str(msgs))

	Profile.mode = Profile.SANDBOX
	p = fresh()
	p[1].add_model("wolf", "prepainted", "storage")
	check(Achievements.tick(p[1], p[0]).is_empty() and Achievements.earned(p[1]).is_empty(), "none in Sandbox")
	Profile.mode = Profile.CAREER
	print("ACHIEVEMENTS " + ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
