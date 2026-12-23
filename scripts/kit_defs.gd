class_name KitDefs
extends RefCounted
## Everything that differs between kits: files, how parts group into modules, build order, paint regions.

const Demo := preload("res://scripts/demo.gd")
const ALL := ["wolf", "rhino", "lion", "scorpion", "cheetah", "hyena", "panther", "bull", "lobster", "ironjaw", "rex", "ironcrest", "riftspine", "shatterback", "hellhorn", "phantom", "ravager", "bastion", "velocity", "eclipse", "azure_emperor", "seraph", "ronin", "chibi_phantom", "chibi_eclipse", "reaper"]
## The kits of this version of the game: all of them, or the demo's.
static var IDS: Array = Demo.KITS if Demo.on() else ALL
## Mythic Frame Series (premium): [title, designation, price, followers needed, blurb]
const MYTHIC := {
	"azure_emperor": ["Azure Emperor", "MF-01", 1800, 450, "sapphire eastern dragon with horns, dorsal blades and a flame-crest tail"],
}
## Prehistoric Assault Series: [title, designation, price, followers needed, blurb]
const DINOS := {
	"rex": ["Rex Havoc", "PX-01", 900, 150, "mechanical tyrannosaurus with a cockpit and segmented tail"],
	"ironcrest": ["Ironcrest", "PX-02", 950, 180, "armoured triceratops with three horns and a modular frill"],
	"riftspine": ["Riftspine", "PX-03", 1000, 210, "spinosaurus with seven dorsal radiator panels"],
	"shatterback": ["Shatterback", "PX-04", 1050, 240, "stegosaurus with mounted back plates and tail spikes"],
	"hellhorn": ["Hellhorn", "PX-05", 1100, 270, "horned carnotaurus, light and fast"],
}
## Neural Frame Series (humanoid mechas): [title, designation, price, followers needed, blurb]
const MECHAS := {
	"phantom": ["Phantom", "NF-01", 1200, 300, "black and tan humanoid frame with T-pin armour and posable joints"],
	"ravager": ["Ravager", "NF-02", 1300, 330, "red and white assault frame with heavy shoulder and shin armour"],
	"bastion": ["Bastion", "NF-03", 1400, 360, "yellow and grey heavy frame with layered leg armour"],
	"velocity": ["Velocity", "NF-04", 1500, 390, "blue and white high-speed frame with swept shoulder fins"],
	"eclipse": ["Eclipse", "NF-05", 1600, 420, "purple and white stealth frame with bronze trim and blade skirts"],
	"seraph": ["Seraph", "NF-06", 2000, 500, "winged white and gold frame with feather-blade wings, a halo crest and a backpack mount"],
	"chibi_phantom": ["Chibi Phantom", "CF-01", 700, 150, "chibi black and gold frame with a big helmet, swept wing blades and a backpack"],
	"chibi_eclipse": ["Chibi Eclipse", "CF-02", 700, 150, "chibi purple and white frame with a crested helmet and flared hip skirt"],
	"reaper": ["Reaper", "NF-08", 2000, 500, "winged black, white and violet frame with blade-feather wings, a V crest and a war scythe"],
	"ronin": ["Ronin", "NF-07", 2000, 500, "samurai frame in navy and gold lamellar armour with a katana and wakizashi on the left hip"],
}
static var selected := ""


static var _pdata := {}


## MagnaFit rollout: a kit whose parts were re-manufactured keeps a frozen copy of the previous production data ("<id>_legacy").
## An unfinished build saved with the old part names keeps using that copy until it is finished or discarded, so no progress is lost.
const LEGACY_KITS := ["lion", "rhino", "cheetah", "hyena", "panther", "bull", "scorpion", "lobster"]
static var _legacy_cache := {}


