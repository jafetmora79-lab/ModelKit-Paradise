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


func film(shot: String, secs: float, fn: Callable) -> void:
	DirAccess.make_dir_recursive_absolute(out + "/" + shot)
	var n := int(secs * FPS)
	for i in n:
		fn.call(i / FPS, float(i) / (n - 1))
		if main != null:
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
	if want("box"):
		await film("box", 3.6, func(_t, k): cam(c + Vector3(0, 1.0, 0), lerpf(40.0, 31.0, ease_io(k)), PI + lerpf(0.85, 0.3, k), lerpf(0.2, 0.5, k)))
	var lid := wb.take_lid()
	lid.set_held(true)
	var top := wb.box._lid                       # only the picture of the cover flies; its body waits off screen
	top.reparent(root)
	var l0 := top.global_position
	await film("lid", 2.6, func(_t, k):
		var e := ease_io(clampf(k * 1.25, 0, 1))
		top.global_position = l0 + Vector3(-22.0 * e * e, 13.0 * sin(e * PI * 0.62), 4.0 * e)
		top.global_basis = Basis(Vector3(0, 0, 1), 0.5 * e) * Basis(Vector3.UP, wb.box.lid_yaw)
		cam(c + Vector3(0, 2.0, 0), lerpf(38.0, 32.0, k), PI + lerpf(0.35, -0.1, k), lerpf(0.55, 0.95, k)))
	top.visible = false
	lid.global_position = Vector3(-60, 5, 30)
	wb.take_manual()
	for i in wb.box.bag_state.size():
		wb.take_bag(i)
		wb.box.finish_tear(i)
		for j in wb.box._bag_proxies[i].size():
			wb.box.take_runner(i, j, true)
		await wait(0.8)
	await wait(0.8)
	if wb._station != null and want("cut"):
		var st: PhysObj = wb._station
		var gates := []
		for key in kit.runner_parts[st.get_meta("rn")]:
			for gi in (kit._gates.get(key, []) as Array).size():
				gates.append({"part": key, "idx": gi})
		print("gates ", gates.size())
		var at := {"i": 0, "p": st.global_position}
		await film("cut", 4.2, func(t, k):
			if t > 0.35 + at["i"] * 0.42 and at["i"] < gates.size() and not wb._cutting:
				var g: Dictionary = gates[at["i"]]
				var half = kit._gates[g["part"]][g["idx"]].get("part")
				if half != null and is_instance_valid(half):
					wb._cut_f = 0.18
					wb._cut_at = (half as Node3D).global_position
					at["p"] = (at["p"] as Vector3).lerp(wb._cut_at, 0.5)
				wb._cut(g)
				at["i"] += 1
			cam(at["p"] if false else st.global_position, lerpf(11.0, 8.5, k), PI + lerpf(-0.35, 0.3, k), lerpf(0.62, 0.8, k)))
	wb.leave_mode()
	await wait(0.8)
	for k in kit.parts:
		for gi in (kit._gates.get(k, []) as Array).size():
			if not kit.cut[k]:
				kit.clip_gate(k, gi)
	for o in wb._objs.values():                       # a clean mat for the build
		if o.kind == "runner" or o.kind == "manual" or o.kind == "bag":
			(o as Node3D).visible = false
			(o as RigidBody3D).freeze = true
			(o as Node3D).global_position = Vector3(80, 1, 60)
	await wait(1.5)
	wb.gather()
	await wait(1.5)
	if want("build"):
		var s := {"next": 0.25, "p": big(wb).global_position, "b": big(wb)}
		Engine.time_scale = 2.6
		await film("build", 6.0, func(t, k):
			if t > s["next"]:
				s["next"] = t + 0.05
				join_some(wb)
			if big(wb) != null:
				s["b"] = big(wb)
			if is_instance_valid(s["b"]):
				s["p"] = (s["p"] as Vector3).lerp((s["b"] as Node3D).global_position, 0.06)
			cam((s["p"] as Vector3) + Vector3(0, 0.8, 0), lerpf(22.0, 13.0, k), PI + lerpf(-0.6, 0.55, k), lerpf(0.75, 0.32, ease_io(k))))
		Engine.time_scale = 1.0
		print("clusters left ", wb._clusters().size())
	# the cabinet, filled with real kits
	if want("cabinet"):
		var room: HobbyRoom = main.bench_node.room
		var show := ["seraph", "reaper", "ronin", "azure_emperor", "phantom", "eclipse", "lion", "rex", "wolf", "ravager", "hellhorn", "cheetah", "bastion", "scorpion", "velocity", "ironcrest", "panther", "rhino", "riftspine", "bull"]
		var slots := room.display_slots()
		var mid := Vector3.ZERO
		for i in slots.size():
			for ch in (slots[i] as Node3D).get_children():
				ch.free()
			if i < show.size():
				room._stand_model(slots[i] as Node3D, show[i])
			mid += (slots[i] as Node3D).global_position / slots.size()
		await wait(1.0)
		await film("cabinet", 4.2, func(_t, k):
			var e := ease_io(k)
			cam(mid * 1.0 + Vector3(0, lerpf(9.0, 2.0, e), 0), lerpf(17.0, 33.0, e), PI + lerpf(-0.5, 0.1, e), lerpf(0.0, 0.05, e), 45.0))


func big(wb: Workbench) -> Node3D:
	var best: Node3D = null
	var n := -1
	for o in wb._clusters():
		var c: int = (o.get_meta("members") as Dictionary).size()
		if c > n:
			n = c
			best = o
	return best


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
	for m in ["Head", "Body"]:
		if wb.studio.module_names().has(m):
			st.select_module(m)
			await wait(0.8)
			var size := Vector2(root.size)
			st.radius = 90
			var r: OrbitCamera = main.rig
			r.camera.fov *= 0.62
			await wait(0.6)
			await film("paint_" + m.to_lower(), 3.2, func(t, k):
				# sweep across the part in rows, every colour under the brush
				for q in 5:
					var p := Vector2(lerpf(0.12, 0.74, pingpong((t + q * 0.0066) * 2.6, 1.0)), lerpf(0.1, 0.85, k)) * size
					if t < 2.4:
						st._spray(p, 150, true))
			print("done ", m, " ", wb.studio.module_finished(m))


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
	if want("lineup"):
		scene.call("industrial_hangar", 0.62)
		var x := [["wolf", -8.2, 1.5, 3.6], ["seraph", -4.3, -1.5, 5.4], ["reaper", 0.0, 0.0, 5.8], ["ronin", 4.0, -1.5, 5.4], ["lion", 8.2, 1.5, 4.0]]
		for r in x:
			var m := stand(r[0], r[3], w)
			m.position += Vector3(r[1], 0, r[2])
		await film("lineup", 5.6, func(_t, k): look.call(lerpf(0.10, -0.06, k), lerpf(24.0, 21.5, k), 2.8, 3.7))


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
