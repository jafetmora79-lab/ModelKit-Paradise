class_name StationPhoto
extends Station
## Photography at the real table, tent, softboxes and tripod. The model in the tent is the collection model itself
## (moved, never copied); the picture is taken from the game view with every control hidden.

const CENTRE := Vector3(225.5, 0.8, -214.0)       # the floor of the light tent
const BACKDROPS := PhotoSet.BACKDROPS
const ANGLES := [["Hero 3/4", 0.55, 0.22], ["Front", 0.0, 0.14], ["Side", 1.05, 0.10], ["Low hero", 0.45, 0.02], ["High", 0.2, 0.55]]
const FRAMES := [["Square", 1.0], ["Portrait", 0.8], ["Wide", 1.777]]

var uid := ""
var backdrop := 0
var tent_on := true              # the light tent diffuses the lights (and shows); off: harder light with a shadow
var lights: Array = []           # [{on, level, tone, az, el}] key, fill, rim
var light_preset := "Soft studio"
var platform := "None"
var props: Dictionary = {}       # prop name -> slot name
var fov := 40.0
var grid := false
var _plat: Dictionary = {}
var _env_hidden: Array = []
var _spots: Array = []
var _glow: OmniLight3D
var _env_on := false
var _fov0 := 0.0
var angle := 0
var frame := 0
var yaw := 0.0
var at := Vector2.ZERO           # offset from the tent centre, cm
var shot: Image
var _model: Node3D
var _set: Node3D
var _review: Control
var _guide: Control
var _score: Dictionary
var _pose_group := ""


func title() -> String:
	return "Photography station"


func view() -> Array:
	return [CENTRE + Vector3(0, 9, 0), 62.0, PI, 0.2, 30.0, 130.0]


func panel_width() -> float:
	return 320.0


## The model waiting in the tent stays visible from the room.
func stage() -> void:
	if is_instance_valid(_model):
		_model.free()
	_model = null
	var rec := {}
	for m in hub.col.models:
		if m["loc"] == "photo":
			rec = m
	uid = String(rec.get("uid", ""))
	if rec.is_empty():
		return
	_model = Node3D.new()
	_model.name = "TentModel"
	hub.room.add_child(_model)
	_model.scale = Vector3.ONE * Workbench.KIT_SCALE
	_model.add_child(ModelView.build(rec))
	_pose()
	if is_instance_valid(_set):
		_rebuild_set()


func _pose() -> void:
	if not is_instance_valid(_model):
		return
	_model.position = CENTRE + Vector3(at.x, float(_plat.get("height", 0.0)), at.y)
	(_model.get_child(0) as Node3D).rotation.y = yaw + PI


func enter(arg: Variant) -> void:
	if arg is String and not hub.col.model(arg).is_empty():
		at = Vector2.ZERO
		yaw = 0.0
		hub.claim(arg, "photo")
	hub.hide_furniture("tripod_camera")          # the player looks through it
	hub.room.set_softboxes(true)
	_load_cfg()
	_set = Node3D.new()
	_set.name = "PhotoSet"
	hub.room.add_child(_set)
	_fov0 = hub.rig.camera.fov
	hub.rig.camera.fov = fov
	_rebuild_set()
	var guide := Control.new()
	_guide = guide
	guide.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	guide.mouse_filter = Control.MOUSE_FILTER_IGNORE
	guide.draw.connect(func():
		var fr := frame_rect()
		guide.draw_rect(fr, Color(1, 1, 1, 0.8), false, 2.0)
		if grid:
			for i in [1, 2]:
				var t: float = float(i) / 3.0
				guide.draw_line(Vector2(fr.position.x + fr.size.x * t, fr.position.y), Vector2(fr.position.x + fr.size.x * t, fr.end.y), Color(1, 1, 1, 0.35), 1.0)
				guide.draw_line(Vector2(fr.position.x, fr.position.y + fr.size.y * t), Vector2(fr.end.x, fr.position.y + fr.size.y * t), Color(1, 1, 1, 0.35), 1.0))
	hub.ui_root().add_child(_guide)


func exit() -> void:
	_restore_room()
	if _fov0 > 0.0 and is_instance_valid(hub.rig):
		hub.rig.camera.fov = _fov0
	for n in [_set, _review, _guide]:
		if is_instance_valid(n):
			n.queue_free()
	_set = null
	_review = null
	_guide = null
	_spots.clear()
	_glow = null
	_plat = {}
	_pose()