## [previous data, current data] for a re-manufactured kit.
static func _legacy_pair(id: String) -> Array:
	match id:
		"lion": return [LionLegacyKitData.JSON_TEXT, LionKitData.JSON_TEXT]
		"rhino": return [RhinoLegacyKitData.JSON_TEXT, RhinoKitData.JSON_TEXT]
		"cheetah": return [CheetahLegacyKitData.JSON_TEXT, CheetahKitData.JSON_TEXT]
		"hyena": return [HyenaLegacyKitData.JSON_TEXT, HyenaKitData.JSON_TEXT]
		"panther": return [PantherLegacyKitData.JSON_TEXT, PantherKitData.JSON_TEXT]
		"bull": return [BullLegacyKitData.JSON_TEXT, BullKitData.JSON_TEXT]
		"scorpion": return [ScorpionLegacyKitData.JSON_TEXT, ScorpionKitData.JSON_TEXT]
		"lobster": return [LobsterLegacyKitData.JSON_TEXT, LobsterKitData.JSON_TEXT]
	return []


static func uses_legacy(id: String) -> bool:
	if not LEGACY_KITS.has(id):
		return false
	var path := Profile.build(id)
	if not FileAccess.file_exists(path):
		SafeSave.read(path)          # an interrupted save: put the good copy back before looking at it
	if not SafeSave.exists(path):
		return false
	var stamp := FileAccess.get_modified_time(path)
	if _legacy_cache.has(id) and _legacy_cache[id][0] == stamp:
		return _legacy_cache[id][1]
	var text := FileAccess.get_file_as_string(path)
	var pair := _legacy_pair(id)
	var old: Dictionary = JSON.parse_string(pair[0])["numbers"]
	var cur: Dictionary = JSON.parse_string(pair[1])["numbers"]
	var legacy := false
	for k in old:
		if not cur.has(k) and text.contains("\"%s\"" % k):
			legacy = true
			break
	_legacy_cache[id] = [stamp, legacy]
	return legacy


static func effective_id(id: String) -> String:
	return id + "_legacy" if uses_legacy(id) else id


static func pipeline_data(id: String) -> Dictionary:
	id = effective_id(id)
	if not _pdata.has(id):
		_pdata[id] = JSON.parse_string({"lion_legacy": LionLegacyKitData.JSON_TEXT, "rhino_legacy": RhinoLegacyKitData.JSON_TEXT, "cheetah_legacy": CheetahLegacyKitData.JSON_TEXT, "hyena_legacy": HyenaLegacyKitData.JSON_TEXT, "panther_legacy": PantherLegacyKitData.JSON_TEXT, "bull_legacy": BullLegacyKitData.JSON_TEXT, "scorpion_legacy": ScorpionLegacyKitData.JSON_TEXT, "lobster_legacy": LobsterLegacyKitData.JSON_TEXT, "rhino": RhinoKitData.JSON_TEXT, "scorpion": ScorpionKitData.JSON_TEXT, "cheetah": CheetahKitData.JSON_TEXT, "hyena": HyenaKitData.JSON_TEXT,
			"panther": PantherKitData.JSON_TEXT, "bull": BullKitData.JSON_TEXT, "lobster": LobsterKitData.JSON_TEXT, "ironjaw": IronjawKitData.JSON_TEXT, "rex": RexKitData.JSON_TEXT,
			"ironcrest": IroncrestKitData.JSON_TEXT, "riftspine": RiftspineKitData.JSON_TEXT, "shatterback": ShatterbackKitData.JSON_TEXT, "hellhorn": HellhornKitData.JSON_TEXT,
			"phantom": PhantomKitData.JSON_TEXT, "ravager": RavagerKitData.JSON_TEXT,
			"bastion": BastionKitData.JSON_TEXT, "velocity": VelocityKitData.JSON_TEXT,
			"eclipse": EclipseKitData.JSON_TEXT, "azure_emperor": AzureEmperorKitData.JSON_TEXT, "seraph": SeraphKitData.JSON_TEXT, "reaper": ReaperKitData.JSON_TEXT, "ronin": RoninKitData.JSON_TEXT, "chibi_phantom": Chibi_phantomKitData.JSON_TEXT, "chibi_eclipse": Chibi_eclipseKitData.JSON_TEXT}.get(id, LionKitData.JSON_TEXT))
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


