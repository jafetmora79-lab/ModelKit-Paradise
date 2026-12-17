extends SceneTree
## Headless check of the kit logic:
##   godot --headless --path . -s tests/smoke_test.gd [-- wolf|rhino]

func _initialize() -> void:
	await process_frame
	_run()


func _run() -> void:
	var ok := true
	var args := OS.get_cmdline_user_args()
	var def := KitDefs.get_def(args[0] if args.size() > 0 else "wolf")
	print("kit: ", def["id"])
	var kit := Kit.new()
	kit.def = def
	root.add_child(kit)
	kit.setup(load(def["assembled"]), load(def["flat"]), Vector3(9, 0.2, 4))
	var total := kit.total()
	print("parts loaded: ", total)
	if total < 12:
		printerr("FAIL: expected ~200 parts"); ok = false

	# every part starts away from its target
	var near := 0
	for k in kit.parts:
		if kit.part_distance(kit.parts[k]) < Kit.SNAP_DISTANCE:
			near += 1
	if near > 0:
		printerr("FAIL: %d parts already start near their target" % near); ok = false

	# modules: legs/head/tail/pods get pads, the body is built in place
	var names := []
	for m in kit.modules:
		names.append(m.name)
	print("modules: ", names)
	var wanted: Array = ["Body"] + def["pad_order"]
	if names.size() != wanted.size():
		printerr("FAIL: expected %d modules, got %d" % [wanted.size(), names.size()]); ok = false
	for want in wanted:
		if not names.has(want):
			printerr("FAIL: missing module " + want); ok = false

	var done_mod := [""]
	kit.module_completed.connect(func(n): done_mod[0] = n)
	# a part dropped far away must NOT snap, one dropped close to its pad spot must
	var legs := kit.modules.filter(func(m): return m.name == "Front Leg L" or m.name == "Leg 1 L" or m.name == "Leg L")
	var leg := legs[0] as Kit.Mod
	var name1: String = leg.part_names[0]
	var mi := kit.parts[name1] as MeshInstance3D
	if kit.try_snap(mi):
		printerr("FAIL: far part snapped"); ok = false
	mi.global_position += kit.target_center(name1) - kit.part_center(mi) + Vector3(0.3, 0.2, 0)
	if not kit.try_snap(mi):
		printerr("FAIL: close part did not snap"); ok = false
	if kit.placed_count() != 1:
		printerr("FAIL: placed_count should be 1"); ok = false

	# finishing a leg's parts turns it into a carryable unit (not yet attached)
	for k in leg.part_names:
		if not kit.placed[k]:
			kit._place(k, false)
	if leg.unit == null or done_mod[0] != leg.name:
		printerr("FAIL: leg did not become a unit"); ok = false
	if leg.attached:
		printerr("FAIL: leg attached by itself"); ok = false

	# the unit far from the wolf does not attach; moved onto the wolf it does
	if kit.try_snap(leg.unit):
		printerr("FAIL: unit attached from the pad"); ok = false
	# realistic drop: camera in front, unit dragged in a camera-facing plane through the pad depth,
	# released where the wolf's leg appears on screen (depth differs from the wolf's by ~9 units)
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.look_at_from_position(Vector3(10, 14, -19), Vector3(10, 6, 0))
	var plane := Plane(-cam.global_transform.basis.z, leg.unit.global_position)
	var sp := cam.unproject_position(leg.center)
	var hit = plane.intersects_ray(cam.project_ray_origin(sp), cam.project_ray_normal(sp))
	leg.unit.global_position = hit
	if not kit.try_snap(leg.unit, cam):
		printerr("FAIL: unit dropped over the wolf on screen did not attach (dist %.1f)" % kit.subject_distance(leg.unit)); ok = false
		leg.unit.global_position = leg.center + Vector3(0.2, 0.1, 0.1)
	cam.queue_free()
	if not leg.attached and not kit.try_snap(leg.unit) or not leg.attached:
		printerr("FAIL: unit did not attach"); ok = false

	# completing the kit fires the signal
	var done := [false]
	kit.kit_completed.connect(func(): done[0] = true)
	kit.auto_place_all()
	if not kit.is_complete() or not done[0]:
		printerr("FAIL: kit did not complete"); ok = false

	# after assembly every part sits exactly in its FINAL place (wait out the snap animations)
	await create_timer(0.6).timeout
	var worst := 0.0
	for k in kit.parts:
		worst = maxf(worst, kit.final_distance(kit.parts[k]))
	print("worst final offset: ", worst)
	if worst > 0.01:
		printerr("FAIL: parts not at target"); ok = false

	print("PASS" if ok else "FAILED")
	quit(0 if ok else 1)