func process(_dt: float) -> void:
	if is_instance_valid(_guide):
		_guide.queue_redraw()


func frame_rect() -> Rect2:
	var vp := hub.get_viewport().get_visible_rect().size
	var free := Vector2(maxf(vp.x - panel_width(), 100.0), maxf(vp.y - 70.0, 100.0))
	var ratio: float = FRAMES[frame][1]
	var h := minf(free.y * 0.92, free.x * 0.94 / ratio)
	var size := Vector2(h * ratio, h)
	return Rect2(Vector2(free.x * 0.5, 8.0 + free.y * 0.5) - size * 0.5, size)


## Saved between visits in the collection's social block.
func _load_cfg() -> void:
	var c: Dictionary = hub.col.social.get("photo_cfg", {})
	backdrop = clampi(int(c.get("backdrop", backdrop)), 0, BACKDROPS.size() - 1)
	if hub.eco.followers < int(BACKDROPS[backdrop]["need"]):
		backdrop = 0
	tent_on = bool(c.get("tent", tent_on))
	platform = String(c.get("platform", platform))
	if not PhotoSet.PLATFORMS.has(platform):
		platform = "None"
	props = {}
	for k in (c.get("props", {}) as Dictionary):
		if PhotoSet.PROPS.has(k) and PhotoSet.PROP_SLOTS.has(c["props"][k]):
			props[k] = c["props"][k]
	fov = clampf(float(c.get("fov", fov)), 25.0, 70.0)
	grid = bool(c.get("grid", grid))
	light_preset = String(c.get("preset", light_preset))
	lights = []
	var saved: Array = c.get("lights", [])
	var base: Array = PhotoSet.LIGHT_PRESETS.get(light_preset, PhotoSet.LIGHT_PRESETS["Soft studio"])
	for i in 3:
		var l: Array = saved[i] if i < saved.size() and saved[i] is Array and (saved[i] as Array).size() == 5 else base[i]
		lights.append({"on": bool(l[0]), "level": clampf(float(l[1]), 0.0, 1.5), "tone": clampi(int(l[2]), 0, 2),
			"az": clampf(float(l[3]), -180.0, 180.0), "el": clampf(float(l[4]), 0.0, 85.0)})


func _save_cfg() -> void:
	var ls := []
	for l in lights:
		ls.append([l["on"], l["level"], l["tone"], l["az"], l["el"]])
	hub.col.social["photo_cfg"] = {"backdrop": backdrop, "tent": tent_on, "platform": platform, "props": props, "fov": fov, "grid": grid,
		"preset": light_preset, "lights": ls}
	hub.col.save()


func _restore_room() -> void:
	for n in _env_hidden:
		if is_instance_valid(n):
			n.visible = true
	_env_hidden.clear()
	_env_on = false


## Backdrop / environment, platform, props and lights: everything of the set except the model.
func _rebuild_set() -> void:
	if not is_instance_valid(_set):
		return
	for c in _set.get_children():
		_set.remove_child(c)
		c.queue_free()
	_spots.clear()
	_glow = null
	_restore_room()
	var b: Dictionary = BACKDROPS[backdrop]
	if b.has("env"):
		for c in hub.room.get_children():             # the room is not part of the picture: only the model and the set
			if c is Node3D and c != _set and c != _model and (c as Node3D).visible:
				(c as Node3D).visible = false
				_env_hidden.append(c)
		_env_on = true
		PhotoSet.build_env(_set, CENTRE, String(b["env"]))
	elif b.has("wall"):
		PhotoSet.build_paper(_set, CENTRE, b)
	_set_tent_visible(tent_on and not _env_on)
	_build_platform()
	_build_props()
	_build_lights()


func _set_tent_visible(on: bool) -> void:
	var tent := hub.room.placed.get("light_tent") as Node3D
	if tent != null and not _env_on:
		tent.visible = on


func _foot() -> Vector2:
	if is_instance_valid(_model) and _model.get_child_count() > 0:
		var box: AABB = (_model.get_child(0) as Node3D).get_meta("box")
		return Vector2(box.size.x, box.size.z) * Workbench.KIT_SCALE
	return Vector2(24, 12)


