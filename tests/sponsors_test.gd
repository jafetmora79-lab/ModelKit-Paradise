extends SceneTree
## Sponsorships and commissions: achievable, paid once, kept across a reload, none in Sandbox. Isolated save folder only.
##   godot --headless --path . -s tests/sponsors_test.gd
var ok := true


func _initialize() -> void:
	_run()


func check(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	ok = ok and cond


func _run() -> void:
	await process_frame
	Economy.new().reset_all()
	var eco := Economy.new()
	var col := Collection.open(eco)
	Sponsors.tick(col, eco)
	var j := Sponsors._state(col)
	check(j["offers"].size() == 2, "two offers on the desk")
	var seen := {}
	for n in 40:
		var o := Sponsors.make(col, eco, n)
		seen[o["type"]] = true
		check(Sponsors.NAMES.has(o["sponsor"]) and Sponsors.wants(o) != "" and int(o["money"]) > 0, "offer %d: %s" % [n, Sponsors.wants(o)]) if n < 5 else null
	check(seen.size() >= 4, "several kinds of offer")
	Sponsors.decline(col, int(j["offers"][0]["id"]))
	Sponsors.tick(col, eco)
	check(j["offers"].size() == 1, "a declined offer is not replaced at once")
	col.clock += Sponsors.EVERY + 1.0
	Sponsors.tick(col, eco)
	check(j["offers"].size() == 2, "and is replaced later")
	var build := Sponsors.make(col, eco, 0)
	j["offers"] = [build]
	col.add_model(String(build["kit"]), "prepainted", "storage")              # done before accepting: does not count
	check(Sponsors.accept(col, eco, int(build["id"])) == "", "accept")
	var money := eco.money
	check(Sponsors.tick(col, eco).is_empty() and eco.money == money, "earlier work does not count")
	col.add_model(String(build["kit"]), "prepainted", "storage")
	col.save()
	col = Collection.open(eco)
	var msgs := Sponsors.tick(col, eco)
	check(msgs.size() == 1 and eco.money == money + int(build["money"]), "completed and paid after a reload: %s" % str(msgs))
	Sponsors.tick(col, eco)
	col = Collection.open(eco)
	Sponsors.tick(col, eco)
	check(eco.money == money + int(build["money"]), "paid once")
	# a commission still completes
	Commissions.tick(col, eco)
	var order: Dictionary = col.jobs["offers"][0]
	check(Commissions.accept(col, int(order["id"])) == "", "commission accepted")
	var m := col.add_model(String(order["kit"]), "prepainted", "storage")
	money = eco.money
	check(Commissions.deliver(col, eco, int(order["id"]), String(m["uid"])) == "" and eco.money == money + int(order["pay"]), "commission delivered and paid")
	check(Commissions.deliver(col, eco, int(order["id"]), String(m["uid"])) != "", "not twice")
	Profile.mode = Profile.SANDBOX
	Economy.new().reset_all()
	var se := Economy.new()
	var sc := Collection.open(se)
	check(Sponsors.tick(sc, se).is_empty() and not sc.jobs.has("sponsor"), "none in Sandbox")
	Profile.mode = Profile.CAREER
	eco = Economy.new()
	Economy.new().reset_all()
	col = Collection.open(eco)
	col.stock = {}
	eco.money = 10
	check(StationComputer.price_now("wolf", eco, col) == 0, "no boxes and no money: the starter box is free")
	col.stock = {"wolf": 1}
	check(StationComputer.price_now("wolf", eco, col) == StationComputer.price_of("wolf"), "but not while a box is waiting")
	print("SPONSORS " + ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
