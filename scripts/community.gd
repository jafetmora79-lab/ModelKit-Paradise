class_name Community
extends RefCounted
## The simulated hobby community: six regulars who post as game time passes and react to the player's pictures.
## Posts are derived from the game clock (same clock, same posts), so nothing has to be stored.

const EVERY := 240.0             # game minutes between community posts
const KEEP := 12
## handle -> kits they build, and how they write
const MEMBERS := {
	"fossil_fern": {"kits": ["rex", "ironcrest", "riftspine", "shatterback", "hellhorn"], "tags": "#dinokit #snapfit",
		"captions": ["Another one from the dig site.", "%s is standing at last.", "Teeth, plates, attitude."]},
	"gunmetal_gus": {"kits": ["rhino", "bull", "lion", "rex"], "tags": "#custompaint #wip",
		"captions": ["Primer is dry. Thoughts?", "%s would look mean in gunmetal.", "Testing a two tone on this one."]},
	"beastframe_bea": {"kits": ["panther", "lion", "cheetah", "hyena", "wolf"], "tags": "#beastframe #modelkit",
		"captions": ["The pack grows.", "%s on patrol.", "Mechanical animals are the best animals."]},
	"nippers_ned": {"kits": ["wolf", "scorpion", "lobster", "cheetah"], "tags": "#firstbuild #cleancuts",
		"captions": ["Cut twice, sand once.", "%s, not a gate mark in sight.", "Slow cuts, happy builder."]},
	"sprue_queen": {"kits": ["scorpion", "lobster", "ironjaw", "bull"], "tags": "#modelkit #shelfdisplay",
		"captions": ["From the stash: finally built.", "Found room for %s on the shelf.", "One down, nine boxes to go."]},
	"topcoat_tina": {"kits": ["hellhorn", "panther", "rhino", "hyena"], "tags": "#mattefinish #studioshot",
		"captions": ["Topcoat day.", "%s, matte and happy.", "No shine, no problem."]},
}
const REMARKS := ["Great build!", "Love the pose.", "That is going on my list.", "Clean work.", "Shelf goals."]


static func _rng(key: String) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = hash(key)
	return r


## Community posts up to `clock`, newest first, in Modelgram's post shape (without the picture).
static func posts(clock: float) -> Array:
	var out := []
	var names := MEMBERS.keys()
	var last := int(clock / EVERY)
	for s in range(last, maxi(last - KEEP, 0), -1):
		var r := _rng("post%d" % s)
		var who: String = names[(s + r.randi() % 2) % names.size()]
		var spec: Dictionary = MEMBERS[who]
		var kit: String = spec["kits"][r.randi() % spec["kits"].size()]
		var caption: String = spec["captions"][r.randi() % spec["captions"].size()]
		var title := String(KitDefs.get_def(kit)["title"])
		var comments := []
		for i in 1 + r.randi() % 2:
			var other: String = names[r.randi() % names.size()]
			if other != who:
				comments.append([other, REMARKS[r.randi() % REMARKS.size()]])
		var age := clock - s * EVERY
		out.append({"key": "g%d" % s, "who": who, "mine": false, "kit": kit, "art": "cover" if r.randf() < 0.65 else "side",
			"likes": int((40 + r.randi() % 190) * clampf(0.2 + age / 1440.0, 0.2, 1.0)),
			"caption": caption % title if caption.contains("%s") else caption, "tags": spec["tags"], "stamp": s * EVERY,
			"comments": comments})
	return out


## Comments on the player's photograph, about what is actually in it.
## info: kit id, painted, sanded, stars, backdrop, first (first photograph of this kit), repeat
static func react(info: Dictionary, following: Array) -> Array:
	var r := _rng("react%s%d%d" % [info.get("kit", ""), int(info.get("stars", 1)), Time.get_ticks_usec()])
	var lines := []
	var title := String(KitDefs.get_def(String(info["kit"]))["title"])
	if bool(info.get("repeat", false)):
		lines.append(["sprue_queen", "Did you post this one already?"])
	else:
		var fan := ""
		for who in MEMBERS:
			if (MEMBERS[who]["kits"] as Array).has(info["kit"]) and (fan == "" or following.has(who)):
				fan = who
		if fan != "":
			lines.append([fan, "A %s! One of my favourites." % title])
		if bool(info.get("first", false)):
			lines.append(["beastframe_bea", "First %s I have seen from you. Welcome to the club." % title])
		if bool(info.get("painted", false)):
			lines.append(["gunmetal_gus", "That paint job is all yours. Nice."])
		elif int(info.get("stars", 1)) <= 3:
			lines.append(["gunmetal_gus", "A coat of paint would make it pop."])
		if bool(info.get("sanded", false)):
			lines.append(["nippers_ned", "No gate marks. Respect."])
		if int(info.get("stars", 1)) >= 4:
			lines.append(["topcoat_tina", "The lighting on this is lovely."])
		else:
			lines.append(["topcoat_tina", "Try filling more of the frame next time."])
	var out := []
	for i in lines.size():
		out.append({"u": lines[i][0], "text": lines[i][1], "at": 4.0 + i * 9.0 + r.randf() * 5.0})
	return out