func _build_platform() -> void:
	_plat = PhotoSet.build_platform(platform, _foot())
	if not _plat.is_empty():
		var n: Node3D = _plat["node"]
		n.position = CENTRE + Vector3(at.x, 0, at.y)
		_set.add_child(n)
	_pose()


func _build_props() -> void:
	var foot := _foot()
	for k in props:
		var slot := String(props[k])
		if slot == "Off":
			continue
		var n := PhotoSet.build_prop(k)
		n.position = CENTRE + Vector3(at.x, 0, at.y) + PhotoSet.slot_offset(slot, foot)
		n.rotation_degrees.y = float(PhotoSet.PROPS.find(k) * 37 % 90) - 30.0
		_set.add_child(n)


func _build_lights() -> void:
	_spots.clear()
	for i in 3:
		var sp := SpotLight3D.new()
		sp.name = "Light_" + String(PhotoSet.LIGHT_NAMES[i])
		sp.shadow_enabled = false
		sp.spot_angle = 62.0
		sp.spot_attenuation = 0.7
		_set.add_child(sp)
		_spots.append(sp)
	_glow = OmniLight3D.new()
	_glow.name = "TentGlow"
	_glow.position = CENTRE + Vector3(0, 40.0, 0)
	_glow.omni_range = 130.0 / Workbench.KIT_SCALE
	_glow.shadow_enabled = false
	_set.add_child(_glow)
	_apply_lights()


func set_backdrop(i: int) -> bool:
	if hub.eco.followers < int(BACKDROPS[i]["need"]):
		hub.say("Locked: reach %d followers" % BACKDROPS[i]["need"])
		return false
	backdrop = i
	_rebuild_set()
	_save_cfg()
	hub.refresh_panel()
	return true


func _apply_lights() -> void:
	var target := CENTRE + Vector3(at.x, 6.0 + float(_plat.get("height", 0.0)), at.y)
	for i in _spots.size():
		var sp := _spots[i] as SpotLight3D
		var l: Dictionary = lights[i]
		sp.visible = bool(l["on"])
		sp.light_color = PhotoSet.TONES[int(l["tone"])][1]
		sp.light_energy = float(l["level"]) * 2.4
		sp.spot_range = 190.0 / Workbench.KIT_SCALE
		sp.position = PhotoSet.light_pos(target, float(l["az"]), float(l["el"]))
		sp.transform = Transform3D(Basis.looking_at(target - sp.position, Vector3.UP), sp.position)
		sp.shadow_enabled = i == 0 and not tent_on and not _env_on          # a hard key light throws a shadow only without the tent
	if _glow != null:
		_glow.visible = tent_on and not _env_on
		_glow.light_energy = 0.55
	for pair in [["softbox_light_2", bool(lights[0]["on"])], ["softbox_light", bool(lights[1]["on"])]]:     # the one at larger x is on the left
		hub.room.set_softbox(pair[0], pair[1] and not _env_on)


func set_angle(i: int) -> void:
	angle = i
	hub.rig.go(cm(CENTRE + Vector3(0, 9, 0)), cm(Vector3(62, 0, 0)).x, PI + float(ANGLES[i][1]), float(ANGLES[i][2]))
	hub.refresh_panel()


func _move(dx: float, dz: float) -> void:
	at = Vector2(clampf(at.x + dx, -14.0, 14.0), clampf(at.y + dz, -10.0, 10.0))
	_pose()


