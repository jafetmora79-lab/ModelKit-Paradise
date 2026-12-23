class_name StationCabinet
extends Station
## The glass display cabinet: twenty compartments (rows A - F of three and G1, G2 below them, A1 top left), each with its own LED
## strip. Models stand in them at true size; one that does not fit is refused, never shrunk.

## usable inside of a compartment, cm
const ROOM_X := 39.5
const ROOM_Y := 21.0
const ROOM_Z := 21.0
const LED_PRESETS := [["Warm white", "#ffd9a8"], ["Cool white", "#dfeaff"], ["Red", "#ff3b30"], ["Blue", "#2f6bff"],
	["Cyan", "#20d8ff"], ["Purple", "#a24bff"], ["Green", "#3dff7a"], ["Amber", "#ffab30"]]

var slot := "A1"
var preview := {}                # {uid, yaw, dx, dz} while trying a model in the selected compartment
var moving := ""                 # uid waiting for a new compartment
var _ghost: Node3D
var _frame: Node3D
var _lamp: OmniLight3D


func title() -> String:
	return "Display cabinet - compartment %s" % slot


func view() -> Array:
	# on the cabinet's own axis: x 240, y 10 (middle of the body, -76..96), looking along +z at its front, pitch 0; the target is the middle of its depth
	# (z 79). Narrow lens from further back, picture shifted clear of the side panel by the hub with an off-axis frustum (the camera does not move sideways).
	return [Vector3(240, 10, 79), 244.0, PI, 0.0, 90.0, 420.0, 48.0]


func enter(arg: Variant) -> void:
	if arg is String and Collection.slot_index(arg) >= 0:
		slot = arg
	elif arg is Dictionary:                        # {"place": uid}
		var m := hub.col.model(String(arg.get("place", "")))
		if not m.is_empty():
			slot = _free_slot(m)
			_try(m)
			if not hub.col.in_slot(slot).is_empty() and hub.col.in_slot(slot)["uid"] != m["uid"]:
				hub.say("Every compartment is full - take a model down first")
	hub.hide_furniture("tool_cabinet")
	hub.room.set_door("Door_L", true)
	hub.room.set_door("Door_R", true)
	_mark()


func exit() -> void:
	_drop_preview()
	moving = ""
	for n in [_frame, _lamp]:
		if is_instance_valid(n):
			n.queue_free()
	_frame = null
	_lamp = null
	hub.room.set_door("Door_L", false)
	hub.room.set_door("Door_R", false)


func _marks() -> Array:
	return hub.room.display_slots()


func _mark_of(id: String) -> Node3D:
	return _marks()[Collection.slot_index(id)] as Node3D


func _free_slot(m: Dictionary) -> String:
	if String(m["slot"]) != "" and hub.col.in_slot(m["slot"]).is_empty():
		return m["slot"]
	for i in _marks().size():
		if hub.col.in_slot(Collection.slot_id(i)).is_empty():
			return Collection.slot_id(i)
	return slot


## Thin lit frame round the chosen compartment, and the one real light the cabinet uses (none of the others cost more
## than their glowing strip).
func _mark() -> void:
	if is_instance_valid(_frame):
		_frame.queue_free()
	var mark := _mark_of(slot)
	_frame = Node3D.new()
	mark.get_parent().add_child(_frame)
	_frame.position = mark.position + Vector3(0, 0, 11.0)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color("83f5ff")
	var bars := []
	for x in [-1.0, 1.0]:
		for y in [-1.0, 1.0]:
			bars.append([Vector3(3.6, 0.46, 0.36), Vector3(x * 18.0, 10.8 + y * 10.25, 0)])
			bars.append([Vector3(0.46, 2.5, 0.36), Vector3(x * 19.57, 10.8 + y * 8.77, 0)])
	for bar in bars:
		var mi := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = bar[0]
		mi.mesh = b
		mi.position = bar[1]
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_frame.add_child(mi)
	_light()


func _light() -> void:
	if is_instance_valid(_lamp):
		_lamp.free()
		_lamp = null
	var l := hub.col.led(slot)
	if not bool(l["on"]):
		return
	var mark := _mark_of(slot)
	_lamp = OmniLight3D.new()
	_lamp.name = "SelectedLamp"
	mark.get_parent().add_child(_lamp)
	_lamp.position = mark.position + Vector3(0, 17.0, 6.0)
	_lamp.omni_range = 26.0 / Workbench.KIT_SCALE
	_lamp.light_color = Color("fff6ea")
	_lamp.light_energy = 0.52 * float(l["level"])


# ------------------------------------------------------------------ trying a model in a compartment

func _try(m: Dictionary) -> void:
	_drop_preview()
	var model := ModelView.build(m)
	var yaw := 0.0
	if not fits(ModelView.cabinet_size(model, yaw)):
		for y in [PI / 2.0, -PI / 2.0, PI / 4.0, -PI / 4.0]:
			if fits(ModelView.cabinet_size(model, y)):
				yaw = y
				break
	model.free()
	preview = {"uid": m["uid"], "yaw": yaw, "dx": 0.0, "dz": 0.0}
	_show_preview()


