class_name Collection
extends RefCounted
## Everything the player owns beyond money: finished models (each with its own id and exactly one location), unopened kit
## boxes, compartment lighting, paints, tools and saved photographs. One file, user://collection.json.
## Unfinished projects stay where they always were: user://build_<kit>.json (one open project per kit).

const PATH := "user://collection.json"
const MAX_PHOTOS := 24
## Where a model can be. A model is in one place only, so moving it can never copy it.
const LOCATIONS := ["bench", "storage", "cabinet", "photo", "paint"]
const SLOT_ROWS := "ABCDEF"
const SLOT_COLS := 3

var path := PATH
var next := 1
var models: Array = []        # [{uid, kit, finish, colors, stickers, loc, slot, yaw, dx, dz, made}]
var stock := {}               # kit id -> unopened boxes owned (the one still sealed on the bench included)
var builds := {}              # kit id -> uid of the model the current build_<kit>.json produced
var opened := {}              # kit id -> true once the current project has taken its box out of stock
var leds := {}                # slot id -> {on, color, level}
var paints: Array = []        # owned paint ids
var tools: Array = []         # owned extra tools
var photos: Array = []        # newest first: {id, model, kit, thumb, stars, score, breakdown, backdrop, angle, painted, posted}
var active_kit := "wolf"
var shipped: Array = []       # models delivered to customers: kept so a finished build is never registered twice
var supplies := {}            # HobbySupply item id -> uses left
var jobs := {}                # commissions, see Commissions
var clock := 0.0             # game minutes played (one real second is one game minute)
var social := {"name": "Builder", "bio": "New to the hobby. Building one runner at a time.", "liked": {}, "saved": {},
	"comments": {}, "following": [], "notes": [], "total": 0, "seen": 0}
var bench_empty := false      # the sealed box was put back on the shelf


static func slot_id(index: int) -> String:                 # 0 = top left
	return "%s%d" % [SLOT_ROWS[index / SLOT_COLS], index % SLOT_COLS + 1]


static func slot_index(id: String) -> int:
	if id.length() != 2 or SLOT_ROWS.find(id[0]) < 0:
		return -1
	return SLOT_ROWS.find(id[0]) * SLOT_COLS + int(id[1]) - 1


## The saved collection, or one made from an older save (see `migrate`).
static func open(eco: Economy, file := "") -> Collection:
	if file == "":
		file = Profile.path("collection.json")
	var c := Collection.new()
	c.path = file
	if FileAccess.file_exists(file):
		var d = JSON.parse_string(FileAccess.get_file_as_string(file))
		if d is Dictionary:
			c.next = int(d.get("next", 1))
			c.models = d.get("models", [])
			c.stock = d.get("stock", {})
			c.builds = d.get("builds", {})
			c.opened = d.get("opened", {})
			c.leds = d.get("leds", {})
			c.paints = d.get("paints", [])
			c.tools = d.get("tools", [])
			c.photos = d.get("photos", [])
			c.clock = float(d.get("clock", 0.0))
			c.shipped = d.get("shipped", [])
			c.supplies = d.get("supplies", {})
			c.jobs = d.get("jobs", {})
			var soc = d.get("social", {})
			if soc is Dictionary:
				c.social.merge(soc, true)
			c.active_kit = String(d.get("active_kit", "wolf"))
			c.bench_empty = bool(d.get("bench_empty", false))
	else:
		c.migrate(eco)
		c.save()
	# a build save that is gone (start over, reset) no longer owns its finished model: keep the model, free the bench
	for kit in c.builds.keys():
		if build_state(String(kit)).is_empty():
			var m := c.model(String(c.builds[kit]))
			if not m.is_empty() and m["loc"] == "bench":
				m["loc"] = "storage"
			c.builds.erase(kit)
	if c.tools.has("sanding_sticks") and not c.supplies.has("sanding_sticks"):
		c.supplies["sanding_sticks"] = 5          # bought when they were only decoration
	for id in PaintShop.FREE:
		if not c.paints.has(id):
			c.paints.append(id)
	if Profile.sandbox():                      # every paint and tool is simply there
		for id in PaintShop.PAINTS:
			if not c.paints.has(id):
				c.paints.append(id)
		for id in PaintShop.TOOLS.keys() + Supplies.ITEMS.keys():
			if not c.tools.has(id):
				c.tools.append(id)
	return c


func save() -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"v": 1, "next": next, "models": models, "stock": stock, "builds": builds, "opened": opened,
			"leds": leds, "paints": paints, "tools": tools, "photos": photos, "active_kit": active_kit, "bench_empty": bench_empty, "clock": clock, "social": social, "shipped": shipped, "supplies": supplies, "jobs": jobs}))


