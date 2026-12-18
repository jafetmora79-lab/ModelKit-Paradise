class_name VerifiedGraph
extends RefCounted
## The physical contact graph of a kit: which parts really touch in the finished model (surface contact measured on the meshes by
## tools/kitpipe/kit_contacts.py, never bounding boxes or distance). Components may only join through these contacts. Data lives in
## verified_graph_data.gd; a kit without data keeps the legacy behaviour until its contacts have been generated and reviewed.

static var _parsed := {}


static func has(id: String) -> bool:
	return VerifiedGraphData.DATA.has(id)


static func data(id: String) -> Dictionary:
	if not _parsed.has(id):
		_parsed[id] = JSON.parse_string(VerifiedGraphData.DATA[id]) if has(id) else {}
	return _parsed[id]


## part -> parent it was permanently attached to (it touches nothing in the source model). Listed for review in the report.
static func absorb(id: String) -> Dictionary:
	var out := {}
	var a: Dictionary = data(id).get("absorb", {})
	for k in a:
		out[k] = a[k]["parent"]
	return out


## Verified contacts between final parts: [{a, b, point, normal, patch}] with merged parts resolved to their owner (assembly space).
static func contacts(id: String) -> Array:
	var map := PartMerge.map_for(id)
	var seen := {}
	var out := []
	for c in data(id).get("contacts", []):
		var a: String = map.get(c["a"], c["a"])
		var b: String = map.get(c["b"], c["b"])
		if a == b:
			continue
		var key := a + "|" + b if a < b else b + "|" + a
		if seen.has(key) and float(seen[key]["patch"]) >= float(c["patch"]):
			continue
		var e := {"a": a, "b": b, "point": c["point"], "normal": c["normal"], "patch": c["patch"]}
		seen[key] = e
	for k in seen:
		out.append(seen[k])
	return out


static func touching(id: String, a: String, b: String) -> bool:
	for c in contacts(id):
		if (c["a"] == a and c["b"] == b) or (c["a"] == b and c["b"] == a):
			return true
	return false


## Pipeline data of a kit (modules, markers, steps) rewritten from the verified graph: connectors only where parts touch, and manual
## steps in an order every part of which touches what is already built (or starts a valid sub-assembly).
static func apply(id: String, kd: Dictionary) -> void:
	if not has(id) or kd.has("verified"):
		return
	kd["verified"] = true
	var pairs := {}
	for c in contacts(id):
		pairs[c["a"] + "|" + c["b"]] = true
		pairs[c["b"] + "|" + c["a"]] = true
	var kept := []
	var dropped := []
	for m in kd["markers"]:
		if pairs.has(String(m["a"]) + "|" + String(m["b"])):
			kept.append(m)
		else:
			dropped.append(m)
	kd["markers"] = kept
	kd["dropped_markers"] = dropped
	_rewrite_steps(id, kd)


static func _rewrite_steps(id: String, kd: Dictionary) -> void:
	var plan: Array = data(id).get("plan", [])
	if plan.is_empty():
		return
	var map := PartMerge.map_for(id)
	var numbers: Dictionary = kd["numbers"]
	var mk := {}
	for m in kd["markers"]:
		mk[String(m["a"]) + "|" + String(m["b"])] = m["type"]
		mk[String(m["b"]) + "|" + String(m["a"])] = m["type"]
	var kinds := {"peg": "round peg", "axle": "axle", "keyed": "keyed fit", "tabs": "tabs", "tpin": "T-pin"}
	var steps := []
	for i in plan.size():
		var order: Array = plan[i]["order"]
		var old: Dictionary = (kd["steps"] as Array)[i] if i < (kd["steps"] as Array).size() else {}
		var parts := []
		var by_runner := {}
		var lines := []
		var fitting := []
		for pair in order:
			var p: String = map.get(pair[0], pair[0])
			if not numbers.has(p) or parts.has(p):
				continue
			parts.append(p)
			var num: String = numbers[p]
			if not by_runner.has(num[0]):
				by_runner[num[0]] = []
			by_runner[num[0]].append(num)
			if pair[1] == null:
				fitting.append("Start a sub-assembly with %s." % num)
			else:
				var q: String = map.get(pair[1], pair[1])
				var how: String = kinds.get(mk.get(p + "|" + q, ""), "contact surface, no pin")
				fitting.append("Press %s onto %s (%s)." % [num, numbers.get(q, q), how])
		for letter in by_runner:
			lines.append("Clip %s from runner %s." % [", ".join(by_runner[letter]), letter])
		lines.append_array(fitting)
		steps.append({"module": plan[i]["module"], "runner": old.get("runner", ""), "parts": parts, "text": lines})
	kd["steps"] = steps
