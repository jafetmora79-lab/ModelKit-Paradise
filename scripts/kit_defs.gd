class_name KitDefs
extends RefCounted
## Everything that differs between kits: files, how parts group into modules, build order, paint regions.

const IDS := ["wolf", "rhino", "lion", "scorpion", "cheetah", "hyena", "panther", "bull", "lobster", "ironjaw"]
static var selected := ""


static var _pdata := {}


static func pipeline_data(id: String) -> Dictionary:
	if not _pdata.has(id):
		_pdata[id] = JSON.parse_string({"rhino": RhinoKitData.JSON_TEXT, "scorpion": ScorpionKitData.JSON_TEXT, "cheetah": CheetahKitData.JSON_TEXT, "hyena": HyenaKitData.JSON_TEXT,
			"panther": PantherKitData.JSON_TEXT, "bull": BullKitData.JSON_TEXT, "lobster": LobsterKitData.JSON_TEXT, "ironjaw": IronjawKitData.JSON_TEXT}.get(id, LionKitData.JSON_TEXT))
		PartMerge.apply(id, _pdata[id])
		VerifiedGraph.apply(id, _pdata[id])
	return _pdata[id]


static func lion_module(n: String) -> String:
	return _pipeline_module("lion", n)


static func rhino_module(n: String) -> String:
	return _pipeline_module("rhino", n)


static func scorpion_module(n: String) -> String:
	return _pipeline_module("scorpion", n)


static func cheetah_module(n: String) -> String:
	return _pipeline_module("cheetah", n)


static func hyena_module(n: String) -> String:
	return _pipeline_module("hyena", n)


static func panther_module(n: String) -> String:
	return _pipeline_module("panther", n)


static func bull_module(n: String) -> String:
	return _pipeline_module("bull", n)


static func lobster_module(n: String) -> String:
	return _pipeline_module("lobster", n)


static func ironjaw_module(n: String) -> String:
	return _pipeline_module("ironjaw", n)


static func _pipeline_module(id: String, n: String) -> String:
	var m: String = pipeline_data(id)["modules"].get(n, "Chassis")
	return "Body" if m == "Chassis" else m


static func get_def(id: String) -> Dictionary:
	if id != "wolf":
		var kd := pipeline_data(id)
		var order: Array = ["Body"]
		for m in kd["assembly_order"]:
			if m != "Chassis":
				order.append(m)
		var meta: Array = {
			"lion": ["Sabertooth Lion", 150, 5, "cannon-backed lion with a fused mane", "Chassis", ["Front_Leg", "Hind_Leg"], "Head", ["Tail", "Top_Mount"], 3.0],
			"rhino": ["Rhino Mech", 250, 20, "heavy armoured rhino", "Chassis", ["Front_Leg", "Hind_Leg"], "Head", ["Tail", "Top_Mount"], 3.2],
			"scorpion": ["Venomstrike Scorpion", 350, 35, "six legs, twin pincers and a stinger tail", "Chassis", ["Leg_"], "Pincer", ["Tail"], 2.6],
			"cheetah": ["Sunstreak Cheetah", 400, 45, "lean sprinter with yellow armour", "Chassis", ["Front_Leg", "Hind_Leg"], "Head", ["Tail", "Top_Mount"], 3.0],
			"hyena": ["Ashfang Hyena", 450, 55, "spiked-back hyena with a curved tail blade", "Chassis", ["Front_Leg", "Hind_Leg"], "Head", ["Tail", "Top_Mount"], 3.0],
			"panther": ["Nightprowl Panther", 500, 65, "stealth panther with a top mount", "Chassis", ["Front_Leg", "Hind_Leg"], "Head", ["Tail", "Top_Mount"], 3.0],
			"bull": ["Ironhorn Bull", 600, 80, "heavy charging bull", "Chassis", ["Front_Leg", "Hind_Leg"], "Head", ["Tail", "Top_Mount"], 3.2],
			"lobster": ["Tidebreaker Lobster", 700, 100, "six legs, crusher claws and a fan tail", "Chassis", ["Leg_"], "Pincer", ["Tail"], 2.6],
			"ironjaw": ["Ironjaw Komodo", 800, 120, "armoured komodo dragon with a cockpit and segmented tail", "Chassis", ["Leg_"], "Head", ["Tail"], 2.4],
		}[id]
		return {
			"id": id, "price": meta[1], "need_followers": meta[2],
			"title": meta[0],
			"blurb": ("%d parts - " + meta[3]) % kd["numbers"].size(),
			"assembled": "res://assets/kits/%s/%s_blockout.glb" % [id, id], "flat": "res://assets/kits/%s/%s_parts_flat.glb" % [id, id],
			"markers": JSON.stringify(kd["markers"]), "stickers": "",
			"module_fn": Callable(KitDefs, id + "_module"),
			"albedo": "res://assets/kits/%s/%s_albedo.png" % [id, id],
			"step_order": order, "pad_order": order.slice(1),
			"paint_steps": [
				{"name": "Body", "prefix": [meta[4]]},
				{"name": "Legs", "prefix": meta[5]},
				{"name": "Head / claws", "prefix": [meta[6]]},
				{"name": "Tail & extras", "prefix": meta[7]},
			],
			"design": meta[0], "workflow": true, "blueprint": bool(kd.get("blueprint", false)),
			"numbers": kd["numbers"], "runners": kd["runners"], "steps": kd["steps"],
			"stage_center": Vector3(0, meta[8], 0), "stage_dist": 17.0, "finish_dist": 11.5,
		}
	return {
		"id": "wolf", "price": 0, "need_followers": 0, "title": "Wolf Mech", "blurb": "27 parts - a fast, light starter kit",
		"assembled": "res://assets/kits/wolf/wolf_blockout.glb", "flat": "res://assets/kits/wolf/wolf_parts_flat.glb",
		"markers": WolfMarkers.JSON_TEXT, "stickers": "res://assets/kits/wolf/wolf_stickers.glb",
		"module_fn": Callable(Kit, "module_name"),
		"albedo": "res://assets/kits/wolf/wolf_albedo.png",
		"step_order": Kit.STEP_ORDER, "pad_order": Kit.PAD_ORDER, "paint_steps": Kit.PAINT_STEPS,
		"design": "Arctic Wolf", "workflow": true,
		"stage_center": Vector3(0, 2.5, 0), "stage_dist": 16.0, "finish_dist": 10.5,
	}
