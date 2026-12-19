extends SceneTree
## The hobby room's stations: ownership and transfers, cabinet and LEDs, photography, painting, computer, shelves, tools.
##   godot --headless --path . -s tests/stations_test.gd
var ok := true
var main: Node
var saved := {}


func check(c: bool, what: String) -> void:
	print(("ok   " if c else "FAIL ") + what)
	if not c:
		ok = false


func _initialize() -> void:
	_run()


func wait(s: float) -> void:
	await create_timer(s).timeout


func boot(id: String) -> void:
	if main != null:
		main.queue_free()
		await process_frame
	KitDefs.selected = id
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await wait(1.2)


func neat(sh: StationShelves) -> bool:
	for i in sh._boxes.size():
		var a: AABB = sh._boxes[i]["box"]
		var on := false
		for l in StationShelves.LEVELS:
			on = on or (a.position.y >= float(l[0]) - 0.01 and a.end.y <= float(l[0]) + float(l[1]))
		if not on or a.position.z < StationShelves.Z_FROM - 0.01 or a.end.z > StationShelves.Z_TO + 0.01 or a.size.x > StationShelves.DEPTH:
			print("bad box ", sh._boxes[i]["kit"], a)
			return false
		for j in range(i + 1, sh._boxes.size()):
			if a.grow(-0.05).intersects(sh._boxes[j]["box"]):
				print("overlap ", sh._boxes[i]["kit"], " ", sh._boxes[j]["kit"])
				return false
	return true


## The real event path: the computer station takes input from the root viewport and forwards it to the screen.
func _send(ev: InputEvent) -> void:
	root.push_input(ev)


func _window_pos(pc: StationComputer, at: Vector2) -> Vector2:
	return pc._overlay.position + at * pc._overlay.size / Vector2(pc.screen.size_2d_override)


func tap(pc: StationComputer, name: String) -> void:
	await process_frame
	await process_frame
	var b := pc.os.find_child(name, true, false) as Control
	if b == null:
		check(false, "no control " + name)
		return
	var p: Node = b.get_parent()
	while p != null and not p is ScrollContainer:
		p = p.get_parent()
	if p != null:
		(p as ScrollContainer).ensure_control_visible(b)
		await process_frame
	var at := _window_pos(pc, b.get_global_rect().get_center())
	var m := InputEventMouseMotion.new()
	m.position = at
	_send(m)
	for down in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = down
		ev.position = at
		_send(ev)
	await process_frame


func wheel(pc: StationComputer, over: Control, button: int) -> void:
	for down in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = button
		ev.pressed = down
		ev.factor = 1.0
		ev.position = _window_pos(pc, over.get_global_rect().get_center())
		_send(ev)
	await process_frame


func drag(button: int) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	ev.pressed = true
	ev.position = root.get_visible_rect().size / 2.0
	_send(ev)
	var m := InputEventMouseMotion.new()
	m.position = ev.position + Vector2(80, 30)
	m.relative = Vector2(80, 30)
	_send(m)
	var up := ev.duplicate()
	up.pressed = false
	_send(up)
	await process_frame


func key(code: int) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.pressed = true
	_send(ev)
	await process_frame


func models_in_cabinet() -> int:
	var n := 0
	for m in main.hub.room.display_slots():
		for c in m.get_children():
			if String(c.name).begins_with("Model_"):
				n += 1
	return n


