class_name Community
extends RefCounted
## The simulated hobby community: six regulars who post as game time passes and react to the player's pictures.
## Posts are derived from the game clock (same clock, same posts), so nothing has to be stored.

const EVERY := 120.0             # game minutes between community posts
const KEEP := 28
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
	"kitbash_kai": {"kits": ["lobster", "scorpion", "wolf", "rex", "riftspine"], "tags": "#kitbash #customparts",
		"captions": ["Swapped the tail on %s. Worth it.", "Bashing leftovers again.", "%s with a few extras."]},
	"pegleg_pia": {"kits": ["cheetah", "hyena", "panther", "shatterback"], "tags": "#pegfit #tightjoints",
		"captions": ["Every peg clicked. Every one.", "%s, fully posed.", "Joints that actually hold."]},
	"glossy_gabe": {"kits": ["lion", "bull", "ironcrest", "hellhorn"], "tags": "#gloss #lightbox",
		"captions": ["Gloss coat cured overnight.", "%s catching the light.", "Softbox test shot."]},
	"newbuilder_noor": {"kits": ["wolf", "rhino", "lion"], "tags": "#beginner #firstkit",
		"captions": ["My first %s! Be kind.", "Took all weekend but it is done.", "Is it normal to be this proud?"]},
}
const REMARKS := ["Great build!", "Love the pose.", "That is going on my list.", "Clean work.", "Shelf goals.", "The paint on this!", "Which kit is that?",
	"Saving this for later.", "Nice angle.", "How long did the build take?", "Those joints are tight.", "Following you for more."]
const REACH := {"fossil_fern": 1.2, "gunmetal_gus": 1.0, "beastframe_bea": 1.4, "nippers_ned": 0.7, "sprue_queen": 1.1, "topcoat_tina": 1.3,
	"kitbash_kai": 0.9, "pegleg_pia": 0.8, "glossy_gabe": 1.5, "newbuilder_noor": 0.4}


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
		var age := clock - s * EVERY
		var comments := []
		for i in mini(1 + int(age / 90.0), 4):          # a post gathers comments as time passes
			var other: String = names[r.randi() % names.size()]
			if other != who:
				comments.append([other, REMARKS[r.randi() % REMARKS.size()]])
		out.append({"key": "g%d" % s, "who": who, "mine": false, "kit": kit, "art": "cover" if r.randf() < 0.65 else "side",
			"likes": int((30 + r.randi() % 160) * float(REACH.get(who, 1.0)) * (1.0 - exp(-age / 300.0)) + 1.0 + age / 60.0),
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
