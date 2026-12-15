class_name KitDefs
extends RefCounted
## Everything that differs between kits: files, how parts group into modules, build order, paint regions.

const IDS := ["wolf", "rhino"]
static var selected := ""


static func get_def(id: String) -> Dictionary:
	if id == "rhino":
		return {
			"id": "rhino", "price": 250, "need_followers": 20, "title": "Rhino Mech", "blurb": "29 parts - heavy, with twin cannons and radars",
			"assembled": "res://assets/kits/rhino/rhino_blockout.glb", "flat": "res://assets/kits/rhino/rhino_parts_flat.glb",
			"markers": RhinoMarkers.JSON_TEXT, "stickers": "",
			"module_fn": Callable(KitDefs, "rhino_module"),
			"albedo": "res://assets/kits/rhino/rhino_albedo.png",
			"step_order": ["Body", "Head", "Front Leg L", "Front Leg R", "Hind Leg L", "Hind Leg R", "Missile L", "Missile R", "Turret", "Cannons", "Radar L", "Radar R", "Rear Deck"],
			"pad_order": ["Head", "Front Leg L", "Front Leg R", "Hind Leg L", "Hind Leg R", "Missile L", "Missile R", "Turret", "Cannons", "Radar L", "Radar R", "Rear Deck"],
			"paint_steps": [
				{"name": "Body", "prefix": ["Body"]},
				{"name": "Legs & feet", "prefix": ["Leg_", "Side_Shoulder"]},
				{"name": "Head & horn", "prefix": ["Head"]},
				{"name": "Weapons & sensors", "prefix": ["Top_", "Side_Missile"]},
			],
			"design": "Rhino Mech",
			"stage_center": Vector3(0, 3.2, 0), "stage_dist": 17.0, "finish_dist": 11.5,
		}
	return {
		"id": "wolf", "price": 0, "need_followers": 0, "title": "Wolf Mech", "blurb": "27 parts - a fast, light starter kit",
		"assembled": "res://assets/kits/wolf/wolf_blockout.glb", "flat": "res://assets/kits/wolf/wolf_parts_flat.glb",
		"markers": WolfMarkers.JSON_TEXT, "stickers": "res://assets/kits/wolf/wolf_stickers.glb",
		"module_fn": Callable(Kit, "module_name"),
		"albedo": "res://assets/kits/wolf/wolf_albedo.png",
		"step_order": Kit.STEP_ORDER, "pad_order": Kit.PAD_ORDER, "paint_steps": Kit.PAINT_STEPS,
		"design": "Arctic Wolf",
		"stage_center": Vector3(0, 2.5, 0), "stage_dist": 16.0, "finish_dist": 10.5,
	}


static func rhino_module(n: String) -> String:
	var side := ""
	for t in n.split("_"):
		if t == "L" or t == "R":
			side = t
	if n.begins_with("Head"):
		return "Head"
	if n.begins_with("Top_Cannon"):
		return "Cannons"
	if n.begins_with("Top_Turret"):
		return "Turret"
	if n.begins_with("Top_Radar"):
		return "Radar " + side
	if n.begins_with("Top_Antenna") or n.begins_with("Top_Rear"):
		return "Rear Deck"
	if n.begins_with("Side_Missile"):
		return "Missile " + side
	if n.begins_with("Side_Shoulder_Front") or n.begins_with("Leg_Front"):
		return "Front Leg " + side
	if n.begins_with("Side_Shoulder_Hind") or n.begins_with("Leg_Hind"):
		return "Hind Leg " + side
	return "Body"