func panel(box: VBoxContainer) -> void:
	var rec := hub.col.model(uid)
	if rec.is_empty():
		StationHub.label(box, "The tent is empty. Bring a model:", true)
	else:
		StationHub.label(box, hub.col.label(rec))
	for m in hub.col.models:
		if m["uid"] != uid:
			StationHub.button(box, "Bring " + hub.col.label(m), func():
				at = Vector2.ZERO
				yaw = 0.0
				hub.claim(m["uid"], "photo")
				hub.refresh_panel())
	if hub.col.models.is_empty():
		StationHub.label(box, "No finished model yet.", true)
	if rec.is_empty():
		return
	var r := StationHub.row(box)
	StationHub.button(r, "Turn <", func():
		yaw -= PI / 12.0
		_pose())
	StationHub.button(r, "Turn >", func():
		yaw += PI / 12.0
		_pose())
	StationHub.button(r, "Left", _move.bind(2.0, 0.0))
	StationHub.button(r, "Right", _move.bind(-2.0, 0.0))
	StationHub.button(r, "Forward", _move.bind(0.0, -2.0))
	StationHub.button(r, "Back", _move.bind(0.0, 2.0))
	var pe := PoseEditor.new(hub, uid, func(): return _model.get_child(0) if is_instance_valid(_model) else null, func(): _pose())
	pe.group = _pose_group
	pe.panel(box)
	_pose_group = pe.group
	box.add_child(HSeparator.new())
	StationHub.label(box, "Camera (right-drag and wheel to fine tune)", true)
	var a := StationHub.row(box)
	for i in ANGLES.size():
		StationHub.button(a, ANGLES[i][0], set_angle.bind(i))
	var f := StationHub.row(box)
	for i in FRAMES.size():
		StationHub.button(f, ("> " if i == frame else "") + FRAMES[i][0], func():
			frame = i
			hub.refresh_panel())
	StationHub.slider(box, "Lens (field of view %d)" % int(fov), fov, 25.0, 70.0, func(v):
		fov = v
		hub.rig.camera.fov = v).drag_ended.connect(func(_c): _save_cfg())
	StationHub.button(box, "Thirds grid: " + ("ON" if grid else "OFF"), func():
		grid = not grid
		_save_cfg()
		hub.refresh_panel())
	StationHub.label(box, "Lights (each one aims at the model)", true)
	var pr := StationHub.row(box)
	for name in PhotoSet.LIGHT_PRESETS:
		StationHub.button(pr, ("> " if name == light_preset else "") + String(name), func():
			light_preset = name
			lights = []
			for l in PhotoSet.LIGHT_PRESETS[name]:
				lights.append({"on": l[0], "level": l[1], "tone": l[2], "az": l[3], "el": l[4]})
			_apply_lights()
			_save_cfg()
			hub.refresh_panel())
	StationHub.button(box, "Light tent: " + ("ON (soft)" if tent_on else "OFF (hard key light, shadow)"), func():
		tent_on = not tent_on
		_rebuild_set()
		_save_cfg()
		hub.refresh_panel())
	for i in 3:
		var l: Dictionary = lights[i]
		var lr := StationHub.row(box)
		StationHub.button(lr, "%s: %s" % [PhotoSet.LIGHT_NAMES[i], "ON" if l["on"] else "OFF"], func():
			lights[i]["on"] = not lights[i]["on"]
			_apply_lights()
			_save_cfg()
			hub.refresh_panel())
		StationHub.button(lr, String(PhotoSet.TONES[int(l["tone"])][0]), func():
			lights[i]["tone"] = (int(lights[i]["tone"]) + 1) % 3
			_apply_lights()
			_save_cfg()
			hub.refresh_panel())
		for spec in [["Power", "level", 0.0, 1.5], ["Side", "az", -180.0, 180.0], ["Height", "el", 0.0, 85.0]]:
			var key: String = spec[1]
			StationHub.slider(box, "%s %s" % [PhotoSet.LIGHT_NAMES[i], spec[0]], float(l[key]), float(spec[2]), float(spec[3]), func(v):
				lights[i][key] = v
				_apply_lights()).drag_ended.connect(func(_c): _save_cfg())
	StationHub.label(box, "Backdrop and places", true)
	var bd := StationHub.row(box)
	for i in BACKDROPS.size():
		var locked: bool = hub.eco.followers < int(BACKDROPS[i]["need"])
		StationHub.button(bd, ("> " if i == backdrop else "") + BACKDROPS[i]["name"] + (" (%d)" % BACKDROPS[i]["need"] if locked else ""), set_backdrop.bind(i))
	StationHub.label(box, "Platform", true)
	var pl := StationHub.row(box)
	for n in PhotoSet.PLATFORMS:
		StationHub.button(pl, ("> " if n == platform else "") + String(n), func():
			platform = n
			_build_platform()
			_apply_lights()
			_save_cfg()
			hub.refresh_panel())
	StationHub.label(box, "Props (press to move a prop around the model)", true)
	var pp := StationHub.row(box)
	for n in PhotoSet.PROPS:
		var cur := String(props.get(n, "Off"))
		StationHub.button(pp, "%s: %s" % [n, cur], func():
			var nxt: int = (PhotoSet.PROP_SLOTS.find(String(props.get(n, "Off"))) + 1) % PhotoSet.PROP_SLOTS.size()
			props[n] = PhotoSet.PROP_SLOTS[nxt]
			_rebuild_set()
			_save_cfg()
			hub.refresh_panel())
	StationHub.button(box, "TAKE PHOTOGRAPH", take).custom_minimum_size = Vector2(0, 40)
	box.add_child(HSeparator.new())
	StationHub.label(box, "When you are done, put the model away:", true)
	var d := StationHub.row(box)
	if String(rec["slot"]) != "" and hub.col.in_slot(rec["slot"]).is_empty():
		StationHub.button(d, "Back to " + String(rec["slot"]), func():
			hub.send_home(uid)
			hub.refresh_world()
			hub.refresh_panel())
	StationHub.button(d, "Display cabinet", func(): hub.go("cabinet", {"place": uid}))
	StationHub.button(d, "Storage", func():
		hub.col.move(uid, "storage")
		hub.refresh_world()
		hub.refresh_panel())
	if String(hub.col.builds.get(rec["kit"], "")) == uid and rec["kit"] == hub.kit.def["id"]:
		StationHub.button(d, "Workbench", func():
			hub.col.move(uid, "bench")
			hub.to_bench())


