class_name RunnerBuilder
extends RefCounted
## Procedural injection-moulded runner (sprue) for one runner of parts lying flat on the cutting mat.
## A thick rounded frame, thinner rails between rows, a branch bar between neighbours (so every part is surrounded by
## plastic close by), a lettered tag above the frame, a small numbered tab under each part and tapered gates.
## Each gate = a rail half (stays on the runner when clipped) + a part half (leaves a small nub on the part).
## Pure geometry from kit data: no per-mecha code.

const R_FRAME := 0.13
const R_RAIL := 0.088
const R_STEM := 0.05
const R_GATE_ROOT := 0.075
const R_GATE_WAIST := 0.052
const R_GATE_TIP := 0.038
const SIDE := 0.55               # frame to the outermost parts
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
	m.roughness = 0.3                 # satin injection-moulded styrene
	m.metallic_specular = 0.55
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


## Same as _tube but the pivot really is at `a` (mesh offset by half its height); `r2` tapers the far end.
static func tube_pivot(parent: Node, mat: Material, a: Vector3, b: Vector3, r: float, r2 := -1.0) -> MeshInstance3D:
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
	c.bottom_radius = r
	c.top_radius = r if r2 < 0.0 else r2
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


## A rounded rectangular frame made of straight bars and quarter turns.
static func _frame(parent: Node, mat: Material, x0: float, x1: float, z0: float, z1: float, y: float) -> void:
	var c := 0.34
	_tube(parent, mat, Vector3(x0 + c, y, z0), Vector3(x1 - c, y, z0), R_FRAME)
	_tube(parent, mat, Vector3(x0 + c, y, z1), Vector3(x1 - c, y, z1), R_FRAME)
	_tube(parent, mat, Vector3(x0, y, z0 + c), Vector3(x0, y, z1 - c), R_FRAME)
	_tube(parent, mat, Vector3(x1, y, z0 + c), Vector3(x1, y, z1 - c), R_FRAME)
	var turns := [[Vector3(x1 - c, y, z1 - c), 0.0], [Vector3(x0 + c, y, z1 - c), PI / 2.0], [Vector3(x0 + c, y, z0 + c), PI], [Vector3(x1 - c, y, z0 + c), PI * 1.5]]
	for turn in turns:
		var o: Vector3 = turn[0]
		var prev := Vector3.ZERO
		for i in 6:
			var ang: float = float(turn[1]) + i * PI / 10.0
			var p := o + Vector3(cos(ang), 0, sin(ang)) * c
			if i > 0:
				_tube(parent, mat, prev, p, R_FRAME)
			_ball(parent, mat, p, R_FRAME)
			prev = p


