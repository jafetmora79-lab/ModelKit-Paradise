class_name StationPhoto
extends Station
## Photography at the real table, tent, softboxes and tripod. The model in the tent is the collection model itself
## (moved, never copied); the picture is taken from the game view with every control hidden.
## The tent interior is a real seamless sweep (PhotoSet.build_tent); four real Godot lights (left and right softbox, overhead, rear
## accent) colour everything in it. The room's own lights are put out while the station is open and come back when it closes.

const CENTRE := Vector3(225.5, 0.8, -214.0)       # the floor of the light tent
const BACKDROPS := PhotoSet.BACKDROPS
## [name, yaw offset from the front, pitch]
const CAM_PRESETS := [["Full model", 0.25, 0.18], ["Front three-quarter", 0.62, 0.22], ["Side profile", 1.1, 0.05], ["Low-angle dramatic", 0.45, 0.0], ["Close-up detail", 0.35, 0.16], ["Custom", 0.0, 0.0]]
const FRAMES := [["Square", 1.0], ["Portrait", 0.8], ["Wide", 1.777]]
const SECTIONS := ["Camera", "Lighting", "Backdrop", "Pose", "Props", "Gallery"]
const X1 := 340.0

var uid := ""
var backdrop := 0
var bd_custom := Color(0.45, 0.62, 0.9)
var panel_color := Color(0.96, 0.96, 0.95)    # the tent's side and upper diffusion panels
var tent_on := true                           # the side and upper panels (off: an open sweep)
var lights: Array = []                        # four PhotoSet light dictionaries
var light_preset := "Product Photography"
var ambient := 0.22                           # the room's ambient light while the studio is open
var shadows := true
var sel_light := 0
var saved_lights: Dictionary = {}
var platform := "None"
var prop_items: Array = []                    # [{name, x, z, rot, scale}] x: viewer's right +, z: away from the camera +
var sel_prop := -1
var fov := 40.0
var grid := false
var section := "Camera"
var _plat: Dictionary = {}
var _env_hidden: Array = []
var _spots: Array = []
var _env_on := false
var _fov0 := 0.0
var angle := 0                                # index of the camera preset last used
var frame := 0
var yaw := 0.0
var at := Vector2.ZERO                        # offset from the tent centre, cm
var shot: Image
var _model: Node3D
var _set: Node3D
var _review: Control
var _guide: Control
var _score: Dictionary
var _sweep_mat: StandardMaterial3D
var _panel_mat: StandardMaterial3D
var _env: Environment
var _saved_ambient := -1.0
var _dimmed: Array = []                       # room lights put out while the studio is open
var _room_tent: Node3D
var _handles: Array = []
var _drag_axis := -1
var _min_d := 18.0
var _max_d := 100.0


func title() -> String:
	return "Photography station"


## The first view of the model: framed from its real size.
func view() -> Array:
	var f := _frame_values(0)
	_compute_limits()
	return [f["target"], f["dist"], f["yaw"], f["pitch"], _min_d, _max_d]


func panel_width() -> float:
	return 320.0


## Model size in cm (length, height, width) from its real bounding box; the platform adds to the height.
func _dims() -> Vector3:
	if is_instance_valid(_model) and _model.get_child_count() > 0 and (_model.get_child(0) as Node3D).has_meta("box"):
		var box: AABB = (_model.get_child(0) as Node3D).get_meta("box")
		return box.size * Workbench.KIT_SCALE
	return Vector3(24, 14, 12)


## Camera target, distance, yaw, pitch (room cm / radians) for a camera preset, so that the whole model (and its platform) fills the frame.
func _frame_values(i: int) -> Dictionary:
	var d := _dims()
	var lift := float(_plat.get("height", 0.0))
	var h := d.y + lift
	var w := maxf(d.x, d.z)
	var ratio := float(FRAMES[frame][1])
	var tan_h := tan(deg_to_rad(fov) * 0.5)
	var fit := maxf(h * 0.5, w * 0.5 / ratio)
	var dist := fit / tan_h * 1.12 + w * 0.3
	var vp := hub.get_viewport().get_visible_rect().size
	dist *= vp.y / maxf(frame_rect().size.y, 1.0)          # the photograph frame covers only part of the view
	var base := CENTRE + Vector3(at.x, lift, at.y)
	var cp: Array = CAM_PRESETS[clampi(i, 0, CAM_PRESETS.size() - 1)]
	var target := base + Vector3(0, h * 0.5, 0)
	match i:
		3:
			dist *= 0.9
			target = base + Vector3(0, h * 0.34, 0)
		4:
			dist *= 0.5
			target = base + Vector3(0, h * 0.62, 0)
	return {"target": target, "dist": dist, "yaw": PI + float(cp[1]), "pitch": float(cp[2])}


func _compute_limits() -> void:
	var d := _dims()
	var full := float(_frame_values(0)["dist"])
	_min_d = clampf(maxf(d.x, d.z) * 0.32, 16.0, 30.0)
	_max_d = clampf(full * 1.8, 90.0, 105.0)


## The model waiting in the tent stays visible from the room.
var _staged := 0


func stage() -> void:
	var rec := {}
	for m in hub.col.models:
		if m["loc"] == "photo":
			rec = m
	# as in the paint booth: outside the studio set, keep the model that stands there while its record is unchanged
	if not is_instance_valid(_set) and is_instance_valid(_model) and rec.hash() == _staged:
		_pose()
		return
	_staged = rec.hash()
	if is_instance_valid(_model):
		_model.free()
	_model = null
	var changed := String(rec.get("uid", "")) != uid
	uid = String(rec.get("uid", ""))
	if rec.is_empty():
		return
	_model = Node3D.new()
	_model.name = "TentModel"
	hub.room.add_child(_model)
	_model.scale = Vector3.ONE * Workbench.KIT_SCALE
	_model.add_child(ModelView.build(rec))
	_pose()
	if changed:
		_auto_frame()
	if is_instance_valid(_set):
		_rebuild_set()
		_show_joint()
		_dim_room()


## A new model: pick the frame shape that suits it (long and low: wide; tall: portrait).
func _auto_frame() -> void:
	var d := _dims()
	var r := maxf(d.x, d.z) / maxf(d.y, 1.0)
	frame = 2 if r > 1.45 else (1 if r < 0.95 else 0)


func _pose() -> void:
	if not is_instance_valid(_model):
		return
	_model.position = CENTRE + Vector3(at.x, float(_plat.get("height", 0.0)), at.y)
	(_model.get_child(0) as Node3D).rotation.y = ModelView.booth_yaw(_model.get_child(0)) + yaw


