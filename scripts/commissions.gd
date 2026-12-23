class_name Commissions
extends RefCounted
## Customer orders. Offers arrive over game time; an accepted order is filled by shipping a finished model that meets
## its requirements, which removes that model from the collection. State: col.jobs (saved).

const KITS := ["wolf", "rhino", "lion", "scorpion", "cheetah", "hyena", "panther", "bull", "lobster"]
const CUSTOMERS := ["Mr. Okafor", "Lena Brandt", "The Corner Cafe", "Priya Nair", "Sam Whitlock", "Toy Museum", "Hana Mori",
	"Diego Ruiz", "Ms. Fairbanks", "Game Shop Nine", "Jonah Reed", "Ines Costa"]
const WHY := ["A birthday present for my nephew.", "Something for the front window.", "I have wanted one on my desk for years.",
	"For our little display case.", "A retirement gift, please take care.", "To complete a shelf of mechanical animals."]
const DAY := 1440.0              # game minutes
const EVERY := 360.0             # a new offer can arrive this often
const COLOURS := ["red", "blue", "yellow", "black", "white", "grey"]


static func _state(col: Collection) -> Dictionary:
	var j := col.jobs
	for k in [["offers", []], ["active", []], ["done", []], ["seq", 0], ["slot", -1]]:
		if not j.has(k[0]):
			j[k[0]] = k[1]
	return j


static func tier(eco: Economy) -> int:
	var r := eco.reputation()
	return 1 if r < 30 else (2 if r < 120 else 3)


static func max_offers(eco: Economy) -> int:
	return 2 + (1 if eco.followers >= 40 else 0) + (1 if eco.followers >= 150 else 0)


## Kits a customer may ask for: ones the player owns or could buy now.
static func open_kits(eco: Economy) -> Array:
	return KITS.filter(func(k): return KitDefs.IDS.has(k) and (eco.has_kit(k) or eco.followers >= int(KitDefs.get_def(k)["need_followers"])))


