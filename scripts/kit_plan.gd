class_name KitPlan
extends RefCounted
## Turns a kit definition into the physical things a real kit has: runners with letters, permanent part IDs (A01, B04...),
## bags, a flat layout of the runners on the cutting mat and the text of every manual step.
## Fully generic: it only needs the part names and the kit's module function, so every kit gets a manual from the same code.
## Kits whose pipeline already produced runners/IDs (lion, rhino, scorpion) keep theirs; only the bags and layout are added.

const LETTERS := "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
const RUNNER_W := 9.0          # packing width of one runner, world units
const GAP_X := 1.0             # between parts in a row: a branch bar and two gates
const GAP_Y := 1.45            # between rows: number tab, bar and gate
const MAX_RUNNER_W := 11.4     # a runner must fit the standard 40 x 28 cm box (inner ~39 x 27 cm): 26 cm wide ...
const MAX_RUNNER_L := 16.0     # ... and 36 cm long (bench units are 2.25 cm). Longer ones are split into two runners.


## Adds def["numbers"], ["runners"], ["steps"], ["bags"], ["layout"] (key -> Vector2 on the mat) and ["mat_size"].
static func make(def: Dictionary) -> void:
	if def.has("layout"):
		return
	ModelView.KitPacks.need(String(def["flat"]).get_base_dir().get_file())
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
		numbers = (def["numbers"] as Dictionary).duplicate()      # never edit the cached kit data
		def["numbers"] = numbers
		if def.has("steps"):
			def["steps"] = (def["steps"] as Array).duplicate(true)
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
	# Lay every part with its broadest (textured) face up, then pack each runner in number order: left to right,
	# top to bottom. Parts are never resized; the gaps leave room for bars, gates and number tabs.
	var sizes := {}
	var orient := {}
	for mi in meshes:
		var k := String(mi.name)
		var o := _best_face(mi)
		orient[k] = o
		sizes[k] = _tray_size(mi, o)
	def["orient"] = orient
	_split_long_runners(def, runners, numbers, sizes, pipeline)
	def["runners"] = runners
	# bags: one runner per bag (a flat bag each, so nothing is doubled up), in build order
	var rn_order: Array = []
	for m in mods:
		for rn in runners:
			if (runners[rn]["parts"] as Array).any(func(k): return by_module.has(m) and (by_module[m] as Array).any(func(mi): return String(mi.name) == k)) and not rn_order.has(rn):
				rn_order.append(rn)
	for rn in runners:
		if not rn_order.has(rn):
			rn_order.append(rn)
	var bags: Array = []
	for rn in rn_order:
		bags.append({"name": "Bag %d" % (bags.size() + 1), "runners": [runners[rn]["letter"]]})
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
	var plane := {}                      # one moulding plane per runner, high enough that no part dips into the mat
	for rn in runners:
		var tall := 0.0
		for k in runners[rn]["parts"]:
			tall = maxf(tall, (sizes[k] as Vector3).z)
		for k in runners[rn]["parts"]:
			plane[k] = tall / 2.0 + 0.1
	def["parting"] = plane
	var layout := {}
	var rect: Dictionary = {}
	for rn in runners:
		var names: Array = (runners[rn]["parts"] as Array).duplicate()
		names.sort_custom(func(a, b): return String(numbers.get(a, a)) < String(numbers.get(b, b)))
		var best := _pack(names, sizes, true)
		if best.is_empty():
			best = _pack(names, sizes, false)
		layout[rn] = best["local"]
		rect[rn] = best["size"]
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
			cy += row_h2 + 3.4
			row_h2 = 0.0
		pos[rn] = Vector2(cx, cy)
		cx += r.x + 3.0
		mat_w = maxf(mat_w, cx)
		row_h2 = maxf(row_h2, r.y)
		i += 1
	var final_layout := {}
	for rn in runners:
		for k in layout[rn]:
			final_layout[k] = (pos[rn] as Vector2) + (layout[rn][k] as Vector2) + Vector2(0.8, 1.6)
	def["layout"] = final_layout
	def["mat_size"] = Vector2(mat_w + 1.0, cy + row_h2 + 3.6)
	flat.queue_free()


## Rows of parts left to right, top to bottom, at the frame width that wastes the least plastic. With `limit` the result must fit
## the standard box (MAX_RUNNER_W x MAX_RUNNER_L); {} when no width does.
static func _pack(names: Array, sizes: Dictionary, limit: bool) -> Dictionary:
	var best := {}
	var best_cost := INF
	var width := 6.0
	while width <= 11.0:
		var x := 0.0
		var y := 0.0
		var row_h := 0.0
		var wmax := 0.0
		var local := {}
		for k in names:
			var s: Vector3 = sizes[k]
			if x > 0.0 and x + s.x > width:
				x = 0.0
				y += row_h + GAP_Y
				row_h = 0.0
			local[k] = Vector2(x, y)
			x += s.x + GAP_X
			row_h = maxf(row_h, s.y)
			wmax = maxf(wmax, x - GAP_X)
		var cost := (wmax + 1.6) * (y + row_h + 2.2) + 2.0 * maxf(0.0, (y + row_h) - wmax * 1.1)
		var fits := wmax + 1.6 <= MAX_RUNNER_W and y + row_h + 2.2 <= MAX_RUNNER_L
		if (not limit or fits) and cost < best_cost:
			best_cost = cost
			best = {"local": local, "size": Vector2(wmax, y + row_h)}
		width += 0.5
	return best


