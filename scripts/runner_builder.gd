class_name RunnerBuilder
extends RefCounted
## Procedural injection-moulded runner (sprue) for one runner of parts lying flat on the cutting mat.
## Output: a Node3D group with a rounded frame, row rails, a moulded runner letter plate, moulded part-number
## tabs and, for every part, gates that join it to the rails at a hidden-ish edge point (away from connectors).
## Each gate = a rail half (stays on the runner when clipped) + a part half (leaves a small nub on the part).
## Pure geometry from kit data: no per-mecha code.

const R_FRAME := 0.11
const R_RAIL := 0.075
const R_GATE := 0.06
const PAD := 0.45
const PALETTE := [
	Color(0.62, 0.65, 0.70), Color(0.44, 0.46, 0.53), Color(0.68, 0.60, 0.43),
	Color(0.34, 0.39, 0.50), Color(0.64, 0.37, 0.28), Color(0.38, 0.48, 0.39),
]


static func plastic_color(def: Dictionary, rn: String, index: int) -> Color:
	var pc: Dictionary = def.get("plastic", {})
	if pc.has(rn):
		return pc[rn]
	return PALETTE[index % PALETTE.size()]


static func plastic_material(c: Color, lift := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	if lift > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = lift      # keeps the dark Meshy normals readable on the mat
	m.roughness = 0.36
	m.metallic_specular = 0.45
	m.rim_enabled = true              # soft edge light separates a part from the one behind it
	m.rim = 0.25
	m.rim_tint = 0.5
	m.cull_mode = BaseMaterial3D.CULL_DISABLED       # Meshy parts may have flipped winding; never look open
	return m


## A centred cylinder from a to b (frame and rails).
static func _tube(parent: Node, mat: Material, a: Vector3, b: Vector3, r: float) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = maxf(a.distance_to(b), 0.02)
	c.radial_segments = 10
	c.rings = 1
	m.mesh = c
	m.material_override = mat
	parent.add_child(m)
	var up := (b - a).normalized()
	var ref := Vector3.RIGHT if absf(up.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD
	var x := ref.cross(up).normalized()
	var z := x.cross(up).normalized()
	m.global_transform = Transform3D(Basis(x, up, z), (a + b) * 0.5)
	return m


## Same as _tube but the pivot really is at `a` (mesh offset by half its height).
static func tube_pivot(parent: Node, mat: Material, a: Vector3, b: Vector3, r: float) -> MeshInstance3D:
	var holder := MeshInstance3D.new()          # empty pivot node carrying the transform
	holder.set_meta("gate_half", true)
	parent.add_child(holder)
	var up := (b - a).normalized()
	var ref := Vector3.RIGHT if absf(up.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD
	var x := ref.cross(up).normalized()
	var z := x.cross(up).normalized()
	holder.global_transform = Transform3D(Basis(x, up, z), a)
	var c := CylinderMesh.new()
	var len := maxf(a.distance_to(b), 0.02)
	c.top_radius = r
	c.bottom_radius = r
	c.height = len
	c.radial_segments = 10
	c.rings = 1
	# a MeshInstance3D draws its mesh centred: the real cylinder is a child offset by half its length
	var body := MeshInstance3D.new()
	body.mesh = c
	body.material_override = mat
	body.position = Vector3(0, len * 0.5, 0)
	holder.add_child(body)
	return holder


static func _ball(parent: Node, mat: Material, p: Vector3, r: float) -> void:
	var m := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = 10
	s.rings = 5
	m.mesh = s
	m.material_override = mat
	parent.add_child(m)
	m.global_position = p


static func _plate(parent: Node, mat: Material, p: Vector3, size: Vector3) -> void:
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	m.mesh = b
	m.material_override = mat
	parent.add_child(m)
	m.global_position = p


static func _text(parent: Node, mat: Material, p: Vector3, txt: String, px: float, depth: float) -> void:
	var m := MeshInstance3D.new()
	var t := TextMesh.new()
	t.text = txt
	t.font_size = 64
	t.pixel_size = px
	t.depth = depth
	t.curve_step = 0.5
	m.mesh = t
	m.material_override = mat
	parent.add_child(m)
	# lie flat, readable from the overhead camera (screen right = -x, screen up = +z)
	m.global_transform = Transform3D(Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, -PI / 2.0), p)


## Build one runner. `bbs`: part key -> world AABB on the mat; `mis`: part key -> MeshInstance3D;
## `xf`: part key -> tray transform; `marks`: part key -> Array[Vector3] world connector points.
## Returns {group, gates:{key:[{rail,part,len}]}, tabs:{key:Node3D}, letter}.
static func build(parent: Node3D, rn: String, letter: String, keys: Array, bbs: Dictionary, mis: Dictionary,
		xf: Dictionary, marks: Dictionary, numbers: Dictionary, color: Color) -> Dictionary:
	var group := Node3D.new()
	group.name = "Runner_" + rn.replace(" ", "_")
	parent.add_child(group)
	var mat := plastic_material(color)
	var emb := plastic_material(color.lightened(0.28))
	var all := AABB()
	var first := true
	for k in keys:
		all = bbs[k] if first else all.merge(bbs[k])
		first = false
	var y := all.position.y + all.size.y * 0.5
	var x0 := all.position.x - PAD
	var x1 := all.end.x + PAD
	# rows: parts whose z-ranges overlap
	var order: Array = keys.duplicate()
	order.sort_custom(func(a, b): return (bbs[a] as AABB).position.z < (bbs[b] as AABB).position.z)
	var rows: Array = []
	var cur: Array = []
	var cur_end := -INF
	for k in order:
		var b: AABB = bbs[k]
		if cur.is_empty() or b.position.z < cur_end - 0.05:
			cur.append(k)
			cur_end = maxf(cur_end, b.end.z)
		else:
			rows.append(cur)
			cur = [k]
			cur_end = b.end.z
	if not cur.is_empty():
		rows.append(cur)
	var rails: Array[float] = []
	rails.append((rows[0] as Array).map(func(k): return (bbs[k] as AABB).position.z).min() - 0.75)
	for i in range(rows.size() - 1):
		var lo := -INF
		for k in rows[i]:
			lo = maxf(lo, (bbs[k] as AABB).end.z)
		var hi := INF
		for k in rows[i + 1]:
			hi = minf(hi, (bbs[k] as AABB).position.z)
		rails.append((lo + hi) * 0.5)
	var last_end := -INF
	for k in rows[rows.size() - 1]:
		last_end = maxf(last_end, (bbs[k] as AABB).end.z)
	rails.append(last_end + 0.75)
	# outer rounded frame + inner rails
	var zlo: float = rails[0]
	var zhi: float = rails[rails.size() - 1]
	var corners := [Vector3(x0, y, zlo), Vector3(x1, y, zlo), Vector3(x1, y, zhi), Vector3(x0, y, zhi)]
	for i in 4:
		var a: Vector3 = corners[i]
		var b: Vector3 = corners[(i + 1) % 4]
		_tube(group, mat, a, b, R_FRAME)
		_ball(group, mat, a, R_FRAME * 1.25)
	for i in range(1, rails.size() - 1):
		_tube(group, mat, Vector3(x0, y, rails[i]), Vector3(x1, y, rails[i]), R_RAIL)
	# letter plate on the top rail, at the left (+x) end
	var plate_x := x1 - 1.1
	_plate(group, mat, Vector3(plate_x, y, zhi + 0.55), Vector3(1.5, 0.2, 1.3))
	_text(group, emb, Vector3(plate_x, y + 0.13, zhi + 0.55), letter, 0.016, 0.07)
	var used_x: Dictionary = {}
	# gates
	var gates := {}
	var tabs := {}
	for ri in rows.size():
		var lower: float = rails[ri]
		var upper: float = rails[ri + 1]
		for k in rows[ri]:
			var mi := mis[k] as MeshInstance3D
			var b: AABB = bbs[k]
			var t: Transform3D = xf[k]
			var bands := 7
			var lo_pt: Array = []
			var hi_pt: Array = []
			lo_pt.resize(bands)
			hi_pt.resize(bands)
			var verts := _verts(mi)
			var stride := maxi(1, verts.size() / 5000)
			var i := 0
			while i < verts.size():
				var w := t * verts[i]
				var f := int(clampf((w.x - b.position.x) / maxf(b.size.x, 0.01) * bands, 0.0, bands - 1.0))
				if lo_pt[f] == null or w.z < (lo_pt[f] as Vector3).z:
					lo_pt[f] = w
				if hi_pt[f] == null or w.z > (hi_pt[f] as Vector3).z:
					hi_pt[f] = w
				i += stride
			var cand: Array = []
			for f in bands:
				for side in 2:
					var p = lo_pt[f] if side == 0 else hi_pt[f]
					if p == null:
						continue
					var rz := lower if side == 0 else upper
					var dist := 99.0
					for m in marks.get(k, []):
						dist = minf(dist, (m as Vector3).distance_to(p))
					var glen := absf((p as Vector3).z - rz)
					cand.append({"p": p, "side": side, "rz": rz, "score": minf(dist, 3.0) * 1.0 - glen * 0.35 + (0.0 if f > 0 and f < bands - 1 else -0.4)})
			cand.sort_custom(func(a, c): return a["score"] > c["score"])
			var chosen: Array = []
			for c in cand:
				if chosen.size() >= 2:
					break
				var ok := true
				for o in chosen:
					if absf((o["p"] as Vector3).x - (c["p"] as Vector3).x) < maxf(b.size.x * 0.25, 0.5) and o["side"] == c["side"]:
						ok = false
				if ok:
					chosen.append(c)
			var gl: Array = []
			for c in chosen:
				var p: Vector3 = c["p"]
				var rail_p := Vector3(p.x, y, c["rz"])
				var part_p := p + (rail_p - p).normalized() * -0.08        # sink the end slightly into the part
				var mid := rail_p.lerp(p, 0.55)
				var rail_half := tube_pivot(group, mat, rail_p, mid, R_GATE)
				var part_half := tube_pivot(mi, mat, mid, part_p, R_GATE * 1.0)
				_ball(group, mat, rail_p, R_GATE * 1.6)
				var rec := {"rail": rail_half, "part": part_half, "cut": false, "pos": mid, "full": rail_p.distance_to(mid), "pfull": mid.distance_to(part_p)}
				_add_gate_body(rail_half, k, gl.size(), rail_p.distance_to(mid), true)
				_add_gate_body(part_half, k, gl.size(), mid.distance_to(part_p), false)
				gl.append(rec)
				var ux: Array = used_x.get(ri + 1, []) if c["side"] == 1 else used_x.get(ri, [])
				ux.append(p.x)
				if c["side"] == 1:
					used_x[ri + 1] = ux
				else:
					used_x[ri] = ux
			gates[k] = gl
	# moulded number tabs on the rail above each part, away from gates
	for ri in rows.size():
		var upper2: float = rails[ri + 1]
		for k in rows[ri]:
			var b: AABB = bbs[k]
			var best_x := b.position.x + b.size.x * 0.5
			var best_d := -1.0
			for f in 5:
				var cx := b.position.x + b.size.x * (0.2 + 0.15 * f)
				var d := 99.0
				for ux in used_x.get(ri + 1, []):
					d = minf(d, absf(float(ux) - cx))
				if d > best_d:
					best_d = d
					best_x = cx
			var tab := Node3D.new()
			group.add_child(tab)
			_plate(tab, mat, Vector3(best_x, y, upper2 + 0.02), Vector3(1.1, 0.14, 0.5))
			_text(tab, emb, Vector3(best_x, y + 0.095, upper2 + 0.02), String(numbers.get(k, k)), 0.0085, 0.05)
			if not used_x.has(ri + 1):
				used_x[ri + 1] = []
			(used_x[ri + 1] as Array).append(best_x)
			tabs[k] = tab
	return {"group": group, "gates": gates, "tabs": tabs, "material": mat}


static func _add_gate_body(holder: MeshInstance3D, key: String, idx: int, len: float, rail_side: bool) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 16
	body.collision_mask = 0
	body.set_meta("gate_part", key)
	body.set_meta("gate_idx", idx)
	var cs := CollisionShape3D.new()
	var sh := CylinderShape3D.new()
	sh.radius = 0.32
	sh.height = maxf(len, 0.3)
	cs.shape = sh
	cs.position = Vector3(0, len * 0.5, 0)
	body.add_child(cs)
	holder.add_child(body)


static func _verts(mi: MeshInstance3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	if mi.mesh == null:
		return out
	for s in mi.mesh.get_surface_count():
		var arr := mi.mesh.surface_get_arrays(s)
		if arr.size() > Mesh.ARRAY_VERTEX and arr[Mesh.ARRAY_VERTEX] != null:
			out.append_array(arr[Mesh.ARRAY_VERTEX])
	return out
