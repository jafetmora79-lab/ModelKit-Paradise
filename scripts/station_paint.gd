class_name StationPaint
extends Station
## Painting in the real spray booth: pick a part, pick a paint, see it at once, save or discard. Paint is stored on
## the model, so it shows in the cabinet and in photographs too.

const CENTRE := Vector3(-285.0, 0.0, 52.0)
const PICK_LAYER := 1 << 19

var uid := ""
var part := ""
var colors := {}                 # working copy while at the booth
var yaw := 0.0
var _model: Node3D
var _floor := 3.0
var studio := StationPaintStudio.new()
var free := preload("res://scripts/free_paint.gd").new()


## While the build is at the painting station its module tray replaces the collection booth.
func _studio_on() -> bool:
	studio.hub = hub
	return studio.active_now()


func handle(event: InputEvent) -> bool:
	if free.on:
		return free.handle(event)
	return _studio_on() and studio.handle(event)


func title() -> String:
	return "Painting station"


func view() -> Array:
	if _studio_on():
		return studio.view()
	return [CENTRE + Vector3(0, 13, 0), 58.0, PI, 0.3, 30.0, 120.0]


var _staged := 0


func stage() -> void:
	var rec := {}
	for m in hub.col.models:
		if m["loc"] == "paint":
			rec = m
	# rebuilding the booth model stalls the game, and this runs on every station change: keep it while nothing changed
	var sig := [rec.hash(), colors.hash(), yaw, _tray_top()].hash()
	if free.on or (not _studio_on() and is_instance_valid(_model) and sig == _staged):
		return
	if is_instance_valid(_model):
		_model.free()
	_model = null
	if _studio_on():
		return
	var was := uid
	uid = String(rec.get("uid", ""))
	if rec.is_empty():
		return
	if uid != was:
		colors = (rec.get("colors", {}) as Dictionary).duplicate()
		part = ""
		yaw = 0.0
	_floor = _tray_top()
	_model = Node3D.new()
	_model.name = "BoothModel"
	hub.room.add_child(_model)
	_model.scale = Vector3.ONE * Workbench.KIT_SCALE
	_model.position = CENTRE + Vector3(0, _floor, 0)
	_model.add_child(ModelView.build(rec))
	ModelView.paint(_model.get_child(0), colors)
	(_model.get_child(0) as Node3D).rotation.y = ModelView.booth_yaw(_model.get_child(0)) + yaw
	_staged = [rec.hash(), colors.hash(), yaw, _floor].hash()       # the click shapes are only needed in the booth: enter() makes them


## Height of the booth's tray above the desk, cm.
func _tray_top() -> float:
	var booth := hub.room.placed.get("spray_booth") as Node3D
	var tray := booth.find_child("Tray", true, false) as MeshInstance3D if booth != null else null
	if tray == null:
		return 3.0
	var a: AABB = tray.global_transform * tray.get_aabb()
	return clampf(a.end.y * Workbench.KIT_SCALE, 0.5, 12.0)


func _add_pickers() -> void:
	for mi in ModelView.parts(_model.get_child(0)):
		var body := StaticBody3D.new()
		body.collision_layer = PICK_LAYER
		body.collision_mask = 0
		body.set_meta("part", String((mi as Node).name))
		var shape := CollisionShape3D.new()
		shape.shape = (mi as MeshInstance3D).mesh.create_trimesh_shape()
		body.add_child(shape)
		(mi as Node).add_child(body)


func panel_width() -> float:
	return studio.panel_width() if _studio_on() else 320.0


func process(dt: float) -> void:
	if free.on:
		free.process(dt)
	elif _studio_on():
		studio.process(dt)


func enter(arg: Variant) -> void:
	if _studio_on():
		studio.enter(arg)
		return
	if arg is String and not hub.col.model(arg).is_empty():
		uid = ""
		hub.claim(arg, "paint")
	else:
		var rec := hub.col.model(uid)
		if not rec.is_empty():
			colors = (rec.get("colors", {}) as Dictionary).duplicate()
			_repaint()
	if is_instance_valid(_model) and _model.find_children("*", "StaticBody3D", true, false).is_empty():
		_add_pickers()


