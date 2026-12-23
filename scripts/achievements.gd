class_name Achievements
extends RefCounted
## Data-driven achievements. Each has a stable id (usable as a platform achievement id later), a counter read from the
## Career save and a target. Awarded exactly once: the id and date are written to the save before the reward is paid.
## Career only: Sandbox has no progression to earn.

const HUMANOIDS := ["phantom", "ravager", "bastion", "velocity", "eclipse", "seraph", "ronin", "reaper", "chibi_phantom", "chibi_eclipse"]
const DINOSAURS := ["rex", "ironcrest", "ironjaw", "riftspine", "shatterback", "hellhorn"]
## Premium kits outside the three families, so no existing achievement gets harder.
const MYTHIC := ["azure_emperor"]
## id, title, what to do, counter, target, money, followers, reputation
const LIST := [
	["first_build", "First Build", "Finish your first kit.", "kits", 1, 20, 0, 0],
	["first_paint", "First Coat", "Finish a model with your own paint.", "painted", 1, 20, 0, 0],
	["first_stream", "On Air", "Hold a stream for two minutes or finish a kit live.", "streams", 1, 20, 2, 0],
	["first_photo", "First Shot", "Photograph a finished model.", "photos", 1, 15, 0, 0],
	["first_order", "Happy Customer", "Deliver a commission.", "orders", 1, 20, 0, 5],
	["builds_5", "Five on the Shelf", "Finish five models.", "models", 5, 40, 0, 10],
	["builds_10", "Ten on the Shelf", "Finish ten models.", "models", 10, 80, 0, 20],
	["family_first", "A Complete Family", "Finish every kit of one model family.", "families", 1, 60, 5, 15],
	["animals", "Menagerie", "Finish every mechanical animal.", "animals", -1, 150, 10, 25],
	["dinosaurs", "Dig Site", "Finish every dinosaur.", "dinosaurs", -2, 150, 10, 25],
	["humanoids", "Neural Frames", "Finish every humanoid frame.", "humanoids", -3, 150, 10, 25],
	["cabinet_full", "Full House", "Fill every place in the display cabinet.", "cabinet", 20, 100, 5, 20],
	["followers_25", "Small Crowd", "Reach 25 followers.", "followers", 25, 30, 0, 0],
	["followers_100", "Community", "Reach 100 followers.", "followers", 100, 80, 0, 10],
	["followers_500", "Headliner", "Reach 500 followers.", "followers", 500, 200, 0, 25],
]


static func animals() -> Array:
	return KitDefs.IDS.filter(func(k): return not HUMANOIDS.has(k) and not DINOSAURS.has(k) and not MYTHIC.has(k))


static func family(counter: String) -> Array:
	match counter:
		"animals": return animals()
		"dinosaurs": return DINOSAURS.filter(func(k): return KitDefs.IDS.has(k))
		"humanoids": return HUMANOIDS.filter(func(k): return KitDefs.IDS.has(k))
	return []


static func target(a: Array) -> int:
	return int(a[4]) if int(a[4]) > 0 else family(String(a[3])).size()


static func count(col: Collection, eco: Economy, counter: String) -> int:
	var every: Array = col.models + col.shipped
	var kinds := {}
	for m in every:
		kinds[String(m["kit"])] = true
	match counter:
		"kits": return mini(every.size(), 1)
		"models": return every.size()
		"painted": return every.filter(func(m): return String(m.get("finish", "")) == "unpainted" or ModelView.PaintArt.has_paint(m) or not (m.get("colors", {}) as Dictionary).is_empty()).size()
		"streams": return (eco.stream_meta.get("history", []) as Array).filter(func(h): return bool(h.get("done", false)) or int(h.get("t", 0)) >= 120).size()
		"photos": return col.photos.size()
		"orders": return (col.jobs.get("done", []) as Array).size()
		"cabinet": return col.models.filter(func(m): return m["loc"] == "cabinet").size()
		"followers": return eco.followers
		"families":
			return ["animals", "dinosaurs", "humanoids"].filter(func(f): return family(f).all(func(k): return kinds.has(k))).size()
	return family(counter).filter(func(k): return kinds.has(k)).size()


static func earned(col: Collection) -> Dictionary:
	return col.social.get("achievements", {})


## Award what has been reached since the last look. Returns the messages for the player.
static func tick(col: Collection, eco: Economy) -> Array:
	if Profile.sandbox():
		return []
	var have: Dictionary = earned(col)
	# a save from before achievements: what was already done is recorded, without a lump of back pay
	var first_look := not col.social.has("achievements")
	var out := []
	var date := Time.get_date_string_from_system()
	var recorded := 0
	for a in LIST:
		var id: String = a[0]
		if have.has(id) or count(col, eco, a[3]) < target(a):
			continue
		have[id] = date
		recorded += 1
		if first_look:
			continue
		eco.money += int(a[5])
		eco.followers += int(a[6])
		eco.job_rep += int(a[7])
		out.append("Achievement: %s%s" % [a[1], reward_text(a, " (", ")")])
	var rank := eco.rank_name()
	var old := String(col.social.get("rank", ""))
	if old != "" and old != rank:
		out.append("New rank: %s" % rank)
	var changed := first_look or recorded > 0 or old != rank
	col.social["achievements"] = have
	col.social["rank"] = rank
	if first_look and recorded > 0:
		out.append("%d achievements recorded from your earlier builds" % recorded)
	if changed:
		col.save()
		eco.save()
	return out


static func reward_text(a: Array, open_ := "", close_ := "") -> String:
	var bits := []
	if int(a[5]) > 0:
		bits.append("+$%d" % a[5])
	if int(a[6]) > 0:
		bits.append("+%d followers" % a[6])
	if int(a[7]) > 0:
		bits.append("+%d reputation" % a[7])
	return "" if bits.is_empty() else open_ + ", ".join(bits) + close_