var warming := false                # only preparing the light programs (StationHub.warm_up_booth): plain set, nothing downloaded


func enter(arg: Variant) -> void:
	if arg is String and not hub.col.model(arg).is_empty():
		at = Vector2.ZERO
		yaw = 0.0
		hub.claim(arg, "photo")
		_auto_frame()
	hub.hide_furniture("tripod_camera")          # the player looks through it
	_load_cfg()
	if warming and BACKDROPS[backdrop].has("env"):
		backdrop = 0
	_dim_room()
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
	guide.draw.connect(_draw_guide)
	hub.ui_root().add_child(_guide)
	_show_joint()


func exit() -> void:
	_restore_room()
	_undim_room()
	if _fov0 > 0.0 and is_instance_valid(hub.rig):
		hub.rig.camera.fov = _fov0
	if is_instance_valid(_room_tent):
		_room_tent.visible = true
	_room_tent = null
	if is_instance_valid(_model) and _model.get_child_count() > 0:
		PoseEditor.highlight(_model.get_child(0), String(hub.col.model(uid).get("kit", "")), "")
	_clear_handles()
	for n in [_set, _review, _guide]:
		if is_instance_valid(n):
			n.queue_free()
	_set = null
	_review = null
	_guide = null
	_feet.clear()
	_spots.clear()
	_plat = {}
	_pose()
	hub.room.set_softboxes(true)


## While the studio is open the room's own lights are out and the ambient light is low, so the set's four lights decide the colours.
func _dim_room() -> void:
	_undim_room(false)
	_env = hub.main.get("_env") as Environment
	if _env != null:
		if _saved_ambient < 0.0:
			_saved_ambient = _env.ambient_light_energy
		_env.ambient_light_energy = ambient
	for l in hub.main.find_children("*", "Light3D", true, false):
		var n := l as Light3D
		if n.visible and not (is_instance_valid(_set) and _set.is_ancestor_of(n)):
			n.visible = false
			_dimmed.append(n)


func _undim_room(restore_ambient := true) -> void:
	for n in _dimmed:
		if is_instance_valid(n):
			n.visible = true
	_dimmed.clear()
	if restore_ambient and _env != null and _saved_ambient >= 0.0:
		_env.ambient_light_energy = _saved_ambient
		_saved_ambient = -1.0


var _feet: Array[MeshInstance3D] = []
var _feet_t := 0.0


## Contact shadows where the model really touches its platform: one soft quad under every part whose underside is at the lowest
## level of the CURRENT pose (feet, claws, a tail tip on the floor), refreshed a few times a second so posing moves them.
func _update_feet() -> void:
	var level := int(Graphics.s.get("contact", 2))
	if not is_instance_valid(_model) or not is_instance_valid(_set) or _model.get_child_count() == 0:
		return
	var to_room := hub.room.global_transform.affine_inverse()
	var base := _model.position.y
	var low := 1e9
	var boxes: Array = []
	for mi in _model.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if not m.visible or m.mesh == null:
			continue
		var a: AABB = to_room * m.global_transform * m.get_aabb()
		boxes.append(a)
		low = minf(low, a.position.y)
	var used := 0
	if level > 0 and low < 1e8:
		for a in boxes:
			var bb := a as AABB
			if bb.position.y > low + 0.7 or used >= 16:
				continue
			if used >= _feet.size():
				var q := ContactShadow.make(_set, true)
				q.name = "FootContact"
				_feet.append(q)
			var q2 := _feet[used]
			ContactShadow.fit(q2, Vector3(bb.get_center().x, base + 0.04, bb.get_center().z), 0.0, Vector2(bb.size.x, bb.size.z) * 0.7, maxf(bb.position.y - base, 0.0) + 1.5, 0.42 if level < 3 else 0.5, level, 3.0)
			used += 1
	for i in range(used, _feet.size()):
		if is_instance_valid(_feet[i]):
			_feet[i].visible = false


func process(_dt: float) -> void:
	_feet_t -= _dt
	if _feet_t <= 0.0:
		_feet_t = 0.25
		_update_feet()
	if is_instance_valid(_guide):
		_guide.queue_redraw()
	if hub._settle <= 0.0:
		constrain()
	_place_handles()


func _draw_guide() -> void:
	var g := _guide
	if g == null or not is_instance_valid(g):
		return
	var fr := frame_rect()
	g.draw_rect(fr, Color(1, 1, 1, 0.8), false, 2.0)
	if grid:
		for i in [1, 2]:
			var t: float = float(i) / 3.0
			g.draw_line(Vector2(fr.position.x + fr.size.x * t, fr.position.y), Vector2(fr.position.x + fr.size.x * t, fr.end.y), Color(1, 1, 1, 0.35), 1.0)
			g.draw_line(Vector2(fr.position.x, fr.position.y + fr.size.y * t), Vector2(fr.end.x, fr.position.y + fr.size.y * t), Color(1, 1, 1, 0.35), 1.0)
	var pv := _pivot_screen()
	if pv.x > -1000.0:
		for h in _handles:
			if is_instance_valid(h):
				g.draw_line(pv, (h as Control).position + (h as Control).size * 0.5, Color(0.2, 0.85, 1.0, 0.8), 2.0)
		g.draw_circle(pv, 5.0, Color(0.2, 0.85, 1.0, 0.9))


func frame_rect() -> Rect2:
	var vp := hub.get_viewport().get_visible_rect().size
	var free := Vector2(maxf(vp.x - panel_width(), 100.0), maxf(vp.y - 70.0, 100.0))
	var ratio: float = FRAMES[frame][1]
	var h := minf(free.y * 0.92, free.x * 0.94 / ratio)
	var size := Vector2(h * ratio, h)
	return Rect2(Vector2(free.x * 0.5, 8.0 + free.y * 0.5) - size * 0.5, size)


# ------------------------------------------------------------------ camera limits

