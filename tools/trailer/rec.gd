extends SceneTree
## Films trailer shots from the real game, frame by frame (never drops a frame):
##   godot --path . --fixed-fps 30 --resolution 1920x1080 -s tools/trailer/rec.gd -- <out dir> <bench|paint|photo|stage> [shot ...]
## Use an isolated APPDATA: it makes throwaway saves. Then tools/trailer/cut.py makes the film.

const FPS := 30.0
var out := ""
var only: Array = []
var main: Node


func _initialize() -> void:
	_run()


func wait(s: float) -> void:
	await create_timer(s).timeout


func want(n: String) -> bool:
	return only.is_empty() or only.has(n)


func film(shot: String, secs: float, fn: Callable, ui := false) -> void:
	DirAccess.make_dir_recursive_absolute(out + "/" + shot)
	for i in 8:                                       # shaders and shadows settle on the first picture
		fn.call(0.0, 0.0)
		await process_frame
	var n := int(secs * FPS)
	for i in n:
		fn.call(i / FPS, float(i) / (n - 1))
		if main != null and not ui:
			for c in main.find_children("*", "CanvasLayer", true, false):
				(c as CanvasLayer).visible = false
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_jpg("%s/%s/%04d.jpg" % [out, shot, i], 0.86)
	print("SHOT ", shot, " ", n, " ", root.size)


func _run() -> void:
	var a := OS.get_cmdline_user_args()
	out = a[0]
	only = Array(a.slice(2))
	await process_frame
	Graphics.load_settings()
	Graphics.preset("High")
	Graphics.s["vsync"] = false
	Graphics.apply(root)
	match a[1]:
		"bench": await bench()
		"paint": await paint()
		"photo": await photo()
		"stage": await stage()
		"room": await room_shots()
		"light": await light()
	quit()


func boot(id: String) -> void:
	KitDefs.selected = id
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	var w := 0.0
	while (main.get("hub") == null or FrameBudget.loading) and w < 120.0:
		await wait(0.5)
		w += 0.5
	await wait(1.5)
	Graphics.preset("High")
	Graphics.apply(root)
	main.rig.enabled = false


func cam(target: Vector3, dist: float, yaw: float, pitch: float, fov := 40.0) -> void:
	var r: OrbitCamera = main.rig
	r.stop_flight()
	r.target = target
	r.distance = dist
	r.yaw = yaw
	r.pitch = pitch
	r.camera.fov = fov


static func ease_io(t: float) -> float:
	return smoothstep(0.0, 1.0, t)


# ------------------------------------------------------------------ the bench

func bench() -> void:
	await boot("wolf")
	var wb: Workbench = main.wf
	var kit: Kit = main.kit
	wb.choose_finish("prepainted")
	await wait(0.5)
	var bx := wb._objs["box"] as Node3D
	var c := bx.global_position
	var lid := wb.take_lid()
	lid.set_held(true)
	var top := wb.box._lid                       # only the picture of the cover flies; its body waits off screen
	top.reparent(root)
	lid.global_position = Vector3(-60, 5, 30)
	var l0 := top.global_transform
	var tall: float = wb.box.box_h * wb.box.global_basis.y.length() + 0.6
	if want("unbox"):                            # one take: the cover goes straight up until it is clear of the walls, then aside
		await film("unbox", 2.7, func(t, k):
			var up := ease_io((t - 0.55) / 0.75)
			var off := ease_io((t - 1.2) / 0.95)
			var x := l0
			x.basis = Basis(Vector3(0, 0, 1), 0.45 * off) * l0.basis
			x.origin += Vector3(-26.0 * off, tall * up + 7.0 * off, 0)
			top.global_transform = x
			var e := ease_io(k)
			cam(c + Vector3(0, lerpf(1.5, 1.0, e), 0), lerpf(39.0, 28.0, e), PI + lerpf(0.75, 0.05, e), lerpf(0.26, 0.95, e)))
	top.visible = false
	var man: Node3D = wb.take_manual()
	for i in wb.box.bag_state.size():
		wb.take_bag(i)
		wb.box.finish_tear(i)
		for j in wb.box._bag_proxies[i].size():
			wb.box.take_runner(i, j, true)
		await wait(0.8)
	await wait(0.8)
	wb.leave_mode()
	await wait(0.8)
	if want("cut"):
		await cut_shot(wb, kit)
	for o in wb._objs.values():                       # a clean mat for the build; the box stays behind it
		if o.uid != "box":
			(o as Node3D).visible = false
	wb.mode = "bench"
	wb.set_process(false)
	if want("build"):
		await build_shot("wolf")


