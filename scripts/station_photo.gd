class_name StationPhoto
extends Station
## Photography at the real table, tent, softboxes and tripod. The model in the tent is the collection model itself
## (moved, never copied); the picture is taken from the game view with every control hidden.

const CENTRE := Vector3(225.5, 0.8, -214.0)       # the floor of the light tent
const BACKDROPS := [
	{"name": "Tent white", "need": 0}, {"name": "Studio grey", "need": 0, "floor": Color(0.55, 0.56, 0.58), "wall": Color(0.62, 0.63, 0.66)},
	{"name": "Graphite", "need": 0, "floor": Color(0.10, 0.11, 0.13), "wall": Color(0.16, 0.17, 0.20)},
	{"name": "Sunset", "need": 25, "floor": Color(0.45, 0.28, 0.20), "wall": Color(1.0, 0.55, 0.30)},
	{"name": "Neon night", "need": 100, "floor": Color(0.07, 0.05, 0.14), "wall": Color(0.45, 0.10, 0.55)},
	{"name": "Arctic", "need": 250, "floor": Color(0.90, 0.94, 0.99), "wall": Color(0.62, 0.78, 0.95)},
]
const ANGLES := [["Hero 3/4", 0.55, 0.22], ["Front", 0.0, 0.14], ["Side", 1.05, 0.10], ["Low hero", 0.45, 0.02], ["High", 0.2, 0.55]]
const FRAMES := [["Square", 1.0], ["Portrait", 0.8], ["Wide", 1.777]]

var uid := ""
var left_on := true
var right_on := true
var level := 0.6
var backdrop := 0
var angle := 0
var frame := 0
var yaw := 0.0
var at := Vector2.ZERO           # offset from the tent centre, cm
var shot: Image
var _model: Node3D
var _set: Node3D
var _lights: Array = []
var _review: Control
var _guide: Control
var _score: Dictionary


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


func _pose() -> void:
	if not is_instance_valid(_model):
		return
	_model.position = CENTRE + Vector3(at.x, 0, at.y)
	(_model.get_child(0) as Node3D).rotation.y = yaw + PI


func enter(arg: Variant) -> void:
	if arg is String and not hub.col.model(arg).is_empty():
		at = Vector2.ZERO
		yaw = 0.0
		hub.claim(arg, "photo")
	hub.hide_furniture("tripod_camera")          # the player looks through it
	hub.room.set_softboxes(true)
	_set = Node3D.new()
	_set.name = "PhotoSet"
	hub.room.add_child(_set)
	_apply_backdrop()
	for side in [1.0, -1.0]:                     # +x is screen left
		var o := OmniLight3D.new()
		o.position = CENTRE + Vector3(side * 34.0, 30.0, -24.0)
		o.omni_range = 110.0 / Workbench.KIT_SCALE
		o.shadow_enabled = false
		_set.add_child(o)
		_lights.append(o)
	_apply_lights()
	var guide := Control.new()
	_guide = guide
	guide.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	guide.mouse_filter = Control.MOUSE_FILTER_IGNORE
	guide.draw.connect(func():
		guide.draw_rect(frame_rect(), Color(1, 1, 1, 0.8), false, 2.0))
	hub.ui_root().add_child(_guide)


func exit() -> void:
	for n in [_set, _review, _guide]:
		if is_instance_valid(n):
			n.queue_free()
	_set = null
	_review = null
	_guide = null
	_lights.clear()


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


func _apply_backdrop() -> void:
	for c in _set.get_children():
		if c is MeshInstance3D:
			c.free()
	var b: Dictionary = BACKDROPS[backdrop]
	if not b.has("wall"):
		return
	for spec in [[b["floor"], Vector2(60, 48), Vector3(0, -0.5, 0), -PI / 2.0], [b["wall"], Vector2(60, 44), Vector3(0, 21.5, 23.0), 0.0]]:
		var mi := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = spec[1]
		mi.mesh = q
		var m := StandardMaterial3D.new()
		m.albedo_color = spec[0]
		m.roughness = 0.8
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		mi.material_override = m
		mi.position = CENTRE + (spec[2] as Vector3)
		mi.rotation.x = spec[3]
		_set.add_child(mi)


