class_name PartMerge
extends RefCounted
## Shared small-part rule (decided by tools/merge_small_parts.gd, relative to each kit's own part sizes).
## Tiny decorative pieces become part of the neighbouring part they sit on: same meshes, UVs, normals, materials and
## position, just no separate runner entry / gate / number. Everything that names parts is updated here.

static var disabled := false

## kit id -> { tiny part : part it is merged into }
const MAP := {
	"cheetah": {
		"Chassis_Block_01": "Chassis_Group_01",
		"Chassis_Block_03": "Chassis_Group_02",
		"Front_Leg_R_Block_01": "Front_Leg_R_Group_02",
	},
	"lobster": {
		"Leg_1_L_Block_03": "Leg_1_L_Block_01",
		"Leg_1_L_Disc_01": "Leg_1_L_Block_01",
		"Tail_Block_03": "Tail_Block_04",
	},
	"scorpion": {
		"Leg_1_L_Plate_01": "Leg_1_L_Block_03",
		"Leg_1_R_Plate_01": "Leg_1_R_Group_02",
		"Leg_2_L_Block_01": "Leg_2_L_Group_01",
		"Leg_2_L_Block_03": "Leg_2_L_Group_01",
		"Leg_2_L_Plate_01": "Leg_2_L_Group_01",
		"Leg_2_R_Block_03": "Leg_2_R_Group_01",
		"Leg_3_L_Block_01": "Leg_3_L_Group_01",
		"Leg_3_R_Block_01": "Leg_3_R_Block_02",
	},
}


static var _cache := {}


## Small-part merges plus parts that touch nothing and were fused into a neighbour by the contact analysis (tools/kitpipe/kit_contacts.py),
## each resolved to its final owner.
static func map_for(id: String) -> Dictionary:
	if disabled:
		return {}
	if not _cache.has(id):
		var m: Dictionary = (MAP.get(id, {}) as Dictionary).duplicate()
		for k in VerifiedGraph.absorb(id):
			m[k] = VerifiedGraph.absorb(id)[k]
		var out := {}
		for k in m:
			var r: String = m[k]
			var guard := 0
			while m.has(r) and guard < 8:
				r = m[r]
				guard += 1
			out[k] = r
		_cache[id] = out
	return _cache[id]


## Old save / data key -> the key that exists now.
static func migrate(id: String, key: String) -> String:
	return map_for(id).get(key, key)


## Rewrites the pipeline data of one kit: modules, numbers, runners, steps and connector markers.
static func apply(id: String, kd: Dictionary) -> void:
	var map := map_for(id)
	if map.is_empty() or kd.has("merged"):
		return
	kd["merged"] = map
	for k in map:
		(kd["modules"] as Dictionary).erase(k)
	# connectors of an absorbed part now belong to its parent; connections inside one part disappear
	var mk := []
	for m in kd["markers"]:
		var a: String = map.get(m["a"], m["a"])
		var b: String = map.get(m["b"], m["b"])
		if a == b:
			continue
		m["a"] = a
		m["b"] = b
		mk.append(m)
	kd["markers"] = mk
	# runner parts and part numbers: remove the absorbed ones, close the gaps (A01, A02 ... stay consecutive)
	var renum := {}
	var old_numbers: Dictionary = kd["numbers"]
	for rn in kd["runners"]:
		var r: Dictionary = kd["runners"][rn]
		r["parts"] = (r["parts"] as Array).filter(func(k): return not map.has(k))
		var letter: String = r["letter"]
		var i := 1
		for k in r["parts"]:
			var fresh := "%s%02d" % [letter, i]
			renum[old_numbers.get(k, "")] = fresh
			i += 1
	var numbers := {}
	for k in old_numbers:
		if not map.has(k):
			numbers[k] = renum.get(old_numbers[k], old_numbers[k])
	kd["numbers"] = numbers
	var gone := []
	for k in map:
		gone.append(old_numbers.get(k, ""))
	var rx := RegEx.create_from_string("\\b([A-Z]\\d\\d)\\b")
	for st in kd["steps"]:
		st["parts"] = (st["parts"] as Array).filter(func(k): return not map.has(k))
		var lines := []
		for line in st["text"]:
			var found := rx.search_all(line)
			var tokens := found.map(func(x): return x.get_string())
			if tokens.any(func(t): return gone.has(t)):
				if (line as String).begins_with("Clip "):
					var keep := tokens.filter(func(t): return not gone.has(t))
					if keep.is_empty():
						continue
					line = "Clip %s from runner %s." % [", ".join(keep), st.get("runner", "")]
				else:
					continue                       # a fitting step for a part that is now one with its neighbour
			lines.append(rx.sub(line, "", true) if false else _renumber(line, renum, rx))
		st["text"] = lines


static func _renumber(line: String, renum: Dictionary, rx: RegEx) -> String:
	var out := ""
	var at := 0
	for m in rx.search_all(line):
		out += line.substr(at, m.get_start() - at) + renum.get(m.get_string(), m.get_string())
		at = m.get_end()
	return out + line.substr(at)