func exit() -> void:
	if studio.hub != null and studio.active_now():
		studio.exit()
		return
	free.close()
	# anything not saved is dropped
	var rec := hub.col.model(uid)
	if not rec.is_empty():
		colors = (rec.get("colors", {}) as Dictionary).duplicate()
	select("")
	_repaint()


func _repaint() -> void:
	if is_instance_valid(_model):
		ModelView.paint(_model.get_child(0), colors)


func select(name: String) -> void:
	part = name
	if is_instance_valid(_model):
		ModelView.set_param(_model.get_child(0), "picked", 0.0)
		if name != "":
			ModelView.set_param(_model.get_child(0), "picked", 1.0, name)


func click(pos: Vector2) -> void:
	if _studio_on() or free.on or KitDefs.Demo.on():
		return
	var cam := hub.rig.camera
	var q := PhysicsRayQueryParameters3D.create(cam.project_ray_origin(pos), cam.project_ray_origin(pos) + cam.project_ray_normal(pos) * 500.0)
	q.collision_mask = PICK_LAYER
	var hit := hub.main.get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		select(String((hit["collider"] as Node).get_meta("part")))
		hub.refresh_panel()


## Paint the selected part, or the whole model when `whole`. An empty id restores the factory colour.
func apply(id: String, whole := false) -> void:
	if not is_instance_valid(_model):
		return
	var names: Array = ModelView.parts(_model.get_child(0)).map(func(n): return String((n as Node).name)) if whole else [part]
	for n in names:
		if n == "":
			hub.say("Click a part of the model first, or use Whole model")
			return
		if id == "":
			colors.erase(n)
		else:
			colors[n] = id
	_repaint()
	AudioManager.get_or_create(hub.get_tree()).cue("spray", -8.0)
	hub.say("Preview - press Save paint to keep it")


func save() -> void:
	var rec := hub.col.model(uid)
	if rec.is_empty():
		return
	rec["colors"] = colors.duplicate()
	hub.col.save()
	hub.say("Paint saved")


## Free paint: the whole tool box on the model in the booth.
func start_free() -> void:
	var rec := hub.col.model(uid)
	if free.on or KitDefs.Demo.on() or not free.supports(rec) or not is_instance_valid(_model):
		return
	if rec.get("colors", {}) != colors:
		save()                             # colours tried on a part are kept: they lie under the free paint
	select("")
	free.hub = hub
	free.open(self, _model, rec)
	hub.refresh_panel()


func leave_free() -> void:
	free.close()
	var v := view()
	hub._fly(v)
	stage()
	enter(null)
	hub.refresh_panel()


var _whole := false


func finish_work(why: String, done: String) -> void:
	if why == "":
		var keep := colors.duplicate()
		stage()
		colors = keep                      # an unsaved paint preview survives
		_repaint()
	hub.say(why if why != "" else done)
	hub.refresh_panel()


func panel(box: VBoxContainer) -> void:
	if _studio_on():
		studio.panel(box)
		return
	if free.on:
		free.panel(box)
		return
	var rec := hub.col.model(uid)
	if rec.is_empty():
		StationHub.label(box, "The booth is empty. Put a model in it:", true)
	else:
		StationHub.label(box, hub.col.label(rec))
	for m in hub.col.models:
		if m["uid"] != uid:
			StationHub.button(box, "Bring " + hub.col.label(m), func():
				uid = ""
				hub.claim(m["uid"], "paint")
				hub.refresh_panel())
	if hub.col.models.is_empty():
		StationHub.label(box, "No finished model yet.", true)
	if rec.is_empty():
		return
	if free.supports(rec) and not KitDefs.Demo.on():
		var fp := StationHub.button(box, "Free paint - any colour", start_free)
		fp.theme_type_variation = "Primary"
		fp.custom_minimum_size = Vector2(0, 40)
	var r := StationHub.row(box)
	StationHub.button(r, "Turn <", func():
		yaw -= PI / 8.0
		(_model.get_child(0) as Node3D).rotation.y = ModelView.booth_yaw(_model.get_child(0)) + yaw)
	StationHub.button(r, "Turn >", func():
		yaw += PI / 8.0
		(_model.get_child(0) as Node3D).rotation.y = ModelView.booth_yaw(_model.get_child(0)) + yaw)
	if KitDefs.Demo.on():
		StationHub.label(box, "The demo keeps every model in its original colours. Painting in your own colours is part of the full game.", true)
	else:
		_swatches(box, rec)
	_finishing(box, rec)


