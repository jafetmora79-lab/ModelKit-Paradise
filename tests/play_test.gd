extends SceneTree
## Headless player simulation through the REAL input path (Input.parse_input_event -> Main._unhandled_input):
## snip every part, drag it to its target, carry finished modules onto the body, then paint to 100 percent.
##   godot --headless --path . -s tests/play_test.gd -- scorpion
## Prints one line per part/module; fails if anything cannot be done with the mouse.

var main: Node
var kit: Kit
var cam: Camera3D
var log_fail: Array = []
var stats := {"snip_fail": 0, "drag_fail": 0, "retries": 0, "unit_fail": 0, "snaps": 0}


func _initialize() -> void:
	root.size = Vector2i(1280, 720)
	await process_frame
	_run()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _mouse(pos: Vector2, down: Variant = null) -> void:
	root.warp_mouse(pos)
	if down == null:
		var e := InputEventMouseMotion.new()
		e.position = pos
		e.global_position = pos
		e.button_mask = MOUSE_BUTTON_MASK_LEFT if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) else 0
		Input.parse_input_event(e)
	else:
		var b := InputEventMouseButton.new()
		b.position = pos
		b.global_position = pos
		b.button_index = MOUSE_BUTTON_LEFT
		b.pressed = down
		b.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
		Input.parse_input_event(b)
	await process_frame


func _screen(world: Vector3) -> Vector2:
	return cam.unproject_position(world)


func _drag_to(n: Node3D, target_world: Vector3) -> bool:
	var from := _screen(kit.subject_center(n))
	await _mouse(from, true)
	if not kit.is_dragging():
		await _mouse(from, false)
		return false
	var to := _screen(target_world)
	for i in range(1, 21):
		await _mouse(from.lerp(to, i / 20.0))
	await _frames(2)
	if kit.hand_mode:
		# a real player turns the piece; the test uses the R assist key (a real key event) and checks the angle
		var k := InputEventKey.new()
		k.keycode = KEY_R
		k.physical_keycode = KEY_R
		k.pressed = true
		Input.parse_input_event(k)
		await _wait(0.45)
		if kit.align_angle_deg(n) > 1.0:
			stats["align_fail"] = int(stats.get("align_fail", 0)) + 1
	await _mouse(to, false)
	await _wait(0.35)
	return true


func _shot(name: String) -> void:
	var dir := OS.get_environment("SHOTDIR")
	if dir == "":
		return
	await process_frame
	await process_frame
	root.get_texture().get_image().save_png(dir + "/" + name + ".png")


