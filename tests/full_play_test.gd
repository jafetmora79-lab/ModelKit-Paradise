extends SceneTree
## A player with a mouse builds a whole unpainted Wolf: opens bags, cuts, joins every part, paints every module, does the final
## assembly and puts it on display, going only by the tutorial's marks and the blue copy. Prints how hard each join was.
## Isolated user dir only (it starts a new game); needs a window; takes several minutes:
##   godot --path . --rendering-method gl_compatibility -s tests/full_play_test.gd -- <screenshot dir> quiet
## "quiet" leaves the real mouse pointer alone; the marked cuts are then made by code.

var fails := 0
var main: Node
var at := Vector2.ZERO
var quiet := "quiet" in OS.get_cmdline_user_args()
var t0 := 0


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func wait(s: float) -> void:
	await create_timer(s).timeout


func g() -> Guides:
	return main.get_node("Guides") as Guides


func step() -> String:
	return String(g()._step.get("id", "-"))


func mark() -> Vector2:
	return g()._ring_rect.get_center()


func ev(p: Vector2, down: Variant = null, mask := 1) -> void:
	var e: InputEventMouse
	if down == null:
		e = InputEventMouseMotion.new()
		e.relative = p - at
		e.button_mask = mask
	else:
		e = InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT if mask == 1 else MOUSE_BUTTON_RIGHT
		e.pressed = down
	e.position = p
	e.global_position = p
	at = p
	if not quiet:
		root.warp_mouse(p)
	root.push_input(e, true)


## What is carried follows the real pointer, which "quiet" leaves alone: carry it to where the test points instead.
var _carried: Object
var _carry_from := Vector3.ZERO

func _physics_process(_dt: float) -> bool:
	if not quiet or main == null or main.get("wf") == null:
		return false
	var wb: Workbench = main.wf
	if wb._held != _carried:
		_carried = wb._held
		_carry_from = wb._hold_offset
	if _carried != null:
		wb._hold_offset = wb._on_plane(at, wb._hold_h) + _carry_from - wb._on_plane(root.get_mouse_position(), wb._hold_h)
	return false


func drag(a: Vector2, b: Vector2, mask := 1) -> void:
	ev(a, null, 0)
	await wait(0.1)
	ev(a, true, mask)
	for i in 24:
		ev(a.lerp(b, (i + 1) / 24.0), null, mask)
		await wait(0.02)
	await wait(0.25)
	ev(b, false, mask)
	await wait(1.0)


func click(p: Vector2) -> void:
	ev(p, null, 0)
	await wait(0.15)
	ev(p, true)
	ev(p, false)
	await wait(0.4)