## Keep the camera inside the photography space: in front of the tent, inside the room, above the floor, outside the furniture and the
## model, looking at the model. Everything in room cm; the rig works in bench units.
func constrain() -> void:
	var rig := hub.rig
	var k := Workbench.KIT_SCALE
	var base := CENTRE + Vector3(at.x, 0, at.y)
	var d := _dims()
	var lift := float(_plat.get("height", 0.0))
	var t := rig.target * k
	t = Vector3(clampf(t.x, base.x - 22.0, base.x + 22.0), clampf(t.y, 2.0, 6.0 + d.y + lift), clampf(t.z, base.z - 14.0, base.z + 14.0))
	rig.target = t / k
	var wide := _env_on
	rig.yaw = PI + clampf(wrapf(rig.yaw - PI, -PI, PI), -1.9 if wide else -1.25, 1.9 if wide else 1.25)
	rig.pitch = clampf(rig.pitch, 0.0, 1.25 if wide else 1.2)
	rig.distance = clampf(rig.distance, _min_d / k, _max_d / k)
	var dir := Vector3(sin(rig.yaw) * cos(rig.pitch), sin(rig.pitch), cos(rig.yaw) * cos(rig.pitch))
	var pos := t + dir * rig.distance * k
	var fixed := valid_camera(pos, base, d, lift)
	if fixed.distance_to(pos) > 0.01:
		var v := fixed - t
		var len := maxf(v.length(), 0.001)
		rig.distance = len / k
		rig.yaw = atan2(v.x, v.z)
		rig.pitch = clampf(asin(clampf(v.y / len, -1.0, 1.0)), 0.0, 1.3)


## The nearest allowed camera position (room cm) to `pos`.
func valid_camera(pos: Vector3, base: Vector3, d: Vector3, lift: float) -> Vector3:
	var p := pos
	p.y = clampf(p.y, 3.0, 95.0)
	if _env_on:
		p.x = clampf(p.x, base.x - 110.0, base.x + 110.0)
		p.z = clampf(p.z, base.z - 115.0, base.z + 60.0)
	else:
		p.x = clampf(p.x, base.x - 100.0, minf(base.x + 100.0, X1 - 15.0))
		p.z = clampf(p.z, maxf(-316.0, base.z - 110.0), base.z - PhotoSet.TENT_D * 0.5 + 4.0)       # never behind the room's front wall; the tent is behind this line
		if p.z > base.z - PhotoSet.TENT_D * 0.5:
			p.y = minf(p.y, PhotoSet.TENT_H - 3.0)
		for slot in ["softbox_light", "softbox_light_2"]:            # the stands
			var bb: AABB = hub.bounds(slot).grow(5.0)
			if bb.size != Vector3.ZERO and Rect2(Vector2(bb.position.x, bb.position.z), Vector2(bb.size.x, bb.size.z)).has_point(Vector2(p.x, p.z)) and p.y < bb.end.y:
				p.z = bb.position.z - 0.5
	var mb := AABB(base + Vector3(-d.x * 0.5, 0, -d.x * 0.5), Vector3(d.x, d.y + lift, d.x)).grow(3.0)       # the model with a margin (it can be turned)
	if mb.has_point(p):
		p.z = mb.position.z - 0.5
	return p


func reset_camera() -> void:
	set_angle(maxi(angle, 0) if angle < CAM_PRESETS.size() - 1 else 0)


func set_angle(i: int) -> void:
	angle = clampi(i, 0, CAM_PRESETS.size() - 1)
	if angle == CAM_PRESETS.size() - 1:
		hub.refresh_panel()
		return
	_compute_limits()
	var f := _frame_values(angle)
	hub.rig.go(cm(f["target"]), float(f["dist"]) / Workbench.KIT_SCALE, f["yaw"], f["pitch"])
	hub.refresh_panel()


# ------------------------------------------------------------------ settings

## Saved between visits in the collection's social block. Older saves (five-number lights, props by slot) are converted.
func _load_cfg() -> void:
	var c: Dictionary = hub.col.social.get("photo_cfg", {})
	backdrop = clampi(int(c.get("backdrop", backdrop)), 0, BACKDROPS.size() - 1)
	if not hub.eco.meets(int(BACKDROPS[backdrop]["need"])):
		backdrop = 0
	if String(c.get("bd_color", "")).is_valid_html_color():
		bd_custom = Color.html(String(c["bd_color"]))
	if String(c.get("panel_color", "")).is_valid_html_color():
		panel_color = Color.html(String(c["panel_color"]))
	tent_on = bool(c.get("tent", tent_on))
	platform = String(c.get("platform", platform))
	if not PhotoSet.PLATFORMS.has(platform):
		platform = "None"
	fov = clampf(float(c.get("fov", fov)), 25.0, 70.0)
	grid = bool(c.get("grid", grid))
	ambient = clampf(float(c.get("ambient", ambient)), 0.0, 0.8)
	shadows = bool(c.get("shadows", shadows))
	light_preset = String(c.get("preset", light_preset))
	var presets := PhotoSet.presets()
	if not presets.has(light_preset) and light_preset != "Custom":
		light_preset = "Product Photography"
	var base: Array = (presets[light_preset]["lights"] if presets.has(light_preset) else presets["Product Photography"]["lights"])
	lights = []
	var saved: Array = c.get("lights", [])
	for i in 4:
		lights.append(PhotoSet.light_from_data(saved[i] if i < saved.size() else null, base[i]))
	saved_lights = {}
	for k in (c.get("saved", {}) as Dictionary):
		saved_lights[k] = c["saved"][k]
	prop_items = []
	var pr = c.get("props", [])
	if pr is Array:
		for it in pr:
			if it is Dictionary and PhotoSet.PROPS.has(String(it.get("name", ""))) and prop_items.size() < PhotoSet.MAX_PROPS:
				prop_items.append({"name": String(it["name"]), "x": clampf(float(it.get("x", 0.0)), -26.0, 26.0), "z": clampf(float(it.get("z", 0.0)), -20.0, 20.0),
					"rot": float(it.get("rot", 0.0)), "scale": clampf(float(it.get("scale", 1.0)), 0.5, 1.6)})
	elif pr is Dictionary:                                     # old saves: prop name -> slot
		for k in pr:
			if PhotoSet.PROPS.has(k) and PhotoSet.PROP_SLOTS.has(pr[k]) and pr[k] != "Off":
				var o := PhotoSet.slot_offset(String(pr[k]), Vector2(24, 12))
				prop_items.append({"name": String(k), "x": -o.x, "z": o.z, "rot": 0.0, "scale": 1.0})
	sel_prop = mini(sel_prop, prop_items.size() - 1)