## The nippers go from gate to gate and close exactly on each one, with the game's own cut. The bench's mouse following is off
## meanwhile: it would drag the nippers back to wherever the real pointer is.
func cut_shot(wb: Workbench, kit: Kit) -> void:
	var runner: PhysObj = null
	var most := 0
	for o in wb._objs.values():
		if o.kind == "runner":
			var n := 0
			for key in kit.runner_parts[o.get_meta("rn")]:
				n += (kit._gates.get(key, []) as Array).size()
			print("runner ", o.get_meta("rn"), " gates ", n, " parts ", kit.runner_parts[o.get_meta("rn")].size())
			if n > most and n <= 14:
				most = n
				runner = o
	for o in wb._objs.values():
		if o != runner and o.uid != "nippers" and o.uid != "box":
			(o as Node3D).visible = false
	wb.enter_cut(runner)
	await wait(1.2)
	wb.set_process(false)
	main.hub.set_process(false)
	var gates := []
	for key in kit.runner_parts[runner.get_meta("rn")]:
		var recs: Array = kit._gates.get(key, [])
		for gi in recs.size():
			var seg: Array = wb._gate_segment(recs[gi])
			if recs[gi]["cut"] or seg.is_empty():
				continue
			var half: Node3D = recs[gi]["part"]
			var at: Vector3 = (seg[0] as Vector3).lerp(seg[1], 0.72)
			gates.append({"part": key, "idx": gi, "node": half, "at": at, "u": 0.72, "jaw": wb._jaws_at(half, at)})
	var nb := wb._objs["nippers"] as PhysObj
	var mid := runner.global_position
	var size: Vector3 = wb._bounds_of(runner).size
	var st := {"i": -1, "from": (gates[0]["jaw"] as Transform3D).translated(Vector3(1.5, 3.0, -4.0)), "p": gates[0]["at"]}
	print("cut runner ", runner.get_meta("rn"), " size ", size, " gates ", gates.size())
	const STEP := 0.5
	await film("cut", 3.5, func(t, k):
		var i := int(t / STEP)
		var u := fmod(t, STEP) / STEP
		if i < gates.size() - 1:
			var g: Dictionary = gates[i]
			if u < 0.56:                              # glide over, a little back from the runner on the way
				var e := ease_io(u / 0.52)
				var x := (st["from"] as Transform3D).interpolate_with(g["jaw"], e)
				x.origin -= x.basis.z.normalized() * sin(e * PI) * 1.2
				x.origin.y += sin(e * PI) * 1.4
				nb.global_transform = x
				wb._nippers.opening = 1.0
				if u > 0.25:
					wb._update_marker(g)
					kit.hover_gate({"part": g["part"], "idx": g["idx"]})
			elif st["i"] < i:
				st["i"] = i
				st["from"] = g["jaw"]
				wb._gate = g
				wb._cut_at = g["at"]
				wb._cut_f = 0.28
				wb._cut(g)
			st["p"] = (st["p"] as Vector3).lerp(g["at"], 0.07)
		cam(mid.lerp(st["p"], 0.4) + Vector3(-0.8, 0, -1.4), lerpf(maxf(size.x, size.z) * 1.35 + 3.0, maxf(size.x, size.z) * 1.15 + 2.0, k), PI + lerpf(-0.22, 0.12, k), 1.05))
	main.hub.set_process(true)
	if wb._marker != null:
		wb._marker.visible = false


## Every part starts on the mat and goes home in order from the middle of the body outwards, seating along its own direction.
func build_shot(id: String) -> void:
	var m := ModelView.build({"kit": id})
	main.add_child(m)
	m.position = Vector3(0, 0.07, -3.0)
	m.rotation.y = PI + 0.5
	await process_frame
	var ps := ModelView.parts(m)
	var mid := Vector3.ZERO
	var info := []
	for p in ps:
		var a: AABB = (p as MeshInstance3D).global_transform * (p as MeshInstance3D).get_aabb()
		info.append({"n": p, "home": (p as Node3D).global_transform, "c": a.get_center(), "a": a})
		mid += a.get_center() / ps.size()
	info.sort_custom(func(x, y): return (x["c"] as Vector3).distance_to(mid) < (y["c"] as Vector3).distance_to(mid))
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for i in info.size():
		var q: Dictionary = info[i]
		var ang := i * 2.39996 + 0.6
		var rad := 6.5 + 6.5 * sqrt(float(i) / info.size())
		q["spin"] = Basis(Vector3.UP, rng.randf_range(-1.2, 1.2))
		q["mat"] = Vector3(cos(ang) * rad * 1.25, (q["a"] as AABB).size.y * 0.5 + 0.09, -3.0 + sin(ang) * rad * 0.8)
		var d: Vector3 = (q["c"] as Vector3) - mid
		q["dir"] = Vector3(d.x, maxf(d.y, -0.2), d.z).normalized() if d.length() > 0.2 else Vector3.UP
	var n := info.size()
	print("build parts ", n)
	const LIFT := 1.6
	for o in main.wf._shadows:                         # the bench's own shadow patches belong to the pieces put away
		(main.wf._shadows[o][0] as Node3D).visible = false
	var before := m.get_children()
	ContactShadow.under_model(m, m.get_node("Parts"), 0.55)
	var feet := m.get_children().filter(func(x): return not before.has(x))
	await film("build", 5.0, func(t, k):
		for x in feet:
			(x as Node3D).visible = t > 4.25
		var low := LIFT * (1.0 - ease_io((t - 4.0) / 0.35))
		for i in n:
			var q: Dictionary = info[i]
			var u := clampf((t - 0.25 - i * 3.0 / n) / 0.6, 0.0, 1.0)
			var goal: Vector3 = q["c"] + Vector3(0, low, 0)
			var pre: Vector3 = goal + (q["dir"] as Vector3) * 1.3
			var e := ease_io(clampf(u / 0.72, 0.0, 1.0))
			var at: Vector3 = (q["mat"] as Vector3).lerp(pre, e) + Vector3(0, sin(e * PI) * 1.4, 0)
			if u > 0.72:
				at = pre.lerp(goal, pow((u - 0.72) / 0.28, 2.0))
			var b := Basis((q["spin"] as Basis).get_rotation_quaternion().slerp(Quaternion.IDENTITY, e))
			(q["n"] as Node3D).global_transform = Transform3D(Basis.IDENTITY, at) * Transform3D(b, Vector3.ZERO) * Transform3D(Basis.IDENTITY, -(q["c"] as Vector3)) * (q["home"] as Transform3D)
		cam(Vector3(0, lerpf(1.8, 2.6, k), -3.0), lerpf(25.0, 14.5, ease_io(k)), PI + lerpf(-0.75, 0.45, k), lerpf(0.72, 0.26, ease_io(k))))
	m.free()


# ------------------------------------------------------------------ the room, the cabinet, the computer and the cat