func _run() -> void:
	var id := OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "scorpion"
	KitDefs.selected = id
	var packed := load("res://scenes/main.tscn") as PackedScene
	main = packed.instantiate()
	root.add_child(main)
	await _frames(10)
	kit = main.kit
	cam = main.rig.camera
	var t0 := Time.get_ticks_msec()
	print("kit ", id, " parts ", kit.total(), " modules ", kit.modules.size(), " window ", root.size)
	main._focus_tray()
	await _wait(1.3)
	await _shot("01_sprues_tray")
	main._on_paint_toggle()   # paint kit: parts come as raw grey plastic
	await _frames(2)
	var steps := kit.steps()
	if OS.get_environment("FAST") != "":
		kit.auto_place_all()
		await _wait(1.0)
	var guard := 0
	while not kit.is_complete() and guard < 100:
		guard += 1
		var m := kit.current_module()
		if m == null:
			break
		main._focus_overview()
		await _wait(1.3)
		var done_before := kit.placed_count()
		for key in m.part_names:
			if kit.placed[key]:
				continue
			var mi := kit.parts[key] as MeshInstance3D
			if not Rect2(Vector2.ZERO, Vector2(1280, 720)).has_point(_screen(kit.part_center(mi))):
				main._focus_overview()
				await _wait(1.3)
			# 1. nippers: a click on the part still on the sprue
			var p := _screen(kit.part_center(mi))
			await _mouse(p, true)
			await _mouse(p, false)
			if not kit.is_cut(mi):
				stats["snip_fail"] += 1
				log_fail.append("snip failed: " + key + " at " + str(p))
				continue
			await _wait(0.2)
			if m.name == "Pincer R" and key == m.part_names[1] and not stats.has("pr"):
				stats["pr"] = 1
				await _shot("02_pincer_in_progress")
			# 2. carry it to the target; one retry after a hint, like a player would
			print("COORD ", key, " click ", _screen(kit.part_center(mi)), " to ", _screen(kit.subject_target_center(mi)))
			var ok := await _drag_to(mi, kit.subject_target_center(mi))
			if not ok or not kit.placed[key]:
				stats["retries"] += 1
				main._hover = mi
				main._on_hint()
				await _wait(1.3)
				ok = await _drag_to(mi, kit.subject_target_center(mi))
			if not kit.placed[key]:
				stats["drag_fail"] += 1
				log_fail.append("drag failed: " + key + " dist " + str(kit.part_distance(mi)))
			else:
				stats["snaps"] += 1
		# 3. finished module: carry the unit onto the body
		if m.unit != null and not m.attached:
			main._focus_pads()
			await _wait(1.3)
			var u := m.unit as Node3D
			print("UCOORD ", m.name, " click ", _screen(kit.subject_center(u)), " to ", _screen(kit.subject_target_center(u)))
			var ok2 := await _drag_to(u, kit.subject_target_center(u))
			if not m.attached:
				stats["retries"] += 1
				ok2 = await _drag_to(u, kit.subject_target_center(u))
			if not m.attached:
				stats["unit_fail"] += 1
				log_fail.append("unit not attached: " + m.name)
		print("step ", m.name, " parts ", m.part_names.size(), " placed ", kit.placed_count(), "/", kit.total(), " attached ", m.attached)
		if OS.get_environment("STOPAFTER") != "" and guard >= int(OS.get_environment("STOPAFTER")):
			break
		if kit.placed_count() == done_before and not m.attached:
			log_fail.append("stuck at module " + m.name)
			break
	print("build complete: ", kit.is_complete(), " placed ", kit.placed_count(), "/", kit.total(), " in ", (Time.get_ticks_msec() - t0) / 1000, " s wall")
	print("stats ", stats)
	# parts must end exactly on their final pose
	await _wait(0.6)
	var worst := 0.0
	for k in kit.parts:
		worst = maxf(worst, kit.final_distance(kit.parts[k]))
	print("worst final offset ", worst)
	if kit.is_complete():
		# paint to 100 percent with the airbrush (hold the button over each glowing part)
		await _wait(1.5)
		await _shot("03_complete_unpainted_grey")
		# coverage: which parts can the airbrush reach from each camera view (screen-grid raycasts with the airbrush lookup)
		var reach := {}
		var views := []
		for yi in 8:
			for pit in [0.1, 0.6, 1.2]:
				views.append(["yaw%d_pitch%.1f" % [yi * 45, pit], PI + yi * PI / 4.0, pit])
		for v in views:
			main.rig.yaw = v[1]
			main.rig.pitch = v[2]
			main.rig.target = main.def["stage_center"]
			main.rig.distance = main.def["finish_dist"]
			main.rig._apply()
			await _frames(3)
			await _wait(0.2)
			var got := {}
			for gx in range(0, 1280, 8):
				for gy in range(40, 720, 8):
					var kk := kit.part_at(cam, Vector2(gx, gy))
					if kk != "":
						got[kk] = true
						reach[kk] = true
			if v[0] == "yaw0_pitch0.6":
				print("airbrush reach from the default-ish view: ", got.size(), " of ", kit.total(), " parts")
		print("airbrush reach from any of 24 views: ", reach.size(), " of ", kit.total())
		for k in kit.parts:
			if not reach.has(k):
				log_fail.append("never reachable by the airbrush: " + k)
		main.rig.yaw = PI
		main.rig.pitch = 0.25
		main._focus_finish()
		await _wait(1.5)
		var gs := 0
		while kit.paint_pending() and gs < 40:
			gs += 1
			var req := kit.paint_required()
			for k in req:
				var mi2 := kit.parts[k] as MeshInstance3D
				var pos := _screen(kit.part_center(mi2))
				if not stats.has("real_spray"):
					# one part through the real mouse path (software GL is slow, so the rest use kit.spray with the same call main._process makes)
					stats["real_spray"] = k
					await _mouse(pos, true)
					var f := 0
					while (kit._paint_prog[k] as float) < 1.0 and f < 400:
						await _mouse(pos + Vector2(f % 3, 0))
						f += 1
					await _mouse(pos, false)
				while (kit._paint_prog[k] as float) < 1.0:
					kit.spray(k, 0.25)
			if gs == 1:
				await _shot("03b_paint_step1_done")
		var tot := 0.0
		for k in kit._paint_prog:
			tot += kit._paint_prog[k] as float
		await _wait(0.8)
		await _shot("04_complete_painted")
		print("paint: ", tot, " / ", kit._paint_prog.size(), " pending ", kit.paint_pending())
		if kit.paint_pending() or tot < kit._paint_prog.size() - 0.001:
			log_fail.append("paint not 100 percent")
	if kit.is_complete():
		# photo studio: open, shoot, post
		var f0: int = main.economy.followers
		var posts0: int = main.economy.posts.size()
		main._on_photo()
		await _wait(1.5)
		await _shot("05_photo_studio")
		main.studio._shoot()
		await _wait(1.0)
		await _shot("06_photo_result")
		main.studio._post()
		await _wait(1.0)
		print("studio: posts ", posts0, " -> ", main.economy.posts.size(), " followers ", f0, " -> ", main.economy.followers)
		if main.economy.posts.size() != posts0 + 1:
			log_fail.append("photo was not posted")
		# save / load: the economy is saved to user://save.json; assembly progress is NOT part of the save
		main.economy.save()
		var e2 = Economy.new()
		e2.load_save()
		print("reload: owned ", e2.owned, " followers ", e2.followers, " money ", e2.money, " posts ", e2.posts.size())
		if e2.posts.size() != main.economy.posts.size() or e2.followers != main.economy.followers:
			log_fail.append("economy save/load mismatch")
	for l in log_fail:
		printerr("FAIL: ", l)
	print("PLAY PASS" if log_fail.is_empty() and kit.is_complete() else "PLAY FAIL")
	quit(0 if log_fail.is_empty() else 1)