static func fits(size_units: Vector3) -> bool:
	var s := size_units * Workbench.KIT_SCALE
	return s.x <= ROOM_X and s.y <= ROOM_Y and s.z <= ROOM_Z


## Keep a model inside the compartment walls.
static func clamp_offset(size_units: Vector3, dx: float, dz: float) -> Vector2:
	var s := size_units * Workbench.KIT_SCALE
	var mx := maxf((ROOM_X - s.x) / 2.0, 0.0)
	var mz := maxf((ROOM_Z - s.z) / 2.0, 0.0)
	return Vector2(clampf(dx, -mx, mx), clampf(dz, -mz, mz))


func _preview_fits() -> bool:
	return is_instance_valid(_ghost) and fits(ModelView.cabinet_size(_ghost.get_child(0), float(preview["yaw"])))


func _show_preview() -> void:
	if is_instance_valid(_ghost):
		_ghost.free()
	var m := hub.col.model(String(preview["uid"]))
	_ghost = hub.room.stand_record(_mark_of(slot), m, preview)
	# while a model already in this compartment is being adjusted, show only the preview
	for c in _mark_of(slot).get_children():
		if c != _ghost:
			(c as Node3D).visible = false


func _drop_preview() -> void:
	if is_instance_valid(_ghost):
		for c in _ghost.get_parent().get_children():
			(c as Node3D).visible = true
		_ghost.free()
	_ghost = null
	preview = {}


func _adjust(turn: float, mx: float, mz: float) -> void:
	if preview.is_empty():
		var m := hub.col.in_slot(slot)
		if m.is_empty():
			return
		preview = {"uid": m["uid"], "yaw": float(m["yaw"]), "dx": float(m["dx"]), "dz": float(m["dz"])}
		_show_preview()
	preview["yaw"] = wrapf(float(preview["yaw"]) + turn, -PI, PI)
	var size := ModelView.cabinet_size(_ghost.get_child(0), float(preview["yaw"]))
	var at := clamp_offset(size, float(preview["dx"]) + mx, float(preview["dz"]) + mz)
	preview["dx"] = at.x
	preview["dz"] = at.y
	_show_preview()
	hub.refresh_panel()


func confirm() -> bool:
	if preview.is_empty() or not _preview_fits():
		return false
	var p := preview.duplicate()
	var there := hub.col.in_slot(slot)
	if not there.is_empty() and there["uid"] != p["uid"]:
		return false
	_drop_preview()
	var m := hub.col.model(String(p["uid"]))
	m["yaw"] = p["yaw"]
	m["dx"] = p["dx"]
	m["dz"] = p["dz"]
	var ok := hub.col.move(String(p["uid"]), "cabinet", slot)
	moving = ""
	hub.refresh_world()
	_mark()
	if ok:
		AudioManager.get_or_create(hub.get_tree()).cue("glass", -10.0)
	hub.say("Placed in %s" % slot if ok else "That compartment is taken")
	hub.refresh_panel()
	return ok


func pick(id: String) -> void:
	_drop_preview()
	slot = id
	hub.message = ""
	if moving != "" and hub.col.in_slot(id).is_empty():
		_try(hub.col.model(moving))
		if _preview_fits():
			confirm()
			return
		hub.say("It does not fit compartment " + id)
	_mark()
	hub.refresh_panel()


func click(pos: Vector2) -> void:
	var best := ""
	var near := 1e18
	for i in _marks().size():
		var at := (_marks()[i] as Node3D).global_position * Workbench.KIT_SCALE
		var d := ray_cm(pos, AABB(at - Vector3(20, 0, 9), Vector3(40, 21.5, 18)))
		if d >= 0.0 and d < near:
			near = d
			best = Collection.slot_id(i)
	if best != "":
		pick(best)


# ------------------------------------------------------------------ lights

func set_led(on: bool, color: Color, level: float, all := false) -> void:
	var ids: Array = range(_marks().size()).map(func(i): return Collection.slot_id(i)) if all else [slot]
	for id in ids:
		hub.col.set_led(id, on, color, level)
	hub.col.save()
	hub.room.apply_leds(hub.col)
	_light()


# ------------------------------------------------------------------ panel