func room_shots() -> void:
	PetData.save_pet({"decided": true, "adopted": true, "enabled": true, "name": "Biscuit"})
	await boot("wolf")
	var hub: StationHub = main.hub
	var room: HobbyRoom = hub.room
	var col: Collection = hub.col
	var show := ["seraph", "lion", "reaper", "azure_emperor", "ronin", "rex", "phantom", "wolf", "eclipse", "hellhorn", "ravager", "cheetah", "bastion", "scorpion", "velocity", "ironcrest", "chibi_phantom", "rhino", "chibi_eclipse", "panther"]
	var leds := [Color(0.25, 0.75, 1.0), Color(1.0, 0.5, 0.15), Color(0.7, 0.3, 1.0), Color(1.0, 0.85, 0.6), Color(1.0, 0.2, 0.2)]
	var slots := room.display_slots()
	for i in slots.size():
		for ch in (slots[i] as Node3D).get_children():
			ch.free()
		col.set_led(Collection.slot_id(i), true, leds[i % leds.size()], 0.75)
	room.apply_leds(col)
	for i in mini(show.size(), slots.size()):
		room.stand_record(slots[i], {"kit": show[i], "dx": 0.0, "dz": 0.0, "yaw": 0.35, "stickers": show[i] == "wolf"})
	room.apply_leds(col)
	print("slots ", slots.size(), " first ", (slots[0] as Node3D).global_position, " last ", (slots[-1] as Node3D).global_position)
	var cat := RoomCat.get_in(main)
	if want("walk"):
		var intro := CinematicIntro.play(main)
		intro.set_process(false)
		await wait(0.3)
		await film("walk", 2.8, func(_t, k): intro._apply(lerpf(3.0, 8.6, ease_io(k) * 0.35 + k * 0.65)))
		intro.finish()
		await wait(0.5)
	if want("cabinet"):
		room.set_door("Door_L", true, 0.01)
		room.set_door("Door_R", true, 0.01)
		await wait(0.4)
		var a: Vector3 = (slots[0] as Node3D).global_position
		var b := a
		for s in slots:
			a = a.min((s as Node3D).global_position)
			b = b.max((s as Node3D).global_position)
		var f: Vector3 = (slots[0] as Node3D).global_basis.z.normalized()
		print("cab ", a, " ", b, " front ", f)
		var c := Camera3D.new()
		main.add_child(c)
		c.fov = 38.0
		c.current = true
		await film("cabinet", 3.2, func(_t, k):
			var e := ease_io(k)
			var look := Vector3(lerpf(b.x, a.x, 0.2 + 0.6 * k), lerpf(b.y, a.y, 0.12 + 0.55 * e) + 3.0, a.z)
			c.look_at_from_position(look + Vector3(lerpf(9.0, -7.0, k), 3.0, 0) + f * lerpf(26.0, 34.0, e), look))
		c.free()
		main.rig.camera.current = true
	if want("cat"):
		cat.auto = false
		await cat_shot(cat)
	for app in [["pc_store", "market"], ["pc_orders", "commissions"], ["pc_supply", "supply"]]:
		if want(app[0]):
			hub.go("computer", app[1])
			await wait(2.2)
			(hub._stations["computer"] as StationComputer).os.open(app[1])
			await wait(0.8)
			await film(app[0], 1.3, func(_t, _k): pass, true)


## The cat stretches out on the desk.
func cat_shot(cat: RoomCat) -> void:
	var a: Node3D = cat.actor
	a.position = RoomCat.DESK_LAND
	a.rotation = Vector3(0, PI - 0.5, 0)
	cat.perch = "desk"
	cat.set_process(false)
	print("cat clips ", a.player.get_animation_list())
	var c := Camera3D.new()
	main.add_child(c)
	c.fov = 36.0
	c.current = true
	a.player.play(&"Idle")
	var at := a.global_position + Vector3(0, 6.0, 0)
	await film("cat", 2.2, func(_t, k): c.look_at_from_position(at + Vector3(lerpf(-14.0, -7.0, k), lerpf(8.0, 5.0, k), lerpf(-30.0, -25.0, k)), at))
	c.free()
	main.rig.camera.current = true


# ------------------------------------------------------------------ the photo studio's light presets on one model

func light() -> void:
	await boot("wolf")
	main.economy.followers = 5000
	var hub: StationHub = main.hub
	var ph: StationPhoto = hub._stations["photo"]
	var rec: Dictionary = hub.col.add_model("seraph", "prepainted", "storage")
	hub.go("photo", rec["uid"])
	await wait(1.0)
	ph.set_backdrop(PhotoSet.backdrop_index("Hangar 3D"))
	ph.yaw = PI
	ph._pose()
	await wait(1.2)
	var f := ph._frame_values(0)
	main.rig.enabled = false
	main.rig.min_distance = 1.0
	var tg: Vector3 = (f["target"] as Vector3) / Workbench.KIT_SCALE
	var ds: float = float(f["dist"]) / Workbench.KIT_SCALE
	var names := ["Industrial", "Cyberpunk", "Inferno", "Golden Hour"]
	var st := {"i": -1}
	await film("light", 4.0, func(t, k):
		var i := mini(int(t + 0.001), 3)
		if i != st["i"]:
			st["i"] = i
			ph.apply_preset(names[i])
		cam(tg + Vector3(0, 0.6, 0), ds * lerpf(0.72, 0.56, k), PI + lerpf(-0.35, 0.35, k), lerpf(0.02, 0.12, k), ph.fov))


## One more join on the biggest piece, and one between small ones.
func join_some(wb: Workbench) -> void:
	var list: Array = wb._clusters()
	list.sort_custom(func(a, b): return (a.get_meta("members") as Dictionary).size() > (b.get_meta("members") as Dictionary).size())
	for a in list:
		for b in list:
			if a != b and a.kind == "part" and b.kind == "part":
				var links: Array = wb.asm.between(b.get_meta("members"), a.get_meta("members"))
				if not links.is_empty():
					wb.merge(b, a, links[0])
					return


# ------------------------------------------------------------------ the spray booth