## Runners that would not fit the standard box are split in two (same parts, same size, same gates: only the sprue is shared out
## over a second runner with the next free letter and its own numbers). Steps written by hand for the kit are updated to match.
static func _split_long_runners(def: Dictionary, runners: Dictionary, numbers: Dictionary, sizes: Dictionary, pipeline: bool) -> void:
	var moved := {}                                  # old id -> new id
	var queue: Array = runners.keys()
	var guard := 0
	while not queue.is_empty() and guard < 40:
		guard += 1
		var rn: String = queue.pop_front()
		var names: Array = (runners[rn]["parts"] as Array).duplicate()
		names.sort_custom(func(a, b): return String(numbers.get(a, a)) < String(numbers.get(b, b)))
		if names.size() < 2 or not _pack(names, sizes, true).is_empty():
			continue
		var used := {}
		for r in runners:
			used[String(runners[r]["letter"])] = true
		var letter := ""
		for ch in LETTERS:
			if not used.has(ch):
				letter = ch
				break
		if letter == "":
			continue
		var half := names.size() / 2
		var first: Array = names.slice(0, half)
		var second: Array = names.slice(half)
		var key := rn + " 2"
		runners[rn]["parts"] = first
		runners[key] = {"letter": letter, "parts": second, "x": 0.0, "y": 0.0, "w": 0.0, "h": 0.0}
		for i in second.size():
			var old := String(numbers[second[i]])
			numbers[second[i]] = "%s%02d" % [letter, i + 1]
			moved[old] = numbers[second[i]]
		queue.append(rn)
		queue.append(key)
	if moved.is_empty() or not pipeline or not def.has("steps"):
		return
	var re := RegEx.create_from_string("\\b[A-Z][0-9]{2}\\b")
	for st in def["steps"]:
		var lines: Array = st.get("text", [])
		for i in lines.size():
			var t := String(lines[i])
			var out := ""
			var last := 0
			for m in re.search_all(t):
				out += t.substr(last, m.get_start() - last)
				var id := m.get_string()
				out += String(moved.get(id, id))
				last = m.get_end()
			lines[i] = out + t.substr(last)
		# the first line names what to clip and from which runners
		var by_letter := {}
		for k in st.get("parts", []):
			var id2 := String(numbers.get(k, ""))
			if id2 != "":
				if not by_letter.has(id2.substr(0, 1)):
					by_letter[id2.substr(0, 1)] = []
				(by_letter[id2.substr(0, 1)] as Array).append(id2)
		if not by_letter.is_empty() and lines.size() > 0:
			var bits: Array = []
			var letters := by_letter.keys()
			letters.sort()
			for l in letters:
				(by_letter[l] as Array).sort()
				bits.append("%s from runner %s" % [", ".join(by_letter[l]), l])
			lines[0] = "Clip " + " and ".join(bits) + "."
			st["runner"] = " + ".join(letters)


## Which way up a part should lie: of the six axis turns, the one showing the camera the most textured surface.
## (Cut faces sample a single dark texel, so they count for little.) The tray view looks along the part's -z.
static func _best_face(mi: MeshInstance3D) -> Basis:
	var turns: Array = [Basis(), Basis(Vector3.UP, PI), Basis(Vector3.UP, PI / 2.0), Basis(Vector3.UP, -PI / 2.0),
		Basis(Vector3.RIGHT, PI / 2.0), Basis(Vector3.RIGHT, -PI / 2.0)]
	var score := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	for s in mi.mesh.get_surface_count():
		var arr := mi.mesh.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV] if arr[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
		var nor: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		var n := idx.size() if idx.size() > 0 else v.size()
		for t in range(0, n - 2, 3):
			var a := idx[t] if idx.size() > 0 else t
			var b := idx[t + 1] if idx.size() > 0 else t + 1
			var c := idx[t + 2] if idx.size() > 0 else t + 2
			var face := (v[b] - v[a]).cross(v[c] - v[a])
			var area := face.length()
			var out := (nor[a] + nor[b] + nor[c]).normalized()
			var cap := uv.size() > 0 and uv[a].is_equal_approx(uv[b]) and uv[a].is_equal_approx(uv[c])
			for i in turns.size():
				var toward := -((turns[i] as Basis) * out).z
				if toward > 0.0:
					score[i] += toward * area * (0.25 if cap else 1.0)
	var best := 0
	for i in range(1, 6):
		if score[i] > score[best] * 1.08:
			best = i
	return turns[best]


## (width, depth on the mat, height) of a part turned by `o`.
static func _tray_size(mi: MeshInstance3D, o: Basis) -> Vector3:
	return (Transform3D(o, Vector3.ZERO) * mi.get_aabb()).size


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