func _save_cfg() -> void:
	var ls := []
	for l in lights:
		ls.append(PhotoSet.light_to_data(l))
	hub.col.social["photo_cfg"] = {"backdrop": backdrop, "bd_color": bd_custom.to_html(false), "panel_color": panel_color.to_html(false), "tent": tent_on,
		"platform": platform, "props": prop_items, "fov": fov, "grid": grid, "ambient": ambient, "shadows": shadows, "preset": light_preset, "lights": ls,
		"saved": saved_lights}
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
	_feet.clear()
	_spots.clear()
	_sweep_mat = null
	_panel_mat = null
	_restore_room()
	var b: Dictionary = BACKDROPS[backdrop]
	var tent := hub.room.placed.get("light_tent") as Node3D
	if b.has("env"):
		for c in hub.room.get_children():             # the room is not part of the picture: only the model and the set
			if c is Node3D and c != _set and c != _model and (c as Node3D).visible:
				(c as Node3D).visible = false
				_env_hidden.append(c)
		_env_on = true
		PhotoSet.build_env(_set, CENTRE, String(b["env"]))
	else:
		if tent != null and tent.visible:
			tent.visible = false                        # the set brings its own tent interior
			_room_tent = tent
		var made := PhotoSet.build_tent(_set, CENTRE, PhotoSet.backdrop_color(b, bd_custom), panel_color, tent_on)
		_sweep_mat = made["sweep"]
		_panel_mat = made["panel"]
	_build_platform()
	_build_props()
	_build_lights()


func _foot() -> Vector2:
	var d := _dims()
	return Vector2(d.x, d.z)


func _build_platform() -> void:
	if not is_instance_valid(_set):
		return
	for c in _set.get_children():
		if c.name == "Platform":
			_set.remove_child(c)
			c.queue_free()
	_plat = PhotoSet.build_platform(platform, _foot())
	if not _plat.is_empty():
		var n: Node3D = _plat["node"]
		n.position = CENTRE + Vector3(at.x, 0, at.y)
		_set.add_child(n)
	_pose()


func _build_props() -> void:
	for it in prop_items:
		var n := PhotoSet.build_prop(String(it["name"]))
		n.scale *= float(it["scale"])
		n.position = CENTRE + Vector3(-float(it["x"]), 0, float(it["z"])) + Vector3(at.x, 0, at.y)
		n.rotation_degrees.y = float(it["rot"])
		n.set_meta("prop", true)
		_set.add_child(n)


const CASTER_ORDER := [0, 2, 1, 3]            # which studio lights get a shadow map first when the preset allows only some


func _on_quality() -> void:
	if not is_instance_valid(_set):
		return
	for sp in _spots:
		if is_instance_valid(sp):
			Graphics.tune_spot(sp as SpotLight3D, 1.6, 0.6)
	_apply_lights()


func _build_lights() -> void:
	_spots.clear()
	for i in 4:
		var sp := SpotLight3D.new()
		sp.name = "Light_" + String(PhotoSet.LIGHT_NAMES[i])
		sp.spot_attenuation = 0.8
		Graphics.tune_spot(sp, 1.6, 0.6)
		_set.add_child(sp)
		_spots.append(sp)
	_apply_lights()
	Graphics.listen(_on_quality)


func set_backdrop(i: int) -> bool:
	if not hub.eco.meets(int(BACKDROPS[i]["need"])):
		hub.say("Locked: reach %d followers" % BACKDROPS[i]["need"])
		return false
	backdrop = i
	_rebuild_set()
	_save_cfg()
	hub.refresh_panel()
	return true


## Everything the lights do, on the real Godot lights. Called only when a setting changes.
func _apply_lights() -> void:
	var target := CENTRE + Vector3(at.x, 6.0 + float(_plat.get("height", 0.0)), at.y)
	for i in _spots.size():
		var sp := _spots[i] as SpotLight3D
		var l: Dictionary = lights[i]
		sp.visible = bool(l["on"]) and float(l["level"]) > 0.001
		sp.light_color = PhotoSet.light_color(l)
		sp.light_energy = float(l["level"]) * 1.8
		sp.spot_angle = float(l["spread"])
		sp.spot_range = 130.0 / Workbench.KIT_SCALE
		sp.position = PhotoSet.light_pos(target, float(l["az"]), float(l["el"]))
		var dir := target - sp.position
		var up := Vector3.UP if absf(dir.normalized().y) < 0.98 else Vector3(0, 0, 1)
		sp.transform = Transform3D(Basis.looking_at(dir, up), sp.position)
		sp.shadow_enabled = shadows and CASTER_ORDER.find(i) < Graphics.effective_casters(Graphics.s)       # key and overhead first
	if _env != null:
		_env.ambient_light_energy = ambient
	for pair in [["softbox_light_2", 0], ["softbox_light", 1]]:        # the one at larger x is on the viewer's left
		var l: Dictionary = lights[pair[1]]
		hub.room.set_softbox_look(pair[0], bool(l["on"]) and not _env_on, PhotoSet.light_color(l), float(l["level"]))


## The whole lighting setup of a named preset: lights, room light and (where it says so) the backdrop.
func apply_preset(name: String) -> void:
	var presets := PhotoSet.presets()
	if not presets.has(name):
		light_preset = "Custom"
		return
	var p: Dictionary = presets[name]
	light_preset = name
	lights = []
	for l in p["lights"]:
		lights.append((l as Dictionary).duplicate(true))
	ambient = float(p["ambient"])
	var rebuild := false
	if p.has("bd") and backdrop != PhotoSet.backdrop_index(String(p["bd"])):
		backdrop = PhotoSet.backdrop_index(String(p["bd"]))
		rebuild = true
	if p.has("tent"):
		panel_color = PhotoSet.TENT_COLORS[int(p["tent"])][1]
		if _panel_mat != null:
			_panel_mat.albedo_color = panel_color
	if rebuild:
		_rebuild_set()
	else:
		_apply_lights()
	_save_cfg()


func _custom() -> void:
	light_preset = "Custom"


func _move(dx: float, dz: float) -> void:
	at = Vector2(clampf(at.x + dx, -14.0, 14.0), clampf(at.y + dz, -10.0, 10.0))
	_pose()
	_apply_lights()


# ------------------------------------------------------------------ posing on the model: selection, highlight, handles

func _editor() -> PoseEditor:
	return PoseEditor.new(hub, uid, func(): return _model.get_child(0) if is_instance_valid(_model) else null, _pose_changed, _show_joint)


func _pose_changed() -> void:
	_pose()
	_apply_lights()
	_place_handles()


