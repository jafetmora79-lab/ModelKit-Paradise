class_name PoseGuard
extends RefCounted
## Keeps a posed model believable: a piece that is being moved stops where it would go into another piece, whatever the rest of the pose is.
## Every part is sampled once per kit with points a little below its surface; a point that lies inside another part means contact.
## The surroundings of the joint itself are left out (there the two pieces are meant to meet). Works on angles only, no mesh is changed.

const DEPTH := 0.011            # how deep a piece may sink into another, as a share of the model's size
const CELL := 0.022             # spacing of the sample points, same share
const SPARE := 7                # this many points of contact are only a graze, not worth stopping for (a real collision has 20 and more)
const STRIDE := 14.0            # degrees between two looks along a fast movement, so nothing is jumped over

static var _kits := {}
static var _rest := {}          # kit/joint -> points in contact in the factory pose


static func _solid(p: Dictionary, at: Vector3) -> bool:
	if not (p["box"] as AABB).has_point(at):
		return false
	var faces: PackedVector3Array = p["faces"]
	for dir in [Vector3(0.31, 0.92, 0.23).normalized(), Vector3(-0.57, -0.36, 0.74).normalized()]:       # two looks: some hulls have a small opening
		var h: Dictionary = (p["tri"] as TriangleMesh).intersect_ray(at, dir)
		if h.is_empty():
			return false
		var f := int(h["face_index"]) * 3
		if (faces[f + 1] - faces[f]).cross(faces[f + 2] - faces[f]).dot(dir) > 0.0:      # Godot's faces turn clockwise: this one is seen from outside
			return false
	return true


static func _load(kit: String) -> Dictionary:
	if _kits.has(kit):
		return _kits[kit]
	ModelView.KitPacks.need(kit)
	var scene := (load("res://assets/kits/%s/%s_blockout.glb" % [kit, kit]) as PackedScene).instantiate()
	var out := {}
	var whole := AABB()
	var nodes := scene.find_children("*", "MeshInstance3D", true, false)
	for i in nodes.size():
		var bb := (nodes[i] as MeshInstance3D).get_aabb()
		whole = bb if i == 0 else whole.merge(bb)
	var size := whole.get_longest_axis_size()
	for n in nodes:
		var mesh := (n as MeshInstance3D).mesh
		var tri := mesh.generate_triangle_mesh()
		if tri == null:
			continue
		var part := {"tri": tri, "faces": tri.get_faces(), "box": (n as MeshInstance3D).get_aabb()}
		var arr := mesh.surface_get_arrays(0)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var nor: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var pts := PackedVector3Array()
		var used := {}
		for i in range(0, v.size(), maxi(1, v.size() / 2500)):
			var key := Vector3i((v[i] / (size * CELL)).floor())
			if used.has(key):
				continue
			for d: float in [DEPTH, DEPTH * 0.45]:                     # thin plates are sampled in their middle
				var p := v[i] - nor[i] * size * d
				if _solid(part, p):
					used[key] = true
					pts.append(p)
					break
		part["pts"] = pts
		out[String(n.name)] = part
	scene.free()
	_kits[kit] = out
	return out


## Points of the pieces moved by joint `jid` that lie inside the rest of the model, and the other way round.
static func contact(kit: String, pose: Dictionary, jid: String, enough := 1 << 30) -> int:
	var parts := _load(kit)
	var j := Articulation.joint(kit, jid)
	var xf := Articulation.transforms(kit, pose)
	var at := {}
	for q in Articulation.joints(kit):
		for pn in q["parts"]:
			at[String(pn)] = xf[q["id"]]
	var moving := Articulation.carried(kit, jid)
	var reach := pow(ArticulationTuned.reach(kit, jid), 2.0)
	var piv := (xf[jid] as Transform3D) * Vector3(j["pivot"][0], j["pivot"][1], j["pivot"][2])
	var found := 0
	for m in moving:
		if not parts.has(m):
			continue
		var tm: Transform3D = at.get(m, Transform3D.IDENTITY)
		for s in parts:
			if moving.has(s):
				continue
			var ts: Transform3D = at.get(s, Transform3D.IDENTITY)
			for way in 2:
				var a: Dictionary = parts[m] if way == 0 else parts[s]
				var b: Dictionary = parts[s] if way == 0 else parts[m]
				var tb := ts if way == 0 else tm
				var rel := tb.affine_inverse() * (tm if way == 0 else ts)
				var bb: AABB = b["box"]
				if not (rel * (a["box"] as AABB)).intersects(bb):
					continue
				var c := tb.affine_inverse() * piv
				for p in rel * (a["pts"] as PackedVector3Array):
					if bb.has_point(p) and p.distance_squared_to(c) > reach and _solid(b, p):
						found += 1
						if found > enough:
							return found
	return found


static func _allowed(kit: String, jid: String) -> int:
	var key := kit + "/" + jid
	if not _rest.has(key):
		_rest[key] = contact(kit, {}, jid)
	return int(_rest[key]) + SPARE


## The angles nearest to `want` that joint `jid` can reach from `pose` without going into another piece. A pose that is already in contact
## (made before this existed) may always be moved out of it.
static func limit(kit: String, pose: Dictionary, jid: String, want: Array) -> Array:
	var j := Articulation.joint(kit, jid)
	var from := Articulation.angles_of(pose, j)
	var far := 0.0
	for i in want.size():
		far = maxf(far, absf(float(want[i]) - float(from[i])))
	if far < 0.01:
		return want
	var p := pose.duplicate()
	var most := _allowed(kit, jid)
	var now := contact(kit, p, jid, most)
	if now > most:
		most = contact(kit, p, jid)
	var good := from
	var steps := ceili(far / STRIDE)
	for k in steps:
		var next := _mix(from, want, float(k + 1) / steps)
		p[jid] = next
		if contact(kit, p, jid, most) <= most:
			good = next
			continue
		for i in 3:                                  # closer to the point of contact
			var half := _mix(good, next, 0.5)
			p[jid] = half
			if contact(kit, p, jid, most) <= most:
				good = half
			else:
				next = half
		if want.size() == 2:                         # and slide along it: each direction on its own
			for i in 2:
				var one := good.duplicate()
				one[i] = want[i]
				if absf(float(want[i]) - float(good[i])) > STRIDE:
					continue
				p[jid] = one
				if contact(kit, p, jid, most) <= most:
					good = one
					break
		break
	return good


static func _mix(a: Array, b: Array, t: float) -> Array:
	var out := []
	for i in a.size():
		out.append(lerpf(float(a[i]), float(b[i]), t))
	return out


## A whole pose (a preset, a mirrored side) built up joint by joint, each as far as it goes.
static func fit(kit: String, pose: Dictionary) -> Dictionary:
	var out := {}
	for j in Articulation.joints(kit):
		if pose.has(j["id"]):
			out[j["id"]] = limit(kit, out, j["id"], Articulation.angles_of(pose, j))
	return Articulation.sanitize(kit, out)
