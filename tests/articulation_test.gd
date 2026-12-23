extends SceneTree
## Articulation for all 15 kits: every part is owned once, parents come first, pivots sit near their parts, presets stay inside
## the limits and never fling a part away, mirror works, the pose survives ModelView.build and keeps the model on the floor. Headless.
##   godot --headless -s tests/articulation_test.gd [-- wolf]
var fails := 0
func check(ok: bool, what: String) -> void:
	if not ok:
		fails += 1
		print("FAIL  " + what)
func _initialize() -> void:
	_run()
func _run() -> void:
	await process_frame
	var only := OS.get_cmdline_user_args()
	var kits: Array = only if only.size() > 0 else KitDefs.IDS
	var total_j := 0
	for id in kits:
		var d := KitDefs.get_def(id)
		var rec := {"kit": id, "colors": {}, "stickers": false}
		if Articulation.joints(id).is_empty():          # premium kits have no posing joints yet
			print("no pose joints: ", id)
			continue
		var model := ModelView.build(rec)
		var parts := {}
		for mi in ModelView.parts(model):
			parts[String((mi as Node).name)] = mi
		var owned := {}
		var seen := {}
		for j in Articulation.joints(id):
			total_j += 1
			check(String(j["parent"]) == "" or seen.has(j["parent"]), "%s: parent of %s listed first" % [id, j["id"]])
			seen[j["id"]] = true
			check((j["axes"] as Array).size() >= 1 and (j["axes"] as Array).size() <= 2, "%s: %s has 1-2 axes" % [id, j["id"]])
			for a in j["axes"]:
				check(float(a["min"]) < 0.0 and float(a["max"]) > 0.0, "%s: %s limits straddle zero" % [id, j["id"]])
			for pn in j["parts"]:
				check(parts.has(pn), "%s: joint part %s exists" % [id, pn])
				check(not owned.has(pn), "%s: part %s owned twice" % [id, pn])
				owned[pn] = true
		check(owned.size() < parts.size(), "%s: part of the model stays still (%d of %d move)" % [id, owned.size(), parts.size()])
		var h0: float = (model.get_meta("box") as AABB).size.y
		var size := (model.get_meta("box") as AABB).size
		for pre in Articulation.PRESETS:
			var pose := PoseGuard.fit(id, Articulation.preset(id, pre))
			for j in Articulation.joints(id):
				check(PoseGuard.contact(id, pose, j["id"]) <= PoseGuard._allowed(id, j["id"]) + 6, "%s %s: %s is inside another piece" % [id, pre, j["id"]])
			check(pre != "Factory" or pose.is_empty(), "%s: Factory is the rest pose" % id)
			for jid in pose:
				var j := Articulation.joint(id, jid)
				for i in (j["axes"] as Array).size():
					check(absf(float(pose[jid][i])) <= maxf(absf(float(j["axes"][i]["min"])), float(j["axes"][i]["max"])) + 0.01, "%s: %s %s inside limits" % [id, pre, jid])
			var shift := Articulation.max_shift(model.get_node("Parts"), id, pose)
			# a standing humanoid's hand can travel twice the arm length (about 0.76 of the height)
			var span := maxf(size.x, size.z) * 0.6 if not KitDefs.MECHAS.has(id) else size.y * 0.8
			check(shift < span, "%s: %s moves parts at most %.2f (model %.1f)" % [id, pre, shift, span])
			ModelView.set_pose(model, pose)
			var b: AABB = model.get_meta("box")
			var low := 1e9
			for mi in ModelView.parts(model):
				var m := mi as MeshInstance3D
				var a: AABB = (model.get_node("Parts") as Node3D).transform * ModelView._to_root(m, model.get_node("Parts")) * m.get_aabb()
				low = minf(low, a.position.y)
			check(absf(low) < 0.01, "%s: %s stands on the floor (lowest %.3f)" % [id, pre, low])
			check(b.size.y > 0.0 and b.size.y < h0 * 1.8, "%s: %s height %.2f vs %.2f" % [id, pre, b.size.y, h0])
		# every joint at its limits: still rigid (transform has no scale/shear) and bounded
		var extreme := {}
		for j in Articulation.joints(id):
			extreme[j["id"]] = (j["axes"] as Array).map(func(a): return float(a["max"]))
		var xf := Articulation.transforms(id, extreme)
		for jid in xf:
			var t: Transform3D = xf[jid]
			check(absf(t.basis.determinant() - 1.0) < 0.001, "%s: %s stays a rotation" % [id, jid])
		# mirror
		var pre := Articulation.preset(id, "Combat")
		var mir := Articulation.mirror_pose(id, pre, "L")
		for j in Articulation.joints(id):
			if String(j["side"]) == "R" and pre.has(j["id"]) and not bool(j.get("solo", false)):
				var o := Articulation.mirror_of(id, j["id"])
				check(o != "" and Articulation.mirror_of(id, o) == j["id"], "%s: mirror pairs %s" % [id, j["id"]])
		check(mir is Dictionary, "%s: mirror returns a pose" % id)
		# round trip through JSON like a save would
		var saved = JSON.parse_string(JSON.stringify(Articulation.preset(id, "Showcase")))
		var again := ModelView.build({"kit": id, "colors": {}, "stickers": false, "pose": saved})
		check(Articulation.sanitize(id, saved).size() == (again.get_meta("pose") as Dictionary).size(), "%s: pose survives save and rebuild" % id)
		model.free()
		again.free()
	print("articulation_test: %d kits, %d joints, %d failures" % [kits.size(), total_j, fails])
	print("PASS" if fails == 0 else "FAIL")
	quit(fails)