# ------------------------------------------------------------------ taking the picture

func take() -> void:
	if not is_instance_valid(_model):
		return
	var r := frame_rect()
	hub.set_chrome(false)
	if is_instance_valid(_guide):
		_guide.visible = false                       # the frame lines and the grid are not part of the picture
	for i in 2:
		await hub.get_tree().process_frame
	var drawn := DisplayServer.get_name() != "headless"      # nothing is drawn in headless checks
	if drawn:
		await RenderingServer.frame_post_draw
	AudioManager.get_or_create(hub.get_tree()).cue("shutter")
	var tex := hub.get_viewport().get_texture()
	var img: Image = tex.get_image() if drawn and tex != null else null
	hub.set_chrome(true)
	if is_instance_valid(_guide):
		_guide.visible = true
	if img == null or img.is_empty():                    # no renderer (headless checks)
		img = Image.create(64, 64, false, Image.FORMAT_RGB8)
	else:
		var k := float(img.get_width()) / hub.get_viewport().get_visible_rect().size.x
		img = img.get_region(Rect2i(Vector2i(r.position * k), Vector2i(r.size * k)))
		img.convert(Image.FORMAT_RGB8)
	shot = img
	_score = score(r)
	_show_review()


func _screen_box() -> Rect2:
	var model := _model.get_child(0) as Node3D
	var box: AABB = model.get_meta("box")
	var out := Rect2()
	for i in 8:
		var p := hub.rig.camera.unproject_position(model.global_transform * box.get_endpoint(i))
		out = Rect2(p, Vector2.ZERO) if i == 0 else out.expand(p)
	return out


