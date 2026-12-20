extends Node3D
## Review-only kit viewer (packaged by tools/magnafit/rollout/package_review.py into the review build; never part of the game).
## Mouse only: drag = orbit, wheel = zoom, buttons below. Shows each kit's NEW production model, its LEGACY (previous) model, or both.
const GROUP := ["wolf", "rhino", "lion", "scorpion", "cheetah", "hyena", "panther", "bull", "lobster", "ironjaw", "rex", "ironcrest", "riftspine", "shatterback", "hellhorn", "phantom", "ravager", "bastion", "velocity", "eclipse"]
var idx := 0
var mode := "both"          # new | legacy | both
var info := {}
var holder := Node3D.new()
var cam := Camera3D.new()
var yaw := 0.6
var pitch := 0.25
var dist := 18.0
var target := Vector3(0, 3, 0)
var label := Label.new()
var drag := false

func _ready() -> void:
	if FileAccess.file_exists("res://review_info.json"):
		info = JSON.parse_string(FileAccess.get_file_as_string("res://review_info.json"))
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.80, 0.83, 0.88)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.78, 0.78, 0.82)
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.8, 0.6, 0)
	add_child(sun)
	add_child(holder)
	add_child(cam)
	var ui := CanvasLayer.new()
	add_child(ui)
	var bar := HBoxContainer.new()
	bar.position = Vector2(12, 10)
	ui.add_child(bar)
	for spec in [["< Prev", "prev"], ["Next >", "next"], ["New", "new"], ["Previous version", "legacy"], ["Side by side", "both"], ["Quit", "quit"]]:
		var b := Button.new()
		b.text = spec[0]
		b.pressed.connect(_on.bind(spec[1]))
		bar.add_child(b)
	label.position = Vector2(14, 56)
	label.add_theme_color_override("font_color", Color(0.1, 0.1, 0.15))
	label.add_theme_font_size_override("font_size", 16)
	ui.add_child(label)
	_show()

func _on(what: String) -> void:
	match what:
		"prev": idx = (idx - 1 + GROUP.size()) % GROUP.size()
		"next": idx = (idx + 1) % GROUP.size()
		"quit": get_tree().quit()
		_: mode = what
	_show()

func _material(id: String) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = load("res://assets/kits/%s/%s_albedo.png" % [id, id]) as Texture2D
	m.roughness = 0.6
	return m

func _model(id: String, legacy: bool) -> Node3D:
	var path := "res://assets/kits/%s_legacy/%s_legacy_blockout.glb" % [id, id] if legacy else "res://assets/kits/%s/%s_blockout.glb" % [id, id]
	var n := (load(path) as PackedScene).instantiate() as Node3D
	var mat := _material(id)
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		for s in m.mesh.get_surface_count():
			var sm := m.mesh.surface_get_material(s)
			if legacy or sm == null or not sm.resource_name.begins_with("INT_"):
				m.set_surface_override_material(s, mat)
	return n

func _show() -> void:
	for c in holder.get_children():
		c.queue_free()
	var id: String = GROUP[idx]
	var has_legacy := ResourceLoader.exists("res://assets/kits/%s_legacy/%s_legacy_blockout.glb" % [id, id])
	var variants := []
	if mode != "legacy" or not has_legacy:
		variants.append(false)
	if has_legacy and mode != "new":
		variants.append(true)
	var span := 0.0
	var boxes := []
	for v in variants:
		var n := _model(id, v)
		holder.add_child(n)
		var bb := AABB()
		var first := true
		for mi in n.find_children("*", "MeshInstance3D", true, false):
			var a := (mi as MeshInstance3D).global_transform * (mi as MeshInstance3D).get_aabb()
			bb = a if first else bb.merge(a)
			first = false
		boxes.append(bb)
		span = maxf(span, bb.size.length())
	var x := 0.0
	for i in variants.size():
		var n := holder.get_child(i) as Node3D
		var bb: AABB = boxes[i]
		n.position = Vector3(x - bb.get_center().x, -bb.position.y, -bb.get_center().z)
		x += span * 0.9
	var ctr := Vector3((x - span * 0.9) * 0.5, span * 0.25, 0)
	target = ctr
	dist = span * (1.15 + 0.55 * (variants.size() - 1))
	_cam()
	var d: Dictionary = info.get(id, {})
	var lines: PackedStringArray = PackedStringArray([ "%d / %d   %s%s" % [idx + 1, GROUP.size(), id.to_upper(), "   (left: previous, right: new)" if variants.size() == 2 else ""] ])
	for l in d.get("lines", ["no review info"]):
		lines.append(String(l))
	label.text = "\n".join(lines)

func _cam() -> void:
	cam.global_position = target + Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * dist
	cam.look_at(target, Vector3.UP)

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseButton:
		var mb := e as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			drag = mb.pressed
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			dist *= 0.9
			_cam()
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			dist *= 1.1
			_cam()
	elif e is InputEventMouseMotion and drag:
		var mm := e as InputEventMouseMotion
		yaw -= mm.relative.x * 0.008
		pitch = clampf(pitch + mm.relative.y * 0.006, -0.6, 1.3)
		_cam()