func paint() -> void:
	await boot("lion")
	var wb: Workbench = main.wf
	var kit: Kit = main.kit
	wb.choose_finish("unpainted")
	if wb.lid_on:
		wb.take_lid()
	wb.take_manual()
	for i in wb.box.bag_state.size():
		wb.take_bag(i)
		wb.box.finish_tear(i)
		for j in wb.box._bag_proxies[i].size():
			wb.box.take_runner(i, j, true)
		await wait(0.5)
	wb.leave_mode()
	for k in kit.parts:
		for gi in (kit._gates.get(k, []) as Array).size():
			if not kit.cut[k]:
				kit.clip_gate(k, gi)
	await wait(1.5)
	for i in 300:
		if wb.studio_modules_built():
			break
		join_some(wb)
		await wait(0.1)
	wb.studio_transfer()
	await wait(0.5)
	main.hub.go("paint")
	await wait(2.0)
	var st: StationPaintStudio = (main.hub._stations["paint"] as StationPaint).studio
	print("modules ", wb.studio.module_names(), " cur ", st.cur)
	st.select_module("Head")
	await wait(1.0)
	st.radius = 105
	for c in main.hub.ui_root().find_children("*", "PanelContainer", true, false):       # the side panel keeps its right edge in the picture
		var pc := c as Control
		var over := pc.get_global_rect().end.x - root.get_visible_rect().size.x
		if pc.is_visible_in_tree() and over > 0.0:
			print("panel over the edge by ", over, " ", pc.size, " ", pc.get_path(), " view ", root.get_visible_rect().size)
			pc.position.x -= over + 12.0
	var coat: PaintCoat = st._coat()
	var names: Array = wb.studio.data.names
	var spots := {}                                   # colour -> where it shows on screen
	for y in range(0, st._lh, 3):
		for x in range(0, st._lw, 3):
			var t: int = st._lookup[y * st._lw + x]
			if t >= 0:
				var j: int = coat.data.labels[t]
				if not spots.has(j):
					spots[j] = []
				spots[j].append(Vector2(x, y) / st._ps)
	var order: Array = coat.required().filter(func(j): return spots.has(j) and (spots[j] as Array).size() > 40)
	order.sort_custom(func(a, b): return spots[a].size() > spots[b].size())
	order = order.slice(0, 4)
	var paths := []
	for j in order:
		var lo := Vector2(9999, 9999)
		var hi := Vector2.ZERO
		for p in spots[j]:
			lo = lo.min(p)
			hi = hi.max(p)
		var rows := maxi(2, ceili((hi.y - lo.y) / 125.0))
		var pts := []
		for q in rows:                                # only as wide as this colour is in that row
			var y0 := lerpf(lo.y, hi.y, float(q) / rows)
			var y1 := lerpf(lo.y, hi.y, float(q + 1) / rows)
			var x0 := 9999.0
			var x1 := -1.0
			for p in spots[j]:
				if p.y >= y0 and p.y <= y1:
					x0 = minf(x0, p.x)
					x1 = maxf(x1, p.x)
			if x1 < 0.0:
				continue
			var l := Vector2(x0, (y0 + y1) / 2.0)
			var r := Vector2(x1, (y0 + y1) / 2.0)
			pts.append_array([l, r] if q % 2 == 0 else [r, l])
		paths.append(pts)
		print("colour ", j, " ", names[j], " spots ", spots[j].size(), " rows ", rows)
	var step := 4.0 / order.size()
	var s := {"i": -1, "last": Vector2.ZERO, "end": false}
	await film("paint", 5.6, func(t, _k):
		var i := int(t / step)
		if i > s["i"] and s["i"] >= 0 and s["i"] < order.size():
			finish_colour(st, order[s["i"]])
		if i < order.size():
			var pts: Array = paths[i]
			var u := clampf((fmod(t, step) - 0.12) / (step - 0.2), 0.0, 1.0)
			var f := u * (pts.size() - 1)
			var p: Vector2 = (pts[int(f)] as Vector2).lerp(pts[mini(int(f) + 1, pts.size() - 1)], f - int(f))
			if i != s["i"]:
				st.choose(order[i])
				s["last"] = p
			if u > 0.0:
				for q in 10:
					st._spray((s["last"] as Vector2).lerp(p, (q + 1) / 10.0), 70, false)
			s["last"] = p
			st._mouse = p
			if is_instance_valid(st._cursor):
				st._cursor.queue_redraw()
		elif not s["end"]:
			s["end"] = true
			for j in coat.required():
				finish_colour(st, j)
			if st._done_t < 0.0:
				st._after_change(false)
		s["i"] = i, true)


## The rest of a colour, as the game itself fills in the last missed specks.
func finish_colour(st: StationPaintStudio, j: int) -> void:
	var c: PaintCoat = st._coat()
	if c.complete[j]:
		return
	for k in PaintData.N:
		if c.data.labels[k] == j:
			c.state[2 * k + 1] = 255
	c.amount[j] = c.total[j] * 255
	c.complete[j] = true
	c._upload()
	st._update_ui()


# ------------------------------------------------------------------ the photo booth's places

func photo() -> void:
	await boot("wolf")
	main.economy.followers = 5000
	var hub: StationHub = main.hub
	var ph: StationPhoto = hub._stations["photo"]
	for s in [["reaper", "Hangar 3D", "None"], ["rex", "Jurassic Valley", "None"], ["seraph", "Frozen Frontier", "None"], ["scorpion", "Desert Wasteland", "None"]]:
		if not want("photo_" + s[0]):
			continue
		var rec: Dictionary = hub.col.add_model(s[0], "prepainted", "storage")
		hub.go("photo", rec["uid"])
		await wait(1.0)
		ph.set_backdrop(PhotoSet.backdrop_index(s[1]))
		await wait(1.2)
		var f := ph._frame_values(0)
		if s[0] in ["reaper", "seraph"]:
			ph.yaw = PI - 0.3
			ph._pose()
		main.rig.enabled = false
		var tg: Vector3 = (f["target"] as Vector3) / Workbench.KIT_SCALE
		var ds: float = float(f["dist"]) / Workbench.KIT_SCALE
		main.rig.min_distance = 1.0
		await film("photo_" + s[0], 2.4, func(_t, k): cam(tg, ds * lerpf(0.95, 0.72, k), PI + lerpf(0.75, 0.25, k), lerpf(0.10, 0.17, k), ph.fov))