## Saves from before the collection existed: finished builds and posted kits become models, untouched owned kits
## become sealed boxes, and anything half built stays an open project.
func migrate(eco: Economy) -> void:
	var posted := {}
	for p in eco.posts:
		posted[String((p as Dictionary).get("kit", ""))] = true
	for id in eco.owned:
		var kit := String(id)
		var state := build_state(kit)
		if not state.is_empty():
			opened[kit] = not bool(state.get("lid_on", true)) or bool(state.get("done", false))
			if not opened[kit]:
				stock[kit] = 1
			if build_finished(state):
				builds[kit] = add_model(kit, String(state.get("finish", "prepainted")), "bench")["uid"]
		elif posted.has(String(KitDefs.get_def(kit)["title"])):
			add_model(kit, "prepainted", "storage")
		else:
			stock[kit] = 1


static func build_state(kit: String) -> Dictionary:
	var p := Profile.build(kit)
	if not FileAccess.file_exists(p):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(p))
	return d if d is Dictionary else {}


static func build_finished(state: Dictionary) -> bool:
	if not (bool(state.get("done", false)) or bool(state.get("celebrated", false))):
		return false
	var paint: Dictionary = state.get("paint", {})
	return not bool(paint.get("enabled", false)) or int(paint.get("step", 0)) >= 4


# ------------------------------------------------------------------ models

func add_model(kit: String, finish: String, loc: String) -> Dictionary:
	var m := {"uid": "m%03d" % next, "kit": kit, "finish": finish, "colors": {}, "stickers": false, "loc": loc, "slot": "",
		"yaw": 0.0, "dx": 0.0, "dz": 0.0, "made": Time.get_unix_time_from_system()}
	next += 1
	models.append(m)
	return m


func model(uid: String) -> Dictionary:
	for m in models + shipped:
		if m["uid"] == uid:
			return m
	return {}


func in_slot(slot: String) -> Dictionary:
	for m in models:
		if m["loc"] == "cabinet" and m["slot"] == slot:
			return m
	return {}


## Move a model. Putting it in the cabinet needs a free compartment; the compartment it came from stays remembered as
## its home while it is out for paint or photos. Returns false when the move is not possible.
func move(uid: String, loc: String, slot := "") -> bool:
	var m := model(uid)
	if m.is_empty() or m["loc"] == "shipped" or not LOCATIONS.has(loc):
		return false
	if loc == "cabinet":
		var at := slot if slot != "" else String(m["slot"])
		if slot_index(at) < 0:
			return false
		var there := in_slot(at)
		if not there.is_empty() and there["uid"] != uid:
			return false
		m["slot"] = at
	elif loc == "storage" or loc == "bench":
		m["slot"] = ""
	m["loc"] = loc
	save()
	return true


## The name shown in lists: "Wolf Mech #1".
func label(m: Dictionary) -> String:
	var n := 0
	for o in models + shipped:
		if o["kit"] == m["kit"] and String(o["uid"]).naturalnocasecmp_to(String(m["uid"])) <= 0:
			n += 1
	return "%s #%d" % [KitDefs.get_def(String(m["kit"]))["title"], n]


func where(m: Dictionary) -> String:
	match String(m["loc"]):
		"cabinet": return "Cabinet " + String(m["slot"])
		"bench": return "On the workbench"
		"photo": return "In the light tent"
		"paint": return "In the spray booth"
	return "In storage"


## The model goes to a customer: it leaves every list and compartment for good.
func ship(uid: String) -> void:
	for m in models:
		if m["uid"] == uid:
			models.erase(m)
			m["loc"] = "shipped"
			m["slot"] = ""
			shipped.append(m)
			break
	save()


# ------------------------------------------------------------------ kits

func add_box(kit: String) -> void:
	stock[kit] = int(stock.get(kit, 0)) + 1
	save()


## The bench box was opened: it is now a project, no longer a box on the shelf.
func mark_opened(kit: String) -> void:
	if opened.get(kit, false):
		return
	opened[kit] = true
	stock[kit] = maxi(int(stock.get(kit, 0)) - 1, 0)
	save()


## Can a fresh box of this kit go to the workbench? "" if so, else why not.
func can_start(kit: String) -> String:
	var state := build_state(kit)
	if state.is_empty():
		return "" if int(stock.get(kit, 0)) > 0 or Profile.sandbox() else "No sealed box of this kit - buy one at the computer"
	if build_finished(state):
		return "" if int(stock.get(kit, 0)) > 0 or Profile.sandbox() else "Built already - buy another box to build a second one"
	return ""                        # an open project: the bench resumes it


