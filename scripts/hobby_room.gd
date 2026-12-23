class_name HobbyRoom
extends Node3D
## The modern hobby and gaming studio around the workbench: matte charcoal, graphite, light grey and off-white; powder-coated metal,
## aluminium, tempered glass, laminate; subtle cyan accent. No gameplay depends on anything built here (the desk collision lives in Workbench).
##
## Every furniture piece is a SLOT described in assets/room/manifest.json (size, orientation, function, collision, movable parts, materials).
## If assets/room/<id>.glb exists it is loaded, fitted to the slot and configured (glass, LED, screen materials; surface colliders), otherwise a
## plain procedural placeholder stands there. Placeholders are temporary and deliberately simple: the final art comes from supplied Meshy GLBs.
## 1 unit = 1 cm. Desk plane y = 0, floor y = FLOOR. Lighting is generated here and in Workshop, never baked.

const MANIFEST := "res://assets/room/manifest.json"
const SETTINGS_PATH := "user://room.json"
const FLOOR := -76.0
const CEIL := 174.0
const X0 := -375.0                 # the room grew by about a quarter (was 680 x 425 cm) so every station has air around it
const X1 := 375.0
const Z0 := -385.0
const Z1 := 95.0
## The furniture adapts to the gameplay, never the other way round: the desk top is the play area of Workbench (its own
## bench-local rectangle, HALF_X x HALF_Z around the origin) plus a 1 cm rim. Replacing the desk model changes none of the physics,
## camera or input code, which only know Workbench's constants.
const WINDOW_HX := 96.0                      # the opening in the back wall, behind the 200 x 120 frame
const WINDOW_Y0 := 18.0
const WINDOW_Y1 := 130.0
const ORGANIZER_AT := Vector3(-82.0, 0.0, 37.0)   # centimetres, like everything in the room
const DESK_HX := Workbench.HALF_X + 1.0      # workbench top: 240 x 110 cm, in bench units (the room itself is in cm)
const DESK_HZ := Workbench.HALF_Z + 1.0

## material name -> metallic, roughness, specular: painted steel, brushed metal, moulded plastic, fabric
const FINISH := {"m_graphite": [0.45, 0.46, 0.5], "m_silver": [0.8, 0.30, 0.6], "m_satin": [0.35, 0.36, 0.55], "m_white": [0.0, 0.46, 0.45],
	"m_dark": [0.0, 0.62, 0.35], "m_office_chair": [0.0, 0.96, 0.12], "m_rug": [0.0, 1.0, 0.05], "m_bead": [0.0, 1.0, 0.05]}
## Atmosphere presets. The task light over the bench stays neutral white in every preset (plastic colours must stay accurate).
const PRESETS := {
	"day": {"ambient": Color(0.70, 0.72, 0.75), "ambient_e": 0.42, "window": Color(0.92, 0.96, 1.0), "day_e": 0.55,
		"fill": Color(0.95, 0.97, 1.0), "fill_e": 0.20, "lamp_e": 0.95, "task_e": 0.30},
	"evening": {"ambient": Color(0.52, 0.45, 0.46), "ambient_e": 0.35, "window": Color(1.0, 0.62, 0.38), "day_e": 0.42,
		"fill": Color(1.0, 0.72, 0.55), "fill_e": 0.12, "lamp_e": 1.15, "task_e": 0.36},
	"rain": {"ambient": Color(0.52, 0.57, 0.64), "ambient_e": 0.38, "window": Color(0.62, 0.70, 0.80), "day_e": 0.30,
		"fill": Color(0.75, 0.82, 0.95), "fill_e": 0.14, "lamp_e": 1.05, "task_e": 0.34},
	"night": {"ambient": Color(0.30, 0.34, 0.50), "ambient_e": 0.30, "window": Color(0.45, 0.55, 0.85), "day_e": 0.16,
		"fill": Color(0.62, 0.68, 0.95), "fill_e": 0.10, "lamp_e": 1.25, "task_e": 0.38},
}
const VIEW_FADE := 1.6                     # seconds to cross-fade the window between presets
## What is outside the window under each preset (assets/shaders/window_view.gdshader).
const VIEWS := {
	"day": {"sky_top": Color(0.36, 0.58, 0.88), "sky_low": Color(0.80, 0.88, 0.96), "far_col": Color(0.60, 0.68, 0.79),
		"house_col": Color(0.66, 0.60, 0.56), "roof_col": Color(0.45, 0.28, 0.24), "tree_col": Color(0.22, 0.40, 0.24), "lit": 0.0, "cloud": 0.55, "rain": 0.0},
	"evening": {"sky_top": Color(0.20, 0.22, 0.42), "sky_low": Color(0.98, 0.56, 0.32), "far_col": Color(0.38, 0.27, 0.38),
		"house_col": Color(0.25, 0.18, 0.23), "roof_col": Color(0.16, 0.10, 0.14), "tree_col": Color(0.08, 0.11, 0.11), "lit": 0.55, "cloud": 0.35, "rain": 0.0},
	"rain": {"sky_top": Color(0.36, 0.41, 0.48), "sky_low": Color(0.62, 0.66, 0.71), "far_col": Color(0.46, 0.51, 0.57),
		"house_col": Color(0.36, 0.36, 0.38), "roof_col": Color(0.24, 0.22, 0.23), "tree_col": Color(0.16, 0.25, 0.20), "lit": 0.22, "cloud": 0.9, "rain": 1.0},
	"night": {"sky_top": Color(0.03, 0.05, 0.14), "sky_low": Color(0.10, 0.14, 0.30), "far_col": Color(0.08, 0.10, 0.20),
		"house_col": Color(0.10, 0.11, 0.18), "roof_col": Color(0.06, 0.06, 0.10), "tree_col": Color(0.04, 0.07, 0.08), "lit": 0.7, "cloud": 0.2, "rain": 0.0},
}
## (night reuses the evening colours, darkened; they only show during a cross-fade)
## Accent colours offered in the lighting menu.
const ACCENTS := {"Cyan": Color(0.10, 0.80, 1.0), "Blue": Color(0.20, 0.35, 1.0), "Violet": Color(0.60, 0.30, 1.0),
	"Green": Color(0.15, 0.95, 0.55), "Amber": Color(1.0, 0.65, 0.20), "White": Color(0.95, 0.97, 1.0)}

var manifest := {}                 # slot id -> manifest entry
var placed := {}                   # slot id (or id_2, id_3 for further instances) -> Node3D
var from_asset := {}               # same keys -> true when a supplied GLB is in use
var preset := "day"
var accent := ACCENTS["Cyan"]
var _window_mat: ShaderMaterial
var _drops_mat: ShaderMaterial
var _drops: MeshInstance3D
var _view_ready := false
var _view_tween: Tween
var _daylight: OmniLight3D
var _accent_mat: StandardMaterial3D
var _led_white: StandardMaterial3D
var _glass: StandardMaterial3D
var _diffuser: StandardMaterial3D       # white fabric and opal panels: lit from Godot, never baked
var _diffuser_off: StandardMaterial3D
var _accent_lights: Array[OmniLight3D] = []
var _task: SpotLight3D
var _mats := {}
var _colours := {}


func _exit_tree() -> void:
	AudioManager.get_or_create(get_tree()).set_rain(false)


## Build the whole room.
func build() -> void:
	name = "HobbyRoom"
	await FrameBudget.breathe()
	_load_manifest()
	await FrameBudget.breathe()
	_load_settings()
	await FrameBudget.breathe()
	_materials()
	await FrameBudget.breathe()
	await _architecture()
	await FrameBudget.breathe()
	await _stations()
	await FrameBudget.breathe()
	await _lights()
	await FrameBudget.breathe()
	apply_preset(preset)
	await FrameBudget.breathe()
	set_accent(accent, false)
	await FrameBudget.breathe()


## The supplied room assets (read ahead on worker threads while the delivery screen runs).
static func asset_paths() -> Array:
	var out := []
	var d = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
	if d is Dictionary:
		for s in d["slots"]:
			out.append("res://assets/room/%s.glb" % String(s["id"]))
	return out


func _load_manifest() -> void:
	var txt := FileAccess.get_file_as_string(MANIFEST)
	var d = JSON.parse_string(txt) if txt != "" else null
	if d is Dictionary:
		for s in d["slots"]:
			manifest[String(s["id"])] = s


func _load_settings() -> void:
	var d := SafeSave.read(Profile.path("room.json"))
	if not d.is_empty():
		if PRESETS.has(String(d.get("preset", ""))):
			preset = d["preset"]
		var a = d.get("accent", null)
		if a is Array and a.size() == 3:
			accent = Color(float(a[0]), float(a[1]), float(a[2]))


func save_settings() -> void:
	SafeSave.write(Profile.path("room.json"), {"preset": preset, "accent": [accent.r, accent.g, accent.b]})


# ------------------------------------------------------------------ materials

func _mat(c: Color, rough := 0.7, metal := 0.0) -> StandardMaterial3D:
	var key := "%s_%s_%s" % [c.to_html(), rough, metal]
	if not _mats.has(key):
		_mats[key] = Workshop.std(c, rough, metal)
	return _mats[key]