## Photograph score only: how the picture looks. The craftsmanship rating of the build is a separate number (see GateQuality)
## and never changes it.
func score(r: Rect2) -> Dictionary:
	var rec := hub.col.model(uid)
	var rows: Array = []
	var custom: bool = not (rec.get("colors", {}) as Dictionary).is_empty() or bool(rec.get("stickers", false))
	var finish := (14 if custom else 9) + (3 if Supplies.owns(hub.col, "tweezers") else 0) + (3 if String(rec.get("topcoat", "")) != "" else 0)
	rows.append(["Finish", mini(finish, 20), 20])
	var sr := _screen_box()
	var fill := maxf(sr.size.x / r.size.x, sr.size.y / r.size.y)
	var comp := 4 if not r.grow(2.0).encloses(sr) else (20 if fill >= 0.45 and fill <= 0.92 else (13 if fill >= 0.3 else 7))
	rows.append(["Composition", comp, 20])
	rows.append(["Pose", 15 if not Articulation.is_default(rec.get("pose", {})) else 7, 15])
	var lit := 0
	var power := 0.0
	for i in 3:
		if bool(lights[i]["on"]):
			lit += [6, 4, 3][i]
			power += float(lights[i]["level"])
	lit += 2 if power >= 1.0 and power <= 2.6 else 0
	rows.append(["Lighting", mini(lit, 15), 15])
	var last: Dictionary = hub.col.photos[0] if not hub.col.photos.is_empty() else {}
	rows.append(["Backdrop variety", 10 if (last.is_empty() or int(last.get("backdrop", -1)) != backdrop) else 4, 10])
	rows.append(["Angle variety", 10 if (last.is_empty() or int(last.get("angle", -1)) != angle) else 4, 10])
	var used := 0
	for k in props:
		if String(props[k]) != "Off":
			used += 1
	var scene := (4 if platform != "None" else 0) + 2 * mini(used, 3) + (4 if BACKDROPS[backdrop].has("env") else 0)
	rows.append(["Scene", mini(scene, 10), 10])
	if Supplies.owns(hub.col, "diffuser"):
		rows.append(["Diffusers", 5, 5])
	var total := 0
	for row in rows:
		total += int(row[1])
	total = mini(total, 100)
	return {"total": total, "stars": clampi(1 + int(round(total / 25.0)), 1, 5), "rows": rows}


## What makes two pictures of one model different: pose, lights, platform and props.
func _scene_sig(rec: Dictionary) -> String:
	var l := []
	for x in lights:
		l.append("%d%d%d" % [int(x["on"]), int(x["tone"]), roundi(float(x["az"]) / 15.0)])
	return "%s|%s|%s|%s" % [JSON.stringify(rec.get("pose", {})).md5_text().substr(0, 8), platform, JSON.stringify(props).md5_text().substr(0, 6), ",".join(l)]


## Keep the photograph (in the album); `post` also sends it to the feed.
func keep(post: bool) -> Dictionary:
	if shot == null:
		return {}
	var th := shot.duplicate() as Image
	var s := 420.0 / float(maxi(th.get_width(), th.get_height()))
	th.resize(maxi(int(th.get_width() * s), 1), maxi(int(th.get_height() * s), 1), Image.INTERPOLATE_LANCZOS)
	var rec := hub.col.model(uid)
	var p := hub.col.add_photo({"model": uid, "kit": rec["kit"], "thumb": Marshalls.raw_to_base64(th.save_jpg_to_buffer(0.82)),
		"stars": _score["stars"], "score": _score["total"], "breakdown": _score["rows"], "backdrop": backdrop, "angle": angle,
		"painted": not (rec.get("colors", {}) as Dictionary).is_empty(),
		"sig": "%s|%s|%d|%d|%d|%d|%s" % [uid, JSON.stringify(rec.get("colors", {})) + String(rec.get("topcoat", "")), backdrop, angle, frame, roundi(wrapf(yaw, -PI, PI) / (PI / 12.0)), _scene_sig(rec)],
		"pose": Articulation.is_default(rec.get("pose", {})) == false, "env": String(BACKDROPS[backdrop].get("env", "")), "platform": platform})
	if post:
		hub.col.upload(p["id"], hub.eco)
		hub.say("Posted on Modelgram")
	else:
		hub.say("Saved. Upload it from the computer whenever you like")
	shot = null
	if is_instance_valid(_review):
		_review.queue_free()
	_review = null
	return p


func _show_review() -> void:
	if is_instance_valid(_review):
		_review.queue_free()
	var cc := CenterContainer.new()
	cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hub.ui_root().add_child(cc)
	_review = cc
	var pc := PanelContainer.new()
	cc.add_child(pc)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	pc.add_child(row)
	var tr := TextureRect.new()
	tr.texture = ImageTexture.create_from_image(shot)
	tr.custom_minimum_size = Vector2(380, 380)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	row.add_child(tr)
	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(260, 0)
	row.add_child(v)
	StationHub.label(v, "Rating %d/5  -  %d/100" % [_score["stars"], _score["total"]])
	for line in _score["rows"]:
		StationHub.label(v, "%s  %d / %d" % [line[0], line[1], line[2]], true)
	StationHub.button(v, "Save photograph", keep.bind(false))
	StationHub.button(v, "Post on Modelgram", keep.bind(true))
	StationHub.button(v, "Retake", func():
		_review.queue_free()
		_review = null)