## Highlight the selected joint's parts and (optionally) give it rotation handles.
func _show_joint() -> void:
	if not is_instance_valid(_model) or _model.get_child_count() == 0:
		return
	var kit := String(hub.col.model(uid).get("kit", ""))
	var jid := PoseEditor.last_joint if section == "Pose" else ""
	PoseEditor.highlight(_model.get_child(0), kit, jid)
	_clear_handles()
	if jid == "" or not PoseEditor.handles or not is_instance_valid(_guide):
		return
	var j := Articulation.joint(kit, jid)
	for i in (j.get("axes", []) as Array).size():
		var h := ColorRect.new()
		h.color = Color(0.2, 0.85, 1.0, 0.9) if i == 0 else Color(1.0, 0.7, 0.2, 0.9)
		h.custom_minimum_size = Vector2(22, 22)
		h.size = Vector2(22, 22)
		h.mouse_filter = Control.MOUSE_FILTER_STOP
		h.mouse_default_cursor_shape = Control.CURSOR_HSIZE
		h.tooltip_text = "Drag left and right: " + String(j["axes"][i]["label"])
		var lb := Label.new()
		lb.text = str(i + 1)
		lb.position = Vector2(6, 0)
		lb.add_theme_color_override("font_color", Color.BLACK)
		h.add_child(lb)
		var axis := i
		h.gui_input.connect(func(e: InputEvent):
			if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
				_drag_axis = axis if e.pressed else -1
				if not e.pressed:
					hub.col.save()
					hub.refresh_panel()
			elif e is InputEventMouseMotion and _drag_axis == axis:
				var ed := _editor()
				var cur := Articulation.angles_of(ed.pose(), Articulation.joint(kit, PoseEditor.last_joint))
				ed.set_axis(PoseEditor.last_joint, axis, float(cur[axis]) + e.relative.x * 0.6))
		hub.ui_root().add_child(h)
		_handles.append(h)


func _clear_handles() -> void:
	for h in _handles:
		if is_instance_valid(h):
			h.queue_free()
	_handles.clear()
	_drag_axis = -1


func _pivot_screen() -> Vector2:
	if _handles.is_empty() or not is_instance_valid(_model) or _model.get_child_count() == 0:
		return Vector2(-9999, -9999)
	var rec := hub.col.model(uid)
	var w := PoseEditor.pivot_world(_model.get_child(0), String(rec["kit"]), rec.get("pose", {}), PoseEditor.last_joint)
	if hub.rig.camera.is_position_behind(w):
		return Vector2(-9999, -9999)
	return hub.rig.camera.unproject_position(w)


func _place_handles() -> void:
	var pv := _pivot_screen()
	for i in _handles.size():
		var h := _handles[i] as Control
		if is_instance_valid(h):
			h.visible = pv.x > -1000.0 and is_instance_valid(_guide) and _guide.visible
			h.position = pv + Vector2(26.0 + 30.0 * i, -26.0) - h.size * 0.5


var _held := ""                      # the joint of the piece under the pressed button
var _held_at := Vector2.ZERO
var _held_from: Array = []
var _held_dirs: Array[Vector2] = []
var _held_moves := false


func dragging() -> bool:
	return _held != "" and _held_moves


## Drag a piece on the model with the left button, as on the hands-on stand. True when the event was used.
func handle(event: InputEvent) -> bool:
	if not is_instance_valid(_model) or _model.get_child_count() == 0 or is_instance_valid(_review):
		_held = ""
		return false
	var body := _model.get_child(0) as Node3D
	var kit := String(hub.col.model(uid).get("kit", ""))
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_held_moves = false
			_held = PoseEditor.pick(body, kit, hub.rig.camera, event.position)
			_held_at = event.position
			return false
		var used := dragging()
		_held = ""
		if used:
			hub.col.save()
			hub.refresh_panel()
		return used
	if event is InputEventMouseMotion and _held != "":
		var ed := _editor()
		if not _held_moves:
			if _held_at.distance_to(event.position) < 8.0:
				return false
			_held_moves = true
			PoseEditor.last_group = String(Articulation.joint(kit, _held)["module"])
			PoseEditor.last_joint = _held
			section = "Pose"
			_show_joint()
			hub.refresh_panel()
			_held_from = Articulation.angles_of(ed.pose(), Articulation.joint(kit, _held))
			_held_dirs = PoseEditor.screen_dirs(body, kit, ed.pose(), hub.rig.camera, _held, PoseEditor.picked_at)
			_held_at = event.position
		var step := PoseEditor.solve_drag(_held_dirs, event.position - _held_at)
		var want := []
		for i in _held_from.size():
			want.append(float(_held_from[i]) + float(step[i]))
		ed.set_joint(_held, want)
		return true
	return false


## A click on the model selects the joint under the pointer (the Pose section opens at once).
func click(pos: Vector2) -> void:
	if not is_instance_valid(_model) or _model.get_child_count() == 0 or frame_rect().grow(400.0).has_point(pos) == false:
		return
	var rec := hub.col.model(uid)
	var jid := PoseEditor.pick(_model.get_child(0), String(rec["kit"]), hub.rig.camera, pos)
	if jid == "":
		return
	var j := Articulation.joint(String(rec["kit"]), jid)
	PoseEditor.last_group = String(j["module"])
	PoseEditor.last_joint = jid
	section = "Pose"
	_show_joint()
	hub.refresh_panel()


# ------------------------------------------------------------------ the panel

func _tabs(box: VBoxContainer) -> void:
	var r := StationHub.row(box)
	for n in SECTIONS:
		StationHub.button(r, ("> " if n == section else "") + String(n), func():
			section = n
			_show_joint()
			hub.refresh_panel())


func panel(box: VBoxContainer) -> void:
	var rec := hub.col.model(uid)
	if rec.is_empty():
		StationHub.label(box, "The tent is empty. Bring a model:", true)
		_bring(box)
		if hub.col.models.is_empty():
			StationHub.label(box, "No finished model yet.", true)
		return
	StationHub.label(box, hub.col.label(rec))
	_tabs(box)
	box.add_child(HSeparator.new())
	match section:
		"Camera": _sec_camera(box)
		"Lighting": _sec_lighting(box)
		"Backdrop": _sec_backdrop(box)
		"Pose": _editor().panel(box)
		"Props": _sec_props(box)
		_: _sec_gallery(box, rec)
	box.add_child(HSeparator.new())
	StationHub.button(box, "TAKE PHOTOGRAPH", take).custom_minimum_size = Vector2(0, 40)