func key(k: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = k
		e.physical_keycode = k
		e.pressed = down
		root.push_input(e, true)
		await wait(0.08)


func shot(name: String) -> void:
	var a := OS.get_cmdline_user_args()
	print(secs(), " CARD ", name, " [", g()._title.text, "] ", g()._text.text.replace("\n", " / "))
	if a.size() > 0:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("%s/%s.png" % [a[0], name])


func marked_gate(wb: Workbench) -> Dictionary:
	var best := {}
	var least := 30.0
	for key in wb.kit.runner_parts[wb._station.get_meta("rn")]:
		for gi in (wb.kit._gates.get(key, []) as Array).size():
			var seg: Array = [] if wb.kit._gates[key][gi]["cut"] or wb.kit.cut[key] else wb._gate_segment(wb.kit._gates[key][gi])
			if seg.size() == 2:
				var d: float = main.rig.camera.unproject_position((seg[0] as Vector3).lerp(seg[1], 0.7)).distance_to(mark())
				if d < least:
					least = d
					best = {"part": key, "idx": gi}
	return best if not best.is_empty() else {"part": wb.kit.runner_parts.values()[0][0], "idx": 0}


func button(text: String) -> Vector2:
	for b in main.wf._row.get_children():
		if b is Button and (b as Button).text.begins_with(text):
			return (b as Button).get_global_rect().get_center()
	return Vector2.ZERO


func secs() -> String:
	return "%5.1f" % ((Time.get_ticks_msec() - t0) / 1000.0)


func fits(wb: Workbench) -> bool:
	return not g()._fitting(wb).is_empty()


## Right-drags until the active piece matches the blue copy. Returns the drags it took.
func turn(wb: Workbench) -> int:
	var fb: FocusBuild = wb.focus_build
	var n := 0
	while wb.mode == "pair" and fb._usable(fb.mover) and fb._frame_error() > 12.0 and n < 25:
		var cam: Basis = main.rig.camera.global_basis
		var need := (wb._frame(fb.base).basis.orthonormalized() * wb._frame(fb.mover).basis.orthonormalized().inverse()).get_rotation_quaternion()
		var best := Vector2(60, 0)
		var least := INF
		for dx in range(-240, 241, 20):
			for dy in range(-240, 241, 20):
				# the best place to be after this drag, looking one more drag ahead is not needed: greedy on the angle
				var q := (Basis(cam.y.normalized(), dx * 0.012) * Basis(cam.x.normalized(), dy * 0.012)).get_rotation_quaternion()
				var e := rad_to_deg((need * q.inverse()).get_angle())
				e = minf(e, 360.0 - e)
				if e < least and (dx != 0 or dy != 0):
					least = e
					best = Vector2(dx, dy)
		var a := Vector2(640, 330)
		ev(a, null, 0)
		await process_frame
		ev(a, true, 2)
		for i in 10:
			ev(a + best * (i + 1) / 10.0, null, 2)
			await physics_frame
			await process_frame
		await wait(0.1)
		ev(a + best, false, 2)
		n += 1
		if n % 6 == 0:                      # stuck between two turns: a nudge out of it
			await wait(0.1)
	return n


## Drags the active piece onto the blue copy and lets go.
func fit(wb: Workbench) -> bool:
	var fb: FocusBuild = wb.focus_build
	var before: int = Guides._largest(wb)
	var count := wb._clusters().size()
	var from: Vector2 = main.rig.camera.unproject_position(fb.center(fb.mover))
	var hit := fb._hit(from)
	if hit != fb.mover:                     # the middle is a hole or behind something: any visible spot of it
		for r: float in [12.0, 24.0, 40.0, 60.0]:
			for k in 12:
				var p := from + Vector2.from_angle(TAU * k / 12.0) * r
				if fb._hit(p) == fb.mover:
					hit = fb.mover
					from = p
					break
			if hit == fb.mover:
				break
	if hit != fb.mover:
		print("  cannot take hold of it at ", from)
		return false
	var goal: Vector3 = wb._body_from_frame(fb.mover, wb._frame(fb.base)) * wb._bounds_of(fb.mover).get_center()
	var move: Vector2 = main.rig.camera.unproject_position(goal) - main.rig.camera.unproject_position(fb.center(fb.mover))
	ev(from, null, 0)
	await process_frame
	ev(from, true)
	for i in 16:
		ev(from + move * (i + 1) / 16.0)
		await physics_frame
		await process_frame
	for i in 40:
		if fb.state == "green":
			break
		await process_frame
	var st := fb.state
	ev(from + move, false)
	await wait(0.8)
	if wb._clusters().size() >= count:
		print("  not joined: state ", st, " angle %.0f" % fb._frame_error() if fb._usable(fb.mover) else "")
		return false
	return true


func joins(wb: Workbench) -> void:
	var tries := 0
	while fits(wb) and tries < 60 and not wb.done:
		tries += 1
		if wb.mode != "pair":
			var m: Dictionary = {}
			var two: Array = g()._join_pair(wb)
			var fb0: FocusBuild = wb.focus_build
			if two.size() < 2:
				await click(main.rig.camera.unproject_position(fb0.center(two[0])))
				continue
			for o in two:
				var p: Vector2 = main.rig.camera.unproject_position(fb0.center(o))
				var seen: Variant = g()._spot(wb, o)
				var h0: Dictionary = {} if seen == null else wb._ray(seen)
				if h0.is_empty() or h0["collider"] != o:
					seen = null
				if seen == null or not Rect2(0, 30, 1280, 600).has_point(p):
					bad += 1
					print("HARD a marked part cannot be clicked at ", p, " ", (o.get_meta("members") as Dictionary).keys())
					await shot("hard_%d" % bad)
					if seen == null:
						await key(KEY_G)
						await wait(1.5)
						break
				await click(seen)
			await wait(1.2)
			if wb.mode != "pair":
				print("HARD the close-up did not open, selected ", fb0.sel.size())
				fb0.clear_selection()
				continue
		var fb: FocusBuild = wb.focus_build
		if not fb._usable(fb.mover):
			await key(KEY_N)
			await wait(0.8)
			if not fb._usable(fb.mover):
				await key(KEY_ESCAPE)
				await wait(1.0)
				continue
		var who := (fb.mover.get_meta("members") as Dictionary).keys()
		var need := fb._frame_error()
		var turns := 0
		if need > 25.0:                      # what the card says: T
			await key(KEY_T)
			await wait(0.6)
			if fb._usable(fb.mover) and fb._frame_error() > 12.0:
				print("HARD T left %.0f deg" % fb._frame_error())
				turns = await turn(wb)
		var ok: bool = await fit(wb)
		if not ok and wb.mode == "pair" and fb._usable(fb.mover):
			await turn(wb)
			ok = await fit(wb)
		print(secs(), " JOIN ", who[0], " (%d)" % who.size(), " came turned %.0f deg, %d drags by hand " % [need, turns], "ok" if ok else "HARD")
		if not ok:
			bad += 1
			await shot("hard_%d" % bad)
			await key(KEY_ESCAPE)
			await wait(1.2)
			misses += 1
			if misses > 6:
				check(false, "joining gave up")
				return
	if wb.mode == "pair":
		await key(KEY_ESCAPE)
		await wait(1.0)


var bad := 0
var misses := 0


func cut_all(wb: Workbench) -> void:
	for n in 60:
		if wb.mode != "cut" or not is_instance_valid(wb._station) or wb._runner_empty(wb._station.get_meta("rn")):
			break
		var p = g()._gate_point(wb)
		if p == null:
			break
		if quiet:
			g()._ring_rect = Rect2(p - Vector2(30, 30), Vector2(60, 60))
			wb._cut(marked_gate(wb))
		else:
			await click(p)
		await wait(0.35)
	await wait(1.6)


func more(wb: Workbench) -> bool:
	if wb.mode != "bench":
		await key(KEY_ESCAPE)
		await wait(1.0)
	await click(button("Bench view"))
	await wait(1.0)
	var states: Array = wb.box.bag_state
	if g()._runner_to_cut(wb) != null:
		await click(g()._gate_point(wb))
		await wait(1.2)
		if wb.mode != "cut":
			print("HARD the marked gate did not bring the runner")
			wb.enter_cut(g()._runner_to_cut(wb))
			await wait(1.0)
		await cut_all(wb)
		return true
	if states.has("torn"):
		var b := states.find("torn")
		var node: Node3D = wb.box.bag_node(b)
		await drag(g()._bag_point(wb), main.rig.camera.unproject_position(node.to_global(Vector3(0, 0, 9))))
		await cut_all(wb)
		if wb.box.bag_state[b] == "torn" and g()._runner_to_cut(wb) == null:
			print("HARD the runner did not slide out of bag ", b)
			for j in wb.box._bag_proxies[b].size():
				if not (wb.box.bag_out[b] as Array).has(j):
					wb.box.take_runner(b, j, true)
					break
			await wait(1.2)
			await cut_all(wb)
		return true
	var i: int = Guides._loose_bag(wb)
	if i >= 0:
		var node: Node3D = wb.box.bag_node(i)
		await drag(g()._bag_point(wb), main.rig.camera.unproject_position(node.to_global(Vector3(wb.box.bag_width(i) * 0.75, 0, wb.box.bag_half(i)))))
		if wb.box.bag_state[i] == "table":               # "Not torn through": once more, as the line at the bottom says
			await drag(g()._bag_point(wb), main.rig.camera.unproject_position(node.to_global(Vector3(wb.box.bag_width(i) * 0.9, 0, wb.box.bag_half(i)))))
		if wb.box.bag_state[i] == "table":
			bad += 1
			print("HARD bag ", i, " did not tear from its marked corner")
			await shot("hard_%d" % bad)
			wb.box.finish_tear(i)
			await wait(1.0)
		return true
	if states.has("box") or states.has("table"):
		var was := states.duplicate()
		await drag(g()._bag_point(wb), Vector2(700, 470))
		if was == wb.box.bag_state and i < 0 and Guides._loose_bag(wb) < 0:
			bad += 1
			print("HARD the marked bag did not come out")
			await shot("hard_%d" % bad)
			var k := states.find("box")
			if k < 0:
				return false
			wb.take_bag(k)
			await wait(1.0)
		return true
	return false


func paint(hub: StationHub, wb: Workbench) -> void:
	var st: StationPaintStudio = (hub._stations["paint"] as StationPaint).studio
	for k in 12:
		if g()._step.has("key") and not g()._step.has("done"):
			g()._advance()
			await wait(0.3)
	for k in 8:
		scroll(Vector2(560, 360), MOUSE_BUTTON_WHEEL_UP)
	var guard := 0
	var last := ""
	while not wb.studio.all_finished() and guard < 260:
		guard += 1
		if g().visible and g()._step.has("key") and not g()._step.has("done"):
			g()._advance()
		if step() == "turn":                 # the card asks for these two before it lets the player spray on
			await drag(Vector2(600, 300), Vector2(760, 330), 2)
		if step() == "brush":
			scroll(Vector2(560, 360), MOUSE_BUTTON_WHEEL_UP)
			await wait(0.3)
		if st.cur != last:
			last = st.cur
			print(secs(), " PAINT ", st.cur, " sweep ", guard, " done ", wb.studio.finished_count())
			await wait(0.4)
			if guard <= 2:
				await shot("p1_paint")
		if st._done_t >= 0.0:
			await wait(0.5)
			continue
		await key(KEY_F)
		await wait(0.35)
		if guard % 12 == 0:
			print(secs(), "   ", st.cur, " %.0f%%" % (100.0 * wb.studio.module_progress(st.cur)), " colour ", st.active + 1, " view %.2f %.2f" % [st.yaw, st.tilt], " ", range(6).map(func(c): return roundi(100.0 * st._coat().percent(c))))
		var lo := Vector2(9999, 9999)
		var hi := Vector2.ZERO
		for k in range(0, st._lookup.size(), 7):
			if st._lookup[k] >= 0:
				var p := Vector2(k % st._lw, k / st._lw) / st._ps
				lo = lo.min(p)
				hi = hi.max(p)
		if lo.x > hi.x:
			continue
		hi.x = minf(hi.x, 930.0)
		ev(lo, null, 0)
		ev(lo, true)
		var rows := maxi(1, ceili((hi.y - lo.y) / 90.0))
		for row in rows + 1:
			var y := lerpf(lo.y, hi.y, float(row) / rows)
			for x in range(0, 13):
				var u := x / 12.0 if row % 2 == 0 else 1.0 - x / 12.0
				ev(Vector2(lerpf(lo.x, hi.x, u), y))
				await process_frame
		ev(at, false)
		await wait(0.1)
	check(wb.studio.all_finished(), "every module is painted with the mouse (%d sweeps)" % guard)


func scroll(p: Vector2, b: int) -> void:
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = b
		e.pressed = down
		e.position = p
		e.global_position = p
		root.push_input(e, true)


func _initialize() -> void:
	create_timer(870.0).timeout.connect(func():
		print("TIMEOUT at ", step())
		quit(2))
	await process_frame
	t0 = Time.get_ticks_msec()
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_wolf.json"))
	Guides.begin_new_game()
	root.set_meta("title_seen", true)
	root.set_meta("guides", true)
	KitDefs.selected = "wolf"
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	while main.get("hub") == null or FrameBudget.loading:
		await wait(0.3)
	await wait(1.0)
	var wb: Workbench = main.wf
	var hub: StationHub = main.hub
	wb.choose_finish("unpainted")
	await wait(0.5)
	await drag(Vector2(900, 400), Vector2(1100, 400), 2)
	if wb.unwrap != null:
		await click(button("Quick unwrap"))
	while wb.unwrap != null:
		await wait(0.3)
	await wait(1.0)
	await drag(mark(), Vector2(1050, 330))
	await drag(mark(), Vector2(560, 440))
	await click(mark())
	await wait(0.8)
	if wb.booklet.is_open():
		await click(wb.booklet.reader.controls.get_child(7).get_global_rect().get_center())
	await wait(0.8)
	print(secs(), " unpacked, step ", step())
	var rounds := 0
	while rounds < 60 and not (wb.studio != null and wb.studio_modules_built()):
		rounds += 1
		if step() == "trim" or wb._clusters().any(func(o): return not wb._members_with_nub(o, 2).is_empty()):
			for o in wb._clusters():
				while wb.mode == "bench" and not wb._members_with_nub(o, 2).is_empty():
					wb._selected = o
					await key(KEY_V)
		for k in 3:
			if g().visible and g()._step.has("key") and not g()._step.has("done"):
				g()._advance()
				await wait(0.3)
		if fits(wb):
			await joins(wb)
			if misses > 6:
				break
			await shot("b%02d" % rounds)
		elif not await more(wb):
			print("HARD nothing left to do: ", step(), " ", wb.box.bag_state)
			break
	check(wb.studio != null and wb.studio_modules_built(), "every module is built (%s)" % step())
	await wait(1.5)
	await shot("c1_built")
	var ok := wb._hud.find_child("PaintOk", true, false) as Button
	check(ok != null, "the time-to-paint popup shows")
	if ok != null:
		await click(ok.get_global_rect().get_center())
	await wait(2.5)
	check(hub.current == "paint", "OK goes to the painting station")
	await shot("p0_arrive")
	if hub.current == "paint":
		await paint(hub, wb)
		await wait(2.0)
		await shot("p2_done")
		var back := hub.ui_root().find_child("AllPaintedOk", true, false) as Button
		check(back != null, "the all-painted popup shows")
		if back != null:
			await click(back.get_global_rect().get_center())
		await wait(2.5)
		check(hub.current == "" and wb.studio.stage == "final", "back on the bench for the final assembly")
		await shot("f0_final")
		misses = 0
		await joins(wb)
		await wait(1.0)
		check(Guides._largest(wb) == wb.kit.total(), "all %d parts are one model (%d)" % [wb.kit.total(), Guides._largest(wb)])
		await shot("f1_joined")
		var b: Variant = g()._button(wb._row, "Display model")
		check(b != null, "Display model is offered")
		if b != null:
			await click((b as Button).get_global_rect().get_center())
		await wait(3.0)
		check(wb.done, "the Wolf is on display (%s)" % step())
		await shot("f2_display")
	print(secs(), " HARD spots ", bad)
	print("FAILS ", fails)
	quit(1 if fails > 0 else 0)
