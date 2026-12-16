class_name Assembly
extends RefCounted
## Which part plugs into which, and where. Built from the kit's connector metadata plus its original assembly
## transforms ("assembly space"). A cluster of joined parts has a frame F with part transform = F * targets[k], so two
## clusters fit together exactly when their frames coincide; nothing depends on a place on the bench.
## Each joint: a (parent side), b, point, dir (insertion, assembly space), kind, physical, clearance,
## pos_a / pos_b / dir_a (part-local).

var joints: Array = []


func _init(kit: Kit) -> void:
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
		return (mine.has(j["a"]) and theirs.has(j["b"])) or (mine.has(j["b"]) and theirs.has(j["a"])))
