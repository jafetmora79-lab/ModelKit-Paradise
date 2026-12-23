class_name Sponsors
extends RefCounted
## Optional sponsorships from fictional makers: no deadlines, no penalty for saying no. Progress counts only what is done
## after accepting, each offer pays once, and the model stays in the collection. State: col.jobs["sponsor"] (Career only).

const NAMES := ["Apex Hobby Supplies", "Precision Forge", "Spectrum Paintworks", "Titan Model Industries", "Artisan Hobby Tools"]
const TYPES := ["build", "photo", "colour", "stream", "collection"]
const COLOURS := ["red", "blue", "yellow", "black", "white", "grey"]          # the free paints, so anyone can do it
const PAINTED_PARTS := 3
const MAX_ACTIVE := 2
const SHOWN := 2
const EVERY := 360.0              # game minutes before a used offer is replaced: sponsorships cannot be farmed


static func _state(col: Collection) -> Dictionary:
	if not (col.jobs.get("sponsor") is Dictionary):
		col.jobs["sponsor"] = {"offers": [], "active": [], "done": [], "seq": 0}
	return col.jobs["sponsor"]


static func _open_kits(eco: Economy) -> Array:
	return KitDefs.IDS.filter(func(k): return eco.has_kit(k) or eco.meets(int(KitDefs.get_def(k)["need_followers"])))


static func _finished(col: Collection) -> Dictionary:
	var out := {}
	for m in col.models + col.shipped:
		out[String(m["kit"])] = true
	return out


static func make(col: Collection, eco: Economy, n: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("sponsor%d" % n)
	var kits := _open_kits(eco)
	var kit: String = kits[rng.randi() % kits.size()]
	var type: String = TYPES[n % TYPES.size()]
	if type == "colour" and KitDefs.Demo.on():          # original colours only
		type = "photo"
	var o := {"id": n, "sponsor": NAMES[rng.randi() % NAMES.size()], "type": type, "kit": kit, "colour": "", "kits": [],
		"money": 0, "followers": 0, "rep": 0, "level": 1}
	match type:
		"build":
			o["money"] = 30 + StationComputer.pieces(kit)
			o["level"] = 2
		"photo":
			o["money"] = 35
		"colour":
			o["colour"] = COLOURS[rng.randi() % COLOURS.size()]
			o["money"] = 50
			o["level"] = 2
		"stream":
			o["money"] = 40
			o["followers"] = 3
		"collection":
			var done := _finished(col)
			var family: Array = [Achievements.animals(), Achievements.DINOSAURS, Achievements.HUMANOIDS][rng.randi() % 3]
			var want: Array = family.filter(func(k): return kits.has(k) and not done.has(k))
			if want.size() < 3:                       # not reachable yet: ask for one build instead
				o["type"] = "build"
				o["money"] = 30 + StationComputer.pieces(kit)
				o["level"] = 2
			else:
				o["kits"] = want.slice(0, 3)
				o["money"] = 150
				o["rep"] = 25
				o["level"] = 3
	return o


static func wants(o: Dictionary) -> String:
	var t := String(KitDefs.get_def(String(o["kit"]))["title"])
	match String(o["type"]):
		"build": return "Finish a %s" % t
		"photo": return "Take a new photograph of a %s" % t
		"colour": return "Paint at least %d parts of any model %s" % [PAINTED_PARTS, String(PaintShop.PAINTS[o["colour"]][0]).to_lower()]
		"stream": return "Stream a %s build for two minutes, or finish it live" % t
	return "Complete this set: %s" % ", ".join((o["kits"] as Array).map(func(k): return String(KitDefs.get_def(k)["title"])))


## The raw count the offer watches.
static func _count(col: Collection, eco: Economy, o: Dictionary) -> int:
	var kit := String(o["kit"])
	match String(o["type"]):
		"build": return (col.models + col.shipped).filter(func(m): return m["kit"] == kit).size()
		"photo": return col.photos.filter(func(p): return p["kit"] == kit).size()
		"colour": return (col.models + col.shipped).filter(func(m): return ModelView.PaintArt.part_colours(m).values().count(o["colour"]) >= PAINTED_PARTS).size()
		"stream":
			var since := float(o.get("since", 0.0))
			return (eco.stream_meta.get("history", []) as Array).filter(func(h): return h.get("kit", "") == kit and (bool(h.get("done", false)) or int(h.get("t", 0)) >= 120) and float(h.get("at", 0.0)) >= since).size()
	var done := _finished(col)
	return (o["kits"] as Array).filter(func(k): return done.has(k)).size()


## [done, needed]
static func progress(col: Collection, eco: Economy, o: Dictionary) -> Array:
	var need: int = (o["kits"] as Array).size() if o["type"] == "collection" else 1
	return [clampi(_count(col, eco, o) - int(o.get("base", 0)), 0, need), need]


static func accept(col: Collection, eco: Economy, id: int) -> String:
	var j := _state(col)
	var o := Commissions.find(j["offers"], id)
	if o.is_empty():
		return "That offer is gone"
	if (j["active"] as Array).size() >= MAX_ACTIVE:
		return "Two sponsorships are already open"
	j["offers"].erase(o)
	o["since"] = Time.get_unix_time_from_system()
	o["base"] = 0 if o["type"] in ["collection", "stream"] else _count(col, eco, o)
	j["active"].append(o)
	col.save()
	return ""


static func decline(col: Collection, id: int) -> void:
	var j := _state(col)
	j["offers"].erase(Commissions.find(j["offers"], id))
	col.save()


## Keep a couple of offers on the desk and pay the ones that are complete. Returns messages for the player.
static func tick(col: Collection, eco: Economy) -> Array:
	if Profile.sandbox():
		return []
	var j := _state(col)
	var out := []
	var changed := false
	var first := int(j["seq"]) == 0
	while (j["offers"] as Array).size() < SHOWN and (first or col.clock >= float(j.get("next", 0.0))):
		j["offers"].append(make(col, eco, int(j["seq"])))
		j["seq"] = int(j["seq"]) + 1
		j["next"] = col.clock + EVERY
		changed = true
	for o in (j["active"] as Array).duplicate():
		var p := progress(col, eco, o)
		if p[0] < p[1]:
			continue
		j["active"].erase(o)                      # closed and saved before the reward, so it can never pay twice
		j["done"].push_front({"sponsor": o["sponsor"], "what": wants(o), "money": o["money"]})
		if j["done"].size() > 20:
			j["done"].resize(20)
		col.save()
		eco.money += int(o["money"])
		eco.followers += int(o["followers"])
		eco.job_rep += int(o["rep"])
		eco.save()
		out.append("%s: sponsorship complete, +$%d" % [o["sponsor"], int(o["money"])])
		changed = true
	if changed:
		col.save()
	return out
