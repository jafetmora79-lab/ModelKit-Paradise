class_name KitPlan
extends RefCounted
## Turns a kit definition into the physical things a real kit has: runners with letters, permanent part IDs (A01, B04...),
## bags, a flat layout of the runners on the cutting mat and the text of every manual step.
## Fully generic: it only needs the part names and the kit's module function, so every kit gets a manual from the same code.
## Kits whose pipeline already produced runners/IDs (lion, rhino, scorpion) keep theirs; only the bags and layout are added.

const LETTERS := "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
const RUNNER_W := 9.0          # packing width of one runner, world units
const GAP := 1.7


## Adds def["numbers"], ["runners"], ["steps"], ["bags"], ["layout"] (key -> Vector2 on the mat) and ["mat_size"].
static func make(def: Dictionary) -> void:
	if def.has("layout"):
		return
	var flat := (load(def["flat"]) as PackedScene).instantiate() as Node3D
	var meshes: Array[MeshInstance3D] = []
	_collect(flat, meshes)
	var fn: Callable = def["module_fn"]
	var by_module := {}
	for mi in meshes:
		var nm := String(mi.name)
		var m: String = fn.call(nm)
		if not by_module.has(m):
			by_module[m] = []
		(by_module[m] as Array).append(mi)
	var order: Array = def.get("step_order", by_module.keys())
	var mods: Array = []
	for m in order:
		if by_module.has(m):
			mods.append(m)
	for m in by_module:
		if not mods.has(m):
			mods.append(m)
	var pipeline := def.has("runners") and def.has("numbers")
	var runners: Dictionary = {}
	var numbers: Dictionary = {}
	if pipeline:
		runners = (def["runners"] as Dictionary).duplicate(true)
		numbers = def["numbers"]
	else:
		# runner = function group: both sides of a limb share a runner ("Front Leg L" + "Front Leg R" -> one runner)
		var groups: Array = []
		var group_of := {}
		for m in mods:
			var g := _function_key(m)
			if not group_of.has(g):
				group_of[g] = []
				groups.append(g)
			(group_of[g] as Array).append(m)
		for gi in groups.size():
			var letter := LETTERS[gi]
			var names: Array = []
			for m in group_of[groups[gi]]:
				for mi in by_module[m]:
					names.append(String(mi.name))
			names.sort()
			runners[groups[gi]] = {"letter": letter, "parts": names}
			for i in names.size():
				numbers[names[i]] = "%s%02d" % [letter, i + 1]
		def["numbers"] = numbers
		def["runners"] = runners
	# bags: two runners per bag, in build order
	var rn_order: Array = []
	for m in mods:
		for rn in runners:
			if (runners[rn]["parts"] as Array).any(func(k): return by_module.has(m) and (by_module[m] as Array).any(func(mi): return String(mi.name) == k)) and not rn_order.has(rn):
				rn_order.append(rn)
	for rn in runners:
		if not rn_order.has(rn):
			rn_order.append(rn)
	var bags: Array = []
	for i in range(0, rn_order.size(), 2):
		var rs: Array = []
		for j in range(i, mini(i + 2, rn_order.size())):
			rs.append(runners[rn_order[j]]["letter"])
		bags.append({"name": "Bag %d" % (bags.size() + 1), "runners": rs})
	def["bags"] = bags
	# the text of every module step
	if not pipeline:
		var steps: Array = []
		for m in mods:
			var ids: Array = []
			var runner_letter := ""
			for rn in runners:
				for k in runners[rn]["parts"]:
					if fn.call(k) == m:
						ids.append(numbers[k])
						runner_letter = runners[rn]["letter"]
			ids.sort()
			var lines: Array = []
			lines.append("Clip %s from runner %s." % [", ".join(ids), runner_letter])
			if m == "Body":
				lines.append("Plug %s together in order in the assembly area." % " -> ".join(ids))
			else:
				lines.append("Plug %s together on the build pad (number order)." % " -> ".join(ids) if ids.size() > 1 else "Single piece: nothing to assemble.")
				lines.append("Carry the finished %s to the model and press it on." % m)
			steps.append({"module": m, "runner": runner_letter, "parts": [], "text": lines})
		def["steps"] = steps
	# shelf-pack each runner, then place the runners in a grid on the cutting mat
	var sizes := {}
	for mi in meshes:
		var bb := mi.get_aabb()
		sizes[String(mi.name)] = bb
	var layout := {}
	var rect: Dictionary = {}
	for rn in runners:
		var names: Array = (runners[rn]["parts"] as Array).duplicate()
		names.sort_custom(func(a, b): return (sizes[a] as AABB).size.y > (sizes[b] as AABB).size.y)
		var x := 0.0
		var y := 0.0
		var row_h := 0.0
		var wmax := 0.0
		var local := {}
		for k in names:
			var s: AABB = sizes[k]
			if x > 0.0 and x + s.size.x > RUNNER_W:
				x = 0.0
				y += row_h + GAP
				row_h = 0.0
			local[k] = Vector2(x, y)
			x += s.size.x + GAP
			row_h = maxf(row_h, s.size.y)
			wmax = maxf(wmax, x - GAP)
		rect[rn] = Vector2(wmax, y + row_h)
		layout[rn] = local
	var cols := 3
	var cx := 0.0
	var cy := 0.0
	var row_h2 := 0.0
	var mat_w := 0.0
	var i := 0
	var pos := {}
	for rn in runners:
		var r: Vector2 = rect[rn]
		if i > 0 and i % cols == 0:
			cx = 0.0
			cy += row_h2 + 2.2
			row_h2 = 0.0
		pos[rn] = Vector2(cx, cy)
		cx += r.x + 2.2
		mat_w = maxf(mat_w, cx)
		row_h2 = maxf(row_h2, r.y)
		i += 1
	var final_layout := {}
	for rn in runners:
		for k in layout[rn]:
			final_layout[k] = (pos[rn] as Vector2) + (layout[rn][k] as Vector2) + Vector2(0.6, 0.6)
	def["layout"] = final_layout
	def["mat_size"] = Vector2(mat_w + 0.6, cy + row_h2 + 1.6)
	flat.queue_free()