# ------------------------------------------------------------------ models in the game's own dioramas

func stage() -> void:
	var w := Node3D.new()
	root.add_child(w)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.012, 0.016, 0.028)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.85, 0.9, 1.0)
	env.ambient_light_energy = 0.5
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = 0.25
	env.ssao_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	w.add_child(we)
	for l in [[Vector3(-7, 10, 11), Color(1.0, 0.95, 0.87), 9.0, true], [Vector3(10, 7, 8), Color(0.75, 0.87, 1.0), 3.5, false], [Vector3(3, 12, -7), Color(1.0, 0.97, 0.9), 6.0, false]]:
		var sp := SpotLight3D.new()
		w.add_child(sp)
		sp.look_at_from_position(l[0], Vector3(0, 2.2, 0))
		sp.light_color = l[1]
		sp.light_energy = l[2]
		sp.spot_range = 60.0
		sp.spot_angle = 50.0
		sp.light_specular = 0.12 if not l[3] else 0.5
		sp.shadow_enabled = l[3]
	var place := {"set": null}
	var scene := func(name: String, size: float):       # one of the photo booth's 3D scenes, opening toward the camera
		if place["set"] != null:
			(place["set"] as Node3D).free()
		var h := Node3D.new()
		w.add_child(h)
		PhotoSet.build_env(h, Vector3.ZERO, "glb_" + name)
		h.scale = Vector3.ONE * size
		h.rotation.y = PI
		place["set"] = h
	var c := Camera3D.new()
	c.fov = 32.0
	w.add_child(c)
	c.current = true
	var look := func(yaw: float, dist: float, h: float, ty: float):
		c.look_at_from_position(Vector3(sin(yaw) * dist, h, cos(yaw) * dist), Vector3(0, ty, 0))

	if want("assemble"):
		scene.call("industrial_hangar", 0.66)
		var m := stand("reaper", 5.0, w)
		var ps := ModelView.parts(m.get_child(0))
		var home := {}
		var mid := Vector3(0, 2.5, 0)
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		for i in ps.size():
			var p := ps[i] as MeshInstance3D
			var ctr: Vector3 = p.global_transform * p.get_aabb().get_center()
			var d := (ctr - mid)
			d = d.normalized() * (3.0 + d.length() * 2.6) + Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.4, 1.4), rng.randf_range(-1, 2.5)) * 2.0
			home[p] = [p.global_transform, ctr, d, Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized(), rng.randf_range(1.5, 4.0), rng.randf_range(0.0, 0.55) + 0.35 * ctr.y / 5.0]
		await film("assemble", 5.2, func(t, k):
			for p in home:
				var h: Array = home[p]
				var q := clampf((t - 0.1 - float(h[5])) / 1.05, 0.0, 1.0)
				var e := 1.0 - pow(1.0 - q, 4.0)
				var x := Transform3D(Basis(h[3], float(h[4]) * (1.0 - e)), Vector3.ZERO)
				var g: Transform3D = h[0]
				p.global_transform = Transform3D(Basis.IDENTITY, (h[1] as Vector3) + (h[2] as Vector3) * (1.0 - e)) * x * Transform3D(Basis.IDENTITY, -(h[1] as Vector3)) * g
			look.call(lerpf(-0.42, 0.2, 1.0 - pow(1.0 - k, 2.0)), lerpf(17.5, 13.2, ease_io(k)), lerpf(1.2, 2.4, k), 2.55))
		m.free()
	for e in [["wolf", "frozen_frontier"], ["rex", "jurassic_valley"], ["ronin", "desert_wasteland"], ["lion", "jurassic_valley"], ["phantom", "industrial_hangar"], ["azure_emperor", "frozen_frontier"],
			["seraph", "industrial_hangar"], ["hellhorn", "jurassic_valley"], ["cheetah", "desert_wasteland"], ["chibi_phantom", "industrial_hangar"], ["scorpion", "frozen_frontier"], ["eclipse", "desert_wasteland"]]:
		var id: String = e[0]
		if not want("kit_" + id):
			continue
		scene.call(e[1], 0.36)
		var m := stand(id, 5.0, w)
		var dir := 1.0 if hash(id) % 2 == 0 else -1.0
		await film("kit_" + id, 0.9, func(_t, k): look.call(dir * lerpf(0.5, 0.2, k), lerpf(11.4, 10.2, k), 2.4, 2.45))
		m.free()
	if want("pose"):
		scene.call("desert_wasteland", 0.36)
		var m := stand("ronin", 5.0, w)
		var mv := m.get_child(0) as Node3D
		var keys := [Articulation.preset("ronin", "Factory"), Articulation.preset("ronin", "Showcase"), Articulation.preset("ronin", "Combat")]
		await film("pose", 3.0, func(t, k):
			var i := mini(int(t), 2)
			var from: Dictionary = keys[maxi(i - 1, 0)]
			var e := 1.0 - pow(1.0 - clampf((t - i) / 0.45, 0.0, 1.0), 3.0)
			var p := {}
			for j in Articulation.joints("ronin"):
				var a := Articulation.angles_of(from, j)
				var b := Articulation.angles_of(keys[i], j)
				var v := []
				for q in a.size():
					v.append(lerpf(float(a[q]), float(b[q]), e))
				p[j["id"]] = v
			ModelView.set_pose(mv, p)
			look.call(lerpf(-0.45, 0.4, k), lerpf(11.4, 10.0, k), 2.2, 2.5))
		m.free()
	if want("title") or want("logo"):
		await title_shot(w, scene, look, c)