func _bring(box: VBoxContainer) -> void:
	for m in hub.col.models:
		if m["uid"] != uid:
			StationHub.button(box, "Bring " + hub.col.label(m), func():
				at = Vector2.ZERO
				yaw = 0.0
				hub.claim(m["uid"], "photo")
				_auto_frame()
				_rebuild_set()
				_show_joint()
				hub.refresh_panel())


func _slide(box: VBoxContainer, text: String, v: float, lo: float, hi: float, cb: Callable, step := 0.0) -> HSlider:
	var s := StationHub.slider(box, text, v, lo, hi, cb)
	if step > 0.0:
		s.step = step
	s.drag_ended.connect(func(_c): _save_cfg())
	return s


func _sec_camera(box: VBoxContainer) -> void:
	StationHub.label(box, "Camera: right-drag orbits, wheel zooms (kept inside the studio)", true)
	var a := StationHub.row(box)
	for i in CAM_PRESETS.size():
		StationHub.button(a, ("> " if i == angle else "") + String(CAM_PRESETS[i][0]), set_angle.bind(i))
	StationHub.button(box, "Reset camera", func():
		var keep := angle
		set_angle(0 if keep == CAM_PRESETS.size() - 1 else keep))
	StationHub.label(box, "Frame (the white line is the photograph)", true)
	var f := StationHub.row(box)
	for i in FRAMES.size():
		StationHub.button(f, ("> " if i == frame else "") + String(FRAMES[i][0]), func():
			frame = i
			if angle < CAM_PRESETS.size() - 1:
				set_angle(angle)
			else:
				hub.refresh_panel())
	_slide(box, "Lens (field of view %d)" % int(fov), fov, 25.0, 70.0, func(v):
		fov = v
		hub.rig.camera.fov = v)
	StationHub.button(box, "Thirds grid: " + ("ON" if grid else "OFF"), func():
		grid = not grid
		_save_cfg()
		hub.refresh_panel())
	StationHub.label(box, "Model on the table", true)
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


func _sec_lighting(box: VBoxContainer) -> void:
	StationHub.label(box, "Lighting setups", true)
	var pr := StationHub.row(box)
	for name in PhotoSet.PRESET_NAMES:
		StationHub.button(pr, ("> " if name == light_preset else "") + String(name), func():
			if name == "Custom":
				_custom()
			else:
				apply_preset(name)
			hub.refresh_panel())
	var sv := StationHub.row(box)
	for i in 3:
		var key := "Setup %d" % (i + 1)
		StationHub.button(sv, "Save " + str(i + 1), func():
			var ls := []
			for l in lights:
				ls.append(PhotoSet.light_to_data(l))
			saved_lights[key] = {"lights": ls, "ambient": ambient}
			_custom()
			_save_cfg()
			hub.say("Saved lighting as " + key)
			hub.refresh_panel())
		StationHub.button(sv, "Load " + str(i + 1) if saved_lights.has(key) else "Empty " + str(i + 1), func():
			if saved_lights.has(key):
				var d: Dictionary = saved_lights[key]
				var base: Array = PhotoSet.presets()["Product Photography"]["lights"]
				for j in 4:
					lights[j] = PhotoSet.light_from_data((d["lights"] as Array)[j] if j < (d["lights"] as Array).size() else null, base[j])
				ambient = float(d.get("ambient", ambient))
				_custom()
				_apply_lights()
				_save_cfg()
				hub.refresh_panel(), saved_lights.has(key))
	_slide(box, "Room light (low keeps the colours clean)", ambient, 0.0, 0.6, func(v):
		ambient = v
		_custom()
		_apply_lights())
	StationHub.button(box, "Soft shadows: " + ("ON" if shadows else "OFF"), func():
		shadows = not shadows
		_apply_lights()
		_save_cfg()
		hub.refresh_panel())
	for i in 4:
		var l: Dictionary = lights[i]
		box.add_child(HSeparator.new())
		var lr := StationHub.row(box)
		StationHub.button(lr, "%s %s" % [PhotoSet.LIGHT_NAMES[i], "ON" if l["on"] else "OFF"], func():
			lights[i]["on"] = not lights[i]["on"]
			_custom()
			_apply_lights()
			_save_cfg()
			hub.refresh_panel())
		var cp := ColorPickerButton.new()
		cp.color = l["color"]
		cp.edit_alpha = false
		cp.custom_minimum_size = Vector2(44, 26)
		cp.focus_mode = Control.FOCUS_NONE
		cp.color_changed.connect(func(c: Color):
			lights[i]["color"] = c
			_custom()
			_apply_lights())
		cp.popup_closed.connect(_save_cfg)
		lr.add_child(cp)
		StationHub.button(lr, ("> " if i == sel_light else "") + "Aim", func():
			sel_light = i
			hub.refresh_panel())
		_slide(box, "Brightness", float(l["level"]), 0.0, 2.0, func(v):
			lights[i]["level"] = v
			_custom()
			_apply_lights())
		if i == sel_light:
			var sw := StationHub.row(box)
			for c in PhotoSet.LIGHT_SWATCHES:
				StationHub.button(sw, String(c[0]), func():
					lights[i]["color"] = c[1]
					_custom()
					_apply_lights()
					_save_cfg()
					hub.refresh_panel())
			_slide(box, "Temperature (warm - cool, near-white light)", float(l["temp"]), -1.0, 1.0, func(v):
				lights[i]["temp"] = v
				_custom()
				_apply_lights())
			_slide(box, "Direction: side", float(l["az"]), -180.0, 180.0, func(v):
				lights[i]["az"] = v
				_custom()
				_apply_lights())
			_slide(box, "Direction: height", float(l["el"]), 0.0, 88.0, func(v):
				lights[i]["el"] = v
				_custom()
				_apply_lights())
			_slide(box, "Spread", float(l["spread"]), 20.0, 85.0, func(v):
				lights[i]["spread"] = v
				_custom()
				_apply_lights())