## Build one runner. `bbs`: part key -> world AABB on the mat; `mis`: part key -> MeshInstance3D;
## `xf`: part key -> tray transform; `marks`: part key -> Array[Vector3] world connector points.
## Returns {group, gates:{key:[{rail,part,len}]}, tabs:{key:Node3D}, letter}.
## Screen directions under the cutting camera: up is +z, right is -x.
static func build(parent: Node3D, rn: String, letter: String, keys: Array, bbs: Dictionary, mis: Dictionary,
		xf: Dictionary, marks: Dictionary, numbers: Dictionary, color: Color) -> Dictionary:
	var group := Node3D.new()
	group.name = "Runner_" + rn.replace(" ", "_")
	parent.add_child(group)
	var mat := plastic_material(color)
	var emb := plastic_material(color.lightened(0.55) if color.v < 0.75 else color.darkened(0.75))
	var all := AABB()
	var first := true
	for k in keys:
		all = bbs[k] if first else all.merge(bbs[k])
		first = false
	var y := all.get_center().y
	var x0 := all.position.x - SIDE
	var x1 := all.end.x + SIDE
	# rows, top of the screen first (KitPlan top-aligns every row)
	var order: Array = keys.duplicate()
	order.sort_custom(func(a, b): return (bbs[a] as AABB).end.z > (bbs[b] as AABB).end.z)
	var rows: Array = []
	for k in order:
		if rows.is_empty() or (bbs[rows.back()[0]] as AABB).end.z - (bbs[k] as AABB).end.z > 0.4:
			rows.append([])
		rows.back().append(k)
	for row in rows:
		row.sort_custom(func(a, b): return (bbs[a] as AABB).get_center().x > (bbs[b] as AABB).get_center().x)
	var rails: Array[float] = []          # rails[i] above row i, rails[i + 1] below it
	rails.append((rows[0] as Array).map(func(k): return (bbs[k] as AABB).end.z).max() + 0.55)
	for i in range(1, rows.size()):
		rails.append((rows[i] as Array).map(func(k): return (bbs[k] as AABB).end.z).max() + 0.5)
	rails.append((rows.back() as Array).map(func(k): return (bbs[k] as AABB).position.z).min() - 0.95)
	_frame(group, mat, x0, x1, rails.back(), rails[0], y)
	for i in range(1, rails.size() - 1):
		_tube(group, mat, Vector3(x0, y, rails[i]), Vector3(x1, y, rails[i]), R_RAIL)
		_ball(group, mat, Vector3(x0, y, rails[i]), R_FRAME * 1.15)
		_ball(group, mat, Vector3(x1, y, rails[i]), R_FRAME * 1.15)
	# runner letter: its own tag above the top left corner, clear of every number
	var tag := Vector3(x1 - 0.75, y, float(rails[0]) + 0.72)
	_tube(group, mat, Vector3(tag.x, y, rails[0]), tag, R_RAIL)
	_plate(group, mat, tag, Vector3(1.0, 0.18, 0.86))
	_text(group, emb, tag + Vector3(0, 0.115, 0), letter, 0.0125, 0.06)
	var gates := {}
	var tabs := {}
	for ri in rows.size():
		var top: float = rails[ri]
		var bottom: float = rails[ri + 1]
		var row: Array = rows[ri]
		# branch bars: the frame on both ends, one between neighbours, one after a short row
		var bars: Array[float] = [x1]
		for i in range(row.size() - 1):
			bars.append(((bbs[row[i]] as AABB).position.x + (bbs[row[i + 1]] as AABB).end.x) * 0.5)
		var last_edge := (bbs[row.back()] as AABB).position.x
		bars.append(last_edge - 0.5 if last_edge - x0 > 1.2 else x0)
		for i in range(1, bars.size()):
			if bars[i] > x0 + 0.01:
				_tube(group, mat, Vector3(bars[i], y, top), Vector3(bars[i], y, bottom), R_RAIL)
				_ball(group, mat, Vector3(bars[i], y, top), R_RAIL * 1.3)
				_ball(group, mat, Vector3(bars[i], y, bottom), R_RAIL * 1.3)
		for pi in row.size():
			var k: String = row[pi]
			var b: AABB = bbs[k]
			var mi := mis[k] as MeshInstance3D
			# number tab just under its part, moulded onto the rail below
			var num := String(numbers.get(k, k))
			var short := str(num.substr(1).to_int()) if num.length() > 1 and num.substr(1).is_valid_int() else num
			var tab := Node3D.new()
			group.add_child(tab)
			var at := Vector3(b.get_center().x, y, b.position.z - 0.36)
			_tube(tab, mat, at, Vector3(at.x, y, bottom), R_STEM)
			_plate(tab, mat, at, Vector3(0.62, 0.14, 0.44))
			_text(tab, emb, at + Vector3(0, 0.095, 0), short, 0.0068, 0.05)
			tabs[k] = tab
			# gates: from the four bars round the part toward its outline
			var t: Transform3D = xf[k]
			var verts := _verts(mi)
			var world := PackedVector3Array()
			var stride := maxi(1, verts.size() / 6000)
			var vi := 0
			while vi < verts.size():
				world.append(t * verts[vi])
				vi += stride
			var cand: Array = []
			var c := b.get_center()
			# [outward axis, sign, bar coordinate]; a second point per long side for big parts
			var sides := [[0, 1.0, bars[pi]], [0, -1.0, bars[pi + 1]], [2, 1.0, top], [2, -1.0, bottom]]
			for s in 4:
				var axis: int = sides[s][0]
				var across := 2 - axis
				var sgn: float = sides[s][1]
				var half: float = b.size[across] * 0.32
				var best = null
				var best_v := -INF
				for w in world:
					var off: float = w[across] - c[across]
					if s == 3:                                   # keep clear of the number tab
						if off < 0.34 and b.size[across] > 0.9:
							continue
					elif absf(off) > half + 0.05:
						continue
					var v: float = w[axis] * sgn - absf(w.y - y) * 0.15
					if v > best_v:
						best_v = v
						best = w
				if best == null:
					continue
				var p: Vector3 = best
				var rail_p := Vector3(p.x, y, p.z)
				rail_p[axis] = sides[s][2]
				var length := rail_p.distance_to(p)
				for m in marks.get(k, []):
					if (m as Vector3).distance_to(p) < 0.3:
						length += 1.5                            # not on a connector
				cand.append({"p": p, "rail": rail_p, "cost": length})
			cand.sort_custom(func(a, d): return a["cost"] < d["cost"])
			var area := b.size.x * b.size.z
			var want := 1 if area < 0.8 else (2 if area < 3.0 else (3 if area < 7.0 else 4))
			var gl: Array = []
			for g in cand.slice(0, want):
				var p: Vector3 = g["p"]
				var rail_p: Vector3 = g["rail"]
				var part_p := p + (p - rail_p).normalized() * 0.07        # sink the end slightly into the part
				var mid := rail_p.lerp(p, 0.55)
				var rail_half := tube_pivot(group, mat, rail_p, mid, R_GATE_ROOT, R_GATE_WAIST)
				var part_half := tube_pivot(mi, mat, mid, part_p, R_GATE_WAIST, R_GATE_TIP)
				_ball(group, mat, rail_p, R_RAIL * 1.15)
				var rec := {"rail": rail_half, "part": part_half, "cut": false, "pos": mid, "full": rail_p.distance_to(mid), "pfull": mid.distance_to(part_p)}
				_add_gate_body(rail_half, k, gl.size(), rail_p.distance_to(mid), true)
				_add_gate_body(part_half, k, gl.size(), mid.distance_to(part_p), false)
				gl.append(rec)
			gates[k] = gl
	return {"group": group, "gates": gates, "tabs": tabs, "material": mat}


static func _add_gate_body(holder: MeshInstance3D, key: String, idx: int, len: float, rail_side: bool) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 16
	body.collision_mask = 0
	body.set_meta("gate_part", key)
	body.set_meta("gate_idx", idx)
	var cs := CollisionShape3D.new()
	var sh := CylinderShape3D.new()
	sh.radius = 0.26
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
