class_name Assembly
extends RefCounted
## Which part plugs into which, and where. Built from the kit's connector metadata plus its original assembly
## transforms ("assembly space"). A cluster of joined parts has a frame F with part transform = F * targets[k], so two
## clusters fit together exactly when their frames coincide; nothing depends on a place on the bench.
## Each joint: a (parent side), b, point, dir (insertion, assembly space), kind, physical, clearance,
## pos_a / pos_b / dir_a (part-local).

var joints: Array = []
## Paint It Myself builds hold back every connection BETWEEN modules until the painted modules are back on the mat. The check
## lives here, in the one function every snap, hint, auto-placement and "bring fitting pieces" goes through.
var defer_cross := false
var _kit: Kit


## Kits with a verified contact graph (VerifiedGraph) connect ONLY where the meshes really touch: each verified contact becomes a joint
## (the kit's own peg/axle connector when it has one for that pair, otherwise a flush surface fit at the contact patch). There is no
## bounding-box or nearest-part fallback; a part without contact simply has no joint and is reported by the pipeline for review.
func _init(kit: Kit) -> void:
	_kit = kit
	var kit_id := String(kit.def.get("id", ""))
	if VerifiedGraph.has(kit_id):
		_verified(kit, kit_id)
		return
	var group := {}
	for k in kit.parts:
		group[k] = k
	for d in kit.marker_data:
		var a := String(d["a"])
		var b := String(d["b"])
		if not (kit.parts.has(a) and kit.parts.has(b)):
			continue
		var p: Array = d["p"]
		var n: Array = d["d"]
		_add(kit, a, b, Vector3(p[0], p[2], -p[1]), Vector3(n[0], n[2], -n[1]).normalized(),
			Kit.connector_kind(a, false), bool(d.get("geometry", true)), float(d.get("r", 0.1)))
		_union(group, a, b)
	if kit.def.get("blueprint", false):        # blueprint V2 kits: the markers are the whole verified tree, nothing is guessed
		return
	# parts without metadata: snap-only surface fit to whatever they touch in the finished model
	var boxes := {}
	for k in kit.parts:
		boxes[k] = (kit.targets[k] as Transform3D) * (kit.parts[k] as MeshInstance3D).get_aabb()
	while true:
		var best: Array = []
		var best_d := 1e18
		var keys: Array = kit.parts.keys()
		for i in keys.size():
			for j in range(i + 1, keys.size()):
				if _root(group, keys[i]) == _root(group, keys[j]):
					continue
				var x: AABB = boxes[keys[i]]
				var y: AABB = boxes[keys[j]]
				var gap := (x.position - y.end).max(y.position - x.end).max(Vector3.ZERO)
				var d := gap.length() * 100.0 + x.get_center().distance_to(y.get_center())
				if d < best_d:
					best_d = d
					best = [keys[i], keys[j]]
		if best.is_empty():
			break
		var u: AABB = boxes[best[0]]
		var v: AABB = boxes[best[1]]
		var mid := (u.position.max(v.position) + u.end.min(v.end)) * 0.5
		var dir := (u.get_center() - v.get_center()).normalized()
		_add(kit, best[1], best[0], mid, dir if dir != Vector3.ZERO else Vector3.UP, "tab", false, 0.1)
		_union(group, best[0], best[1])


func _verified(kit: Kit, kit_id: String) -> void:
	var marker := {}
	for d in kit.marker_data:
		marker[String(d["a"]) + "|" + String(d["b"])] = d
		marker[String(d["b"]) + "|" + String(d["a"])] = d
	for c in VerifiedGraph.contacts(kit_id):
		var a: String = c["a"]
		var b: String = c["b"]
		if not (kit.parts.has(a) and kit.parts.has(b)):
			continue
		var m = marker.get(a + "|" + b)
		if m != null:
			var p: Array = m["p"]
			var n: Array = m["d"]
			_add(kit, String(m["a"]), String(m["b"]), Vector3(p[0], p[2], -p[1]), Vector3(n[0], n[2], -n[1]).normalized(),
				Kit.connector_kind(String(m["a"]), false), true, float(m.get("r", 0.1)))
		else:
			var pt: Array = c["point"]
			var nn: Array = c["normal"]
			var point := Vector3(pt[0], pt[1], pt[2])
			var dir := Vector3(nn[0], nn[1], nn[2]).normalized()
			var toward := ((kit.targets[b] as Transform3D) * (kit.parts[b] as MeshInstance3D).get_aabb().get_center()) - ((kit.targets[a] as Transform3D) * (kit.parts[a] as MeshInstance3D).get_aabb().get_center())
			if dir.dot(toward) < 0.0:
				dir = -dir
			_add(kit, a, b, point, dir, "tab", true, 0.1)


func _add(kit: Kit, a: String, b: String, point: Vector3, dir: Vector3, kind: String, physical: bool, clearance: float) -> void:
	var ta := kit.targets[a] as Transform3D
	var tb := kit.targets[b] as Transform3D
	joints.append({"a": a, "b": b, "point": point, "dir": dir, "kind": kind, "physical": physical, "clearance": clearance,
		"pos_a": ta.affine_inverse() * point, "pos_b": tb.affine_inverse() * point, "dir_a": (ta.basis.inverse() * dir).normalized()})


func _root(g: Dictionary, k: String) -> String:
	while g[k] != k:
		k = g[k]
	return k


func _union(g: Dictionary, a: String, b: String) -> void:
	g[_root(g, a)] = _root(g, b)


## Joints that would link a cluster holding `mine` with one holding `theirs` (both {part: anything}).
func between(mine: Dictionary, theirs: Dictionary) -> Array:
	return joints.filter(func(j):
		if defer_cross and is_cross_module(j):
			return false
		return (mine.has(j["a"]) and theirs.has(j["b"])) or (mine.has(j["b"]) and theirs.has(j["a"])))


## A joint whose two parts belong to different modules (a final connection of the kit).
func is_cross_module(j: Dictionary) -> bool:
	var a = _kit.mod_of.get(String(j["a"]))
	var b = _kit.mod_of.get(String(j["b"]))
	return a != null and b != null and a != b


## Joints of one module only (its internal construction).
func internal_joints(module_name: String) -> Array:
	return joints.filter(func(j): return not is_cross_module(j) and _kit.mod_of.has(String(j["a"])) and (_kit.mod_of[String(j["a"])] as Kit.Mod).name == module_name)


## The final connections that were held back, as [{a, b, module_a, module_b}].
func cross_joints() -> Array:
	return joints.filter(func(j): return is_cross_module(j))


## True when every part of the module can be joined to the rest of it using internal joints only.
func module_connected(module_name: String) -> bool:
	var m: Kit.Mod = null
	for x in _kit.modules:
		if x.name == module_name:
			m = x
	if m == null:
		return false
	if m.part_names.size() <= 1:
		return true
	var seen := {m.part_names[0]: true}
	var changed := true
	var js := internal_joints(module_name)
	while changed:
		changed = false
		for j in js:
			var a := String(j["a"])
			var b := String(j["b"])
			if seen.has(a) != seen.has(b):
				seen[a] = true
				seen[b] = true
				changed = true
	return seen.size() == m.part_names.size()