## Paint by part or for the whole model.
func _swatches(box: VBoxContainer, rec: Dictionary) -> void:
	var pick := OptionButton.new()
	pick.focus_mode = Control.FOCUS_NONE
	pick.add_item("Click a part, or choose it here")
	var names: Array = ModelView.parts(_model.get_child(0)).map(func(n): return String((n as Node).name))
	for n in names:
		pick.add_item(String(n).replace("_", " "))
	pick.selected = names.find(part) + 1
	pick.item_selected.connect(func(i): select(names[i - 1] if i > 0 else ""))
	box.add_child(pick)
	var w := StationHub.row(box)
	StationHub.button(w, ("> " if not _whole else "") + "Selected part", func():
		_whole = false
		hub.refresh_panel())
	StationHub.button(w, ("> " if _whole else "") + "Whole model", func():
		_whole = true
		hub.refresh_panel())
	StationHub.label(box, "Your paints (more at the computer)", true)
	var p := StationHub.row(box)
	for id in PaintShop.PAINTS:
		if hub.col.paints.has(id):
			var sw := Button.new()                         # a real colour swatch: the paint's colour in a metal frame
			sw.focus_mode = Control.FOCUS_ALL
			sw.tooltip_text = PaintShop.PAINTS[id][0]
			sw.custom_minimum_size = Vector2(44, 44)
			var c := PaintShop.colour(id)
			for st in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
				var f := UiStyle.box(c.lightened(0.12) if st.begins_with("hover") else c, 4, 0, Color(0.78, 0.84, 0.92) if st != "focus" else UiStyle.BRASS, 3 if st != "normal" else 2)
				if st == "focus":
					f.draw_center = false
				sw.add_theme_stylebox_override(st, f)
			sw.pressed.connect(func(): apply(id, _whole))
			p.add_child(sw)
	StationHub.label(box, "Hover a swatch for its name. Factory colour restores the original paint.", true)
	var f := StationHub.row(box)
	StationHub.button(f, "Factory colour", func(): apply("", _whole))
	StationHub.button(f, "Restore all factory", func(): apply("", true))
	box.add_child(HSeparator.new())
	var s := StationHub.row(box)
	var sv := StationHub.button(s, "Save paint", save)
	sv.theme_type_variation = "Primary"
	sv.custom_minimum_size = Vector2(150, 40)
	var dc := StationHub.button(s, "Discard changes", func():
		colors = (rec.get("colors", {}) as Dictionary).duplicate()
		_repaint()
		hub.say("Changes discarded"))
	dc.theme_type_variation = "Danger"


## Sanding, topcoats and where the model goes next.
func _finishing(box: VBoxContainer, rec: Dictionary) -> void:
	box.add_child(HSeparator.new())
	var coat := String(rec.get("topcoat", ""))
	if rec.has("q"):
		StationHub.label(box, "Build quality: %s - %s (%d / 100)" % [rec["q"]["rating"], GateQuality.rating_name(String(rec["q"]["rating"])), int(rec["q"]["score"])], true)
	StationHub.label(box, "Finish: %s build%s%s" % [Supplies.GRADES[Supplies.grade(rec)], ", sanded" if rec.get("sanded", false) else "",
		", %s topcoat" % coat if coat != "" else ""], true)
	var fin := StationHub.row(box)
	StationHub.button(fin, "Sand gate marks", func(): finish_work(Supplies.sand(hub.col, uid), "Gate marks sanded off"),
		not rec.get("sanded", false))
	for kind in ["matte", "gloss"]:
		StationHub.button(fin, "%s coat (%d)" % [kind.capitalize(), Supplies.count(hub.col, "topcoat_" + kind)],
			func(): finish_work(Supplies.topcoat(hub.col, uid, kind), "%s topcoat applied" % kind.capitalize()), coat != kind)
	var d := StationHub.row(box)
	StationHub.button(d, "Display cabinet", func():
		save()
		hub.go("cabinet", {"place": uid}))
	StationHub.button(d, "Photograph", func():
		save()
		hub.go("photo", uid))
	StationHub.button(d, "Put away", func():
		save()
		hub.send_home(uid)
		hub.refresh_world()
		hub.refresh_panel())