static func rex_module(n: String) -> String:
	return _pipeline_module("rex", n)


static func ironcrest_module(n: String) -> String:
	return _pipeline_module("ironcrest", n)


static func riftspine_module(n: String) -> String:
	return _pipeline_module("riftspine", n)


static func shatterback_module(n: String) -> String:
	return _pipeline_module("shatterback", n)


static func hellhorn_module(n: String) -> String:
	return _pipeline_module("hellhorn", n)


static func phantom_module(n: String) -> String:
	return _pipeline_module("phantom", n)


static func ravager_module(n: String) -> String:
	return _pipeline_module("ravager", n)


static func bastion_module(n: String) -> String:
	return _pipeline_module("bastion", n)


static func velocity_module(n: String) -> String:
	return _pipeline_module("velocity", n)


static func eclipse_module(n: String) -> String:
	return _pipeline_module("eclipse", n)


static func _pipeline_module(id: String, n: String) -> String:
	var m: String = pipeline_data(id)["modules"].get(n, "Chassis")
	return "Body" if m == "Chassis" else m


static func azure_emperor_module(n: String) -> String:
	return _pipeline_module("azure_emperor", n)


static func reaper_module(n: String) -> String:
	return _pipeline_module("reaper", n)


static func seraph_module(n: String) -> String:
	return _pipeline_module("seraph", n)


static func ronin_module(n: String) -> String:
	return _pipeline_module("ronin", n)


static func chibi_phantom_module(n: String) -> String:
	return _pipeline_module("chibi_phantom", n)


static func chibi_eclipse_module(n: String) -> String:
	return _pipeline_module("chibi_eclipse", n)


static func get_def(id: String) -> Dictionary:
	var def := _get_def(id)
	if Demo.on():                          # every kit is there to be tried, without saving up for it
		def["price"] = 0
		def["need_followers"] = 0
	return def