## The logo's own letters, drawn on a grid 7 high: [width, outline, hole]. Both run counterclockwise.
const GLYPHS := {
	"M": [8.0, [0,0, 2,0, 2,3.9, 4,1.7, 6,3.9, 6,0, 8,0, 8,6, 7,7, 6.2,7, 4,4.5, 1.8,7, 1,7, 0,6], []],
	"O": [6.0, [1.2,0, 4.8,0, 6,1.2, 6,5.8, 4.8,7, 1.2,7, 0,5.8, 0,1.2], [2,2, 4,2, 4,5, 2,5]],
	"D": [6.0, [0,0, 4.5,0, 6,1.5, 6,5.5, 4.5,7, 0,7], [2,2, 4,2, 4,5, 2,5]],
	"E": [5.2, [1.2,0, 5.2,0, 5.2,1.8, 2,1.8, 2,2.7, 4.6,2.7, 4.6,4.3, 2,4.3, 2,5.2, 5.2,5.2, 5.2,7, 0,7, 0,1.2], []],
	"L": [5.0, [1.2,0, 5,0, 5,1.9, 2,1.9, 2,7, 0,7, 0,1.2], []],
	"K": [6.3, [0,0, 2,0, 2,2.3, 2.7,2.9, 4.0,0, 6.3,0, 4.3,4.1, 6.2,7, 3.9,7, 2,4.5, 2,7, 0,7], []],
	"I": [2.0, [0,0, 2,0, 2,7, 0,7], []],
	"T": [5.6, [1.8,0, 3.8,0, 3.8,5.1, 5.6,5.1, 5.6,7, 0,7, 0,5.1, 1.8,5.1], []],
	"P": [5.8, [0,0, 2,0, 2,2, 4.6,2, 5.8,3.2, 5.8,5.8, 4.6,7, 0,7], [2,3.7, 3.8,3.7, 3.8,5.3, 2,5.3]],
	"A": [6.4, [0,0, 2,0, 2,1.6, 4.4,1.6, 4.4,0, 6.4,0, 6.4,5.2, 4.6,7, 1.8,7, 0,5.2], [2,3.2, 4.4,3.2, 4.4,4.6, 3.8,5.2, 2.6,5.2, 2,4.6]],
	"R": [6.1, [0,0, 2,0, 2,2.1, 2.9,2.1, 3.9,0, 6.1,0, 4.9,2.4, 5.9,3.4, 5.9,5.8, 4.7,7, 0,7], [2,3.8, 3.8,3.8, 3.8,5.3, 2,5.3]],
	"S": [5.6, [0,0, 4.4,0, 5.6,1.2, 5.6,3.1, 4.4,4.3, 2,4.3, 2,5.2, 5.6,5.2, 5.6,7, 1.2,7, 0,5.8, 0,3.9, 1.2,2.7, 3.6,2.7, 3.6,1.8, 0,1.8], []],
}


static func glyph_width(ch: String) -> float:
	return GLYPHS[ch][0]


