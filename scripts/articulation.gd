class_name Articulation
extends RefCounted
## Rigid hierarchical joints of a finished model. Data comes from ArticulationData (made by tools/articulation/gen_articulation.py from the
## part geometry): every joint owns whole parts, has a rest-space pivot, one or two rotation axes with limits, and a parent joint.
## A pose is {joint id: [angle, angle]} in degrees. Parts only move rigidly: no mesh is ever deformed, merged or re-baked.

const PRESETS := ["Factory", "Showcase", "Combat", "Resting"]

static var _all: Dictionary = {}
static var _index: Dictionary = {}


static func _load() -> void:
	if not _all.is_empty():
		return
	var d = JSON.parse_string(ArticulationData.JSON_TEXT)
	_all = d if d is Dictionary else {}
	for kit in ArticulationTuned.KITS:
		if not _all.has(kit):
			_all[kit] = {}
		_all[kit]["joints"] = ArticulationTuned.joints(kit)
	for kit in _all:
		var idx := {}
		for j in _all[kit]["joints"]:
			idx[j["id"]] = j
		_index[kit] = idx


static func joints(kit: String) -> Array:
	_load()
	return (_all[kit]["joints"] as Array) if _all.has(kit) else []


static func joint(kit: String, id: String) -> Dictionary:
	_load()
	return (_index[kit] as Dictionary).get(id, {}) if _index.has(kit) else {}


## Joint ids that are the other side of `id` (Front Leg L:hip <-> Front Leg R:hip), or "".
static func mirror_of(kit: String, id: String) -> String:
	var j := joint(kit, id)
	if j.is_empty() or String(j["side"]) == "":
		return ""
	var m := String(j["module"])
	var other := m.substr(0, m.length() - 1) + ("R" if m.ends_with("L") else "L")
	var cand: String = other + id.substr(m.length())
	return cand if not joint(kit, cand).is_empty() else ""


static func angles_of(pose: Dictionary, j: Dictionary) -> Array:
	var a: Array = pose.get(j["id"], [])
	var out := []
	for i in (j["axes"] as Array).size():
		out.append(float(a[i]) if i < a.size() else 0.0)
	return out


static func clamp_angle(j: Dictionary, axis: int, v: float) -> float:
	var a: Dictionary = j["axes"][axis]
	return clampf(v, float(a["min"]), float(a["max"]))


## Every angle inside its limit; unknown joints dropped; all-zero joints omitted so a saved pose stays small.
static func sanitize(kit: String, pose: Variant) -> Dictionary:
	var out := {}
	if not (pose is Dictionary):
		return out
	for id in pose:
		var j := joint(kit, String(id))
		if j.is_empty() or not (pose[id] is Array):
			continue
		var src: Array = pose[id]
		var a := []
		var any := false
		for i in (j["axes"] as Array).size():
			var v := clamp_angle(j, i, float(src[i]) if i < src.size() and (src[i] is float or src[i] is int) else 0.0)
			a.append(snappedf(v, 0.1))
			any = any or absf(v) > 0.05
		if any:
			out[String(id)] = a
	return out


static func is_default(pose: Dictionary) -> bool:
	for id in pose:
		for v in pose[id]:
			if absf(float(v)) > 0.05:
				return false
	return true


## Where each joint's parts sit: id -> Transform3D acting on rest-space points.
static func transforms(kit: String, pose: Dictionary) -> Dictionary:
	var out := {}
	for j in joints(kit):
		var a := angles_of(pose, j)
		var p := Vector3(j["pivot"][0], j["pivot"][1], j["pivot"][2])
		var r := Basis.IDENTITY
		for i in a.size():
			var axv: Array = j["axes"][i]["axis"]
			r = r * Basis(Vector3(axv[0], axv[1], axv[2]), deg_to_rad(float(a[i])))
		var local := Transform3D(Basis.IDENTITY, p) * Transform3D(r, Vector3.ZERO) * Transform3D(Basis.IDENTITY, -p)
		var parent := String(j["parent"])
		out[j["id"]] = (out[parent] * local) if parent != "" and out.has(parent) else local
	return out


## The parts that move with joint `id`: its own and those of every joint further out (part name -> true).
static func carried(kit: String, id: String) -> Dictionary:
	var ids := {id: true}
	var out := {}
	for j in joints(kit):                      # parents are listed first
		if ids.has(j["parent"]):
			ids[j["id"]] = true
		if ids.has(j["id"]):
			for pn in j["parts"]:
				out[String(pn)] = true
	return out