func panel(box: VBoxContainer) -> void:
	var grid := GridContainer.new()
	grid.columns = 3
	box.add_child(grid)
	for i in _marks().size():
		var id := Collection.slot_id(i)
		var b := StationHub.button(grid, id + (" *" if not hub.col.in_slot(id).is_empty() else ""), pick.bind(id))
		b.custom_minimum_size = Vector2(78, 24)
		if id == slot:
			b.add_theme_color_override("font_color", Color(1.0, 0.75, 0.3))
	box.add_child(HSeparator.new())
	var there := hub.col.in_slot(slot)
	if moving != "":
		StationHub.label(box, "Click an empty compartment to move the model there.")
		StationHub.button(box, "Cancel the move", func():
			moving = ""
			hub.refresh_panel())
	if not preview.is_empty():
		var m := hub.col.model(String(preview["uid"]))
		StationHub.label(box, "Trying: " + hub.col.label(m))
		var size := ModelView.cabinet_size(_ghost.get_child(0), float(preview["yaw"])) * Workbench.KIT_SCALE
		StationHub.label(box, "%d x %d x %d cm" % [roundi(size.x), roundi(size.y), roundi(size.z)], true)
		if not _preview_fits():
			StationHub.label(box, "Does not fit this compartment at this angle. Turn it, or keep it in storage.")
		_adjust_buttons(box)
		var r := StationHub.row(box)
		StationHub.button(r, "Confirm placement", confirm, _preview_fits())
		StationHub.button(r, "Cancel", func():
			_drop_preview()
			hub.refresh_world()
			hub.refresh_panel())
	elif not there.is_empty():
		StationHub.label(box, hub.col.label(there))
		_adjust_buttons(box)
		var r := StationHub.row(box)
		StationHub.button(r, "Move", func():
			moving = there["uid"]
			hub.refresh_panel())
		StationHub.button(r, "To storage", func():
			hub.col.move(there["uid"], "storage")
			hub.refresh_world()
			hub.refresh_panel())
		if ArticulationTuned.has(String(there["kit"])):
			StationHub.button(r, "Move its parts", hub.go.bind("play", there["uid"]))
		StationHub.button(r, "Photograph", hub.go.bind("photo", there["uid"]))
		StationHub.button(r, "Paint", hub.go.bind("paint", there["uid"]))
	else:
		StationHub.label(box, "Empty. Place a model:", true)
		var any := false
		for m in hub.col.models:
			if m["loc"] != "cabinet":
				any = true
				StationHub.button(box, "%s (%s)" % [hub.col.label(m), hub.col.where(m)], func():
					_try(m)
					hub.refresh_panel())
		if not any:
			StationHub.label(box, "No finished model is waiting. Complete a build at the workbench.", true)
	_led_panel(box)


func _adjust_buttons(box: VBoxContainer) -> void:
	var r := StationHub.row(box)
	StationHub.button(r, "Turn <", _adjust.bind(-PI / 12.0, 0.0, 0.0))
	StationHub.button(r, "Turn >", _adjust.bind(PI / 12.0, 0.0, 0.0))
	StationHub.button(r, "Left", _adjust.bind(0.0, -1.0, 0.0))         # the cabinet faces the player: its -x is screen left
	StationHub.button(r, "Right", _adjust.bind(0.0, 1.0, 0.0))
	StationHub.button(r, "Forward", _adjust.bind(0.0, 0.0, 1.0))
	StationHub.button(r, "Back", _adjust.bind(0.0, 0.0, -1.0))
	if not preview.is_empty() and not hub.col.in_slot(slot).is_empty() and hub.col.in_slot(slot)["uid"] == preview["uid"]:
		StationHub.button(r, "Keep this position", confirm, _preview_fits())


func _led_panel(box: VBoxContainer) -> void:
	box.add_child(HSeparator.new())
	var l := hub.col.led(slot)
	var color := Color(String(l["color"]))
	var level := float(l["level"])
	var on := bool(l["on"])
	StationHub.label(box, "LED strip %s" % slot, true)
	var r := StationHub.row(box)
	StationHub.button(r, "Light: " + ("ON" if on else "OFF"), func():
		set_led(not on, color, level)
		hub.refresh_panel())
	var sw := StationHub.row(box)
	for p in LED_PRESETS:
		var b := StationHub.button(sw, "", func():
			set_led(true, Color(String(p[1])), level)
			hub.refresh_panel())
		b.name = "Led" + String(p[0]).replace(" ", "")
		b.tooltip_text = p[0]
		b.custom_minimum_size = Vector2(28, 26)
		var now := color.is_equal_approx(Color(String(p[1])))
		for st in ["normal", "hover", "pressed"]:
			b.add_theme_stylebox_override(st, OsUi.sb(Color(String(p[1])), 7, 2, OsUi.TEXT if now else OsUi.LINE, 2 if now else 1))
	var custom := ColorPickerButton.new()
	custom.text = "Custom colour"
	custom.color = color
	custom.edit_alpha = false
	custom.focus_mode = Control.FOCUS_NONE
	custom.custom_minimum_size = Vector2(130, 28)
	custom.color_changed.connect(func(c): set_led(true, c, float(hub.col.led(slot)["level"])))
	r.add_child(custom)
	StationHub.slider(box, "Brightness", level, 0.1, 1.0, func(v):
		set_led(true, Color(String(hub.col.led(slot)["color"])), v))
	var r2 := StationHub.row(box)
	StationHub.button(r2, "Apply to whole cabinet", func():
		var now := hub.col.led(slot)
		set_led(bool(now["on"]), Color(String(now["color"])), float(now["level"]), true))
	StationHub.button(r2, "All off", func():
		set_led(false, color, level, true)
		hub.refresh_panel())