## Every corner moved outwards (d > 0) or inwards along its bisector; the number of corners stays the same.
static func grow(pts: PackedVector2Array, d: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in pts.size():
		var a := (pts[i] - pts[i - 1]).normalized()
		var b := (pts[(i + 1) % pts.size()] - pts[i]).normalized()
		var na := Vector2(a.y, -a.x)
		var nb := Vector2(b.y, -b.x)
		out.append(pts[i] + (na + nb) * d / maxf(1.0 + na.dot(nb), 0.35))
	return out


## A letter as a solid with bevelled front edges, centred. `fat` widens it (grid units, hole closed) for the plate behind.
static func glyph_mesh(ch: String, sc: float, fat: float, depth: float, holes: bool) -> ArrayMesh:
	var g: Array = GLYPHS[ch]
	var read := func(l: Array) -> PackedVector2Array:
		var r := PackedVector2Array()
		for i in range(0, l.size(), 2):
			r.append((Vector2(l[i], l[i + 1]) - Vector2(g[0] / 2.0, 3.5)) * sc)
		return r
	var outer: PackedVector2Array = read.call(g[1])
	if fat > 0.0:
		outer = grow(outer, fat * sc)
	var hole: PackedVector2Array = read.call(g[2] if holes else [])
	var bev := 0.075
	var z := depth / 2.0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tri := func(a: Vector3, b: Vector3, c: Vector3, want: Vector3):
		var n := (b - a).cross(c - a).normalized()
		var l := [a, c, b]                                # front faces are clockwise
		if n.dot(want) < 0.0:
			n = -n
			l = [a, b, c]
		for v in l:
			st.set_normal(n)
			st.add_vertex(v)
	var ring := func(p: PackedVector2Array, inner: PackedVector2Array, side: float):
		for i in p.size():
			var k := (i + 1) % p.size()
			var e := (p[k] - p[i]).normalized()
			var n := Vector3(e.y, -e.x, 0) * side
			var f := [[Vector3(p[i].x, p[i].y, -z), Vector3(p[k].x, p[k].y, -z), Vector3(p[k].x, p[k].y, z - bev), Vector3(p[i].x, p[i].y, z - bev), n],
				[Vector3(p[i].x, p[i].y, z - bev), Vector3(p[k].x, p[k].y, z - bev), Vector3(inner[k].x, inner[k].y, z), Vector3(inner[i].x, inner[i].y, z), n + Vector3(0, 0, 1)]]
			for q in f:
				tri.call(q[0], q[1], q[2], q[4])
				tri.call(q[0], q[2], q[3], q[4])
	var top := grow(outer, -bev)
	ring.call(outer, top, 1.0)
	var gap := PackedVector2Array()
	if not hole.is_empty():
		gap = grow(hole, bev)
		ring.call(hole, gap, -1.0)
	var pieces: Array = [top]
	if not gap.is_empty():                              # cut through the hole into two halves without holes
		pieces = []
		var mx := (gap[0].x + gap[1].x) / 2.0
		for half in [[-99.0, mx], [mx, 99.0]]:
			var box := PackedVector2Array([Vector2(half[0], -99), Vector2(half[1], -99), Vector2(half[1], 99), Vector2(half[0], 99)])
			for q in Geometry2D.intersect_polygons(top, box):
				pieces.append_array(Geometry2D.clip_polygons(q, gap))
	for q in pieces:
		var idx := Geometry2D.triangulate_polygon(q)
		if idx.is_empty():
			print("letter ", ch, " has a face that cannot be filled")
		for i in range(0, idx.size(), 3):
			tri.call(Vector3(q[idx[i]].x, q[idx[i]].y, z), Vector3(q[idx[i + 1]].x, q[idx[i + 1]].y, z), Vector3(q[idx[i + 2]].x, q[idx[i + 2]].y, z), Vector3(0, 0, 1))
	return st.commit()


## How far a letter reaches along `axis` (0 = x, 1 = y) toward `side`, on the line where the other coordinate is `v`. INF when it is not there.
static func reach(pts: PackedVector2Array, axis: int, side: float, v: float) -> float:
	var best := -INF
	for i in pts.size():
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		var da := a[1 - axis] - v
		var db := b[1 - axis] - v
		if da * db < 0.0:
			best = maxf(best, side * lerpf(a[axis], b[axis], da / (da - db)))
	return side * best if best > -INF else INF


## The title: the name in thick plastic letters still on their runner, over the line-up. The lettering is the owner's pick: do not change it.
func title_shot(w: Node3D, scene: Callable, _look: Callable, c: Camera3D) -> void:
	scene.call("industrial_hangar", 0.74)
	for r in [["wolf", -7.9, 1.8, 3.5], ["seraph", -4.4, -0.6, 5.0], ["reaper", 0.0, 0.6, 5.2], ["ronin", 4.2, -0.6, 5.0], ["lion", 8.5, 1.8, 3.7]]:
		var m := stand(r[0], r[3], w)
		m.position += Vector3(r[1], 0, r[2])
	var plastic := func(col: Color, rough: float, glow: float) -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.roughness = rough
		m.clearcoat_enabled = true
		m.clearcoat = 0.6
		m.emission_enabled = glow > 0.0
		m.emission = col
		m.emission_energy_multiplier = glow
		return m
	var cream: Material = plastic.call(Color(0.97, 0.95, 0.90), 0.35, 0.10)
	var orange: Material = plastic.call(Color(1.0, 0.36, 0.05), 0.32, 0.22)
	var navy: Material = plastic.call(Color(0.02, 0.035, 0.08), 0.5, 0.0)
	var red: Material = plastic.call(Color(0.80, 0.07, 0.05), 0.35, 0.10)
	var sign_ := Node3D.new()
	w.add_child(sign_)
	var add_mesh := func(mesh: Mesh, mat: Material, at: Vector3) -> MeshInstance3D:
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = mat
		mi.position = at
		sign_.add_child(mi)
		return mi
	# a round bar from a to b, r0 thick at a and r1 at b
	var bar := func(a: Vector3, b: Vector3, r0: float, r1: float):
		var cy := CylinderMesh.new()
		cy.bottom_radius = r0
		cy.top_radius = r1
		cy.height = a.distance_to(b)
		var mi: MeshInstance3D = add_mesh.call(cy, red, (a + b) / 2.0)
		mi.basis = Basis(Quaternion(Vector3.UP, (b - a).normalized()))
	var knob := func(at: Vector3, r: float):
		var sp := SphereMesh.new()
		sp.radius = r
		sp.height = r * 2.0
		add_mesh.call(sp, red, at)
	# a gate as on a real runner: a full bar that narrows to a small neck just before the letter
	var gate := func(a: Vector3, b: Vector3, foot := 0.20):
		var neck := b.move_toward(a, 0.30)
		bar.call(a, neck, 0.115, 0.115)
		bar.call(neck, b, 0.115, 0.06)
		knob.call(a, foot)
	# the place on a letter's side where it reaches furthest, closest to the one wished for
	var spot := func(pts: PackedVector2Array, axis: int, side: float, from: float, to: float, wish: float) -> float:
		var far := -INF
		var best := wish
		var err := INF
		for pass_ in 2:
			for k in 41:
				var q := lerpf(from, to, (k + 0.5) / 41.0)
				var v: float = side * reach(pts, axis, side, q)
				if not is_finite(v):
					continue
				if pass_ == 0:
					far = maxf(far, v)
				elif v > far - 0.03 and absf(q - wish) < err:
					err = absf(q - wish)
					best = q
		return best
	const WIDE := 13.6
	const FX := WIDE / 2.0 + 1.05                # the frame
	const FY := 3.62
	var mids := []                               # where the upper word meets the middle bar
	const R := 0.20
	const Z := -0.38                             # level with the dark back plate, so a gate goes into it and never crosses a letter's face
	for line in [["MODELKIT", 1.64, cream], ["PARADISE", -1.64, orange]]:
		var word: String = line[0]
		var by: float = line[1]
		var total := -0.7
		for ch in word:
			total += glyph_width(ch) + 0.7
		var sc := WIDE / total
		var x := -WIDE / 2.0
		for i in word.length():
			var ch := word[i]
			var gw := glyph_width(ch) * sc
			var at := Vector3(x + gw / 2.0, by, 0)
			add_mesh.call(glyph_mesh(ch, sc, 0.0, 0.75, true), line[2], at)
			add_mesh.call(glyph_mesh(ch, sc, 0.6, 0.5, false), navy, at + Vector3(0, 0, -0.35))
			var pts := PackedVector2Array()
			for k in range(0, GLYPHS[ch][1].size(), 2):
				pts.append(Vector2(x + GLYPHS[ch][1][k] * sc, by + (GLYPHS[ch][1][k + 1] - 3.5) * sc))
			var h := 3.5 * sc
			# two gates a letter, always to the runner and never to another letter (owner's rule: that is how real kits are)
			var end := i == 0 or i == word.length() - 1
			var outer := signf(by)
			var gx: float = spot.call(pts, 1, outer, x + 0.1, x + gw - 0.1, x + gw / 2.0)
			gate.call(Vector3(gx, outer * FY, Z), Vector3(gx, reach(pts, 1, outer, gx) + outer * 0.10, Z))
			if end:                                          # the ends of the word are held from the side of the frame
				var side := -1.0 if i == 0 else 1.0
				var y: float = spot.call(pts, 0, side, by - h + 0.1, by + h - 0.1, by - outer * 0.2 * h)
				gate.call(Vector3(side * FX, y, Z), Vector3(reach(pts, 0, side, y) + side * 0.10, y, Z))
			else:                                            # the others from the middle bar, in line with the first gate
				var ix: float = spot.call(pts, 1, -outer, x + 0.1, x + gw - 0.1, gx)
				for m in mids:                               # the lower word uses the same places, so the bar stays tidy
					if m > x + 0.1 and m < x + gw - 0.1 and is_finite(reach(pts, 1, -outer, m)) and absf(reach(pts, 1, -outer, m) - reach(pts, 1, -outer, ix)) < 0.03:
						ix = m
				if outer > 0.0:
					mids.append(ix)
				gate.call(Vector3(ix, 0.0, Z), Vector3(ix, reach(pts, 1, -outer, ix) - outer * 0.10, Z), 0.15)
			x += gw + 0.7 * sc
	bar.call(Vector3(-FX, 0, Z), Vector3(FX, 0, Z), 0.125, 0.125)
	# the frame, with rounded corners
	const CR := 0.6
	var path := []
	for q in [[FX - CR, FY - CR, 0.0], [-FX + CR, FY - CR, 0.5], [-FX + CR, -FY + CR, 1.0], [FX - CR, -FY + CR, 1.5]]:
		for k in 9:
			var an: float = (q[2] + k / 16.0) * PI
			path.append(Vector3(q[0] + cos(an) * CR, q[1] + sin(an) * CR, Z))
	for k in path.size():
		bar.call(path[k], path[(k + 1) % path.size()], R, R)
		knob.call(path[k], R)
	# the runner's name tag
	var tag := BoxMesh.new()
	tag.size = Vector3(1.5, 0.66, 0.26)
	add_mesh.call(tag, red, Vector3(-FX + 1.75, FY + 0.42, Z))
	var tm := TextMesh.new()
	tm.text = "MKP"
	tm.font = load("res://assets/ui/fonts/Rajdhani-Bold.ttf")
	tm.font_size = 64
	tm.pixel_size = 0.0115
	tm.depth = 0.06
	add_mesh.call(tm, cream, Vector3(-FX + 1.75, FY + 0.42, Z + 0.15))
	var shape := Basis(Vector3(1, 0, 0), Vector3(0.17, 1, 0), Vector3(0, 0, 1)).scaled(Vector3.ONE * 0.69)
	var home := Vector3(0, 8.70, 2.0)
	var hook := Vector3(0, FY * 0.69, 0)         # it swings from its upper edge
	await film("title", 4.0, func(t, k):
		var drop: float = pow(1.0 - clampf(t / 0.45, 0.0, 1.0), 3.0)
		var sway: float = sin(t * 11.0) * 0.14 * exp(-t * 3.2) + drop * 0.5
		sign_.transform = Transform3D(Basis(Vector3.RIGHT, sway), home + hook + Vector3(0, 9.0 * drop, 0)) * Transform3D(shape, -hook)
		var yaw := lerpf(0.13, -0.05, 1.0 - pow(1.0 - k, 2.0))
		var dist := lerpf(26.5, 24.5, ease_io(k))
		c.look_at_from_position(Vector3(sin(yaw) * dist, 4.2, cos(yaw) * dist), Vector3(0, 5.55, 0)))
	if only.has("logo"):
		await logo_image(w, sign_, c)


## The title alone, twice: on black and on white. tools/trailer/logo.py turns the pair into assets/ui/title.png with clean transparency.
func logo_image(w: Node3D, sign_: Node3D, c: Camera3D) -> void:
	for v in sign_.find_children("*", "VisualInstance3D", true, false):
		(v as VisualInstance3D).layers = 3
	for l in w.find_children("*", "Light3D", true, false):    # a camera only sees the light of lamps on its own layers
		(l as Light3D).layers = 3
	c.cull_mask = 2
	c.fov = 17.6
	c.look_at(Vector3(0.05, 8.85, 2.0))
	var env: Environment = (w.find_children("*", "WorldEnvironment", true, false)[0] as WorldEnvironment).environment
	env.glow_enabled = false
	env.ssao_enabled = false
	for q in [["black", Color.BLACK], ["white", Color.WHITE]]:
		env.background_color = q[1]
		for i in 6:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("%s/logo_%s.png" % [out, q[0]])
	print("LOGO")


## A finished kit on the floor, its longest side or height fitted to `size`, facing the camera.
func stand(id: String, size: float, w: Node3D) -> Node3D:
	var holder := Node3D.new()
	w.add_child(holder)
	var m := ModelView.build({"kit": id, "stickers": id == "wolf"})
	holder.add_child(m)
	var bb: AABB = m.get_meta("box")
	var long := maxf(bb.size.x, bb.size.z)
	var s := size / maxf(bb.size.y, long * 0.62)
	m.scale = Vector3.ONE * s
	m.rotation.y = PI if bb.size.y > long * 0.8 else (PI + 0.6)
	return holder