## Move the part nodes of `scene` (children named like the parts) into the pose. Returns how many parts moved.
static func apply(scene: Node3D, kit: String, pose: Dictionary) -> int:
	var xf := transforms(kit, pose)
	var moved := 0
	var nodes := {}
	for n in scene.find_children("*", "MeshInstance3D", true, false):
		nodes[String(n.name)] = n
	for j in joints(kit):
		var t: Transform3D = xf[j["id"]]
		for pn in j["parts"]:
			var mi := nodes.get(pn) as MeshInstance3D
			if mi != null:
				mi.transform = t
				moved += 1
	_balls(scene, kit, xf, pose)
	return moved


## A posed limb shows a dark joint ball where the pieces open, like the ball joints of a real kit. At rest every ball is hidden inside.
## A MultiMesh, not MeshInstance3D: painting, picking and measuring the model never see it.
static func _balls(scene: Node3D, kit: String, xf: Dictionary, pose: Dictionary) -> void:
	var node := scene.get_node_or_null("JointBalls") as MultiMeshInstance3D
	if node == null:
		if is_default(pose):
			return
		var data := ArticulationTuned.balls(kit)
		if data.is_empty():
			return
		var ball := SphereMesh.new()
		ball.radius = 1.0
		ball.height = 2.0
		ball.radial_segments = 24
		ball.rings = 12
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.10, 0.11, 0.13)
		m.roughness = 0.6
		ball.material = m
		node = MultiMeshInstance3D.new()
		node.name = "JointBalls"
		node.multimesh = MultiMesh.new()
		node.multimesh.transform_format = MultiMesh.TRANSFORM_3D
		node.multimesh.mesh = ball
		node.multimesh.instance_count = data.size()
		node.set_meta("ids", data.keys())
		scene.add_child(node)
	node.visible = not is_default(pose)
	var ids: Array = node.get_meta("ids")
	for i in ids.size():
		var j := joint(kit, ids[i])
		var r := ArticulationTuned.ball(kit, ids[i])
		var at := (xf[ids[i]] as Transform3D) * Vector3(j["pivot"][0], j["pivot"][1], j["pivot"][2])
		node.multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * r), at))


# ------------------------------------------------------------------ presets

## A pose for a named preset, built from the joint kinds so it fits every kit. Mirrored sides get mirrored values.
static func preset(kit: String, name: String) -> Dictionary:
	var out := {}
	if name == "Factory":
		return out
	for j in joints(kit):
		if bool(j.get("solo", false)):         # one side only: a preset would leave the model lopsided
			continue
		var v := _preset_angles(name, j)
		if v.is_empty():
			continue
		var a := []
		for i in (j["axes"] as Array).size():
			var x := float(v[i]) if i < v.size() else 0.0
			a.append(clamp_angle(j, i, x))
		out[j["id"]] = a
	return sanitize(kit, out)


static func _preset_angles(name: String, j: Dictionary) -> Array:
	var kind := String(j["kind"])
	var m := String(j["module"])
	var left := String(j["side"]) == "L"
	var sgn := 1.0 if left else -1.0
	var front := m.begins_with("Front") or m.begins_with("Arm") or m.begins_with("Leg 1")
	var hind := m.begins_with("Hind") or m.begins_with("Rear") or m.begins_with("Leg 3")
	if kind in ["waist", "h_neck", "h_shoulder", "h_elbow", "wrist", "h_hip", "h_knee", "h_ankle"]:
		return _humanoid_angles(name, kind, left)
	match name:
		"Showcase":                         # proud stance: one fore leg stepping, head turned a little, tail lifted
			match kind:
				"hip": return [(14.0 if (front and left) else (-10.0 if front else (12.0 if hind and not left else -8.0))), 0.0]
				"knee": return [-22.0 if (front and left) else -8.0]
				"ankle": return [10.0 if (front and left) else 4.0]
				"neck": return [16.0, 6.0]
				"jaw": return [-6.0]
				"tail": return [5.0 * sgn, 5.0]
				"shoulder": return [-20.0 if left else 8.0, 6.0]
				"elbow": return [38.0]
				"pincer_arm": return [14.0 * sgn, 6.0]
				"claw": return [14.0]
				"turret": return [35.0]
				"pod": return [-8.0 * sgn]
				"spider_hip": return [10.0 * (1.0 if left else -1.0), 4.0]
		"Combat":                           # crouched and ready: knees bent, head low, arms and claws up
			match kind:
				"hip": return [(-18.0 if hind else 22.0), 8.0 * sgn]
				"knee": return [-45.0 if hind else -30.0]
				"ankle": return [24.0 if hind else 12.0]
				"neck": return [-12.0 * sgn, -20.0]
				"jaw": return [-22.0]
				"tail": return [8.0 * sgn, 6.0]
				"shoulder": return [48.0, 20.0 * sgn]
				"elbow": return [78.0]
				"pincer_arm": return [-26.0 * sgn, 10.0]
				"claw": return [30.0]
				"turret": return [-60.0 * sgn]
				"pod": return [20.0]
				"spider_hip": return [-18.0 * sgn, 12.0 * sgn]
				"spider_knee": return [24.0 * sgn]
		"Resting":                          # settled low: legs folded in, head down, tail at rest
			match kind:
				"hip": return [(-24.0 if hind else 26.0), 4.0 * sgn]
				"knee": return [-60.0 if hind else -42.0]
				"ankle": return [18.0]
				"neck": return [0.0, -26.0]
				"tail": return [-5.0 * sgn, -3.0]
				"shoulder": return [-10.0, 0.0]
				"elbow": return [28.0]
				"pincer_arm": return [8.0 * sgn, -8.0]
				"claw": return [-6.0]
				"turret": return [0.0]
				"pod": return [-14.0]
				"spider_hip": return [0.0, -8.0 * sgn]
	return []


