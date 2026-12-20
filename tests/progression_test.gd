extends SceneTree
## Commissions, community, supplies and milestones, plus: no app is wider than the screen at common window sizes.
##   godot --headless --path . -s tests/progression_test.gd

var ok := true
var main: Node
var saved := {}


func check(c: bool, what: String) -> void:
	print(("ok   " if c else "FAIL ") + what)
	ok = ok and c


func wait(s: float) -> void:
	await create_timer(s).timeout


func _initialize() -> void:
	_run()


func _files() -> Array:
	var out := ["user://save.json", Collection.PATH]
	for id in KitDefs.IDS:
		out.append("user://build_%s.json" % id)
	return out


## Controls of the open page that reach past either side of the screen.
func overflow(os: HobbyOs, n: Node, out: Array) -> void:
	for c in n.get_children():
		if c is Control and (c as Control).is_visible_in_tree():
			var r := (c as Control).get_global_rect()
			if r.end.x > os.size.x + 1.0 or r.position.x < -1.0:
				out.append("%s %s %s" % [c.get_class(), c.name, r])
				continue
		overflow(os, c, out)


func _run() -> void:
	await process_frame
	for p in _files():
		if FileAccess.file_exists(p):
			saved[p] = FileAccess.get_file_as_string(p)
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	KitDefs.selected = "wolf"
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await wait(1.0)
	var hub = main.hub
	var col: Collection = main.col
	var eco: Economy = main.economy
	hub.show_room()
	await wait(0.3)

	# ---- offers
	Commissions.tick(col, eco)
	var j := col.jobs
	check((j["offers"] as Array).size() == 2, "two requests wait on the first visit")
	var first: Dictionary = j["offers"][0]
	check(first["kit"] == "wolf" and first["grade"] == 1 and first["colour"] == "", "the first order is a plain wolf, $%d" % first["pay"])
	check(first["pay"] > StationComputer.price_of("wolf"), "it pays more than the box costs")
	for n in 200:
		var o := Commissions.make(col, eco, n)
		if not Commissions.KITS.has(o["kit"]) or (eco.followers == 0 and o["kit"] != "wolf"):
			check(false, "offer %d asks for a locked kit %s" % [n, o["kit"]])
			break
	check(Commissions.accept(col, first["id"]) == "", "accepted")
	var order: Dictionary = j["active"][0]
	check(Commissions.deliver(col, eco, order["id"], "nope") != "", "nothing to ship yet")

	# ---- ship a model: it leaves, pays once, and cannot come back
	var m := col.add_model("wolf", "prepainted", "storage")
	col.builds["wolf"] = m["uid"]
	var money := eco.money
	var rep := eco.reputation()
	check(Commissions.deliver(col, eco, order["id"], m["uid"]) == "", "shipped")
	check(eco.money == money + int(order["pay"]) and eco.reputation() > rep, "paid and reputation earned")
	check(col.models.is_empty() and col.model(m["uid"])["loc"] == "shipped", "the model left the collection")
	check(not col.move(m["uid"], "storage") and not col.move(m["uid"], "cabinet", "A1"), "it cannot be moved back")
	check(col.register_build("wolf", "prepainted", false)["uid"] == m["uid"] and col.models.is_empty(), "the old build is not counted twice")
	check(Commissions.deliver(col, eco, order["id"], m["uid"]) != "", "an order pays only once")
	var again := Collection.open(eco)
	check(again.models.is_empty() and again.shipped.size() == 1 and (again.jobs["done"] as Array).size() == 1, "delivery survives a reload")

	# ---- requirements and tools
	var hard := {"kit": "wolf", "grade": 3, "colour": "red", "topcoat": "matte", "photo": true, "base": true}
	var w := col.add_model("wolf", "prepainted", "storage")
	check(Supplies.grade(w) == 1 and not Commissions.meets(col, hard, w), "a basic build does not fill a showcase order")
	eco.money = 2000
	check(Supplies.sand(col, w["uid"]) != "", "no sanding without sheets")
	for id in ["spare_nippers", "sanding_sticks", "topcoat_matte", "display_base", "diffuser", "tweezers"]:
		check(Supplies.buy(col, eco, id) == "", "bought " + id)
	check(Supplies.buy(col, eco, "diffuser") != "", "permanent items are bought once")
	check(Supplies.grade(w) == 1, "better nippers do not change an already built model")
	check(Supplies.sand(col, w["uid"]) == "" and Supplies.count(col, "sanding_sticks") == 4, "sanding uses a sheet")
	check(Supplies.grade(w) == 2 and Supplies.sand(col, w["uid"]) != "", "sanded once: Clean")
	var w2 := col.register_build("rhino", "prepainted", false)
	check(Supplies.grade(w2) == 2, "a model built with precision nippers starts Clean")
	w["cut"] = 2
	for i in StationComputer.pieces("wolf"):
		w["colors"]["p%d" % i] = "red"
	Supplies.topcoat(col, w["uid"], "matte")
	col.add_photo({"model": w["uid"], "kit": "wolf", "stars": 3})
	check(Commissions.meets(col, hard, w), "with tools, paint, topcoat, photo and base it does: %s" % str(Commissions.checklist(col, hard, w)))

	# ---- deadlines and refills
	Commissions.accept(col, col.jobs["offers"][0]["id"])
	col.clock += 6.0 * Commissions.DAY
	var said := Commissions.tick(col, eco)
	check((col.jobs["active"] as Array).is_empty() and said.size() >= 1, "late orders lapse: %s" % str(said))
	check((col.jobs["offers"] as Array).size() == Commissions.max_offers(eco), "offers are refilled, never past the limit")

	# ---- photographs
	col.photos.clear()
	var shot := {"model": w["uid"], "kit": "wolf", "stars": 4, "score": 80, "breakdown": [], "backdrop": 0, "angle": 0, "thumb": "", "painted": true, "sig": "a"}
	var built := eco.kits_built
	col.upload(col.add_photo(shot)["id"], eco)
	var p1: Dictionary = eco.posts[0]
	check(p1["follow_final"] > 0 and eco.kits_built == built + 1, "a first photograph earns")
	check((p1["comments"] as Array).any(func(c): return String(c["text"]).contains("Wolf")), "comments talk about the model")
	col.upload(col.add_photo(shot)["id"], eco)
	check(eco.posts[0]["follow_final"] == 0 and eco.posts[0]["money_final"] == 0, "the same shot earns nothing")
	col.photos.clear()
	col.upload(col.add_photo(shot)["id"], eco)
	check(eco.posts[0]["money_final"] == 0, "still nothing after the gallery was emptied")
	for i in 8:
		shot["sig"] = "b%d" % i
		col.upload(col.add_photo(shot)["id"], eco)
	check(eco.posts[0]["money_final"] == 0 and eco.kits_built == built + 1, "one model cannot be farmed with new angles")

	# ---- the community moves on with the clock
	var a := Community.posts(1000.0)
	var b := Community.posts(1000.0 + 2.0 * Commissions.DAY)
	check(a == Community.posts(1000.0) and a.size() >= 4, "same time, same posts")
	check(b[0]["key"] != a[0]["key"] and b.size() == Community.KEEP, "days later there are new posts")
	check(b.all(func(p): return p["stamp"] <= 1000.0 + 2.0 * Commissions.DAY and Community.MEMBERS.has(p["who"])), "from the regulars, not from the future")

	# ---- milestones
	col.social.erase("milestone")
	eco.followers = 0
	check(Progress.tick(col, eco).is_empty(), "nothing at zero")
	eco.followers = 45
	var got := Progress.tick(col, eco)
	check(got.size() >= 2 and Progress.tick(col, eco).is_empty(), "milestones are told once: %s" % str(got))
	check(Progress.next(eco).contains("more followers"), Progress.next(eco))
	check(Progress.goal(col, eco) != "", Progress.goal(col, eco))

	# ---- every app fits the screen at common window sizes
	col.social["shots"] = {}
	Commissions.accept(col, col.jobs["offers"][0]["id"])
	hub.refresh_world()
	var was := root.size
	for size in [Vector2i(800, 600), Vector2i(1024, 768), Vector2i(1280, 720), Vector2i(1920, 1080)]:
		root.size = size
		hub.show_room()
		await wait(0.3)
		hub.go("computer")
		await wait(1.3)
		var pc: StationComputer = hub.station
		var os: HobbyOs = pc.os
		for big in [1.0, 1.35]:
			pc.set_text_scale(big)
			await wait(0.1)
			var bad := []
			var pages := [["", ""], ["market", ""], ["supply", ""], ["modelgram", "feed"], ["modelgram", "explore"], ["modelgram", "profile"],
				["modelgram", "create"], ["collection", "Completed models"], ["collection", "Display cabinet"], ["commissions", "Requests"],
				["commissions", "Open orders"], ["settings", ""]]
			for pg in pages:
				if pg[0] == "modelgram":
					os.apps["modelgram"].page = pg[1]
				elif pg[1] != "":
					os.apps[pg[0]].tab = pg[1]
				os.open(pg[0])
				await process_frame
				await process_frame
				var found := []
				overflow(os, os, found)
				if not found.is_empty():
					bad.append("%s/%s: %s" % [pg[0], pg[1], found[0]])
				var dock := os.find_child("Dock_settings", true, false) as Control
				if dock != null and dock.get_global_rect().end.y > os.size.y + 1.0:   # the redesigned desktop page has no dock
					bad.append("%s/%s: the dock runs off the bottom" % [pg[0], pg[1]])
					break
			check(bad.is_empty(), "%dx%d text %.2f: screen %s laid out %s %s" % [size.x, size.y, big, pc.screen_rect().size.round(), os.size, "\n     " + "\n     ".join(bad) if not bad.is_empty() else ""])
	root.size = was

	for p in _files():
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	for p in saved:
		FileAccess.open(p, FileAccess.WRITE).store_string(saved[p])
	print("PASS" if ok else "FAILED")
	quit(0 if ok else 1)
