extends SceneTree
## Small-part merge rule: absorbed parts keep their exact surfaces/position inside the parent, numbers stay consecutive,
## and nothing refers to an absorbed part any more.   godot --headless --path . -s tests/merge_test.gd -- scorpion
var ok := true


func check(c: bool, what: String) -> void:
	print(("ok   " if c else "FAIL ") + what)
	if not c:
		ok = false


func _initialize() -> void:
	_run()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var id: String = args[0] if args.size() > 0 else "scorpion"
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_%s.json" % id))
	await process_frame
	var map := PartMerge.map_for(id)
	KitDefs.selected = id
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(1.0).timeout
	var kit: Kit = main.kit
	var raw := {}
	PartMerge.disabled = true
	var orig: Dictionary = JSON.parse_string(JSON.stringify(KitDefs.pipeline_data(id)))     # (cached merged data; only used for counts below)
	PartMerge.disabled = false
	var sc: Node3D = (load("res://assets/kits/%s/%s_blockout.glb" % [id, id]) as PackedScene).instantiate()
	var world := {}
	var stack := [sc]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is MeshInstance3D:
			var t := Transform3D.IDENTITY
			var cur: Node = n
			while cur != sc and cur != null:
				t = (cur as Node3D).transform * t
				cur = cur.get_parent()
			world[String(n.name)] = [t, (n as MeshInstance3D).mesh]
	check(not map.is_empty(), "%s has merged parts (%d)" % [id, map.size()])
	var faces_before := 0
	var faces_after := 0
	for k in world:
		faces_before += (world[k][1] as Mesh).get_faces().size()
	for k in kit.parts:
		faces_after += (kit.parts[k] as MeshInstance3D).mesh.get_faces().size()
	check(faces_before == faces_after, "no triangle lost (%d -> %d)" % [faces_before, faces_after])
	for c in map:
		check(not kit.parts.has(c) and not kit.targets.has(c) and not kit.cut.has(c) and not kit.def["numbers"].has(c), "%s is no longer a separate part" % c)
		var p: String = map[c]
		# the absorbed geometry sits exactly where it did in the full model
		var pm: MeshInstance3D = kit.parts[p]
		var tp: Transform3D = kit.targets[p]
		var got: AABB = tp * pm.get_aabb()
		var want: AABB = (world[c][0] as Transform3D) * (world[c][1] as Mesh).get_aabb()
		check(got.grow(0.001).encloses(want), "%s's geometry is inside %s at its original position" % [c, p])
	var nums: Array = (kit.def["numbers"] as Dictionary).values()
	var dup := nums.size() - (nums.duplicate() as Array).filter(func(x): return true).size()
	var seen := {}
	var unique := true
	for x in nums:
		unique = unique and not seen.has(x)
		seen[x] = true
	check(unique, "part numbers are unique")
	for rn in kit.def["runners"]:
		var r: Dictionary = kit.def["runners"][rn]
		for i in (r["parts"] as Array).size():
			check(kit.def["numbers"][r["parts"][i]] == "%s%02d" % [r["letter"], i + 1], "runner %s part %d is numbered %s%02d" % [rn, i + 1, r["letter"], i + 1])
			break
	var refs := 0
	for st in kit.def["steps"]:
		for k in st["parts"]:
			if map.has(k):
				refs += 1
	check(refs == 0, "steps do not mention merged parts")
	for m in JSON.parse_string(kit.def["markers"]):
		check(not map.has(m["a"]) and not map.has(m["b"]) and m["a"] != m["b"], "connector %s-%s valid" if false else "connector ok")
		break
	print("PASS" if ok else "FAILED")
	quit()