static func _get_def(id: String) -> Dictionary:
	if id != "wolf":
		var eid := effective_id(id)
		var kd := pipeline_data(id)
		var order: Array = ["Body"]
		for m in kd["assembly_order"]:
			if m != "Chassis":
				order.append(m)
		var mecha: bool = MECHAS.has(id)
		var mythic: bool = MYTHIC.has(id)
		var dino: Array = DINOS.get(id, MECHAS.get(id, MYTHIC.get(id, [])))
		var meta: Array = [dino[0], dino[2], dino[3], dino[4], "", [], "", [], 2.8] if not dino.is_empty() else {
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
		var paint: Array = [
			{"name": "Body", "prefix": [meta[4]]},
			{"name": "Legs", "prefix": meta[5]},
			{"name": "Head / claws", "prefix": [meta[6]]},
			{"name": "Tail & extras", "prefix": meta[7]},
		]
		if id == "reaper":
			paint = [{"name": "Torso and skirt", "prefix": ["Chest", "Abdomen", "Waist", "Hips", "Skirt", "Backpack", "Neck"]}, {"name": "Shoulders and arms", "prefix": ["Shoulder", "Arm_"]},
				{"name": "Legs", "prefix": ["Leg_"]}, {"name": "Head", "prefix": ["Head", "Helmet", "Face"]}, {"name": "Wings", "prefix": ["Wing"]}, {"name": "Scythe", "prefix": ["Scythe"]}]
		elif id == "seraph":
			paint = [{"name": "Torso and skirt", "prefix": ["Chest", "Abdomen", "Waist", "Hips", "Skirt", "Backpack", "Neck"]}, {"name": "Shoulders and arms", "prefix": ["Shoulder", "Arm_"]},
				{"name": "Legs", "prefix": ["Leg_"]}, {"name": "Head", "prefix": ["Head", "Helmet", "Face"]}, {"name": "Wings", "prefix": ["Wing"]}]
		elif id.begins_with("chibi_"):
			paint = [{"name": "Torso", "prefix": ["Chest", "Waist", "Hips", "Backpack"]}, {"name": "Arms", "prefix": ["Arm_"]}, {"name": "Legs", "prefix": ["Leg_"]}, {"name": "Head", "prefix": ["Head", "Helmet", "Face"]}]
		elif id == "ronin":
			paint = [{"name": "Torso and skirt", "prefix": ["Chest", "Backplate", "Waist", "Hips", "Obi", "Skirt", "Neck"]}, {"name": "Shoulders and arms", "prefix": ["Shoulder", "Sode", "Arm_"]},
				{"name": "Legs", "prefix": ["Leg_"]}, {"name": "Helmet", "prefix": ["Head", "Helmet", "Face"]}, {"name": "Swords", "prefix": ["Daisho"]}]
		elif mecha:
			paint = [{"name": "Chassis", "prefix": ["Torso", "Pelvis"]}, {"name": "Arms", "prefix": ["Arm_"]},
				{"name": "Legs", "prefix": ["Leg_"]}, {"name": "Head", "prefix": ["Head"]}]
		elif mythic:
			paint = [{"name": "Body", "prefix": ["Chest", "Body", "Hips", "Neck"]}, {"name": "Legs", "prefix": ["Leg_"]},
				{"name": "Head", "prefix": ["Head"]}, {"name": "Blades and tail", "prefix": ["Blades", "Tail"]}]
		elif not dino.is_empty():
			paint = [{"name": "Skeleton", "prefix": ["Torso", "Pelvis"]}, {"name": "Limbs", "prefix": ["Leg_", "Arm_"]},
				{"name": "Head", "prefix": ["Head", "Neck", "Frill"]}, {"name": "Armour and tail", "prefix": ["Armour", "Tail"]}]
		var def := {
			"id": id, "price": meta[1], "need_followers": meta[2],
			"title": meta[0],
			"blurb": ("%d parts - " + meta[3]) % kd["numbers"].size(),
			# "flat" is the same scene: KitPlan lays the tray out itself, so a second copy of the meshes would only cost disk and memory
			"assembled": "res://assets/kits/%s/%s_blockout.glb" % [eid, eid], "flat": "res://assets/kits/%s/%s_blockout.glb" % [eid, eid],
			"legacy": eid != id, "solid_inside": eid != id,
			"markers": JSON.stringify(kd["markers"]), "stickers": "",
			"module_fn": Callable(KitDefs, id + "_module"),
			"albedo": "res://assets/kits/%s/%s_albedo.png" % [id, id],
			"step_order": order, "pad_order": order.slice(1),
			"paint_steps": paint,
			"design": meta[0], "workflow": true, "blueprint": bool(kd.get("blueprint", false)),
			"numbers": kd["numbers"], "runners": kd["runners"], "steps": kd["steps"],
			"stage_center": Vector3(0, meta[8], 0), "stage_dist": 17.0, "finish_dist": 11.5,
		}
		if not dino.is_empty():
			def["designation"] = dino[1]
			def["collection"] = "MYTHIC FRAME SERIES" if mythic else ("CHIBI FRAME SERIES" if id.begins_with("chibi_") else "NEURAL FRAME SERIES" if mecha else "PREHISTORIC ASSAULT SERIES")
			def["difficulty"] = "LEVEL 3 - ADVANCED"
		return def
	return {
		"id": "wolf", "price": 0, "need_followers": 0, "title": "Wolf Mech", "blurb": "27 parts - a fast, light starter kit",
		"assembled": "res://assets/kits/wolf/wolf_blockout.glb", "flat": "res://assets/kits/wolf/wolf_blockout.glb",
		"markers": WolfMarkers.JSON_TEXT, "stickers": "res://assets/kits/wolf/wolf_stickers.glb",
		"module_fn": Callable(Kit, "module_name"),
		"albedo": "res://assets/kits/wolf/wolf_albedo.png",
		"step_order": Kit.STEP_ORDER, "pad_order": Kit.PAD_ORDER, "paint_steps": Kit.PAINT_STEPS,
		"design": "Arctic Wolf", "workflow": true,
		"stage_center": Vector3(0, 2.5, 0), "stage_dist": 16.0, "finish_dist": 10.5,
	}