static func _collect(n: Node, out: Array[MeshInstance3D]) -> void:
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		_collect(c, out)


## "Front Leg L" -> "Front Leg"; "Pod R" -> "Pod"; "Leg 2 R" -> "Leg 2"
static func _function_key(m: String) -> String:
	if m.ends_with(" L") or m.ends_with(" R"):
		return m.substr(0, m.length() - 2)
	return m


static func runner_letter_of(def: Dictionary, part: String) -> String:
	var id: String = def["numbers"].get(part, "")
	return id.substr(0, 1)


static func bag_of_runner(def: Dictionary, letter: String) -> int:
	var bags: Array = def.get("bags", [])
	for i in bags.size():
		if (bags[i]["runners"] as Array).has(letter):
			return i
	return 0


## Product metadata for packaging and booklet (every field can be overridden in the kit def).
static func meta(def: Dictionary, part_count: int) -> Dictionary:
	var idx := KitDefs.IDS.find(String(def.get("id", "")))
	var diff := "LEVEL 1 - BEGINNER" if part_count < 36 else ("LEVEL 2 - INTERMEDIATE" if part_count < 60 else "LEVEL 3 - ADVANCED")
	return {
		"title": String(def.get("title", "Kit")),
		"designation": String(def.get("designation", "MK-%02d" % (idx + 1))),
		"collection": String(def.get("collection", "BEAST FRAME SERIES")),
		"scale": String(def.get("scale", "1/35")),
		"difficulty": String(def.get("difficulty", diff)),
		"parts": str(part_count),
		"cover_yaw": float(def.get("cover_yaw", 38.0)),
	}
