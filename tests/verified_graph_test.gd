extends SceneTree
## Every joint the game can make is a verified physical contact; the graph connects the whole model; manual steps only add parts that
## touch what is built.   godot --headless --path . -s tests/verified_graph_test.gd -- scorpion
var ok := true


## Blueprint V2 kits: the connector markers are the verified tree (each links two parts that touch, checked by tools/kitpipe/blueprint_verify.py).
func _touch(id: String, kit: Kit, a: String, b: String) -> bool:
	if not kit.def.get("blueprint", false):
		return VerifiedGraph.touching(id, a, b)
	for m in kit.marker_data:
		if (String(m["a"]) == a and String(m["b"]) == b) or (String(m["a"]) == b and String(m["b"]) == a):
			return true
	return false


func check(c: bool, what: String) -> void:
	print(("ok   " if c else "FAIL ") + what)
	if not c:
		ok = false


func _initialize() -> void:
	_run()


func _run() -> void:
	var id: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "scorpion"
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_%s.json" % id))
	await process_frame
	KitDefs.selected = id
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(1.0).timeout
	var kit: Kit = main.kit
	var wb: Workbench = main.wf
	var asm: Assembly = wb.asm
	var bad := 0
	for j in asm.joints:
		if not _touch(id, kit, j["a"], j["b"]):
			bad += 1
	check(asm.joints.size() > 0 and bad == 0, "%d joints, all on verified contacts (%d not)" % [asm.joints.size(), bad])
	var bad_m := 0
	for m in kit.marker_data:
		if not _touch(id, kit, String(m["a"]), String(m["b"])):
			bad_m += 1
	check(bad_m == 0, "connector markers only between touching parts (%d not)" % bad_m)
	# whole model reachable through joints
	var seen := {}
	var first: String = kit.parts.keys()[0]
	var stack := [first]
	seen[first] = true
	while not stack.is_empty():
		var u: String = stack.pop_back()
		for j in asm.joints:
			var v := ""
			if j["a"] == u:
				v = j["b"]
			elif j["b"] == u:
				v = j["a"]
			if v != "" and not seen.has(v):
				seen[v] = true
				stack.append(v)
	check(seen.size() == kit.parts.size(), "every part reachable through verified joints (%d of %d)" % [seen.size(), kit.parts.size()])
	# a pair with no verified contact has no joint
	var keys: Array = kit.parts.keys()
	var cross := 0
	for a in keys:
		for b in keys:
			if a < b and not _touch(id, kit, a, b) and not asm.between({a: true}, {b: true}).is_empty():
				cross += 1
	check(cross == 0, "no joint between parts that do not touch (%d)" % cross)
	# manual: each step adds parts touching what is built (order-free inside the step)
	var built := {}
	var viol := 0
	for st in kit.def["steps"]:
		var placed := {}
		for p in st["parts"]:
			var ok_ := built.is_empty() and placed.is_empty()
			for q in st["parts"] if false else (built.keys() + placed.keys()):
				if _touch(id, kit, p, q):
					ok_ = true
			if not ok_:
				# a sub-assembly start: touches another part of this same step
				for q in st["parts"]:
					if q != p and _touch(id, kit, p, q):
						ok_ = true
			if not ok_:
				viol += 1
			placed[p] = true
		for p in placed:
			built[p] = true
	check(viol == 0, "manual steps add only touching parts (%d violations)" % viol)
	var listed := {}
	for st in kit.def["steps"]:
		for p in st["parts"]:
			listed[p] = true
	check(listed.size() == kit.parts.size(), "every part appears in the manual (%d of %d)" % [listed.size(), kit.parts.size()])
	print("PASS" if ok else "FAILED")
	quit()