func set_backdrop(i: int) -> bool:
	if hub.eco.followers < int(BACKDROPS[i]["need"]):
		hub.say("Locked: reach %d followers" % BACKDROPS[i]["need"])
		return false
	backdrop = i
	_apply_backdrop()
	hub.refresh_panel()
	return true


func _apply_lights() -> void:
	for i in _lights.size():
		var o := _lights[i] as OmniLight3D
		o.visible = left_on if i == 0 else right_on
		o.light_energy = level * 1.3
	for pair in [["softbox_light_2", left_on], ["softbox_light", right_on]]:     # the one at larger x is on the left
		hub.room.set_softbox(pair[0], pair[1])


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
	StationHub.label(box, "Camera (right-drag and wheel to fine tune)", true)
	var a := StationHub.row(box)
	for i in ANGLES.size():
		StationHub.button(a, ANGLES[i][0], set_angle.bind(i))
	var f := StationHub.row(box)
	for i in FRAMES.size():
		StationHub.button(f, ("> " if i == frame else "") + FRAMES[i][0], func():
			frame = i
			hub.refresh_panel())
	StationHub.label(box, "Softboxes", true)
	var s := StationHub.row(box)
	StationHub.button(s, "Left: " + ("ON" if left_on else "OFF"), func():
		left_on = not left_on
		_apply_lights()
		hub.refresh_panel())
	StationHub.button(s, "Right: " + ("ON" if right_on else "OFF"), func():
		right_on = not right_on
		_apply_lights()
		hub.refresh_panel())
	StationHub.slider(box, "Light intensity", level, 0.1, 1.0, func(v):
		level = v
		_apply_lights())
	StationHub.label(box, "Backdrop", true)
	var bd := StationHub.row(box)
	for i in BACKDROPS.size():
		var locked: bool = hub.eco.followers < int(BACKDROPS[i]["need"])
		StationHub.button(bd, ("> " if i == backdrop else "") + BACKDROPS[i]["name"] + (" (%d)" % BACKDROPS[i]["need"] if locked else ""), set_backdrop.bind(i))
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
	for i in 2:
		await hub.get_tree().process_frame
	var drawn := DisplayServer.get_name() != "headless"      # nothing is drawn in headless checks
	if drawn:
		await RenderingServer.frame_post_draw
	AudioManager.get_or_create(hub.get_tree()).cue("shutter")
	var tex := hub.get_viewport().get_texture()
	var img: Image = tex.get_image() if drawn and tex != null else null
	hub.set_chrome(true)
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


func score(r: Rect2) -> Dictionary:
	var rec := hub.col.model(uid)
	var rows: Array = [["Build", 40, 40]]
	var custom: bool = not (rec.get("colors", {}) as Dictionary).is_empty() or bool(rec.get("stickers", false))
	var finish := (20 if custom else 14) + (3 if Supplies.owns(hub.col, "tweezers") else 0) \
		+ (3 if String(rec.get("topcoat", "")) != "" else 0)
	rows.append(["Finish", mini(finish, 20), 20])
	var sr := _screen_box()
	var fill := maxf(sr.size.x / r.size.x, sr.size.y / r.size.y)
	var comp := 4 if not r.grow(2.0).encloses(sr) else (20 if fill >= 0.45 and fill <= 0.92 else (13 if fill >= 0.3 else 7))
	rows.append(["Composition", comp, 20])
	var last: Dictionary = hub.col.photos[0] if not hub.col.photos.is_empty() else {}
	rows.append(["Backdrop variety", 10 if (last.is_empty() or int(last.get("backdrop", -1)) != backdrop) else 4, 10])
	rows.append(["Angle variety", 10 if (last.is_empty() or int(last.get("angle", -1)) != angle) else 4, 10])
	rows.append(["Lighting", 5 if left_on and right_on else (3 if left_on or right_on else 0), 5])
	if Supplies.owns(hub.col, "diffuser"):
		rows.append(["Diffusers", 5, 5])
	var total := 0
	for row in rows:
		total += int(row[1])
	total = mini(total, 100)
	return {"total": total, "stars": clampi(1 + int(round(total / 25.0)), 1, 5), "rows": rows}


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
		"sig": "%s|%s|%d|%d|%d|%d" % [uid, JSON.stringify(rec.get("colors", {})) + String(rec.get("topcoat", "")), backdrop, angle, frame, roundi(wrapf(yaw, -PI, PI) / (PI / 12.0))]})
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