func _materials() -> void:
	_window_mat = ShaderMaterial.new()
	_window_mat.shader = load("res://assets/shaders/window_view.gdshader")
	_window_mat.set_shader_parameter("layer0d", preload("res://assets/room/harbor/layer0d.png"))
	_window_mat.set_shader_parameter("layer0n", preload("res://assets/room/harbor/layer0n.png"))
	_window_mat.set_shader_parameter("layer1d", preload("res://assets/room/harbor/layer1d.png"))
	_window_mat.set_shader_parameter("layer1n", preload("res://assets/room/harbor/layer1n.png"))
	_window_mat.set_shader_parameter("layer2d", preload("res://assets/room/harbor/layer2d.png"))
	_window_mat.set_shader_parameter("layer2n", preload("res://assets/room/harbor/layer2n.png"))
	_drops_mat = ShaderMaterial.new()
	_drops_mat.shader = load("res://assets/shaders/window_rain.gdshader")
	_accent_mat = Workshop.std(Color(0.05, 0.05, 0.06), 0.5)
	_accent_mat.emission_enabled = true
	_accent_mat.emission_energy_multiplier = 1.6
	_led_white = Workshop.std(Color(0.96, 0.97, 1.0), 0.5)
	_led_white.emission_enabled = true
	_led_white.emission = Color(0.96, 0.97, 1.0)
	_led_white.emission_energy_multiplier = 1.4
	_diffuser = Workshop.std(Color(0.93, 0.94, 0.95), 0.85)
	_diffuser.emission_enabled = true
	_diffuser.emission = Color(0.97, 0.98, 1.0)
	_diffuser.emission_energy_multiplier = 0.9
	_diffuser_off = Workshop.std(Color(0.80, 0.81, 0.83), 0.9)
	_glass = StandardMaterial3D.new()
	_glass.albedo_color = Color(0.78, 0.88, 0.95, 0.14)
	_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_glass.roughness = 0.04
	_glass.metallic_specular = 0.9


func _graphite() -> StandardMaterial3D:
	return _mat(Color(0.17, 0.18, 0.20), 0.55, 0.35)           # powder-coated steel


func _laminate() -> StandardMaterial3D:
	return _mat(Color(0.80, 0.81, 0.82), 0.6)


func _alu() -> StandardMaterial3D:
	return _mat(Color(0.70, 0.72, 0.75), 0.35, 0.85)