func _run() -> void:
	var files := ["user://save.json", "user://collection.json", "user://room.json"]
	for id in KitDefs.IDS:
		files.append("user://build_%s.json" % id)
	for p in files:
		if FileAccess.file_exists(p):
			saved[p] = FileAccess.get_file_as_string(p)
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	root.set_meta("title_seen", true)

	# ---- a new game
	await boot("wolf")
	var hub: StationHub = main.hub
	var col: Collection = main.col
	check(hub != null and int(col.stock.get("wolf", 0)) == 1 and col.models.is_empty(), "new game: one sealed wolf box, no models")
	check(col.paints.size() == 6, "the basic paints are owned")
	hub.show_room()
	await wait(1.0)
	var found := []
	for id in StationHub.STATIONS:
		var bb := hub.bounds(StationHub.STATIONS[id][1][0])
		var at: Vector2 = hub.rig.camera.unproject_position(bb.get_center() + Vector3(0, bb.size.y * 0.45, 0))
		if hub.station_at(at) == id:
			found.append(id)
	check(found.size() >= 7, "stations can be clicked in the room overview %s" % str(found))
	for id in StationHub.STATIONS:
		hub.go(id)
		await process_frame
		check(hub.current == ("" if id == "bench" else id), "station %s opens" % id)
	hub.to_bench()
	check(not hub.away() and main._hud.visible, "back at the workbench")

	# ---- completion gives the model an identity, once
	main.wf.choose_finish("prepainted")
	main.wf._celebrated = true
	var m: Dictionary = hub.bench_model()
	var again: Dictionary = hub.bench_model()
	check(not m.is_empty() and m["uid"] == again["uid"] and col.models.size() == 1, "one finished build is one model")
	var uid: String = m["uid"]

	# ---- cabinet
	hub.go("cabinet", {"place": uid})
	await process_frame
	var cab: StationCabinet = hub.station
	check(cab.slot == "A1" and cab._preview_fits(), "preview in A1 fits")
	cab._adjust(0.0, 100.0, 100.0)
	var size := ModelView.size_at(cab._ghost.get_child(0), float(cab.preview["yaw"])) * Workbench.KIT_SCALE
	check(absf(float(cab.preview["dx"])) <= (StationCabinet.ROOM_X - size.x) / 2.0 + 0.01, "position is kept inside the walls")
	check(cab.confirm() and col.model(uid)["loc"] == "cabinet" and models_in_cabinet() == 1, "placed in the cabinet")
	hub._apply_bench()
	var shown := 0
	for o in main.wf._objs.values():
		if o.visible and o.has_meta("members") and o.get_meta("members").size() == main.kit.parts.size():
			shown += 1
	var part: Node3D = main.kit.parts.values()[0]
	check(shown == 0 and not part.visible, "it is no longer on the workbench as well")
	cab.pick("C2")
	cab.moving = uid
	cab.pick("C2")
	check(col.model(uid)["slot"] == "C2" and models_in_cabinet() == 1, "moved to C2 without copying")
	cab.set_led(true, Color.RED, 0.8)
	check(bool(col.led("C2")["on"]) and not bool(col.led("C1")["on"]), "one compartment's light")
	check(hub.room.placed["display_cabinet"].find_children("Glow_*", "MeshInstance3D", true, false).size() == 1, "its wash is drawn")
	cab.set_led(true, Color.CYAN, 0.5, true)
	var file = JSON.parse_string(FileAccess.get_file_as_string(Collection.PATH))
	check(file["leds"].size() == 18 and file["leds"]["F3"]["color"] == "#00ffff", "lighting is saved for all 18")
	var led_lights: Array = hub.room.placed["display_cabinet"].find_children("LedLight_*", "OmniLight3D", true, false)
	var led_on: Array = led_lights.filter(func(l): return (l as Light3D).visible)
	check(led_on.size() <= int(Graphics.s.get("cab_lights", 6)) and led_lights.all(func(l): return not (l as Light3D).shadow_enabled), "cabinet LED lights stay within the preset budget (%d of %d) and cast no shadow maps" % [led_on.size(), int(Graphics.s.get("cab_lights", 6))])
	check(hub.room.placed["display_cabinet"].find_children("Shade_floor_*", "MeshInstance3D", true, false).size() == 18, "every compartment has its own ambient shading")
	check(hub.room.placed["display_cabinet"].find_children("FootContact", "MeshInstance3D", true, false).size() >= 1, "a displayed model has contact shadows under it")

	# ---- photography
	hub.go("photo", uid)
	await wait(0.8)
	var photo: StationPhoto = hub.station
	check(col.model(uid)["loc"] == "photo" and models_in_cabinet() == 0 and is_instance_valid(photo._model), "model moved to the light tent")
	check(absf(photo._model.scale.x - Workbench.KIT_SCALE) < 0.001, "true size in the tent")
	# ---- the photo set: seamless sweep, four real lights, presets, camera limits, pose controls, props
	var paint_before := JSON.stringify(col.model(uid).get("colors", {}))
	check(photo._spots.size() == 4 and photo.lights.size() == 4, "four lights aim at the model")
	check((photo._spots[0] as Node3D).visible and (photo._spots[0] as SpotLight3D).light_energy > 0.5, "the left softbox is on")
	var sweeps := photo._set.find_children("Sweep", "MeshInstance3D", true, false)
	check(sweeps.size() == 1 and (sweeps[0] as MeshInstance3D).mesh.get_surface_count() == 1, "the backdrop is ONE continuous sweep mesh")
	var sab: AABB = (sweeps[0] as MeshInstance3D).get_aabb()
	check(absf(sab.size.y - PhotoSet.TENT_H) < 0.5 and absf(sab.size.z - PhotoSet.TENT_D) < 0.5, "the sweep runs from the front of the floor up the whole back wall")
	print("PANELS ", photo._set.find_children("TentPanel*", "MeshInstance3D", true, false).size(), " tent_on=", photo.tent_on)
	check(photo._set.find_children("TentPanel*", "MeshInstance3D", true, false).size() == 3, "left, right and upper diffusion panels")
	var smat := photo._sweep_mat
	var pmat := photo._panel_mat
	check(smat != null and not smat.emission_enabled and smat.shading_mode != BaseMaterial3D.SHADING_MODE_UNSHADED and not pmat.emission_enabled and pmat.shading_mode != BaseMaterial3D.SHADING_MODE_UNSHADED, "tent surfaces are plain lit materials (nothing emissive or unshaded)")
	check(smat.albedo_color.is_equal_approx(PhotoSet.BACKDROPS[0]["color"]) and pmat.albedo_color.v > 0.9, "default is a neutral white tent")
	var panel_before := pmat.albedo_color
	photo.bd_custom = Color(0.1, 0.4, 0.9)
	photo.set_backdrop(PhotoSet.BACKDROPS.size() - 1)
	check(photo._sweep_mat.albedo_color.is_equal_approx(Color(0.1, 0.4, 0.9)) and photo._panel_mat.albedo_color.is_equal_approx(panel_before), "backdrop colour changes the sweep, not the panels")
	photo.panel_color = Color(0.9, 0.2, 0.2)
	photo._panel_mat.albedo_color = photo.panel_color
	check(photo._sweep_mat.albedo_color.is_equal_approx(Color(0.1, 0.4, 0.9)), "tent interior colour is independent of the backdrop")
	photo.panel_color = Color(0.96, 0.96, 0.95)
	photo.set_backdrop(0)
	var seen := {}
	for name in PhotoSet.PRESET_NAMES:
		if name == "Custom":
			continue
		photo.apply_preset(name)
		var sig := ""
		for i in 4:
			var sp := photo._spots[i] as SpotLight3D
			sig += "%s%d%s|" % [sp.light_color.to_html(false), int(sp.visible), str(snappedf(sp.light_energy, 0.1))]
		seen[sig] = true
	check(seen.size() == 7, "the seven presets configure seven different sets of real lights")
	photo.set_backdrop(0)
	photo.apply_preset("Cyberpunk")
	check((photo._spots[0] as SpotLight3D).light_color.b > 0.9 and (photo._spots[0] as SpotLight3D).light_color.r < 0.2 and (photo._spots[1] as SpotLight3D).light_color.r > 0.9 and (photo._spots[1] as SpotLight3D).light_color.g < 0.3, "Cyberpunk: cyan left, magenta right")
	check(photo._env != null and photo._env.ambient_light_energy < 0.1, "ambient light is low so the colours stay clean")
	check(photo.backdrop == 0, "Cyberpunk keeps the white backdrop")
	photo.apply_preset("Dark Showcase")
	check(photo._sweep_mat.albedo_color.v < 0.1, "Dark Showcase darkens the backdrop")
	photo.apply_preset("Product Photography")
	check(not photo._spots[3].visible and photo._spots[2].visible, "Product: three white lights, the rear accent off")
	photo.lights[0]["on"] = false
	photo._apply_lights()
	check(not (photo._spots[0] as Node3D).visible, "a light can be switched off")
	photo.lights[0]["on"] = true
	photo.lights[0]["color"] = Color(1, 0.2, 0.2)
	photo.lights[0]["level"] = 1.5
	photo.lights[0]["az"] = -30.0
	photo._apply_lights()
	var sp0 := photo._spots[0] as SpotLight3D
	check(sp0.light_color.is_equal_approx(Color(1, 0.2, 0.2)) and absf(sp0.light_energy - 2.7) < 0.01, "colour and brightness reach the real light")
	photo.lights[1]["color"] = Color(1, 1, 1)
	photo.lights[1]["temp"] = -1.0
	check(PhotoSet.light_color(photo.lights[1]).r > PhotoSet.light_color(photo.lights[1]).b + 0.2, "warm temperature warms white light")
	photo.lights[1]["temp"] = 1.0
	check(PhotoSet.light_color(photo.lights[1]).b > PhotoSet.light_color(photo.lights[1]).r + 0.2, "cool temperature cools white light")
	photo.lights[1]["temp"] = 0.0
	check(JSON.stringify(col.model(uid).get("colors", {})) == paint_before, "lighting never touches the model's paint data")
	check(photo._dimmed.size() > 0 and main.get("_sun").visible == false, "the room's own lights are out while the studio is open")
	# camera limits
	photo._compute_limits()
	var rig: OrbitCamera = hub.rig
	var k := Workbench.KIT_SCALE
	hub._settle = 0.0
	var base: Vector3 = photo.CENTRE + Vector3(photo.at.x, 0, photo.at.y)
	var bad := 0
	for tryv in [[1e4, 0.0, 0.0], [0.001, 1.0, 0.5], [60.0, -3.0, -0.9], [60.0, 3.0, 1.5], [30.0, 0.5, 3.0], [200.0, 2.0, 0.2]]:
		rig.distance = tryv[0] / k
		rig.yaw = tryv[1]
		rig.pitch = tryv[2]
		for i in 4:
			photo.constrain()
		var dirv := Vector3(sin(rig.yaw) * cos(rig.pitch), sin(rig.pitch), cos(rig.yaw) * cos(rig.pitch))
		var cam := rig.target * k + dirv * rig.distance * k
		var ok: bool = rig.distance * k >= photo._min_d - 0.5 and rig.distance * k <= photo._max_d + 0.5 and cam.z <= base.z - PhotoSet.TENT_D * 0.5 + 4.5 and cam.z >= -316.5 and cam.y >= 2.9 and absf(cam.x - base.x) <= 100.5
		if not ok:
			bad += 1
			print("CAMERA FAIL ", tryv, " -> ", cam, " d=", rig.distance * k)
	check(bad == 0, "camera stays in the photography space at max zoom-out, max zoom-in and extreme orbits")
	check(rig.ui_blocks.is_valid() and rig.ui_blocks.call(hub._side.get_global_rect().get_center()) and not rig.ui_blocks.call(Vector2(5, 300)), "the wheel over the panel never zooms the camera")
	photo.set_angle(0)
	await wait(0.2)
	var fv: Dictionary = photo._frame_values(0)
	check(((fv["target"] as Vector3) - photo.CENTRE).length() < 30.0 and float(fv["dist"]) > photo._min_d and float(fv["dist"]) < photo._max_d + 5.0, "automatic framing is inside the camera limits")
	# platform, props
	var y0 := photo._model.position.y
	photo.platform = "Round plinth"
	photo._build_platform()
	check(float(photo._plat.get("height", 0.0)) > 1.0 and photo._model.position.y > y0 + 1.0, "a platform lifts the model")
	photo.platform = "None"
	photo._build_platform()
	check(absf(photo._model.position.y - y0) < 0.01, "no platform: back on the floor")
	photo.prop_items = [{"name": "Crates", "x": -10.0, "z": 5.0, "rot": 0.0, "scale": 1.0}, {"name": "Cones", "x": 12.0, "z": 6.0, "rot": 10.0, "scale": 1.0}, {"name": "Barrels", "x": 0.0, "z": 12.0, "rot": 0.0, "scale": 1.0}]
	photo._rebuild_set()
	check(photo._set.find_child("Prop_Crates", true, false) != null and photo._set.find_child("Prop_Cones", true, false) != null, "props stand around the model")
	var barrel := photo._set.find_child("Prop_Barrels", true, false) as Node3D
	var s0 := barrel.scale.x
	photo.prop_items[2]["scale"] = 1.5
	photo.prop_items[2]["x"] = 7.0
	photo._refresh_props()
	barrel = photo._set.find_child("Prop_Barrels", true, false) as Node3D
	check(absf(barrel.scale.x - s0 * 1.5) < 0.01 and absf(barrel.position.x - (photo.CENTRE.x - 7.0)) < 0.01, "a prop can be moved and scaled")
	for mi in barrel.find_children("*", "MeshInstance3D", true, false):
		check((mi as MeshInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "props throw shadows and take the same lights")
		break
	photo.prop_items.remove_at(0)
	photo._rebuild_set()
	check(photo._set.find_child("Prop_Crates", true, false) == null and photo._set.find_child("Prop_Cones", true, false) != null, "one prop can be removed")
	photo.prop_items.clear()
	photo._rebuild_set()
	check(photo._set.find_children("Prop_*", "Node3D", true, false).is_empty(), "all props can be cleared")
	var hangar := PhotoSet.backdrop_index("Industrial Hangar")
	check(photo.set_backdrop(hangar) and photo._env_on and not photo._env_hidden.is_empty(), "the Industrial Hangar replaces the room")
	check(photo._set.find_children("*", "MeshInstance3D", true, false).size() > 10, "the hangar is built")
	check(photo.set_backdrop(0) and photo._env_hidden.is_empty() and not photo._env_on, "paper backdrop brings the room back")
	var desert := PhotoSet.backdrop_index("Desert Frontier")
	var need: int = StationPhoto.BACKDROPS[desert]["need"]
	check(need == 100 and (hub.eco.followers >= 100 or not photo.set_backdrop(desert)), "Desert Frontier needs 100 followers")
	# articulation controls: the groups really select, and the joints really move their parts
	var kit_id := String(col.model(uid)["kit"])
	var pe := PoseEditor.new(hub, uid, func(): return photo._model.get_child(0), photo._pose_changed, photo._show_joint)
	var groups := pe.groups()
	var moved_groups := 0
	var mdl: Node3D = photo._model.get_child(0)
	for g in groups:
		pe.select(g, "")
		var pe2 := PoseEditor.new(hub, uid, func(): return photo._model.get_child(0))
		pe2.normalise()
		if PoseEditor.last_group != g:
			print("GROUP LOST ", g, " -> ", PoseEditor.last_group)
			continue
		var js := pe.joints_of(g)
		if js.is_empty():
			continue
		var jn: Dictionary = js[0]
		var gpart := mdl.find_child(String(jn["parts"][0]), true, false) as MeshInstance3D
		var t0 := gpart.transform
		pe.set_axis(String(jn["id"]), 0, float(jn["axes"][0]["max"]))
		var t1 := gpart.transform
		var moved := not t0.is_equal_approx(t1)
		pe.reset_joint(String(jn["id"]))
		if moved and gpart.transform.is_equal_approx(t0):
			moved_groups += 1
		else:
			print("GROUP DID NOT MOVE ", g)
	check(moved_groups == groups.size() and groups.size() >= 5, "every group (%d) selects, moves its parts and resets" % groups.size())
	var legs := 0
	for g in groups:
		if String(g).begins_with("Front Leg") or String(g).begins_with("Hind Leg") or String(g) == "Tail":
			legs += 1
	check(legs >= 3, "front legs, hind legs and tail all have joints")
	var picked := 0
	var tried := 0
	for j in Articulation.joints(kit_id):
		var pmi := mdl.find_child(String(j["parts"][0]), true, false) as MeshInstance3D
		if pmi == null:
			continue
		var c := pmi.global_transform * pmi.get_aabb().get_center()
		if hub.rig.camera.is_position_behind(c):
			continue
		tried += 1
		if PoseEditor.pick(mdl, kit_id, hub.rig.camera, hub.rig.camera.unproject_position(c)) != "":
			picked += 1
	check(tried > 0 and picked >= tried / 3, "clicking the model selects a joint (%d of %d parts picked)" % [picked, tried])
	pe.select("Front Leg L", "")
	pe.set_pose(Articulation.preset(kit_id, "Combat"))
	check(not (col.model(uid).get("pose", {}) as Dictionary).is_empty() and not ((photo._model.get_child(0) as Node3D).get_meta("pose") as Dictionary).is_empty(), "a pose is saved on the model and shown")
	check(not (ModelView.build(col.model(uid)).get_meta("pose") as Dictionary).is_empty(), "the pose survives a rebuild (cabinet, thumbnails)")
	photo.section = "Pose"
	photo._show_joint()
	var hl := 0
	for n in mdl.find_children("*", "MeshInstance3D", true, false):
		if (n as MeshInstance3D).material_overlay != null:
			hl += 1
	check(hl > 0, "the selected joint's parts are highlighted")
	var jsel := Articulation.joint(kit_id, PoseEditor.last_joint)
	PoseEditor.handles = true
	photo._show_joint()
	check(photo._handles.size() == (jsel["axes"] as Array).size() and photo._handles.size() > 0, "rotation handles appear for the selected joint's axes")
	var before := float(Articulation.angles_of(col.model(uid).get("pose", {}), jsel)[0])
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	(photo._handles[0] as Control).gui_input.emit(press)
	var drag := InputEventMouseMotion.new()
	drag.relative = Vector2(12, 0)
	(photo._handles[0] as Control).gui_input.emit(drag)
	var after := float(Articulation.angles_of(col.model(uid).get("pose", {}), jsel)[0])
	check(absf(after - before) > 1.0, "dragging a handle turns the joint (%.1f to %.1f)" % [before, after])
	press.pressed = false
	(photo._handles[0] as Control).gui_input.emit(press)
	PoseEditor.handles = false
	photo._show_joint()
	check(photo._handles.is_empty(), "handles can be switched off")
	var pscore := photo.score(photo.frame_rect())
	check(not (pscore["rows"] as Array).any(func(r): return r[0] == "Build") and int(pscore["total"]) <= 100 and (pscore["rows"] as Array).any(func(r): return r[0] == "Pose" and r[1] == 15), "photo score has no craftsmanship row and rewards a pose")
	photo._save_cfg()
	check(col.social.has("photo_cfg") and (col.social["photo_cfg"]["lights"] as Array).size() == 4, "studio settings are saved")
	photo.section = "Camera"
	photo._show_joint()
	pe.set_pose({})
	await photo.take()
	check(photo.shot != null, "photograph taken")
	check(photo._guide.visible and hub._ui.visible, "the interface is back after the shutter")
	var money_posts: int = main.economy.posts.size()
	photo.keep(true)
	check(col.photos.size() == 1 and bool(col.photos[0]["posted"]) and main.economy.posts.size() == money_posts + 1, "saved and posted")
	hub.send_home(uid)
	hub.refresh_world()
	check(col.model(uid)["slot"] == "C2" and col.model(uid)["loc"] == "cabinet" and models_in_cabinet() == 1, "back in its compartment")

	# ---- painting
	hub.go("paint", uid)
	await wait(0.5)
	var paint: StationPaint = hub.station
	check(col.model(uid)["loc"] == "paint" and is_instance_valid(paint._model), "model in the spray booth")
	var head: String = ModelView.parts(paint._model.get_child(0))[0].name
	paint.select(head)
	paint.apply("red")
	check((col.model(uid)["colors"] as Dictionary).is_empty(), "preview does not save")
	paint.apply("blue", true)
	paint.apply("red")
	paint.save()
	var saved_colors: Dictionary = Collection.open(main.economy).model(uid)["colors"]
	check(saved_colors.size() == main.kit.parts.size() and saved_colors[head] == "red", "paint is saved per part")
	hub.send_home(uid)
	hub.go("cabinet", "C2")
	await process_frame
	var holder: Node3D = null
	for c in hub.room.display_slots()[Collection.slot_index("C2")].get_children():
		holder = c
	var mat: ShaderMaterial = ModelView.parts(holder.get_child(0))[0].material_override
	check(float(mat.get_shader_parameter("painted")) == 1.0, "the cabinet shows the paint")
	hub.go("paint", uid)
	await process_frame
	hub.station.apply("", true)
	hub.station.save()
	check((col.model(uid)["colors"] as Dictionary).is_empty(), "factory colours restored")
	hub.send_home(uid)
	hub.refresh_world()

	# ---- computer: the real monitor, its own input, the store
	hub.to_bench()
	hub.show_room()
	hub.go("computer")
	await wait(1.4)
	var pc: StationComputer = hub.station
	var r := pc.screen_rect()
	var vp := root.get_visible_rect().size
	check(is_instance_valid(pc._overlay) and r.size.x / vp.x > 0.8 and r.size.x <= vp.x, "the screen fills the view (%d of %d px)" % [r.size.x, vp.x])
	check(pc.screen.render_target_update_mode == SubViewport.UPDATE_ALWAYS and hub.room.get_node_or_null("HobbyScreen") != null, "desktop on the monitor")
	var cam := [hub.rig.distance, hub.rig.yaw, hub.rig.pitch, hub.rig.target]
	await tap(pc, "App_market")
	check(pc.os.current == "market", "clicking the icon on the monitor opens KitMarket")
	var sc: ScrollContainer = pc.os._find_scroll(pc.os._body)
	for i in 4:
		await wheel(pc, sc, MOUSE_BUTTON_WHEEL_DOWN)
	check(sc.scroll_vertical > 0, "the wheel scrolls the store")
	await drag(MOUSE_BUTTON_RIGHT)
	await drag(MOUSE_BUTTON_MIDDLE)
	check([hub.rig.distance, hub.rig.yaw, hub.rig.pitch, hub.rig.target] == cam, "the room camera does not move under the computer")
	for id in HobbyOs.APPS:
		if HobbyOs.HIDDEN.has(id):
			continue                                # Modelgram is kept internally; HobbyLive replaced it on the desktop
		await tap(pc, "Dock_" + id)
		check(pc.os.current == id and pc.os._body.get_child_count() > 0, "app %s opens" % id)
	main.economy.money = 0
	check(pc.buy_kit("rex") != "", "no money, no kit")
	main.economy.money = 5000
	main.economy.followers = 500
	var market: AppMarket = pc.os.apps["market"]
	pc.os.open("market")
	market.detail = "rex"
	pc.os.refresh()
	await process_frame
	await tap(pc, "Buy_rex")
	check(int(col.stock.get("rex", 0)) == 1 and main.economy.has_kit("rex"), "rex bought with a click, box delivered")
	await key(KEY_ESCAPE)
	check(market.detail == "" and pc.os.current == "market", "Escape leaves the product page first")
	await key(KEY_ESCAPE)
	check(pc.os.current == "" and hub.current == "computer", "then closes the app")
	check(PaintShop.buy_paint(col, main.economy, "gold") == "" and col.paints.has("gold"), "paint bought")
	check(PaintShop.buy_tool(col, main.economy, "tweezers") == "", "tool bought")
	hub.refresh_world()
	check(hub.room.placed["paint_rack"].find_children("Bottle_*", "Node3D", true, false).size() == 7, "seven bottles on the rack")

	# ---- a click on a floating name in the room goes to that station
	hub.show_room()
	await create_timer(0.9).timeout
	root.size = Vector2i(1280, 720)                        # the headless window is tiny: the panels would cover the name
	await create_timer(0.9).timeout
	var tag := hub.find_child("Tag_organizer", true, false) as Control
	var spot := root.get_final_transform() * tag.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = spot
	Input.parse_input_event(motion)
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = spot
		Input.parse_input_event(e)
		await process_frame
	await process_frame
	check(hub.current == "organizer", "the station name is clickable")
	root.size = Vector2i(64, 64)
	hub.go("computer")
	await create_timer(0.9).timeout

	# ---- commissions and supplies, with real clicks on the screen
	pc.os.open("commissions")
	var want: int = col.jobs["offers"][0]["id"]
	await tap(pc, "Accept_%d" % want)
	check((col.jobs["active"] as Array).size() == 1, "an order accepted on the monitor")
	var order: Dictionary = col.jobs["active"][0]
	order.merge({"kit": "wolf", "grade": 1, "colour": "", "topcoat": "", "photo": false, "base": false}, true)
	pc.os.refresh()
	var money: int = main.economy.money
	await tap(pc, "Ship_%d" % order["id"])
	if main.economy.money == money:
		var sb := pc.os.find_child("Ship_%d" % order["id"], true, false) as Control
		print("DIAG ship: button ", "gone" if sb == null else str(sb.get_global_rect()), " os ", pc.os.size, " app ", pc.os.current,
			" active ", col.jobs["active"].size(), " shipped ", col.shipped.size(), " clock ", col.clock)
	check(main.economy.money == money + int(order["pay"]) and col.shipped.size() == 1, "shipped with a click and paid $%d" % order["pay"])
	col.models.push_back(col.shipped.pop_back())           # the rest of this test still needs that wolf
	col.model(uid)["loc"] = "storage"
	col.move(uid, "cabinet", "C2")
	hub.refresh_world()
	pc.os.open("supply")
	await tap(pc, "Item_diffuser")
	check(Supplies.owns(col, "diffuser"), "diffusers bought on the monitor")

	# ---- Modelgram
	var gram: AppModelgram = pc.os.apps["modelgram"]
	check(gram.posts().size() >= AppModelgram.POSTS.size(), "the feed is not empty")
	var shot: Dictionary = col.photos[0].duplicate()
	shot["posted"] = false
	var copy := col.add_photo(shot)
	var had: int = main.economy.posts.size()
	gram.chosen = copy["id"]
	gram.caption = "Again"
	gram.tags = ["#snapfit"]
	pc.os.open("modelgram")
	gram.publish()
	var post: Dictionary = main.economy.posts[0]
	check(main.economy.posts.size() == had + 1 and post["caption"] == "Again" and post["tags"] == "#snapfit", "published with caption and hashtag")
	check(int(post["follow_final"]) == 0 and int(post["money_final"]) == 0, "the same shot again earns nothing")
	gram.page = "feed"
	pc.os.refresh()
	await process_frame
	await tap(pc, "Like_c0")
	check(col.social["liked"].has("c0") and Collection.open(main.economy).social["liked"].has("c0"), "a like is saved")
	gram.comment("c0", "Lovely")
	check(Collection.open(main.economy).social["comments"]["c0"] == ["Lovely"], "a comment is saved")

	# ---- MyCollection
	var mine: AppCollection = pc.os.apps["collection"]
	pc.os.open("collection")
	mine.tab = "Display cabinet"
	pc.os.refresh()
	await process_frame
	mine.moving = uid
	mine.pick_slot("D2")
	check(col.model(uid)["slot"] == "D2" and col.models.size() == 1, "moved from the computer, not copied")
	mine.moving = uid
	mine.pick_slot("C2")
	for t in AppCollection.TABS:
		mine.tab = t
		pc.os.refresh()
	await key(KEY_ESCAPE)
	await key(KEY_ESCAPE)
	await wait(0.8)
	check(hub.current == "room" and absf(hub.rig.camera.fov - 75.0) < 0.5, "Escape on the desktop returns to the room camera (%s fov %.2f app %s moving %s)" % [hub.current, hub.rig.camera.fov, pc.os.current, mine.moving])
	check(pc.screen.render_target_update_mode != SubViewport.UPDATE_ALWAYS, "the screen stops rendering")

	# ---- the bottom bar fits a small window
	var was := root.size
	root.size = Vector2i(800, 600)
	hub.go("paint")
	await wait(0.3)
	check(hub._bar.get_combined_minimum_size().x <= 800.0, "bottom bar fits 800 px (%d)" % hub._bar.get_combined_minimum_size().x)
	root.size = was
	hub.show_room()
	await wait(0.3)

	# ---- shelves and tools
	hub.go("shelves", "rex")
	await process_frame
	var shelves: StationShelves = hub.station
	check(shelves.contents().any(func(e): return e["kit"] == "rex" and not e["project"]) and shelves.overflow == 0, "the rex box is on the shelves")
	check(neat(shelves), "boxes rest on the boards, inside the uprights, none overlapping")
	check(hub.room.get_node("ShelfStock").find_children("*", "Label3D", true, false).is_empty(), "no floating labels on the boxes")
	var d: Array = shelves.describe(0)
	check(d[1] == "Unopened", "hover card %s" % str(d))
	for id in ["lion", "bull", "cheetah", "lobster", "panther"]:
		col.add_box(id)
	hub.refresh_world()
	check(neat(shelves), "still neat with %d boxes (%d over)" % [shelves.contents().size(), shelves.overflow])
	var wrong := []
	for id in ["wolf", "rex"]:
		if (BoxArt.inner(id) - Vector3(main.wf.box.box_w, main.wf.box.box_h, main.wf.box.box_d)).length() > 0.05 and id == main.kit.def["id"]:
			wrong.append(id)
	check(wrong.is_empty(), "stored box is the bench box's size")
	hub.go("organizer")
	await process_frame
	hub.nippers_away = true
	hub.refresh_world()
	var tools: Node = hub.room.get_node_or_null("OwnedTools")
	check(tools != null and tools.get_child_count() >= 3 and not main.wf._objs["nippers"].visible, "tools in the organizer, nippers put away")
	hub.nippers_away = false
	hub.refresh_world()
	check(main.wf._objs["nippers"].visible, "nippers back on the bench")

	# ---- every kit fits some compartment at true size
	var too_big := []
	for id in KitDefs.IDS:
		var mv := ModelView.build({"kit": id, "colors": {}})
		var fits := false
		for y in [0.0, PI / 2.0, PI / 4.0]:
			fits = fits or StationCabinet.fits(ModelView.size_at(mv, y))
		if not fits:
			too_big.append(id)
		mv.free()
	check(too_big.is_empty(), "every kit's model fits a compartment %s" % str(too_big))

	# ---- another kit on the bench: the wolf model is untouched, the unfinished rex is kept
	check(col.start("rex") == "" and col.active_kit == "rex", "rex goes to the bench")
	await boot("rex")
	check(main.col.models.size() == 1 and main.col.model(uid)["slot"] == "C2", "the wolf stays in C2")
	main.wf.choose_finish("prepainted")
	main.col.mark_opened("rex")
	main.wf.save()
	check(int(main.col.stock.get("rex", 0)) == 0, "the opened box left the stock")
	await boot("wolf")
	check(models_in_cabinet() == 1, "still one wolf after reloading (%d in cabinet, %s)" % [models_in_cabinet(), str(main.col.models)])
	check(main.hub._stations["shelves"].contents().any(func(e): return e["kit"] == "rex" and e["project"]), "rex waits on the shelves as a project")
	check(main.col.can_start("wolf") != "", "a second wolf needs another box")
	main.col.add_box("wolf")
	var why: String = main.col.start("wolf")
	check(why == "" and main.col.model(uid)["loc"] == "cabinet", "second copy starts, first model kept")
	var second: Dictionary = main.col.register_build("wolf", "prepainted", false)
	check(second["uid"] != uid and main.col.models.size() == 2, "two wolves are two collectibles")

	# ---- a save from before the collection
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Collection.PATH))
	var eco := Economy.new()
	eco.owned = ["wolf", "lion"]
	eco.posts = [{"kit": "Sabertooth Lion"}]
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_wolf.json"))
	var old := Collection.open(eco)
	check(old.models.size() == 1 and old.models[0]["kit"] == "lion" and int(old.stock.get("wolf", 0)) == 1, "old save: posted lion is a model, wolf a sealed box")

	for p in files:
		if saved.has(p):
			FileAccess.open(p, FileAccess.WRITE).store_string(saved[p])
		elif FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	print("PASS" if ok else "FAILED")
	quit()