func _sec_backdrop(box: VBoxContainer) -> void:
	StationHub.label(box, "Backdrop material: the seamless back and floor", true)
	var bd := StationHub.row(box)
	for i in BACKDROPS.size():
		var b: Dictionary = BACKDROPS[i]
		if b.has("env") or b.get("custom", false):
			continue
		var locked: bool = not hub.eco.meets(int(b["need"]))
		StationHub.button(bd, ("> " if i == backdrop else "") + String(b["name"]) + (" (%d)" % b["need"] if locked else ""), set_backdrop.bind(i))
	var cr := StationHub.row(box)
	var custom_i := BACKDROPS.size() - 1
	StationHub.button(cr, ("> " if backdrop == custom_i else "") + "Custom colour", set_backdrop.bind(custom_i))
	var cp := ColorPickerButton.new()
	cp.color = bd_custom
	cp.edit_alpha = false
	cp.custom_minimum_size = Vector2(44, 26)
	cp.focus_mode = Control.FOCUS_NONE
	cp.color_changed.connect(func(c: Color):
		bd_custom = c
		if backdrop != custom_i:
			backdrop = custom_i
			_rebuild_set()
		elif _sweep_mat != null:
			_sweep_mat.albedo_color = c)
	cp.popup_closed.connect(func():
		_save_cfg()
		hub.refresh_panel())
	cr.add_child(cp)
	StationHub.label(box, "Tent interior: side and upper diffusion panels", true)
	var tr := StationHub.row(box)
	for t in PhotoSet.TENT_COLORS:
		StationHub.button(tr, String(t[0]), func():
			panel_color = t[1]
			if _panel_mat != null:
				_panel_mat.albedo_color = panel_color
			_save_cfg())
	var pcp := ColorPickerButton.new()
	pcp.color = panel_color
	pcp.edit_alpha = false
	pcp.custom_minimum_size = Vector2(44, 26)
	pcp.focus_mode = Control.FOCUS_NONE
	pcp.color_changed.connect(func(c: Color):
		panel_color = c
		if _panel_mat != null:
			_panel_mat.albedo_color = c)
	pcp.popup_closed.connect(_save_cfg)
	tr.add_child(pcp)
	StationHub.button(box, "Side and upper panels: " + ("ON" if tent_on else "OFF (open sweep)"), func():
		tent_on = not tent_on
		_rebuild_set()
		_save_cfg()
		hub.refresh_panel())
	StationHub.label(box, "Places (replace the room)", true)
	var pl := StationHub.row(box)
	for i in BACKDROPS.size():
		var b: Dictionary = BACKDROPS[i]
		if not b.has("env"):
			continue
		var locked: bool = not hub.eco.meets(int(b["need"]))
		StationHub.button(pl, ("> " if i == backdrop else "") + String(b["name"]) + (" (%d)" % b["need"] if locked else ""), set_backdrop.bind(i))
	StationHub.label(box, "Platform", true)
	var pf := StationHub.row(box)
	for n in PhotoSet.PLATFORMS:
		StationHub.button(pf, ("> " if n == platform else "") + String(n), func():
			platform = n
			_build_platform()
			_apply_lights()
			_save_cfg()
			if angle < CAM_PRESETS.size() - 1:
				set_angle(angle)
			else:
				hub.refresh_panel())


func _sec_props(box: VBoxContainer) -> void:
	StationHub.label(box, "Add a prop (up to %d)" % PhotoSet.MAX_PROPS, true)
	var ad := StationHub.row(box)
	for n in PhotoSet.PROPS:
		StationHub.button(ad, String(n), func():
			if prop_items.size() >= PhotoSet.MAX_PROPS:
				hub.say("That is enough props: remove one first")
				return
			var slot: String = PhotoSet.PROP_SLOTS[1 + prop_items.size() % (PhotoSet.PROP_SLOTS.size() - 1)]
			var o := PhotoSet.slot_offset(slot, _foot())
			prop_items.append({"name": String(n), "x": clampf(-o.x, -26.0, 26.0), "z": clampf(o.z, -20.0, 20.0), "rot": float(prop_items.size() * 37 % 90) - 30.0, "scale": 1.0})
			sel_prop = prop_items.size() - 1
			_rebuild_set()
			_save_cfg()
			hub.refresh_panel(), prop_items.size() < PhotoSet.MAX_PROPS)
	if prop_items.is_empty():
		StationHub.label(box, "No props. They are lit by the same lights as the model.", true)
		return
	StationHub.label(box, "On the set", true)
	var li := StationHub.row(box)
	for i in prop_items.size():
		StationHub.button(li, ("> " if i == sel_prop else "") + String(prop_items[i]["name"]), func():
			sel_prop = i
			hub.refresh_panel())
	if sel_prop < 0 or sel_prop >= prop_items.size():
		sel_prop = 0
	var it: Dictionary = prop_items[sel_prop]
	for spec in [["Left - right", "x", -26.0, 26.0], ["Front - back", "z", -20.0, 20.0], ["Rotation", "rot", -180.0, 180.0], ["Size", "scale", 0.5, 1.6]]:
		var key: String = spec[1]
		_slide(box, String(spec[0]), float(it[key]), float(spec[2]), float(spec[3]), func(v):
			prop_items[sel_prop][key] = v
			_refresh_props())
	var rr := StationHub.row(box)
	StationHub.button(rr, "Remove this prop", func():
		prop_items.remove_at(sel_prop)
		sel_prop = mini(sel_prop, prop_items.size() - 1)
		_rebuild_set()
		_save_cfg()
		hub.refresh_panel())
	StationHub.button(rr, "Clear all props", func():
		prop_items.clear()
		sel_prop = -1
		_rebuild_set()
		_save_cfg()
		hub.refresh_panel())


## Move the props without rebuilding the lights.
func _refresh_props() -> void:
	if not is_instance_valid(_set):
		return
	for c in _set.get_children():
		if c.has_meta("prop"):
			_set.remove_child(c)
			c.queue_free()
	_build_props()