## Humanoid kits (Neural Frame): positive angles mean the same movement on both sides.
static func _humanoid_angles(name: String, kind: String, left: bool) -> Array:
	match name:
		"Showcase":                         # hero stance: left arm raised forward, weight on the right leg, head turned
			match kind:
				"waist": return [8.0, 0.0]
				"h_neck": return [14.0, 4.0]
				"h_shoulder": return [70.0, 18.0] if left else [-8.0, 12.0]
				"h_elbow": return [40.0, 0.0] if left else [18.0, 0.0]
				"wrist": return [-10.0, 0.0]
				"h_hip": return [14.0, 8.0] if left else [-6.0, 6.0]
				"h_knee": return [14.0] if left else [4.0]
				"h_ankle": return [-4.0, 0.0]
		"Combat":                           # guard up, knees bent, leaning in
			match kind:
				"waist": return [-12.0, 12.0]
				"h_neck": return [10.0, -12.0]
				"h_shoulder": return [40.0, 16.0]
				"h_elbow": return [95.0, 0.0]
				"wrist": return [10.0, 0.0]
				"h_hip": return [24.0, 10.0]
				"h_knee": return [40.0]
				"h_ankle": return [16.0, 0.0]
		"Resting":                          # at ease: arms loose, head down a little
			match kind:
				"waist": return [0.0, 4.0]
				"h_neck": return [0.0, -18.0]
				"h_shoulder": return [6.0, 6.0]
				"h_elbow": return [16.0, 0.0]
				"wrist": return [0.0, 0.0]
				"h_hip": return [0.0, 4.0]
				"h_knee": return [4.0]
				"h_ankle": return [0.0, 0.0]
	return []


## Copy the pose of one side onto the other. Axes marked mirror = -1 flip their sign.
static func mirror_pose(kit: String, pose: Dictionary, from_side: String) -> Dictionary:
	var out := pose.duplicate(true)
	for j in joints(kit):
		if String(j["side"]) != from_side:
			continue
		var other := mirror_of(kit, String(j["id"]))
		if other == "":
			continue
		var src := angles_of(pose, j)
		var oj := joint(kit, other)
		var a := []
		for i in (oj["axes"] as Array).size():
			var v: float = float(src[i]) if i < src.size() else 0.0
			a.append(clamp_angle(oj, i, v * float(oj["axes"][i]["mirror"])))
		out[other] = a
	return sanitize(kit, out)


## Everything that moves a lot: the largest displacement of any part corner for this pose (a sanity measure for tests).
static func max_shift(scene: Node3D, kit: String, pose: Dictionary) -> float:
	var xf := transforms(kit, pose)
	var worst := 0.0
	var nodes := {}
	for n in scene.find_children("*", "MeshInstance3D", true, false):
		nodes[String(n.name)] = n
	for j in joints(kit):
		var mi := nodes.get(j["parts"][0]) as MeshInstance3D if not (j["parts"] as Array).is_empty() else null
		if mi == null:
			continue
		var bb := mi.get_aabb()
		for c in 8:
			var corner := bb.position + Vector3(bb.size.x * (c & 1), bb.size.y * ((c >> 1) & 1), bb.size.z * ((c >> 2) & 1))
			worst = maxf(worst, ((xf[j["id"]] as Transform3D) * corner).distance_to(corner))
	return worst