## Large matte floor tiles with a fine speckle: enough texture to give the floor scale, quiet enough to stay behind.
func _floor_material() -> StandardMaterial3D:
	var w := 256
	var img := Image.create(w, w, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for y in w:
		for x in w:
			var tone := 1.0 if ((x < w / 2) == (y < w / 2)) else 0.955      # alternate tiles
			var k := tone + (rng.randf() - 0.5) * 0.07
			if x % (w / 2) < 2 or y % (w / 2) < 2:
				k *= 0.80                                                       # joint
			img.set_pixel(x, y, Color(0.50 * k, 0.47 * k, 0.43 * k))
	img.generate_mipmaps()
	var m := Workshop.std(Color.WHITE, 0.72)
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.uv1_triplanar = true
	m.uv1_scale = Vector3.ONE / 120.0                    # object space is centimetres: 60 cm tiles
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


## A flat, unlit dark patch with soft edges. `soft` is the share of each half that fades out.
func _shade(size: Vector2, pos: Vector3, rot: Vector3, strength: float, edge_only: bool) -> void:
	var key := "shade_%s_%s" % [strength, edge_only]
	if not _mats.has(key):
		var n := 64
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		for y in n:
			for x in n:
				var a := 0.0
				if edge_only:                          # darkest at v = 1 (the corner of the room), gone at v = 0
					a = pow((y + 0.5) / n, 2.2)
				else:                                  # soft rounded rectangle
					var q := Vector2(absf((x + 0.5) / n * 2.0 - 1.0), absf((y + 0.5) / n * 2.0 - 1.0))
					var out := Vector2(maxf(q.x - 0.45, 0.0), maxf(q.y - 0.45, 0.0)).length()
					a = 1.0 - smoothstep(0.0, 0.55, out)
				img.set_pixel(x, y, Color(0, 0, 0, a * strength))
		var m := StandardMaterial3D.new()
		m.albedo_texture = ImageTexture.create_from_image(img)
		m.texture_repeat = false
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.render_priority = -1
		_mats[key] = m
	var mi := MeshInstance3D.new()
	mi.name = "Shade"
	var quad := QuadMesh.new()
	quad.size = size
	mi.mesh = quad
	mi.material_override = _mats[key]
	mi.position = pos
	mi.rotation = rot
	add_child(_noshadow(mi), true)


## Soft darkening where the floor and ceiling meet the walls, so the room stops reading as flat planes.
func _room_shading(w: float, d: float, cx: float, cz: float) -> void:
	var band := 45.0
	_shade(Vector2(w, band), Vector3(cx, FLOOR + 0.15, Z1 - band / 2.0), Vector3(-PI / 2.0, PI, 0), 0.42, true)     # floor, back wall
	_shade(Vector2(d, band), Vector3(X0 + band / 2.0, FLOOR + 0.2, cz), Vector3(-PI / 2.0, -PI / 2.0, 0), 0.34, true)
	_shade(Vector2(d, band), Vector3(X1 - band / 2.0, FLOOR + 0.2, cz), Vector3(-PI / 2.0, PI / 2.0, 0), 0.34, true)
	get_child(get_child_count() - 1).name = "RightShade0"
	_shade(Vector2(w, band), Vector3(cx, FLOOR + band / 2.0, Z1 - 0.12), Vector3(0, PI, 0), 0.30, true)            # up the back wall
	_shade(Vector2(d, band), Vector3(X0 + 0.12, FLOOR + band / 2.0, cz), Vector3(0, PI / 2.0, 0), 0.24, true)
	_shade(Vector2(d, band), Vector3(X1 - 0.12, FLOOR + band / 2.0, cz), Vector3(0, -PI / 2.0, 0), 0.24, true)
	get_child(get_child_count() - 1).name = "RightShade1"


## Contact shadows under the furniture and the desk organizer.
func _grounding() -> void:
	for key in placed:
		var n := placed[key] as Node3D
		var id := String(key).rstrip("_0123456789")
		var s := _size_of(id)
		var on_floor := absf(n.position.y - FLOOR) < 2.0
		if id == "floor_rug" or s == Vector3.ZERO or not (on_floor or id == "tool_organizer"):
			continue
		var k := 1.25
		var alpha := 0.42
		if id in ["workbench_body", "paint_desk", "photo_table", "computer_desk", "office_chair", "tripod_camera", "softbox_light"]:
			alpha = 0.30                              # open legs let light under
			k = 1.1
		var yaw := deg_to_rad(n.rotation_degrees.y)
		var lift := 1.05 if id == "office_chair" else (0.25 if on_floor else 0.12)          # the chair stands on the rug
		_shade(Vector2(s.x, s.z) * k, Vector3(n.position.x, n.position.y + lift, n.position.z), Vector3(-PI / 2.0, yaw, 0), alpha, false)


# ------------------------------------------------------------------ primitive helpers

func _bx(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _cy(parent: Node3D, r: float, h: float, pos: Vector3, mat: Material, segs := 14) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = h
	c.radial_segments = segs
	c.rings = 1
	mi.mesh = c
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _noshadow(mi: MeshInstance3D) -> MeshInstance3D:
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


# ------------------------------------------------------------------ slots

func _size_of(id: String) -> Vector3:
	var s: Array = manifest.get(id, {}).get("size", [10, 10, 10])
	return Vector3(s[0], s[2], s[1])           # manifest W x D x H -> (x, y up, z)


## Put the slot's content (supplied GLB, else the placeholder from `builder`) at `pos` (bottom centre) turned by `yaw` degrees.
## Further instances of one slot get the key id_2, id_3 ...
func _slot(id: String, pos: Vector3, yaw: float, builder: Callable) -> Node3D:
	if manifest.has(id) and not bool(manifest[id].get("enabled", true)):
		return null
	var key := id
	var n := 2
	while placed.has(key):
		key = "%s_%d" % [id, n]
		n += 1
	var root := Node3D.new()
	root.name = key
	root.position = pos
	root.rotation_degrees.y = yaw
	add_child(root)
	var path := "res://assets/room/%s.glb" % id
	var used := false
	if id == "interior_door":
		root.add_child(HobbyDoor.build())
		used = true
	elif id == "kit_shelf":
		var replacement := load("res://storage/%s.tscn" % id) as PackedScene
		root.add_child(replacement.instantiate())
		used = true
	elif ResourceLoader.exists(path):
		var ps = load(path)
		if ps is PackedScene:
			var inst := (ps as PackedScene).instantiate() as Node3D
			root.add_child(inst)
			_fit(inst, _size_of(id))
			_configure_asset(root)
			used = true
	if not used:
		builder.call(root, _size_of(id))
	_surface_colliders(root)
	placed[key] = root
	from_asset[key] = used
	_ground_shadow(root, id)
	return root


## [strength, size factor, round?] of the soft footprint shadow under each slot's content. Missing ids (window, ceiling light, tent
## walls) get none. Static: made once, only its strength follows the graphics preset.
const GROUND := {"floor_rug": [0.30, 1.05, false], "workbench_body": [0.26, 0.98, false], "paint_desk": [0.26, 0.98, false],
	"computer_desk": [0.26, 0.98, false], "photo_table": [0.26, 0.98, false], "office_chair": [0.5, 0.62, true],
	"tool_organizer": [0.4, 1.0, false], "spray_booth": [0.4, 1.0, false], "paint_rack": [0.4, 1.0, false],
	"display_cabinet": [0.5, 1.04, false], "kit_shelf": [0.5, 1.04, false], "tool_cabinet": [0.5, 1.04, false],
	"light_tent": [0.3, 1.0, false], "softbox_light": [0.45, 0.7, true], "tripod_camera": [0.42, 0.62, true],
	"monitor": [0.4, 0.55, false], "pc_tower": [0.45, 1.0, false], "keyboard_mouse": [0.4, 1.0, false], "mouse": [0.4, 1.0, false]}
var _ground: Array = []            # [quad, base strength]


func _ground_shadow(root: Node3D, id: String) -> void:
	if not GROUND.has(id):
		return
	var g: Array = GROUND[id]
	var sz := _size_of(id)
	var q := ContactShadow.make(root, bool(g[2]))
	var foot := Vector2(sz.x, sz.z) * float(g[1])
	q.position = Vector3(0, 0.05, 0)
	_ground.append([q, float(g[0]), foot])
	_apply_ground_level()


func _apply_ground_level() -> void:
	var lv := clampi(int(Graphics.s.get("contact", 2)), 0, 3)
	var f: float = [0.0, 0.85, 1.0, 1.1][lv]
	for r in _ground:
		var q := r[0] as MeshInstance3D
		if is_instance_valid(q):
			ContactShadow.fit(q, Vector3(0, 0.05, 0), 0.0, r[2], 0.0, float(r[1]) * f, lv)
			q.visible = f > 0.0


func from_asset_path(id: String) -> bool:
	return ResourceLoader.exists("res://assets/room/%s.glb" % id)


## Scale a supplied asset uniformly to fit the slot, bottom centre on the origin.
func _fit(n: Node3D, size: Vector3) -> void:
	var bb := AABB()
	var first := true
	var to_slot := (n.get_parent() as Node3D).global_transform.affine_inverse()      # measure in the slot's own space, wherever it stands
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var a: AABB = to_slot * (mi as MeshInstance3D).global_transform * (mi as MeshInstance3D).get_aabb()
		bb = a if first else bb.merge(a)
		first = false
	if first or bb.size.x < 0.0001 or bb.size.y < 0.0001 or bb.size.z < 0.0001:
		return
	var k := minf(size.x / bb.size.x, minf(size.y / bb.size.y, size.z / bb.size.z))
	n.scale = Vector3.ONE * k
	n.position = Vector3(-(bb.position.x + bb.size.x * 0.5), -bb.position.y, -(bb.position.z + bb.size.z * 0.5)) * k


## Supplied GLBs keep their own textures. By material-name convention only: "Glass" becomes clear tempered glass, "LED" takes the accent
## (or white for task lights), "Screen" becomes a dim emissive screen. Everything else is left exactly as authored.
func _configure_asset(root: Node3D) -> void:
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		for s in m.mesh.get_surface_count():
			var mat := m.mesh.surface_get_material(s)
			var mn := (mat.resource_name if mat != null else "").to_lower()
			if mn.contains("glass"):
				m.set_surface_override_material(s, _glass)
				m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			elif mn.contains("diffuser"):
				m.set_surface_override_material(s, _diffuser)
				m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			elif mn.contains("led"):
				m.set_surface_override_material(s, _led_white if root.name.begins_with("led_task") or root.name.begins_with("softbox") else _accent_mat)
			elif mat is StandardMaterial3D and FINISH.has(mn):              # same colour, a finish that reads as what it is
				var fin := (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
				var f: Array = FINISH[mn]
				fin.metallic = f[0]
				fin.roughness = f[1]
				fin.metallic_specular = f[2]
				m.set_surface_override_material(s, fin)
			elif mn.contains("screen"):
				m.set_surface_override_material(s, _mat(Color(0.03, 0.05, 0.08), 0.2, 0.1))


## Display and storage surfaces: a thin collider under every ModelSlot_n / KitSlot_n marker, so objects can rest on shelves.
func _surface_colliders(root: Node3D) -> void:
	var marks := []
	for c in root.find_children("*", "Node3D", true, false):
		var nm := String(c.name)
		if nm.begins_with("ModelSlot_") or nm.begins_with("KitSlot_"):
			marks.append(c)
	if marks.is_empty():
		return
	var body := StaticBody3D.new()
	body.name = "SurfaceColliders"
	body.collision_layer = PhysObj.LAYER_FLOOR
	body.collision_mask = 0
	root.add_child(body)
	for m in marks:
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		if root.name == "display_cabinet" and from_asset_path("display_cabinet"):
			sh.size = Vector3(39.5, 1.0, 21.0)                                       # one compartment each
		else:
			sh.size = Vector3(46, 1, 56) if String(m.name).begins_with("KitSlot_") else Vector3(30, 1, 30)
		cs.shape = sh
		cs.position = (m as Node3D).position - Vector3(0, 0.5, 0)
		body.add_child(cs)


## Independently movable parts of a slot (doors, drawers, bottles ...), by the naming convention in the manifest.
func movables(slot_key: String) -> Array:
	var out := []
	if placed.has(slot_key):
		for c in placed[slot_key].find_children("*", "Node3D", true, false):
			var n := String(c.name)
			if n.begins_with("Door") or n.begins_with("Drawer") or n.begins_with("Bottle_") or n == "Fan" or n.begins_with("Hood"):
				out.append(c)
	return out


# ------------------------------------------------------------------ architecture

func _architecture() -> void:
	var wall := _mat(Color(0.84, 0.82, 0.78), 0.95)                   # warm neutral
	await FrameBudget.breathe()
	var back := _mat(Color(0.34, 0.33, 0.33), 0.9)             # graphite accent wall behind the displays
	await FrameBudget.breathe()
	var floor_m := _floor_material()
	await FrameBudget.breathe()
	var ceil_m := _mat(Color(0.93, 0.93, 0.92), 0.95)
	await FrameBudget.breathe()
	var w := X1 - X0
	await FrameBudget.breathe()
	var d := Z1 - Z0
	await FrameBudget.breathe()
	var h := CEIL - FLOOR
	await FrameBudget.breathe()
	var cx := (X0 + X1) / 2.0
	await FrameBudget.breathe()
	var cz := (Z0 + Z1) / 2.0
	await FrameBudget.breathe()
	var cy := (FLOOR + CEIL) / 2.0
	await FrameBudget.breathe()
	_bx(self, Vector3(w, 1.0, d), Vector3(cx, FLOOR - 0.5, cz), floor_m)
	await FrameBudget.breathe()
	_bx(self, Vector3(w, 1.0, d), Vector3(cx, CEIL + 0.5, cz), ceil_m).name = "Ceiling"
	await FrameBudget.breathe()
	# back wall in four pieces around the window opening, with the daylight card well behind it
	for piece in [[X0, -WINDOW_HX, FLOOR, CEIL], [WINDOW_HX, X1, FLOOR, CEIL], [-WINDOW_HX, WINDOW_HX, FLOOR, WINDOW_Y0], [-WINDOW_HX, WINDOW_HX, WINDOW_Y1, CEIL]]:
		_bx(self, Vector3(piece[1] - piece[0], piece[3] - piece[2], 1.0), Vector3((piece[0] + piece[1]) / 2.0, (piece[2] + piece[3]) / 2.0, Z1 + 0.5), back)
	var sky := _bx(self, Vector3(WINDOW_HX * 2.0 + 60.0, WINDOW_Y1 - WINDOW_Y0 + 50.0, 0.5), Vector3(0, (WINDOW_Y0 + WINDOW_Y1) / 2.0, Z1 + 14.0), _window_mat)
	await FrameBudget.breathe()
	sky.name = "Sky"
	await FrameBudget.breathe()
	_noshadow(sky)
	await FrameBudget.breathe()
	var drops := QuadMesh.new()                       # drops on the glass, rain only: inside the opening, behind the frame
	await FrameBudget.breathe()
	drops.size = Vector2(WINDOW_HX * 2.0, WINDOW_Y1 - WINDOW_Y0)
	await FrameBudget.breathe()
	_drops = MeshInstance3D.new()
	await FrameBudget.breathe()
	_drops.name = "SkyDrops"                          # part of the view, like the card behind it
	await FrameBudget.breathe()
	_drops.mesh = drops
	await FrameBudget.breathe()
	_drops.material_override = _drops_mat
	await FrameBudget.breathe()
	_drops.position = Vector3(0, (WINDOW_Y0 + WINDOW_Y1) / 2.0, Z1 + 0.6)
	await FrameBudget.breathe()
	_drops.rotation.y = PI
	await FrameBudget.breathe()
	add_child(_noshadow(_drops))
	await FrameBudget.breathe()
	_bx(self, Vector3(w, h, 1.0), Vector3(cx, cy, Z0 - 0.5), wall).name = "NearWall"
	await FrameBudget.breathe()
	_bx(self, Vector3(1.0, h, d), Vector3(X0 - 0.5, cy, cz), wall)
	await FrameBudget.breathe()
	_bx(self, Vector3(1.0, h, d), Vector3(X1 + 0.5, cy, cz), wall).name = "RightWall"
	await FrameBudget.breathe()
	# slim skirting and an accent LED strip along the back wall and the left wall (the strip takes the accent colour)
	var skirt := _mat(Color(0.93, 0.92, 0.89), 0.6)                   # warm white baseboards
	await FrameBudget.breathe()
	_bx(self, Vector3(w, 6.0, 1.0), Vector3(cx, FLOOR + 3.0, Z1 - 0.5), skirt)
	await FrameBudget.breathe()
	_bx(self, Vector3(1.0, 6.0, d), Vector3(X0 + 0.5, FLOOR + 3.0, cz), skirt)
	await FrameBudget.breathe()
	_bx(self, Vector3(1.0, 6.0, d), Vector3(X1 - 0.5, FLOOR + 3.0, cz), skirt).name = "RightSkirt"
	await FrameBudget.breathe()
	_noshadow(_bx(self, Vector3(w, 0.6, 0.6), Vector3(cx, CEIL - 6.0, Z1 - 0.5), _accent_mat))      # one thin accent line, high on the back wall
	await FrameBudget.breathe()
	_bx(self, Vector3(w, 9.0, 1.0), Vector3(cx, FLOOR + 4.5, Z0 + 0.5), skirt)
	await FrameBudget.breathe()
	var plate := _mat(Color(0.95, 0.95, 0.93), 0.5)
	await FrameBudget.breathe()
	for o in [[-190.0, Z1 - 0.7, 0.0], [190.0, Z1 - 0.7, 0.0], [X0 + 0.7, -60.0, 90.0], [X0 + 0.7, -190.0, 90.0], [X1 - 0.7, -20.0, 90.0]]:
		var pl := _bx(self, Vector3(7.0, 11.0, 1.0), Vector3(o[0], FLOOR + 30.0, o[1]), plate)
		pl.rotation_degrees.y = o[2]
		_bx(pl, Vector3(1.2, 2.2, 0.3), Vector3(-1.4, 1.8, -0.55), _mat(Color(0.25, 0.25, 0.26), 0.8))
		_bx(pl, Vector3(1.2, 2.2, 0.3), Vector3(1.4, 1.8, -0.55), _mat(Color(0.25, 0.25, 0.26), 0.8))
		_bx(pl, Vector3(1.2, 2.2, 0.3), Vector3(-1.4, -1.8, -0.55), _mat(Color(0.25, 0.25, 0.26), 0.8))
		_bx(pl, Vector3(1.2, 2.2, 0.3), Vector3(1.4, -1.8, -0.55), _mat(Color(0.25, 0.25, 0.26), 0.8))
	_room_shading(w, d, cx, cz)
	await FrameBudget.breathe()


func _stations() -> void:
	# Main model-building station (centre): the workbench with nothing built onto it, a chair pushed out to one side
	_slot("floor_rug", Vector3(0, FLOOR, -45), 0.0, _ph_rug)
	await FrameBudget.breathe()
	_slot("workbench_body", Vector3(0, FLOOR, 0), 180.0, _ph_desk.bind(true))
	await FrameBudget.breathe()
	_slot("office_chair", Vector3(-60, FLOOR + 0.55, -108), 18.0, _ph_chair)          # stands on the rug
	await FrameBudget.breathe()
	_slot("led_task_bar", Vector3(0, CEIL - 24.0, 0), 0.0, _ph_task_bar)
	await FrameBudget.breathe()
	_slot("window", Vector3(0, 14.0, Z1 - 2.0), 180.0, _ph_window)
	await FrameBudget.breathe()
	_solid_mesh(_slot("tool_organizer", ORGANIZER_AT, 180.0, _ph_organizer))         # on the workbench, clear of the play area
	await FrameBudget.breathe()
	# Painting and customization station (back left)
	_slot("paint_desk", Vector3(-235, FLOOR, 55), 180.0, _ph_desk.bind(false))
	await FrameBudget.breathe()
	var booth := _slot("spray_booth", Vector3(-285, 0.0, 56), 180.0, _ph_booth)
	await FrameBudget.breathe()
	if booth != null and from_asset["spray_booth"]:
		var lamp := OmniLight3D.new()              # the booth's chamber light (Godot, never baked into the model)
		lamp.name = "BoothLight"
		lamp.position = Vector3(0, 30.0, 12.0)
		lamp.omni_range = 34.0 / Workbench.KIT_SCALE
		lamp.light_energy = 0.55
		lamp.light_color = Color(0.97, 0.98, 1.0)
		booth.add_child(lamp)
	_slot("paint_rack", Vector3(-180, 0.0, 62), 180.0, _ph_paint_rack)      # stands on the paint desk, beside the booth
	await FrameBudget.breathe()
	# Model collection and display area (back right)
	_slot("display_cabinet", Vector3(240, FLOOR, Z1 - 16.0), 180.0, _ph_cabinet)
	await FrameBudget.breathe()
	_compartment_lights()
	await FrameBudget.breathe()
	_grounding()
	await FrameBudget.breathe()
	# Unopened model kit storage (right wall)
	_slot("kit_shelf", Vector3(X1 - 38.0, FLOOR, -70), -90.0, _ph_kit_shelf)
	await FrameBudget.breathe()
	# Photography station (front right)
	_slot("photo_table", Vector3(225, FLOOR, -214), 180.0, _ph_desk.bind(false))
	await FrameBudget.breathe()
	var tent := _slot("light_tent", Vector3(225, 0.0, -214), 180.0, _ph_tent)
	await FrameBudget.breathe()
	if tent != null and from_asset["light_tent"] and from_asset["photo_table"]:       # the tent brings its own sweep
		var sweep := placed["photo_table"].find_child("Backdrop", true, false) as Node3D
		if sweep != null:
			sweep.visible = false
	for side in [[150.0, 48.0], [300.0, -48.0]]:
		var box_at := Vector3(side[0], FLOOR, -288)
		_softbox_setup(_slot("softbox_light", box_at, side[1], _ph_softbox))
	_slot("tripod_camera", Vector3(225, FLOOR, -291), 0.0, _ph_tripod)
	await FrameBudget.breathe()
	_slot("interior_door", Vector3(X1 - 5.0, FLOOR, -300.0), -90.0, _ph_door)          # decorative, right wall near the front
	await FrameBudget.breathe()
	# Computer and community station (left wall, front half)
	_slot("computer_desk", Vector3(X0 + 40.0, FLOOR, -150), 90.0, _ph_desk.bind(false))
	await FrameBudget.breathe()
	_slot("office_chair", Vector3(X0 + 112.0, FLOOR + 0.55, -150), -90.0, _ph_chair)         # the computer has its own chair, with room to pull it out
	await FrameBudget.breathe()
	_slot("monitor", Vector3(X0 + 23.0, 12.0, -135), 90.0, _ph_monitor)
	await FrameBudget.breathe()
	_slot("pc_tower", Vector3(X0 + 45.0, 0.0, -204.0), 90.0, _ph_tower)
	await FrameBudget.breathe()
	_slot("keyboard_mouse", Vector3(X0 + 62.0, 0.0, -135), 90.0, _ph_keyboard)
	await FrameBudget.breathe()
	_slot("mouse", Vector3(X0 + 62.0, 0.0, -167), 90.0, _ph_mouse)
	await FrameBudget.breathe()


# ------------------------------------------------------------------ lights (generated, never baked)

func _lights() -> void:
	# neutral white wide task light over the bench (no shadows; the desk lamp spot makes the soft shadows)
	_task = SpotLight3D.new()
	await FrameBudget.breathe()
	_task.name = "TaskLight"
	await FrameBudget.breathe()
	_task.position = Vector3(0, CEIL - 25.0, 0)          # just under the task bar's diffuser
	await FrameBudget.breathe()
	_task.rotation_degrees = Vector3(-90, 0, 0)
	await FrameBudget.breathe()
	_task.light_color = Color(1.0, 0.99, 0.97)
	await FrameBudget.breathe()
	_task.spot_range = 280.0 / Workbench.KIT_SCALE
	await FrameBudget.breathe()
	_task.spot_angle = 62.0
	await FrameBudget.breathe()
	_task.spot_attenuation = 0.5
	await FrameBudget.breathe()
	_task.shadow_enabled = false
	await FrameBudget.breathe()
	add_child(_task)
	await FrameBudget.breathe()
	# daylight spilling in from the window, in the colour of the preset (gives the room a direction to be lit from)
	_daylight = OmniLight3D.new()
	await FrameBudget.breathe()
	_daylight.name = "Daylight"
	await FrameBudget.breathe()
	_daylight.position = Vector3(0, 90.0, Z1 - 45.0)
	await FrameBudget.breathe()
	_daylight.omni_range = 420.0 / Workbench.KIT_SCALE
	await FrameBudget.breathe()
	_daylight.omni_attenuation = 1.2
	await FrameBudget.breathe()
	_daylight.shadow_enabled = false
	await FrameBudget.breathe()
	add_child(_daylight)
	await FrameBudget.breathe()
	# subtle accent glow at the display cabinets, the computer station and the kit shelf (short range: never reaches the bench)
	for p in [Vector3(235, 60, 40), Vector3(X1 - 60.0, 60, -70)]:           # two instead of four: each omni light costs a measurable ~1 ms at 1080p
		var o := OmniLight3D.new()
		o.position = p
		o.omni_range = 120.0 / Workbench.KIT_SCALE
		o.light_energy = 0.22
		o.shadow_enabled = false
		add_child(o)
		_accent_lights.append(o)


# ------------------------------------------------------------------ placeholders (procedural, replaceable, deliberately plain)

## Desk: slab top plus four steel legs; the main bench gets one drawer pod at the right and an open middle (legroom).
func _ph_desk(r: Node3D, s: Vector3, main: bool) -> void:
	var h := s.y
	_bx(r, Vector3(s.x, 3.0, s.z), Vector3(0, h - 1.5, 0), _laminate())
	_bx(r, Vector3(s.x, 0.8, 0.8), Vector3(0, h - 3.3, s.z / 2.0 - 0.4), _alu())            # brushed aluminium edge under the front
	var g := _graphite()
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_bx(r, Vector3(5.0, h - 3.0, 5.0), Vector3(sx * (s.x / 2.0 - 6.0), (h - 3.0) / 2.0, sz * (s.z / 2.0 - 6.0)), g)
	_bx(r, Vector3(s.x - 20.0, 4.0, 2.0), Vector3(0, h - 12.0, -s.z / 2.0 + 8.0), g)         # rear stretcher (leaves legroom clear)
	if main:
		_bx(r, Vector3(44.0, 50.0, s.z - 24.0), Vector3(s.x / 2.0 - 34.0, h - 3.0 - 25.0, 0), g)
		for i in 3:
			_bx(r, Vector3(40.0, 14.5, 1.0), Vector3(s.x / 2.0 - 34.0, h - 3.0 - 8.0 - i * 16.0, s.z / 2.0 - 12.0 + 0.6), _mat(Color(0.24, 0.25, 0.27), 0.6, 0.2))


func _ph_rug(r: Node3D, s: Vector3) -> void:
	_bx(r, Vector3(s.x, 0.8, s.z), Vector3(0, 0.4, 0), _mat(Color(0.16, 0.17, 0.19), 1.0))
	_bx(r, Vector3(s.x - 14.0, 0.9, s.z - 14.0), Vector3(0, 0.4, 0), _mat(Color(0.24, 0.25, 0.28), 1.0))


func _ph_chair(r: Node3D, s: Vector3) -> void:
	var fab := _mat(Color(0.19, 0.20, 0.22), 0.9)
	var blk := _graphite()
	for i in 5:
		var a := i * TAU / 5.0
		var leg := _bx(r, Vector3(4.0, 2.6, 30.0), Vector3(sin(a) * 15.0, 7.0, cos(a) * 15.0), _alu())
		leg.rotation.y = a
		_cy(r, 2.4, 4.0, Vector3(sin(a) * 29.0, 2.5, cos(a) * 29.0), blk, 10)
	_cy(r, 3.0, 30.0, Vector3(0, 22.0, 0), blk, 10)
	_bx(r, Vector3(54.0, 9.0, 50.0), Vector3(0, 47.0, 0), fab)                                  # seat
	_bx(r, Vector3(50.0, 66.0, 10.0), Vector3(0, 86.0, -25.0), fab)                             # back
	_bx(r, Vector3(28.0, 16.0, 8.0), Vector3(0, 126.0 - 8.0, -25.0), fab)                       # headrest
	for sg in [-1.0, 1.0]:
		_bx(r, Vector3(5.0, 26.0, 5.0), Vector3(sg * 29.0, 62.0, -2.0), blk)
		_bx(r, Vector3(7.0, 3.0, 28.0), Vector3(sg * 29.0, 76.0, 2.0), blk)
	_bx(r, Vector3(1.2, 62.0, 0.6), Vector3(0, 86.0, -19.6), _accent_mat)                       # cyan piping


func _ph_task_bar(r: Node3D, s: Vector3) -> void:
	_bx(r, s, Vector3(0, s.y / 2.0, 0), _alu())
	_noshadow(_bx(r, Vector3(s.x - 4.0, 0.6, s.z - 1.5), Vector3(0, -0.2, 0), _led_white))
	for sx in [-1.0, 1.0]:
		_bx(r, Vector3(0.6, 8.0, 0.6), Vector3(sx * (s.x / 2.0 - 8.0), s.y + 4.0, 0), _alu())


func _ph_organizer(r: Node3D, s: Vector3) -> void:
	_bx(r, Vector3(s.x, 2.0, s.z), Vector3(0, 1.0, 0), _graphite())


## Loose pieces rest on and inside the model's real surfaces.
func _solid_mesh(slot: Node3D) -> void:
	if slot == null:
		return
	var body := StaticBody3D.new()
	body.name = "Solid"
	body.collision_layer = PhysObj.LAYER_FLOOR
	body.collision_mask = 0
	slot.add_child(body)
	for n in slot.find_children("*", "MeshInstance3D", true, false):
		var m := n as MeshInstance3D
		var cs := CollisionShape3D.new()
		cs.shape = m.mesh.create_trimesh_shape()
		body.add_child(cs)
		cs.global_transform = m.global_transform


## Where a tool of this kind sits ("nipper", "file", "tweezer", "round", "sanding", "bin", "tray"), for future equipment.
func tool_anchors(kind: String) -> Array:
	var out := []
	if placed.has("tool_organizer"):
		for n in placed["tool_organizer"].find_children("Anchor_%s_*" % kind, "Node3D", true, false):
			out.append(n)
	return out


func _ph_window(r: Node3D, s: Vector3) -> void:
	# s = (200, 120, 8): wall mounted, the pane glows with the atmosphere's daylight colour
	var blk := _mat(Color(0.07, 0.07, 0.08), 0.5, 0.4)
	_bx(r, Vector3(s.x, 3.0, 4.0), Vector3(0, s.y - 1.5, 1.5), blk)
	_bx(r, Vector3(s.x, 3.0, 4.0), Vector3(0, 1.5, 1.5), blk)
	for sg in [-1.0, 1.0]:
		_bx(r, Vector3(3.0, s.y, 4.0), Vector3(sg * (s.x / 2.0 - 1.5), s.y / 2.0, 1.5), blk)
	_bx(r, Vector3(2.4, s.y - 3.0, 3.0), Vector3(0, s.y / 2.0, 1.5), blk)


func _ph_booth(r: Node3D, s: Vector3) -> void:
	# s = (60, 62, 45): open-front hood with a fan on the back and an LED strip under the roof
	var g := _graphite()
	_bx(r, Vector3(s.x, 2.0, s.z), Vector3(0, 1.0, 0), _mat(Color(0.30, 0.31, 0.33), 0.6))
	_bx(r, Vector3(s.x, s.y - 2.0, 2.0), Vector3(0, s.y / 2.0 + 1.0, -s.z / 2.0 + 1.0), g)
	_bx(r, Vector3(s.x, 3.0, s.z), Vector3(0, s.y - 1.5, 0), g)
	_bx(r, Vector3(2.0, s.y - 2.0, s.z), Vector3(-s.x / 2.0 + 1.0, s.y / 2.0 + 1.0, 0), g)
	_noshadow(_bx(r, Vector3(1.0, s.y - 8.0, s.z - 6.0), Vector3(s.x / 2.0 - 0.5, s.y / 2.0, 0), _glass))
	var fan := _cy(r, 9.0, 3.0, Vector3(0, s.y * 0.55, -s.z / 2.0 - 2.0), _alu(), 18)
	fan.rotation.x = PI / 2.0
	fan.name = "Fan"
	_noshadow(_bx(r, Vector3(s.x - 8.0, 0.8, 1.2), Vector3(0, s.y - 3.4, s.z / 2.0 - 4.0), _led_white))


func _ph_paint_rack(r: Node3D, s: Vector3) -> void:
	# s = (90, 60, 10): clear acrylic tiers on graphite brackets; bottles are separate children named Bottle_nn
	var cols := [Color(0.85, 0.2, 0.15), Color(0.2, 0.45, 0.85), Color(0.95, 0.75, 0.15), Color(0.9, 0.9, 0.9), Color(0.12, 0.12, 0.14), Color(0.2, 0.6, 0.35), Color(0.55, 0.3, 0.65), Color(0.9, 0.5, 0.15)]
	var per := 9
	var n := 0
	for t in 3:
		var y := 6.0 + t * 20.0
		_bx(r, Vector3(s.x, 0.8, s.z), Vector3(0, y, 0), _mat(Color(0.8, 0.88, 0.95, 1.0), 0.2))
		for i in per:
			n += 1
			var b := _cy(r, 1.9, 7.0, Vector3(-s.x / 2.0 + 6.0 + i * (s.x - 12.0) / (per - 1), y + 4.2, 0), _mat(cols[(i + t * 3) % cols.size()], 0.4), 10)
			b.name = "Bottle_%02d" % n
	for sg in [-1.0, 1.0]:
		_bx(r, Vector3(1.2, s.y, s.z), Vector3(sg * (s.x / 2.0 - 0.6), s.y / 2.0, 0), _graphite())


func _ph_cabinet(r: Node3D, s: Vector3) -> void:
	# s = (90, 200, 40): graphite frame, tempered glass doors, LED shelves with an accent strip, ModelSlot markers on the shelf surfaces
	var g := _graphite()
	_bx(r, Vector3(s.x, s.y, 1.0), Vector3(0, s.y / 2.0, -s.z / 2.0 + 0.5), _mat(Color(0.12, 0.13, 0.14), 0.8))
	for sg in [-1.0, 1.0]:
		_bx(r, Vector3(2.0, s.y, s.z), Vector3(sg * (s.x / 2.0 - 1.0), s.y / 2.0, 0), g)
	_bx(r, Vector3(s.x, 2.0, s.z), Vector3(0, 1.0, 0), g)
	_bx(r, Vector3(s.x, 2.0, s.z), Vector3(0, s.y - 1.0, 0), g)
	var shelves := 5
	var k := 1
	for i in shelves:
		var y := 12.0 + i * (s.y - 24.0) / (shelves - 1)
		_bx(r, Vector3(s.x - 4.0, 1.0, s.z - 2.0), Vector3(0, y, 0), _mat(Color(0.75, 0.82, 0.88, 1.0), 0.15))
		_noshadow(_bx(r, Vector3(s.x - 6.0, 0.6, 0.6), Vector3(0, y + 0.8, s.z / 2.0 - 1.4), _accent_mat))
		for px in [-0.22, 0.22]:
			var m := Marker3D.new()
			m.name = "ModelSlot_%d" % k
			m.position = Vector3(s.x * px, y + 0.5, 0)
			r.add_child(m)
			k += 1
	for sg in [-1.0, 1.0]:                                                                       # the two glass doors
		var door := Node3D.new()
		door.name = "Door_L" if sg < 0.0 else "Door_R"
		door.position = Vector3(sg * (s.x / 2.0 - 1.0), 0, s.z / 2.0 - 0.3)
		r.add_child(door)
		_noshadow(_bx(door, Vector3(s.x / 2.0 - 2.0, s.y - 6.0, 0.4), Vector3(-sg * (s.x / 4.0 - 1.0), s.y / 2.0, 0), _glass))


func _ph_kit_shelf(r: Node3D, s: Vector3) -> void:
	# s = (120, 190, 40): open steel shelving; KitSlot markers on each level; placeholder kit boxes are separate children
	var g := _graphite()
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_bx(r, Vector3(3.0, s.y, 3.0), Vector3(sx * (s.x / 2.0 - 1.5), s.y / 2.0, sz * (s.z / 2.0 - 1.5)), g)
	var levels := 5
	var k := 1
	for i in levels:
		var y := 4.0 + i * (s.y - 8.0) / (levels - 1)
		_bx(r, Vector3(s.x, 1.6, s.z), Vector3(0, y, 0), _laminate())
		for px in [-0.27, 0.0, 0.27]:
			var m := Marker3D.new()
			m.name = "KitSlot_%d" % k
			m.position = Vector3(s.x * px, y + 0.8, 0)
			r.add_child(m)
			k += 1
			if i > 0 and i < levels - 1:                                                       # a few stand-in boxes, independent nodes
				var b := _bx(r, Vector3(30.0, 6.0, 22.0), Vector3(s.x * px, y + 0.8 + 3.0, 0), _mat(Color(0.30, 0.34, 0.40).lerp(Color(0.8, 0.5, 0.2), float(k % 3) / 3.0), 0.8))
				b.name = "PlaceholderKitBox_%d" % k
				b.set_meta("placeholder", true)


func _ph_tent(r: Node3D, s: Vector3) -> void:
	var tent := StandardMaterial3D.new()
	tent.albedo_color = Color(0.97, 0.97, 0.95, 0.5)
	tent.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	tent.cull_mode = BaseMaterial3D.CULL_DISABLED
	_noshadow(_bx(r, Vector3(s.x, s.y, 0.4), Vector3(0, s.y / 2.0, -s.z / 2.0), tent))
	_noshadow(_bx(r, Vector3(0.4, s.y, s.z), Vector3(-s.x / 2.0, s.y / 2.0, 0), tent))
	_noshadow(_bx(r, Vector3(0.4, s.y, s.z), Vector3(s.x / 2.0, s.y / 2.0, 0), tent))
	_noshadow(_bx(r, Vector3(s.x, 0.4, s.z), Vector3(0, s.y, 0), tent))
	for sx in [-1.0, 1.0]:
		_bx(r, Vector3(0.8, s.y, 0.8), Vector3(sx * s.x / 2.0, s.y / 2.0, s.z / 2.0), _alu())


func _ph_softbox(r: Node3D, s: Vector3) -> void:
	_cy(r, 1.2, s.y - 40.0, Vector3(0, (s.y - 40.0) / 2.0, 0), _graphite(), 8)
	_bx(r, Vector3(26.0, 3.0, 26.0), Vector3(0, 1.5, 0), _graphite())
	var head := _bx(r, Vector3(s.x, s.x * 0.8, 12.0), Vector3(0, s.y - 40.0 + 20.0, 0), _graphite())
	for fz in [-6.2, 6.2]:
		_noshadow(_bx(head, Vector3(s.x - 5.0, s.x * 0.8 - 5.0, 0.6), Vector3(0, 0, fz), _led_white))


func _ph_tripod(r: Node3D, s: Vector3) -> void:
	for i in 3:
		var a := i * TAU / 3.0
		var leg := _bx(r, Vector3(1.4, 110.0, 1.4), Vector3(sin(a) * 10.0, 55.0, cos(a) * 10.0), _graphite())
		leg.rotation = Vector3(-sin(a) * 0.1, 0, cos(a) * 0.1)
	_bx(r, Vector3(14.0, 9.0, 7.0), Vector3(0, 120.0, 0), _mat(Color(0.08, 0.08, 0.09), 0.5, 0.3))
	_cy(r, 3.0, 5.0, Vector3(0, 120.0, 5.0), _mat(Color(0.12, 0.14, 0.18), 0.2, 0.6), 12).rotation.x = PI / 2.0


func _ph_monitor(r: Node3D, s: Vector3) -> void:
	# s = (80, 50, 25)
	_bx(r, Vector3(26.0, 1.5, 18.0), Vector3(0, 0.75, 0), _graphite())
	_bx(r, Vector3(5.0, 14.0, 3.0), Vector3(0, 8.0, -2.0), _graphite())
	_bx(r, Vector3(s.x, s.y - 14.0, 2.0), Vector3(0, 14.0 + (s.y - 14.0) / 2.0, 0), _mat(Color(0.05, 0.05, 0.06), 0.4, 0.3))
	_noshadow(_bx(r, Vector3(s.x - 2.0, s.y - 16.0, 0.4), Vector3(0, 14.0 + (s.y - 14.0) / 2.0, 1.1), _mat(Color(0.03, 0.06, 0.10), 0.15, 0.1)))


func _ph_tower(r: Node3D, s: Vector3) -> void:
	# s = (22, 48, 45): graphite case with a glass side and an accent strip
	_bx(r, s, Vector3(0, s.y / 2.0, 0), _graphite())
	_noshadow(_bx(r, Vector3(0.4, s.y - 6.0, s.z - 6.0), Vector3(s.x / 2.0 + 0.2, s.y / 2.0, 0), _glass))
	_noshadow(_bx(r, Vector3(0.6, s.y - 10.0, 1.0), Vector3(s.x / 2.0 - 1.0, s.y / 2.0, s.z / 2.0 - 3.0), _accent_mat))


func _ph_keyboard(r: Node3D, s: Vector3) -> void:
	_bx(r, Vector3(s.x, 2.0, s.z), Vector3(0, 1.0, 0), _mat(Color(0.08, 0.08, 0.09), 0.5))


func _ph_mouse(r: Node3D, s: Vector3) -> void:
	_bx(r, s, Vector3(0, s.y / 2.0, 0), _mat(Color(0.08, 0.08, 0.09), 0.5))


func _ph_door(r: Node3D, s: Vector3) -> void:
	_bx(r, Vector3(s.x, s.z, 6.0), Vector3(0, s.z / 2.0, 0), _mat(Color(0.88, 0.86, 0.82), 0.55))


func _ph_cabinet_cart(r: Node3D, s: Vector3) -> void:
	_bx(r, Vector3(s.x, s.y - 10.0, s.z), Vector3(0, s.y / 2.0 + 5.0, 0), _graphite())


# ------------------------------------------------------------------ atmosphere and accent

func _set_view(p: String, instant: bool) -> void:
	if _window_mat == null:
		return
	if _view_tween != null and _view_tween.is_valid():
		_view_tween.kill()
	var v: Dictionary = VIEWS[p]
	var wet := p == "rain"
	if instant or not _view_ready:
		for key in v:
			_window_mat.set_shader_parameter(key, v[key])
		_drops_mat.set_shader_parameter("intensity", float(v.rain))
		_drops.visible = wet
		_view_ready = true
		return
	_view_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	for key in v:
		_view_tween.tween_property(_window_mat, "shader_parameter/" + String(key), v[key], VIEW_FADE)
	if wet:
		_drops.visible = true
	_view_tween.tween_property(_drops_mat, "shader_parameter/intensity", float(v.rain), VIEW_FADE)
	_view_tween.chain().tween_callback(func(): _drops.visible = wet)


## Restyle the scene lights for "day", "evening" or "rain". The bench's task light stays neutral white. Safe to call any time.
func apply_preset(p: String, env: Environment = null, fill: OmniLight3D = null, spot: SpotLight3D = null, fade := 0.0) -> void:
	if not PRESETS.has(p):
		return
	preset = p
	var d: Dictionary = PRESETS[p]
	_set_view(p, not is_inside_tree())
	if is_inside_tree():
		AudioManager.get_or_create(get_tree()).set_rain(p == "rain")
	if _light_tween != null and _light_tween.is_valid():
		_light_tween.kill()
	_light_tween = null
	if fade > 0.0 and is_inside_tree():            # picked by hand: the lamps warm up or dim instead of jumping
		_light_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_SINE).set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	if _daylight != null:
		_light(_daylight, "light_color", d["window"], fade)
		_light(_daylight, "light_energy", d["day_e"], fade)
	if _task != null:
		_light(_task, "light_energy", float(d["task_e"]), fade)
	if _diffuser != null:
		_light(_diffuser, "emission_energy_multiplier", 0.55 + 2.0 * float(d["task_e"]), fade)
	if env != null:
		_light(env, "ambient_light_color", d["ambient"], fade)
		_light(env, "ambient_light_energy", d["ambient_e"], fade)
	if fill != null:
		_light(fill, "light_color", d["fill"], fade)
		_light(fill, "light_energy", d["fill_e"], fade)
	if spot != null:
		spot.light_color = Color(1.0, 0.99, 0.96)
		_light(spot, "light_energy", d["lamp_e"], fade)


var _light_tween: Tween


func _light(target: Object, property: String, value: Variant, fade: float) -> void:
	if _light_tween != null:
		_light_tween.tween_property(target, property, value, fade)
	else:
		target.set(property, value)


## The RGB accent: LED strips, cabinet and computer glow. Subtle by design.
func set_accent(c: Color, save := true) -> void:
	accent = c
	if _accent_mat != null:
		_accent_mat.emission = c
		_accent_mat.albedo_color = c.darkened(0.7)
	for o in _accent_lights:
		o.light_color = c
	if save:
		save_settings()


# ------------------------------------------------------------------ cabinet doors and lights, collection, paints

## Swing one glass door ("Door_L" or "Door_R") of the display cabinet. Nothing in the game calls this yet.
func set_door(door: String, open: bool, seconds := 0.6) -> void:
	for d in movables("display_cabinet"):
		if String((d as Node).name) == door:
			var a := (-100.0 if door == "Door_L" else 100.0) if open else 0.0
			create_tween().tween_property(d, "rotation_degrees:y", a, seconds)


## One small lamp per compartment (CompartmentLight_01..20), built dark: emissive strip and light only while switched on.
func _compartment_lights() -> void:
	for m in display_slots():
		var strip := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = Vector3(31.0, 0.66, 1.15)
		strip.mesh = b
		strip.name = "CompartmentLight_" + String((m as Node).name).get_slice("_", 1)
		strip.material_override = _mat(Color("455362"), 0.48)
		strip.position = (m as Node3D).position + Vector3(0, 21.0, 6.0)
		strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		(m as Node3D).get_parent().add_child(strip)
		# ambient shading inside the compartment: the floor and the back wall darken toward their edges and corners
		var holder := (m as Node3D).get_parent()
		var fl := ContactShadow.shade(holder, Vector2(39.6, 20.4), 0.40, true)
		_cabinet_graphite(fl, 0.54)
		fl.name = "Shade_floor_" + String((m as Node).name).get_slice("_", 1)
		fl.position = (m as Node3D).position + Vector3(0, 0.06, 0)
		var bk := ContactShadow.shade(holder, Vector2(39.6, 20.6), 0.44, false)
		_cabinet_graphite(bk, 0.86)
		bk.name = "Shade_back_" + String((m as Node).name).get_slice("_", 1)
		bk.position = (m as Node3D).position + Vector3(0, 10.6, -10.15)


func set_compartment_light(number: int, on: bool) -> void:
	if not placed.has("display_cabinet"):
		return
	var strip := placed["display_cabinet"].find_child("CompartmentLight_%02d" % number, true, false) as MeshInstance3D
	if strip == null:
		return
	strip.material_override = _led_white if on else _mat(Color("455362"), 0.48)
	var lamp := strip.get_node_or_null("Lamp") as OmniLight3D
	if on and lamp == null:
		lamp = OmniLight3D.new()
		lamp.name = "Lamp"
		lamp.position = Vector3(0, -2.0, 0)
		lamp.omni_range = 28.0 / Workbench.KIT_SCALE
		lamp.light_energy = 0.5
		strip.add_child(lamp)
	elif not on and lamp != null:
		lamp.free()


## A softbox's head tips a little towards the table and carries its own soft, shadowless light.
func _softbox_setup(slot: Node3D) -> void:
	if slot == null:
		return
	var head := slot.find_child("Head", true, false) as Node3D
	if head == null:
		return
	head.rotation_degrees.x = 8.0
	var lamp := SpotLight3D.new()
	lamp.name = "SoftboxLight"
	lamp.position = Vector3(0, 5.0, 21.0)
	lamp.rotation_degrees.y = 180.0          # a spot shines along -Z; the diffuser faces +Z
	lamp.spot_range = 150.0 / Workbench.KIT_SCALE
	lamp.spot_angle = 48.0
	lamp.spot_attenuation = 0.8
	lamp.light_energy = 0.5
	lamp.light_color = Color(1.0, 0.98, 0.96)
	lamp.shadow_enabled = false
	head.add_child(lamp)


## Both photography softboxes on or off (panel and light together).
func set_softboxes(on: bool) -> void:
	for k in placed:
		if String(k).begins_with("softbox_light"):
			set_softbox(String(k), on)


## A softbox as a studio light: its panel glows in the light's colour and brightness (the studio's own spot light does the lighting,
## so the softbox's small built-in lamp stays out). `set_softbox` puts it back to the plain white look.
func set_softbox_look(k: String, on: bool, c: Color, level: float) -> void:
	if not placed.has(k):
		return
	for l in placed[k].find_children("SoftboxLight", "SpotLight3D", true, false):
		(l as SpotLight3D).visible = false
	var mat := _diffuser.duplicate() as StandardMaterial3D if on else _diffuser_off
	if on:
		mat.albedo_color = c.lerp(Color.WHITE, 0.55)
		mat.emission = c
		mat.emission_energy_multiplier = 0.35 + 1.1 * level
	for n in placed[k].find_children("*", "MeshInstance3D", true, false):
		var m := n as MeshInstance3D
		for i in m.mesh.get_surface_count():
			var sm := m.mesh.surface_get_material(i)
			if sm != null and sm.resource_name == "Diffuser":
				m.set_surface_override_material(i, mat)


## One softbox on its own.
func set_softbox(k: String, on: bool) -> void:
	if placed.has(k):
		for l in placed[k].find_children("SoftboxLight", "SpotLight3D", true, false):
			(l as SpotLight3D).visible = on
		for n in placed[k].find_children("*", "MeshInstance3D", true, false):
			var m := n as MeshInstance3D
			for i in m.mesh.get_surface_count():
				var mat := m.mesh.surface_get_material(i)
				if mat != null and mat.resource_name == "Diffuser":
					m.set_surface_override_material(i, _diffuser if on else _diffuser_off)


## Fill the cabinet and the paint rack from what the save already records. A kit's finished model stands in the compartment with
## its kit number once it has been photographed and posted; each owned kit puts three bottles, in its own colours, on the rack.
var _populated := 0


## Everything the cabinet and the paint rack are built from, including the nodes standing there now.
func _populate_signature(owned: Array, col: Collection, slots: Array) -> int:
	var state: Array = [owned.hash(), col.paints.hash(), Graphics.s.get("small_display", false), placed.get("paint_rack")]
	for m in col.models:
		if m["loc"] == "cabinet":
			state.append(m.hash())
	for s in slots:
		state.append((s as Node3D).get_instance_id())
		for c in (s as Node3D).get_children():
			state.append(c.get_instance_id())
	return state.hash()


func populate(owned: Array, posts: Array, col: Collection = null) -> void:
	var built := {}
	for p in posts:
		built[String((p as Dictionary).get("kit", ""))] = true
	var slots := display_slots()
	# standing all the models again stalls the game, and this runs on every station change: skip it while nothing changed
	var sig := _populate_signature(owned, col, slots) if col != null else 0
	if col != null and sig == _populated:
		apply_leds(col)
		return
	_populated = 0
	for m in slots:
		for c in (m as Node3D).get_children():
			c.free()
	if col != null:                                   # the game: every model stands where the collection says
		for m in col.models:
			var at := Collection.slot_index(String(m["slot"]))
			if m["loc"] == "cabinet" and at >= 0 and at < slots.size():
				stand_record(slots[at] as Node3D, m)
				await FrameBudget.breathe()
		apply_leds(col)
	else:                                             # furniture checks: one of every built kit
		for i in KitDefs.IDS.size():
			var id: String = KitDefs.IDS[i]
			if built.has(id) and i < slots.size():
				_stand_model(slots[i] as Node3D, id)
	if not placed.has("paint_rack"):
		return
	var rack := placed["paint_rack"] as Node3D
	var marks := rack.find_children("BottleSlot_*", "Node3D", true, false)
	for c in rack.find_children("Bottle_*", "Node3D", true, false):
		c.free()
	if col != null:                                   # one bottle per paint the player owns
		var n := 0
		for id in PaintShop.PAINTS:
			if col.paints.has(id) and n < marks.size():
				_bottle(marks[n] as Node3D, n + 1, PaintShop.colour(id))
				n += 1
		_populated = _populate_signature(owned, col, slots)
		return
	for i in KitDefs.IDS.size():
		var id: String = KitDefs.IDS[i]
		if not owned.has(id):
			continue
		var cols := _kit_colours(id)
		for j in cols.size():
			var n := i * 3 + j
			if n < marks.size():
				_bottle(marks[n] as Node3D, n + 1, cols[j])


func _bottle(mark: Node3D, number: int, col: Color) -> void:
	var b := Node3D.new()
	b.name = "Bottle_%02d" % number
	b.position = mark.position
	mark.get_parent().add_child(b)
	_cy(b, 1.9, 5.2, Vector3(0, 2.6, 0), _mat(col, 0.35), 16)
	_cy(b, 1.2, 1.8, Vector3(0, 6.1, 0), _mat(Color(0.10, 0.10, 0.11), 0.5), 14)


## The three colours that cover most of a kit's texture and differ from each other.
func _kit_colours(id: String) -> Array:
	if _colours.has(id):
		return _colours[id]
	var out := []
	var tex := load("res://assets/kits/%s/%s_albedo.png" % [id, id]) as Texture2D
	if tex != null:
		var img := tex.get_image()
		if img.is_compressed():
			img.decompress()
		img.resize(64, 64, Image.INTERPOLATE_BILINEAR)
		var count := {}
		for y in 64:
			for x in 64:
				var c := img.get_pixel(x, y)
				if c.v < 0.08:
					continue
				var key := Vector3i(int(c.r * 7.0), int(c.g * 7.0), int(c.b * 7.0))
				count[key] = count.get(key, 0.0) + 0.15 + c.s * c.s * 3.0          # accent colours count for more than grey plastic
		var keys := count.keys()
		keys.sort_custom(func(a, b): return count[a] > count[b])
		for k in keys:
			var c := Color((k.x + 0.5) / 7.0, (k.y + 0.5) / 7.0, (k.z + 0.5) / 7.0).clamp()
			if out.all(func(o): return absf(o.r - c.r) + absf(o.g - c.g) + absf(o.b - c.b) > 0.3):
				out.append(c)
			if out.size() == 3:
				break
	_colours[id] = out
	return out


## A finished kit, as modelled (never scaled or simplified), turned a little and standing on the compartment floor.
func _stand_model(mark: Node3D, id: String) -> void:
	var ps := load("res://assets/kits/%s/%s_blockout.glb" % [id, id]) as PackedScene
	if ps == null:
		return
	var holder := Node3D.new()
	holder.name = "Model_" + id
	mark.add_child(holder)
	holder.scale = Vector3.ONE * Workbench.KIT_SCALE          # true size: the room is in cm, kits are in bench units
	var model := ps.instantiate() as Node3D
	holder.add_child(model)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = ModelView.albedo(id, bool(Graphics.s.get("small_display", false)))
	mat.roughness = 0.85
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var bb := AABB()
	var first := true
	for n in model.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		mi.material_override = mat
		var a: AABB = holder.global_transform.affine_inverse() * mi.global_transform * mi.get_aabb()
		bb = a if first else bb.merge(a)
		first = false
	model.position -= Vector3(bb.get_center().x, bb.position.y, bb.get_center().z)
	holder.rotation_degrees.y = 8.0          # nearly square on, so the longest kit fits a 20 cm compartment
	ContactShadow.under_model(holder, model, 0.5)


## A collection model standing in a compartment at its saved turn and offset (or those in `pose`), at true size.
func stand_record(mark: Node3D, rec: Dictionary, pose := {}) -> Node3D:
	var p: Dictionary = pose if not pose.is_empty() else rec
	var holder := Node3D.new()
	holder.name = "Model_" + String(rec["kit"])
	mark.add_child(holder)
	holder.scale = Vector3.ONE * Workbench.KIT_SCALE * ModelView.cabinet_scale(String(rec["kit"]))          # display-only scale for the humanoids
	holder.position = Vector3(float(p["dx"]), 0, float(p["dz"]))
	var model := ModelView.build(rec, bool(Graphics.s.get("small_display", false)), true)
	model.rotation.y = float(p["yaw"]) + ModelView.cabinet_yaw(String(rec["kit"]))          # display-only; the saved yaw is untouched
	holder.add_child(model)
	var slot := Collection.slot_id(display_slots().find(mark))
	if _leds.has(slot):
		ModelView.set_param(model, "led", _leds[slot])
	ContactShadow.under_model(holder, model, 0.5)
	return holder


var _leds := {}                    # slot id -> the light that falls on what stands there


## Show every compartment's saved LED strip: the strip glows, a soft wash climbs the back panel and the model picks up
## the colour. No lights are created, so twenty strips cost almost nothing.
func apply_leds(col: Collection) -> void:
	var slots := display_slots()
	_leds.clear()
	_led_col = col
	var lights_left := int(Graphics.s.get("cab_lights", 6))
	Graphics.listen(_on_graphics)
	for i in slots.size():
		var mark := slots[i] as Node3D
		var id := Collection.slot_id(i)
		var l := col.led(id)
		var on := bool(l["on"])
		var color := Color(String(l["color"]))
		var level := float(l["level"])
		var holder := mark.get_parent()
		var strip := holder.get_node_or_null("CompartmentLight_%02d" % (i + 1)) as MeshInstance3D
		var glow := holder.get_node_or_null("Glow_%02d" % (i + 1)) as MeshInstance3D
		if on:
			_leds[id] = Color(color.r, color.g, color.b) * level
			if strip != null:
				var m := Workshop.std(color.darkened(0.3), 0.5)
				m.emission_enabled = true
				m.emission = color.lerp(Color.WHITE, 0.30)
				m.emission_energy_multiplier = 0.13 + 1.42 * level
				strip.material_override = m
			if glow == null:
				glow = MeshInstance3D.new()
				glow.name = "Glow_%02d" % (i + 1)
				var q := QuadMesh.new()
				q.size = Vector2(39.6, 20.6)
				glow.mesh = q
				glow.position = mark.position + Vector3(0, 10.6, -10.2)
				_noshadow(glow)
				holder.add_child(glow)
			var gm := StandardMaterial3D.new()
			gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			gm.render_priority = 2
			gm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			gm.albedo_texture = _wash_texture()
			gm.albedo_color = Color(color.r, color.g, color.b, 0.94 * level)
			glow.material_override = gm
			glow.visible = true
			# the strip lights the compartment: a coloured wash on its floor and sides (additive, no cost), and while the preset's
			# budget lasts a real unshadowed light that also lights the model itself
			_led_wash(holder, i + 1, mark, color, level)
			lights_left = _led_light(holder, i + 1, mark, color, level, lights_left)
		else:
			_led_off(holder, i + 1)
			if strip != null:
				strip.material_override = _mat(Color("455362"), 0.48)
			if glow != null:
				glow.visible = false
		for c in mark.get_children():
			if c.get_child_count() > 0 and (c.get_child(0) as Node).has_node("Parts"):
				ModelView.set_param(c.get_child(0), "led", _leds.get(id, Color.BLACK))


var _wash: ImageTexture
var _led_col: Collection


## A graphics preset change: contact shadow strength and how many real LED lights the cabinet may use.
func _on_graphics() -> void:
	_apply_ground_level()
	if _led_col != null:
		apply_leds(_led_col)


func _led_wash(holder: Node, n: int, mark: Node3D, color: Color, level: float) -> void:
	var w := holder.get_node_or_null("LedFloor_%02d" % n) as MeshInstance3D
	if w == null:
		w = MeshInstance3D.new()
		w.name = "LedFloor_%02d" % n
		var q := QuadMesh.new()
		q.orientation = PlaneMesh.FACE_Y
		q.size = Vector2(39.0, 20.0)
		w.mesh = q
		w.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.add_child(w)
		w.position = mark.position + Vector3(0, 0.1, 0)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.render_priority = 2
	m.albedo_texture = _wash_texture()
	m.albedo_color = Color(color.r, color.g, color.b, level * 0.44)
	w.material_override = m
	w.visible = true


## Returns the number of real LED lights still allowed after this one.
func _led_light(holder: Node, n: int, mark: Node3D, color: Color, level: float, left: int) -> int:
	var l := holder.get_node_or_null("LedLight_%02d" % n) as OmniLight3D
	if left <= 0:
		if l != null:
			l.visible = false
		return left
	if l == null:
		l = OmniLight3D.new()
		l.name = "LedLight_%02d" % n
		l.shadow_enabled = false                     # no shadow map per compartment, ever
		l.omni_attenuation = 1.4
		holder.add_child(l)
		l.position = mark.position + Vector3(0, 17.0, 3.0)
	l.omni_range = 24.0 / Workbench.KIT_SCALE
	l.light_color = color.lerp(Color.WHITE, 0.65)
	l.light_energy = 0.95 * level
	l.visible = true
	return left - 1


func _led_off(holder: Node, n: int) -> void:
	for nm in ["LedFloor_%02d", "LedLight_%02d"]:
		var node := holder.get_node_or_null(nm % n) as Node3D
		if node != null:
			node.visible = false


var _graphite_tex: ImageTexture

func _cabinet_graphite(panel: MeshInstance3D, opacity: float) -> void:
	if _graphite_tex == null:
		var img := Image.create(128, 64, false, Image.FORMAT_RGBA8)
		for y in 64:
			for x in 128:
				var p := Vector2((x - 63.5) / 64.0, (y - 31.5) / 32.0)
				var edge := smoothstep(0.48, 1.16, p.length())
				img.set_pixel(x, y, Color("263346").lerp(Color("090e17"), edge))
		img.generate_mipmaps()
		_graphite_tex = ImageTexture.create_from_image(img)
	var mat := panel.material_override as StandardMaterial3D
	mat.albedo_texture = _graphite_tex
	mat.albedo_color = Color(1, 1, 1, opacity)
	mat.render_priority = -2


func _wash_texture() -> ImageTexture:
	if _wash == null:
		var img := Image.create(128, 64, false, Image.FORMAT_RGBA8)
		for y in 64:
			for x in 128:
				var u := absf(x - 63.5) / 64.0
				var v := y / 63.0
				var halo := (1.0 - smoothstep(0.62, 1.0, u)) * exp(-v * 13.0)
				var pool := (1.0 - u * u) * pow(1.0 - v, 1.8)
				img.set_pixel(x, y, Color(1, 1, 1, 0.60 * halo + 0.40 * pool))
		img.generate_mipmaps()
		_wash = ImageTexture.create_from_image(img)
	return _wash


## Free positions for completed models in the display cabinets (ModelSlot markers), for the collection phase.
func display_slots() -> Array:
	var out := []
	for k in placed:
		if String(k).begins_with("display_cabinet"):
			for c in placed[k].find_children("ModelSlot_*", "Node3D", true, false):
				out.append(c)
	return out


## Free positions for unopened kits on the kit shelf (KitSlot markers).
func kit_slots() -> Array:
	var out := []
	for k in placed:
		if String(k).begins_with("kit_shelf"):
			for c in placed[k].find_children("KitSlot_*", "Node3D", true, false):
				out.append(c)
	return out