func _sec_gallery(box: VBoxContainer, rec: Dictionary) -> void:
	StationHub.label(box, "Photographs (%d)" % hub.col.photos.size(), true)
	var gr := StationHub.row(box)
	for i in mini(hub.col.photos.size(), 8):
		var ph: Dictionary = hub.col.photos[i]
		var img := Image.new()
		if img.load_jpg_from_buffer(Marshalls.base64_to_raw(String(ph.get("thumb", "")))) == OK:
			var tr := TextureRect.new()
			tr.texture = ImageTexture.create_from_image(img)
			tr.custom_minimum_size = Vector2(64, 64)
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tr.tooltip_text = "%d/5" % int(ph.get("stars", 0))
			gr.add_child(tr)
	StationHub.label(box, "Other models", true)
	_bring(box)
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
	var kit := String(hub.col.model(uid).get("kit", ""))
	PoseEditor.highlight(_model.get_child(0), kit, "")       # the selection glow is not part of the picture
	if is_instance_valid(_guide):
		_guide.visible = false                       # the frame lines and the grid are not part of the picture
	for i in 2:
		await hub.get_tree().process_frame
	var drawn := DisplayServer.get_name() != "headless"      # nothing is drawn in headless checks
	if drawn:
		await RenderingServer.frame_post_draw
	AudioManager.get_or_create(hub.get_tree()).cue("shutter")
	var img: Image = null
	if drawn:
		img = await _hq_capture(r)                       # the real lit scene again at a higher quality: same camera, lights, pose, props
	var cropped := img != null
	var k := 1.0
	if img == null:
		var tex := hub.get_viewport().get_texture()
		img = tex.get_image() if drawn and tex != null else null
		k = float(img.get_width()) / hub.get_viewport().get_visible_rect().size.x if img != null else 1.0
	hub.set_chrome(true)
	if is_instance_valid(_guide):
		_guide.visible = true
	_show_joint()
	if img == null or img.is_empty():                    # no renderer (headless checks)
		img = Image.create(64, 64, false, Image.FORMAT_RGB8)
	else:
		if not cropped:                                       # the high quality path already cut the frame out
			img = img.get_region(Rect2i(Vector2i(r.position * k), Vector2i(r.size * k)))
		img.convert(Image.FORMAT_RGB8)
	shot = img
	_score = score(r)
	_show_review()


## Photograph at a better quality than the live preview, without touching gameplay settings for more than a moment: a second,
## larger SubViewport shares the same World3D (so the lights, shadows, pose, props, backdrop and the model's own paint are exactly
## what the preview shows), uses a copy of the preview camera, 4x/8x MSAA, a bigger shadow map and the finest shadow filter, renders
## once, and is freed. Returns the picture already cropped to the frame, or null (headless, or the preset's photo scale is 1).
func _hq_capture(r: Rect2) -> Image:
	var k := clampf(float(Graphics.s.get("photo_hq", 1.0)), 1.0, 3.0)
	var vp := hub.get_viewport()
	var base := vp.get_visible_rect().size
	var cap := 2048.0 if Graphics.is_web() else 3840.0
	k = minf(k, cap / maxf(base.x, 1.0))
	if k <= 1.05:
		return null
	var cam := hub.rig.camera
	var sv := SubViewport.new()
	sv.size = Vector2i((base * k).round())
	sv.world_3d = vp.world_3d
	sv.own_world_3d = false
	sv.transparent_bg = false
	sv.render_target_update_mode = SubViewport.UPDATE_ONCE
	sv.msaa_3d = {0: Viewport.MSAA_DISABLED, 2: Viewport.MSAA_2X, 4: Viewport.MSAA_4X, 8: Viewport.MSAA_8X}.get(Graphics.effective_photo_msaa(Graphics.s), Viewport.MSAA_2X)
	sv.positional_shadow_atlas_size = maxi(int(Graphics.s.get("atlas", 2048)), 4096 if not Graphics.is_web() else 2048)
	var c := Camera3D.new()
	c.fov = cam.fov
	c.near = cam.near
	c.far = cam.far
	c.keep_aspect = cam.keep_aspect
	c.projection = cam.projection
	c.h_offset = cam.h_offset
	c.v_offset = cam.v_offset
	c.environment = cam.environment
	sv.add_child(c)
	hub.add_child(sv)
	c.global_transform = cam.global_transform
	c.current = true
	var q := int(Graphics.s.get("filter", 2))
	Graphics._shadow_filters(mini(q + 1, 5), int(Graphics.s.get("dir_atlas", 2048)))    # a finer shadow edge for this one picture
	for i in 3:
		await hub.get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img: Image = sv.get_texture().get_image()
	Graphics._shadow_filters(q, int(Graphics.s.get("dir_atlas", 2048)))
	sv.queue_free()
	if img == null or img.is_empty():
		return null
	return img.get_region(Rect2i(Vector2i(r.position * k), Vector2i(r.size * k)))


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
	var custom: bool = ModelView.PaintArt.has_paint(rec) or not (rec.get("colors", {}) as Dictionary).is_empty() or bool(rec.get("stickers", false))
	var finish := (14 if custom else 9) + (3 if Supplies.owns(hub.col, "tweezers") else 0) + (3 if String(rec.get("topcoat", "")) != "" else 0)
	rows.append(["Finish", mini(finish, 20), 20])
	var sr := _screen_box()
	var fill := maxf(sr.size.x / r.size.x, sr.size.y / r.size.y)
	var comp := 4 if not r.grow(2.0).encloses(sr) else (20 if fill >= 0.45 and fill <= 0.92 else (13 if fill >= 0.3 else 7))
	rows.append(["Composition", comp, 20])
	rows.append(["Pose", 15 if not Articulation.is_default(rec.get("pose", {})) else 7, 15])
	var lit := 0
	var power := 0.0
	var hues := {}
	for i in 4:
		if bool(lights[i]["on"]):
			lit += [4, 3, 3, 2][i]
			power += float(lights[i]["level"])
			hues[int((lights[i]["color"] as Color).h * 12.0)] = true
	lit += 2 if power >= 1.0 and power <= 4.2 else 0
	lit += 1 if hues.size() >= 2 else 0
	rows.append(["Lighting", mini(lit, 15), 15])
	var last: Dictionary = hub.col.photos[0] if not hub.col.photos.is_empty() else {}
	rows.append(["Backdrop variety", 10 if (last.is_empty() or int(last.get("backdrop", -1)) != backdrop) else 4, 10])
	rows.append(["Angle variety", 10 if (last.is_empty() or int(last.get("angle", -1)) != angle) else 4, 10])
	var used := prop_items.size()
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
		l.append("%d%s%d" % [int(x["on"]), (x["color"] as Color).to_html(false), roundi(float(x["az"]) / 15.0)])
	return "%s|%s|%s|%s|%s" % [JSON.stringify(rec.get("pose", {})).md5_text().substr(0, 8), platform, JSON.stringify(prop_items).md5_text().substr(0, 6), ",".join(l), (PhotoSet.backdrop_color(BACKDROPS[backdrop], bd_custom)).to_html(false)]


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
		"painted": ModelView.PaintArt.has_paint(rec) or not (rec.get("colors", {}) as Dictionary).is_empty(),
		"sig": "%s|%s|%d|%d|%d|%d|%s" % [uid, JSON.stringify(rec.get("colors", {})) + String(rec.get("topcoat", "")) + ModelView.PaintArt.signature(rec), backdrop, angle, frame, roundi(wrapf(yaw, -PI, PI) / (PI / 12.0)), _scene_sig(rec)],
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