## Make `kit` the bench kit. A finished project makes way for a fresh box; its model is untouched.
func start(kit: String) -> String:
	var why := can_start(kit)
	if why != "":
		return why
	var state := build_state(kit)
	if not state.is_empty() and build_finished(state):
		var m := model(String(builds.get(kit, "")))
		if not m.is_empty() and m["loc"] == "bench":
			m["loc"] = "storage"
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Profile.build(kit)))
		builds.erase(kit)
		opened.erase(kit)
	elif state.is_empty():
		builds.erase(kit)
		opened.erase(kit)
	active_kit = kit
	bench_empty = false
	save()
	return ""


## The bench build is complete: it gets its own identity, once.
func register_build(kit: String, finish: String, stickers: bool) -> Dictionary:
	if builds.has(kit) and not model(String(builds[kit])).is_empty():
		var had := model(String(builds[kit]))
		had["stickers"] = stickers
		return had
	mark_opened(kit)
	var m := add_model(kit, finish, "bench")
	m["stickers"] = stickers
	m["cut"] = Supplies.cutter_tier(self)
	builds[kit] = m["uid"]
	save()
	return m


# ------------------------------------------------------------------ lights, photos

func led(slot: String) -> Dictionary:
	return leds.get(slot, {"on": false, "color": "#ffd9a8", "level": 0.7})


func set_led(slot: String, on: bool, color: Color, level: float) -> void:
	leds[slot] = {"on": on, "color": "#" + color.to_html(false), "level": level}


func add_photo(info: Dictionary) -> Dictionary:
	var p := info.duplicate()
	p["id"] = "p%03d" % next
	next += 1
	p["posted"] = false
	photos.push_front(p)
	while photos.size() > MAX_PHOTOS:
		photos.pop_back()
	save()
	return p


const PAID_SHOTS := 4           # photographs of one model that can still earn


## Send a saved photograph to the feed, once. Only new pictures earn: a repeat gets nothing, each further picture of
## one model gets less, and the first picture ever of a kit gets a bonus.
func upload(photo_id: String, eco: Economy, caption := "", tags := "") -> bool:
	for p in photos:
		if p["id"] == photo_id and not bool(p["posted"]):
			var uid := String(p["model"])
			var m := model(uid)
			var kit := String(p["kit"])
			var title := String(KitDefs.get_def(kit)["title"])
			var shots: Dictionary = social.get("shots", {})
			var kits: Dictionary = social.get("kits_shot", {})
			var sigs: Array = social.get("sigs", [])
			var earlier := maxi(int(shots.get(uid, 0)), photos.filter(func(o): return bool(o["posted"]) and o["model"] == uid).size())
			var repeat := shared_before(p)
			var reward := 0.0 if repeat or earlier >= PAID_SHOTS else 1.0 / (1.0 + 0.5 * earlier)
			reward *= 1.0 + 0.1 * clampf((float(m.get("q", {}).get("score", 70)) - 70.0) / 30.0, -1.0, 1.0)      # clean work is a modest bonus
			var first: bool = not kits.has(kit) and not repeat
			if first:
				reward *= 1.25
			eco.add_post({"kit": title, "caption": caption if caption.strip_edges() != "" else "My %s!" % (label(m) if not m.is_empty() else title),
				"tags": tags, "gt": clock, "reward": reward, "first": earlier == 0 and not repeat, "stars": p["stars"],
				"score": p["score"], "breakdown": p["breakdown"], "backdrop": p["backdrop"], "angle": p["angle"],
				"thumb": p["thumb"], "painted": p["painted"], "env": p.get("env", ""), "platform": p.get("platform", "None"), "posed": bool(p.get("pose", false)),
				"reactions": Community.react({"kit": kit, "painted": p["painted"], "sanded": m.get("sanded", false), "stars": p["stars"],
					"first": first, "repeat": repeat}, social.get("following", []))})
			p["posted"] = true
			shots[uid] = earlier + 1
			kits[kit] = true
			if String(p.get("sig", "")) != "":
				sigs.append(p["sig"])
				if sigs.size() > 200:
					sigs.pop_front()
			social["shots"] = shots
			social["kits_shot"] = kits
			social["sigs"] = sigs
			save()
			return true
	return false


## True when a photograph just like this one (model, paint, backdrop, angle, framing, turn) is already on the feed.
func shared_before(photo: Dictionary) -> bool:
	var sig := String(photo.get("sig", ""))
	return sig != "" and (social.get("sigs", []) as Array).has(sig) or sig != "" and photos.any(func(o): return bool(o["posted"]) and o["id"] != photo["id"] and String(o.get("sig", "")) == sig)


func note(text: String) -> void:
	social["notes"].push_front({"text": text, "t": clock})
	if social["notes"].size() > 20:
		social["notes"].resize(20)
	social["total"] = int(social["total"]) + 1
	save()


func unread() -> int:
	return maxi(int(social["total"]) - int(social["seen"]), 0)