## Order `n`, the same every time for the same number and the same progress.
static func make(col: Collection, eco: Economy, n: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("order%d" % n)
	var kits := open_kits(eco)
	var first := n == 0
	var t := 1 if first else tier(eco)
	var kit: String = "wolf" if first else kits[rng.randi() % kits.size()]
	var o := {"id": n, "customer": CUSTOMERS[rng.randi() % CUSTOMERS.size()], "why": WHY[rng.randi() % WHY.size()], "kit": kit,
		"grade": 1, "colour": "", "topcoat": "", "photo": false, "base": false, "days": 3 + rng.randi() % 3, "created": col.clock}
	if t >= 2:
		o["grade"] = 2 if rng.randf() < 0.45 else 1
		if rng.randf() < 0.4:
			o["colour"] = COLOURS[rng.randi() % COLOURS.size()]
		o["base"] = rng.randf() < 0.3
		o["photo"] = rng.randf() < 0.3
	if KitDefs.Demo.on():                  # original colours only
		o["colour"] = ""
	if t >= 3:
		o["grade"] = 3 if rng.randf() < 0.35 else maxi(int(o["grade"]), 2)
		if rng.randf() < 0.3:
			o["topcoat"] = "matte" if rng.randf() < 0.5 else "gloss"
	var pay: int = StationComputer.price_of(kit) + 40 + StationComputer.pieces(kit) * 2
	pay += (int(o["grade"]) - 1) * 80 + (50 if o["colour"] != "" else 0) + (60 if o["base"] else 0)
	pay += (40 if o["topcoat"] != "" else 0) + (25 if o["photo"] else 0)
	o["pay"] = pay
	o["rep"] = 5 + (int(o["grade"]) - 1) * 5 + (3 if o["colour"] != "" else 0)
	o["fans"] = 2 + int(o["grade"]) * 2
	return o


## Add offers as time passes and drop what ran out of time. Returns messages for the player.
static func tick(col: Collection, eco: Economy) -> Array:
	if Profile.sandbox():
		return []
	var j := _state(col)
	var out := []
	var changed := false
	for o in (j["active"] as Array).duplicate():
		if col.clock > float(o["due"]):
			j["active"].erase(o)
			out.append("Order for %s ran out of time" % o["customer"])
			changed = true
	for o in (j["offers"] as Array).duplicate():
		if col.clock > float(o["created"]) + 3.0 * DAY:
			j["offers"].erase(o)
			changed = true
	var slot := int(col.clock / EVERY)
	if int(j["slot"]) < 0:                       # first visit: two offers waiting, the first one easy
		for i in 2:
			j["offers"].append(make(col, eco, int(j["seq"])))
			j["seq"] = int(j["seq"]) + 1
		j["slot"] = slot
		changed = true
	elif slot > int(j["slot"]):
		var added := 0
		for i in mini(slot - int(j["slot"]), max_offers(eco)):
			if (j["offers"] as Array).size() < max_offers(eco):
				j["offers"].append(make(col, eco, int(j["seq"])))
				j["seq"] = int(j["seq"]) + 1
				added += 1
		j["slot"] = slot
		changed = true
		if added > 0:
			out.append("New commission request" if added == 1 else "%d new commission requests" % added)
	if changed:
		col.save()
	return out


static func find(list: Array, id: int) -> Dictionary:
	for o in list:
		if int(o["id"]) == id:
			return o
	return {}


static func accept(col: Collection, id: int) -> String:
	var j := _state(col)
	var o := find(j["offers"], id)
	if o.is_empty():
		return "That offer is gone"
	if (j["active"] as Array).size() >= 3:
		return "Three orders are already open"
	j["offers"].erase(o)
	o["due"] = col.clock + float(o["days"]) * DAY
	j["active"].append(o)
	col.save()
	return ""


static func decline(col: Collection, id: int) -> void:
	var j := _state(col)
	var o := find(j["offers"], id)
	if not o.is_empty():
		j["offers"].erase(o)
		col.save()


## [[requirement, met]] for shipping model `m` against order `o`.
static func checklist(col: Collection, o: Dictionary, m: Dictionary) -> Array:
	var kit := String(o["kit"])
	var rows := [["Finished %s" % KitDefs.get_def(kit)["title"], not m.is_empty() and m["kit"] == kit]]
	rows.append(["%s build or better" % Supplies.GRADES[int(o["grade"])], not m.is_empty() and Supplies.grade(m) >= int(o["grade"])])
	if o["colour"] != "":
		var n := 0 if m.is_empty() else ModelView.PaintArt.part_colours(m).values().count(o["colour"])
		rows.append(["Mostly %s" % PaintShop.PAINTS[o["colour"]][0], n * 2 >= StationComputer.pieces(kit)])
	if o["topcoat"] != "":
		rows.append(["%s topcoat" % String(o["topcoat"]).capitalize(), not m.is_empty() and String(m.get("topcoat", "")) == o["topcoat"]])
	if o["photo"]:
		rows.append(["A saved photograph of it", not m.is_empty() and col.photos.any(func(p): return p["model"] == m["uid"])])
	if o["base"]:
		rows.append(["Display base in stock", Supplies.count(col, "display_base") > 0])
	return rows


static func meets(col: Collection, o: Dictionary, m: Dictionary) -> bool:
	return checklist(col, o, m).all(func(r): return r[1])


## Ship `uid` for order `id`: the model leaves the collection and the customer pays. "" on success.
static func deliver(col: Collection, eco: Economy, id: int, uid: String) -> String:
	var j := _state(col)
	var o := find(j["active"], id)
	if o.is_empty():
		return "That order is closed"
	var m := col.model(uid)
	if m.is_empty() or m["loc"] == "shipped" or not meets(col, o, m):
		return "That model does not meet the order yet"
	if o["base"]:
		col.supplies["display_base"] = Supplies.count(col, "display_base") - 1
	col.ship(uid)
	j["active"].erase(o)
	j["done"].push_front({"customer": o["customer"], "kit": o["kit"], "pay": o["pay"], "rep": o["rep"], "t": col.clock})
	if j["done"].size() > 20:
		j["done"].resize(20)
	eco.money += int(o["pay"])
	eco.job_rep += int(o["rep"])
	eco.followers += int(o["fans"])
	eco.save()
	col.save()
	return ""
