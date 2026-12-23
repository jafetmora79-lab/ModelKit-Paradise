class_name PhotoSet
extends RefCounted
## What stands around the model in the photography tent: studio paper backdrops, two data-driven environments (Industrial Hangar,
## Desert Frontier), platforms and diorama props. Everything is plain meshes with simple materials (Compatibility renderer, no
## decals); sizes are centimetres in room space. Adding a backdrop or environment means adding a row to BACKDROPS.

const TONES := [["Warm", Color(1.0, 0.80, 0.60)], ["Neutral", Color(1.0, 0.98, 0.95)], ["Cool", Color(0.74, 0.85, 1.0)]]

## Studio paper rows keep their old indices (saved photographs refer to them); new ones are appended.
## `env` rows are whole places: "need" is the follower count that unlocks them.
const BACKDROPS := [
	{"name": "Tent white", "need": 0, "color": Color(0.96, 0.96, 0.95)}, {"name": "Studio grey", "need": 0, "floor": Color(0.55, 0.56, 0.58), "wall": Color(0.62, 0.63, 0.66)},
	{"name": "Graphite", "need": 0, "floor": Color(0.10, 0.11, 0.13), "wall": Color(0.16, 0.17, 0.20)},
	{"name": "Sunset", "need": 25, "floor": Color(0.45, 0.28, 0.20), "wall": Color(1.0, 0.55, 0.30)},
	{"name": "Neon night", "need": 100, "floor": Color(0.07, 0.05, 0.14), "wall": Color(0.45, 0.10, 0.55)},
	{"name": "Arctic", "need": 250, "floor": Color(0.90, 0.94, 0.99), "wall": Color(0.62, 0.78, 0.95)},
	{"name": "Cream", "need": 0, "floor": Color(0.93, 0.89, 0.80), "wall": Color(0.96, 0.93, 0.85)},
	{"name": "Brick red", "need": 10, "floor": Color(0.35, 0.16, 0.14), "wall": Color(0.62, 0.24, 0.20)},
	{"name": "Midnight blue", "need": 10, "floor": Color(0.06, 0.09, 0.20), "wall": Color(0.10, 0.17, 0.38)},
	{"name": "Mint", "need": 40, "floor": Color(0.78, 0.92, 0.86), "wall": Color(0.62, 0.86, 0.78)},
	{"name": "Industrial Hangar", "need": 0, "env": "hangar"},
	{"name": "Desert Frontier", "need": 100, "env": "desert"},
	# Complete 3D dioramas (Astra), about 60 x 42 x 20 cm with a 33 x 21 cm clear posing surface at the origin. Unlocked for playtesting.
	{"name": "Hangar 3D", "need": 0, "env": "glb_industrial_hangar"}, {"name": "Desert Wasteland", "need": 0, "env": "glb_desert_wasteland"},
	{"name": "Jurassic Valley", "need": 0, "env": "glb_jurassic_valley"}, {"name": "Frozen Frontier", "need": 0, "env": "glb_frozen_frontier"},
	{"name": "Pure black", "need": 0, "color": Color(0.03, 0.03, 0.035)},
	{"name": "Neutral grey", "need": 0, "color": Color(0.46, 0.47, 0.49)},
	{"name": "Beige", "need": 0, "color": Color(0.84, 0.77, 0.64)},
	{"name": "Custom colour", "need": 0, "custom": true},
]
## The side and top diffusion panels of the tent can be recoloured on their own.
const TENT_COLORS := [["White", Color(0.96, 0.96, 0.95)], ["Black", Color(0.04, 0.04, 0.045)], ["Grey", Color(0.46, 0.47, 0.49)], ["Beige", Color(0.84, 0.77, 0.64)]]
const TENT_W := 60.0          # cm, inside the 65 cm tent
const TENT_D := 55.0
const TENT_H := 49.0
const SWEEP_R := 11.0         # radius of the curve between the back and the floor

## A studio light: on, colour, brightness (0 - 2), temperature (-1 warm .. 1 cool, used only by near-white light), direction
## (azimuth: 0 = from the camera, + = to the viewer's right; elevation) and spread (spot angle, degrees).
const LIGHT_NAMES := ["Left softbox", "Right softbox", "Overhead", "Rear accent"]
const LIGHT_SWATCHES := [["White", Color(1, 1, 1)], ["Cyan", Color(0.0, 0.9, 1.0)], ["Magenta", Color(1.0, 0.1, 0.8)], ["Red", Color(1.0, 0.1, 0.05)],
	["Orange", Color(1.0, 0.5, 0.05)], ["Amber", Color(1.0, 0.7, 0.3)], ["Blue", Color(0.25, 0.45, 1.0)], ["Pale cyan", Color(0.7, 0.95, 1.0)]]
const PRESET_NAMES := ["Product Photography", "Cyberpunk", "Industrial", "Inferno", "Frozen", "Golden Hour", "Dark Showcase", "Custom"]


static func backdrop_index(name: String) -> int:
	for i in BACKDROPS.size():
		if String(BACKDROPS[i]["name"]) == name:
			return i
	return 0


static func _l(on: bool, c: Color, level: float, az: float, el: float, spread := 70.0, temp := 0.0) -> Dictionary:
	return {"on": on, "color": c, "level": level, "temp": temp, "az": az, "el": el, "spread": spread}


## Every preset sets the real lights (and the room light level); "bd" / "tent" also set the seamless backdrop and the panels.
static func presets() -> Dictionary:
	var W := Color(1, 1, 1)
	return {
		"Product Photography": {"ambient": 0.22, "bd": "Tent white", "tent": 0, "lights": [_l(true, W, 1.0, -62, 30), _l(true, W, 0.9, 62, 30), _l(true, W, 0.8, 0, 85, 80), _l(false, W, 0.5, 180, 35)]},
		"Cyberpunk": {"ambient": 0.04, "lights": [_l(true, Color(0.0, 0.9, 1.0), 1.7, -66, 25), _l(true, Color(1.0, 0.1, 0.8), 1.7, 66, 25), _l(true, Color(0.5, 0.2, 1.0), 0.35, 0, 85, 80), _l(true, Color(0.2, 0.3, 1.0), 0.6, 180, 35)]},
		"Industrial": {"ambient": 0.07, "lights": [_l(true, Color(0.4, 0.62, 1.0), 1.4, -66, 22), _l(true, Color(0.4, 0.62, 1.0), 1.2, 66, 22), _l(true, Color(1.0, 0.72, 0.4), 1.3, 0, 85, 75), _l(false, W, 0.5, 180, 35)]},
		"Inferno": {"ambient": 0.03, "lights": [_l(true, Color(1.0, 0.1, 0.03), 1.9, -70, 18), _l(true, Color(1.0, 0.48, 0.05), 1.5, 62, 22), _l(false, W, 0.3, 0, 85, 70), _l(true, Color(1.0, 0.35, 0.05), 0.9, 180, 30)]},
		"Frozen": {"ambient": 0.09, "lights": [_l(true, Color(0.25, 0.5, 1.0), 1.5, -64, 26), _l(true, Color(0.7, 0.95, 1.0), 1.3, 64, 26), _l(true, Color(0.85, 0.97, 1.0), 0.8, 0, 85, 80), _l(false, W, 0.5, 180, 35)]},
		"Golden Hour": {"ambient": 0.12, "lights": [_l(true, Color(1.0, 0.68, 0.28), 1.8, -78, 14, 75), _l(true, W, 0.35, 60, 25, 80, 0.0), _l(false, W, 0.5, 0, 85), _l(true, Color(1.0, 0.62, 0.22), 0.7, 180, 25)]},
		"Dark Showcase": {"ambient": 0.02, "bd": "Pure black", "tent": 1, "lights": [_l(true, Color(0.85, 0.92, 1.0), 1.3, -80, 20, 55), _l(true, Color(0.85, 0.92, 1.0), 0.6, 80, 20, 55), _l(false, W, 0.5, 0, 85), _l(true, Color(0.8, 0.9, 1.0), 1.5, 180, 35, 60)]},
	}


## The colour a light really shines with: near-white light follows its temperature, saturated colour is left alone.
static func light_color(l: Dictionary) -> Color:
	var c: Color = l["color"]
	if c.s < 0.2:
		var t := clampf(float(l.get("temp", 0.0)), -1.0, 1.0)
		var tint := Color(1.0, 0.78, 0.55).lerp(c, 1.0 + t) if t < 0.0 else c.lerp(Color(0.62, 0.78, 1.0), t)
		return tint
	return c


static func light_to_data(l: Dictionary) -> Dictionary:
	return {"on": l["on"], "color": (l["color"] as Color).to_html(false), "level": l["level"], "temp": l["temp"], "az": l["az"], "el": l["el"], "spread": l["spread"]}


static func light_from_data(d: Variant, fallback: Dictionary) -> Dictionary:
	if not (d is Dictionary) or not (d as Dictionary).has("color"):
		return fallback.duplicate(true)
	var c := Color.html(String(d["color"])) if String(d["color"]).is_valid_html_color() else (fallback["color"] as Color)
	return _l(bool(d.get("on", true)), c, clampf(float(d.get("level", 1.0)), 0.0, 2.0), clampf(float(d.get("az", 0.0)), -180.0, 180.0),
		clampf(float(d.get("el", 30.0)), 0.0, 88.0), clampf(float(d.get("spread", 70.0)), 20.0, 85.0), clampf(float(d.get("temp", 0.0)), -1.0, 1.0))


const PLATFORMS := ["None", "Round plinth", "Hex plinth", "Rock slab", "Steel grate", "Sand mound", "Hangar plate", "Display riser", "Floor panel"]
const PROPS := ["Crates", "Barrels", "Cones", "Rocks", "Sandbags", "Antenna", "Cactus", "Light bars", "Barrier", "Pallet", "Tyres", "Jerry cans"]
## Modelled in Blender (tools/blender/photo_props.py): bevelled, miniature proportions, flat materials. The code below is the fallback.
const PROP_FILES := {"Crates": "Crates", "Barrels": "Barrels", "Cones": "Cones", "Rocks": "Rocks", "Sandbags": "Sandbags", "Antenna": "Antenna",
	"Cactus": "Cactus", "Light bars": "Lightbars", "Barrier": "Barrier", "Pallet": "Pallet", "Tyres": "Tyres", "Jerry cans": "JerryCans"}
const PROP_SLOTS := ["Off", "Left", "Right", "Back left", "Back right", "Front left", "Front right"]
const MAX_PROPS := 10

## The miniature diorama accessories (assets/props/mini, nominal 1:35, GLBs in metres with the origin at the bottom centre). Every
## prop of the list is one or a few of those models placed as [file, x cm, z cm, yaw degrees, y cm].
const MINI_SETS := {
	"Crates": [["01_crate_large", 0.0, 0.0, 0.0, 0.0], ["01_crate_medium", 3.7, 0.5, 14.0, 0.0], ["01_crate_small", 0.1, 0.0, -12.0, 2.51]],
	"Barrels": [["02_drum_blue", 0.0, 0.0, 0.0, 0.0], ["02_drum_orange", 1.85, 0.4, 40.0, 0.0], ["02_drum_graphite", 0.9, -1.6, 80.0, 0.0]],
	"Cones": [["04_cone_tall", 0.0, 0.0, 0.0, 0.0], ["04_cone_short", 1.7, 0.9, 30.0, 0.0], ["04_cone_short", -1.4, 1.1, 70.0, 0.0]],
	"Rocks": [["06_rock_slab", 0.0, 2.2, 6.0, 0.0], ["06_rock_spire", -1.8, -0.7, 20.0, 0.0], ["06_rock_mesa", 2.2, -0.9, -25.0, 0.0]],
	"Sandbags": [["07_sandbag_wall", 0.0, 0.0, 0.0, 0.0], ["07_sandbag", 0.4, 1.9, 8.0, 0.0]],
	"Antenna": [["03_relay_tower", 0.0, 0.0, 0.0, 0.0]],
	"Cactus": [["05_saguaro", 0.0, 0.0, 0.0, 0.0]],
	"Light bars": [["08_led_bar", 0.0, 0.0, 0.0, 0.0]],
	"Barrier": [["09_jersey_barrier", 0.0, 0.0, 0.0, 0.0]],
	"Pallet": [["10_field_pallet", 0.0, 0.0, 0.0, 0.0]],
	"Tyres": [["11_tire_stack", 0.0, 0.0, 0.0, 0.0], ["11_tire", 3.1, 0.9, 25.0, 0.0]],
	"Jerry cans": [["12_fuel_can_olive", 0.0, 0.0, 10.0, 0.0], ["12_fuel_can_red", 0.4, 1.1, -20.0, 0.0]]}


static func _mini_group(name: String) -> Node3D:
	var root := Node3D.new()
	root.name = "Prop_" + name
	for e in MINI_SETS[name]:
		var path := "res://assets/props/mini/%s.glb" % String(e[0])
		if not ResourceLoader.exists(path):
			root.free()
			return null
		var inst := (load(path) as PackedScene).instantiate() as Node3D
		inst.scale = Vector3.ONE * 100.0                       # metres to the studio's centimetres
		inst.position = Vector3(float(e[1]), float(e[4]), float(e[2]))
		inst.rotation_degrees.y = float(e[3])
		root.add_child(inst)
		for mi in inst.find_children("*", "MeshInstance3D", true, false):
			var m := mi as MeshInstance3D
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			if String(e[0]) == "08_led_bar":
				for i in m.mesh.get_surface_count():
					var sm := m.mesh.surface_get_material(i)
					if sm is StandardMaterial3D and String(sm.resource_name).begins_with("RGB_Diffuser"):
						var d := (sm as StandardMaterial3D).duplicate() as StandardMaterial3D
						d.emission_enabled = true
						d.emission = Color(0.2, 0.85, 1.0)
						d.emission_energy_multiplier = 1.6
						m.set_surface_override_material(i, d)
	return root
const PROP_BASE := {"Crates": 1.0, "Barrels": 1.0, "Cones": 1.0, "Rocks": 0.75, "Sandbags": 0.6, "Antenna": 0.6, "Cactus": 0.7, "Light bars": 0.6}

const HANGAR_DOME := """
shader_type spatial;
render_mode unshaded, cull_front, depth_draw_always;
varying vec3 dir;
void vertex() { dir = normalize(VERTEX); }
void fragment() {
	vec3 d = normalize(dir);
	float a = atan(d.z, d.x);
	float h = d.y;
	vec3 col = vec3(0.11, 0.12, 0.145);
	float rib = abs(fract(a * 7.639437) - 0.5);
	col += vec3(0.035) * smoothstep(0.44, 0.5, rib);
	float seam = abs(fract(h * 9.0) - 0.5);
	col -= vec3(0.03) * smoothstep(0.43, 0.5, seam);
	// the big blast door sits behind the model (+z)
	float u = (a - 1.5708) / 0.42;
	float v = h / 0.55;
	float indoor = step(abs(u), 1.0) * step(0.0, h) * step(h, 0.55);
	float diag = min(abs(u - (2.0 * v - 1.0)), abs(u + (2.0 * v - 1.0)));
	vec3 door = vec3(0.19, 0.2, 0.225) + vec3(0.08) * smoothstep(0.07, 0.0, diag) + vec3(0.07) * smoothstep(0.012, 0.0, abs(u));
	col = mix(col, door, indoor);
	// hazard stripe along the foot of the walls
	float low = step(0.0, h) * step(h, 0.06);
	float hz = step(0.5, fract(a * 22.0 + h * 70.0));
	col = mix(col, mix(vec3(0.06), vec3(0.95, 0.66, 0.06), hz), low);
	// amber strip lights on the walls, cold blue ones beside the door
	float amber = step(0.55, fract(a * 1.2732)) * step(0.30, h) * step(h, 0.33);
	col = mix(col, vec3(1.0, 0.62, 0.15), amber);
	float blue = step(abs(abs(u) - 1.18), 0.025) * step(0.08, h) * step(h, 0.38);
	col = mix(col, vec3(0.35, 0.7, 1.0), blue);
	// ceiling with long white strip lights
	float roof = smoothstep(0.55, 0.62, h);
	vec3 ceil_col = vec3(0.05, 0.055, 0.07) + vec3(0.03) * step(0.5, fract(a * 3.8197));
	float strip = step(0.3, fract(a * 3.8197)) * step(0.7, fract(a * 3.8197) + 0.3) * step(0.72, h) * step(h, 0.78);
	ceil_col = mix(ceil_col, vec3(0.85, 0.93, 1.0), strip);
	col = mix(col, ceil_col, roof);
	ALBEDO = col;
}
"""

const HANGAR_FLOOR := """
shader_type spatial;
void fragment() {
	vec2 p = (UV - 0.5) * 320.0;
	vec2 cell = abs(fract(p / vec2(26.0, 16.0)) - 0.5);
	float seam = smoothstep(0.47, 0.5, max(cell.x, cell.y));
	vec3 col = vec3(0.16, 0.17, 0.19) - vec3(0.06) * seam;
	float ring = step(abs(abs(p.x) - 34.0), 0.7) * step(abs(p.y), 28.0) + step(abs(abs(p.y) - 28.0), 0.7) * step(abs(p.x), 34.0);
	float dash = step(0.5, fract((p.x + p.y) / 4.0));
	col = mix(col, mix(vec3(0.05), vec3(0.95, 0.66, 0.06), dash), clamp(ring, 0.0, 1.0));
	float grate = step(abs(p.y + 60.0), 3.0) * step(abs(p.x), 70.0);
	col = mix(col, vec3(0.04) + vec3(0.06) * step(0.5, fract(p.x / 1.2)), grate);
	ALBEDO = col;
	ROUGHNESS = 0.34;
	METALLIC = 0.55;
}
"""

const DESERT_DOME := """
shader_type spatial;
render_mode unshaded, cull_front, depth_draw_always;
varying vec3 dir;
void vertex() { dir = normalize(VERTEX); }
void fragment() {
	vec3 d = normalize(dir);
	float h = d.y;
	float a = atan(d.z, d.x);
	vec3 col = mix(vec3(1.0, 0.74, 0.52), vec3(0.30, 0.50, 0.88), smoothstep(0.0, 0.75, h));
	vec3 sd = normalize(vec3(-0.6, 0.18, 0.78));
	float s = max(dot(d, sd), 0.0);
	col += vec3(1.0, 0.58, 0.28) * pow(s, 6.0) * 0.55 + vec3(1.0, 0.92, 0.75) * pow(s, 160.0) * 2.0;
	float cl = sin(a * 5.0 + h * 14.0) * sin(a * 11.0 - h * 9.0);
	cl = smoothstep(0.3, 0.9, cl) * smoothstep(0.12, 0.3, h) * (1.0 - smoothstep(0.45, 0.8, h));
	col = mix(col, vec3(1.0, 0.88, 0.8), cl * 0.6);
	float ridge = 0.06 + 0.045 * sin(a * 3.0 + 1.0) + 0.03 * sin(a * 7.0 + 2.0) + 0.025 * step(0.55, sin(a * 13.0 + 0.4));
	vec3 rock = vec3(0.50, 0.28, 0.22) * (0.75 + 0.25 * smoothstep(0.0, ridge, h)) + vec3(0.12, 0.05, 0.02) * s;
	col = mix(col, rock, step(h, ridge));
	ALBEDO = col;
}
"""

const SAND_FLOOR := """
shader_type spatial;
void fragment() {
	vec2 p = (UV - 0.5) * 340.0;
	float n = sin(p.x * 0.35 + sin(p.y * 0.21) * 2.0) * 0.5 + 0.5;
	float g = sin(p.x * 3.1) * sin(p.y * 2.7);
	vec3 sand = mix(vec3(0.78, 0.56, 0.42), vec3(0.90, 0.70, 0.52), n) + vec3(0.025) * g;
	ALBEDO = sand;
	ROUGHNESS = 0.95;
}
"""

static var _shaders := {}


static func _shader(key: String, code: String) -> Shader:
	if not _shaders.has(key):
		var s := Shader.new()
		s.code = code
		_shaders[key] = s
	return _shaders[key]


static func _mat(c: Color, rough := 0.7, metal := 0.0, glow := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = glow
	return m


static var _casts := false      # platforms and props throw shadows; the room-sized scenery does not


static func _mesh(parent: Node3D, mesh: Mesh, pos: Vector3, mat: Material, rot := Vector3.ZERO, casts := false) -> MeshInstance3D:
	casts = casts or _casts
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if casts else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = size
	return _mesh(parent, b, pos, mat, rot)


static func _cyl(parent: Node3D, top: float, bottom: float, h: float, pos: Vector3, mat: Material, rot := Vector3.ZERO, seg := 24) -> MeshInstance3D:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = h
	c.radial_segments = seg
	c.rings = 1
	return _mesh(parent, c, pos, mat, rot)


# ------------------------------------------------------------------ studio paper and environments

## The colour of a backdrop row (`custom` is used by the "Custom colour" row).
static func backdrop_color(b: Dictionary, custom: Color) -> Color:
	if b.get("custom", false):
		return custom
	if b.has("color"):
		return b["color"]
	return b.get("wall", Color(0.96, 0.96, 0.95))


## The seamless interior of the light tent: ONE continuous sweep (floor, a curve, then the back wall - a single mesh, one material, no
## seams) plus the left, right and upper diffusion panels. The sweep colour is the backdrop material; the panels have their own colour.
## All plain lit materials (nothing emissive or unshaded), so every light of the set colours them. Returns {"sweep": mat, "panel": mat}.
static func build_tent(parent: Node3D, centre: Vector3, sweep_col: Color, panel_col: Color, panels := true) -> Dictionary:
	var hw := TENT_W / 2.0
	var dz := TENT_D / 2.0
	var prof: Array = [[-dz, 0.0, 0.0, 1.0], [dz - SWEEP_R, 0.0, 0.0, 1.0]]
	for i in range(1, 13):
		var t := float(i) / 12.0 * PI / 2.0
		prof.append([dz - SWEEP_R + SWEEP_R * sin(t), SWEEP_R - SWEEP_R * cos(t), -sin(t), cos(t)])
	prof.append([dz, TENT_H, -1.0, 0.0])
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var idx := PackedInt32Array()
	for p in prof:
		for x in [-hw, hw]:
			verts.append(Vector3(x, p[1], p[0]))
			norms.append(Vector3(0, p[3], p[2]))
	for i in prof.size() - 1:
		var k := i * 2
		idx.append_array(PackedInt32Array([k, k + 1, k + 2, k + 1, k + 3, k + 2]))
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_INDEX] = idx
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var sm := _mat(sweep_col, 0.92)
	sm.cull_mode = BaseMaterial3D.CULL_DISABLED
	var sweep := MeshInstance3D.new()
	sweep.name = "Sweep"
	sweep.mesh = am
	sweep.material_override = sm
	sweep.position = centre + Vector3(0, -0.04, 0)
	sweep.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(sweep)
	var pm := _mat(panel_col, 0.95)
	if panels:
		for spec in [[Vector2(TENT_D, TENT_H), Vector3(hw, TENT_H / 2.0, 0), Vector3(0, -90, 0), "TentPanelLeft"], [Vector2(TENT_D, TENT_H), Vector3(-hw, TENT_H / 2.0, 0), Vector3(0, 90, 0), "TentPanelRight"],
				[Vector2(TENT_W, TENT_D), Vector3(0, TENT_H, 0), Vector3(90, 0, 0), "TentPanelTop"]]:
			var q := QuadMesh.new()
			q.size = spec[0]
			var mi := MeshInstance3D.new()
			mi.name = String(spec[3])
			mi.mesh = q
			mi.material_override = pm           # single sided: the inside is lit, from outside the panels are not in the way
			mi.position = centre + (spec[1] as Vector3)
			mi.rotation_degrees = spec[2]
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parent.add_child(mi)
	return {"sweep": sm, "panel": pm}


## A whole place around the tent: a dome, a floor, set dressing and (desert) a low sun. `kind` is "hangar" or "desert".
static func build_env(parent: Node3D, centre: Vector3, kind: String) -> void:
	if kind.begins_with("glb_"):
		_build_glb_env(parent, centre, kind.substr(4))
		return
	var dome := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 150.0
	sph.height = 300.0
	sph.radial_segments = 48
	sph.rings = 24
	dome.mesh = sph
	var dm := ShaderMaterial.new()
	dm.shader = _shader(kind + "_dome", HANGAR_DOME if kind == "hangar" else DESERT_DOME)
	dome.material_override = dm
	dome.position = centre
	dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(dome)
	var floor_mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(340, 340)
	floor_mi.mesh = q
	var fm := ShaderMaterial.new()
	fm.shader = _shader(kind + "_floor", HANGAR_FLOOR if kind == "hangar" else SAND_FLOOR)
	floor_mi.material_override = fm
	floor_mi.position = centre + Vector3(0, -0.05, 0)
	floor_mi.rotation.x = -PI / 2.0
	floor_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(floor_mi)
	if kind == "desert":
		_desert_dressing(parent, centre)
	else:
		_hangar_dressing(parent, centre)


## A finished 3D diorama from assets/photo_env (GLB in metres, Y up, origin at the middle of the posing surface). Geometry, UVs, textures
## and materials are untouched; only the scale (metres to the studio's centimetres), the shadow flags and a far backdrop are set here.
static func _build_glb_env(parent: Node3D, centre: Vector3, file: String) -> void:
	ModelView.KitPacks.need("photo")
	var path := "res://assets/photo_env/%s.glb" % file
	if not ResourceLoader.exists(path):
		return
	var inst := (load(path) as PackedScene).instantiate() as Node3D
	inst.name = "Diorama_" + file
	inst.scale = Vector3.ONE * 100.0
	inst.rotation.y = PI                                # the dioramas open toward glTF +Z; the studio camera looks from -Z
	inst.position = centre
	parent.add_child(inst)
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		var n := String(m.name)
		var wall := n.begins_with("Wall_") or n.begins_with("Ribs") or n.begins_with("Ducts") or n.begins_with("VentBank") or n.begins_with("Shutter") or n.begins_with("BlastFrame")
		# the studio lights stand about where the hangar walls are: walls would only shade the whole set, so they do not cast
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if wall else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var sky := MeshInstance3D.new()                    # what the camera sees beyond the cutaway: a soft dark-to-light gradient dome
	var sph := SphereMesh.new()
	sph.radius = 150.0
	sph.height = 300.0
	sph.radial_segments = 32
	sph.rings = 16
	sky.mesh = sph
	var sm := ShaderMaterial.new()
	sm.shader = _shader("glb_sky", GLB_SKY)
	var tint: Array = ({"industrial_hangar": [Color(0.05, 0.06, 0.08), Color(0.22, 0.25, 0.30)], "desert_wasteland": [Color(0.55, 0.40, 0.28), Color(0.95, 0.80, 0.62)],
		"jurassic_valley": [Color(0.10, 0.20, 0.14), Color(0.55, 0.72, 0.55)], "frozen_frontier": [Color(0.18, 0.26, 0.36), Color(0.78, 0.88, 0.97)]}.get(file, [Color(0.1, 0.1, 0.1), Color(0.5, 0.5, 0.5)]) as Array)
	sm.set_shader_parameter("low", tint[0])
	sm.set_shader_parameter("high", tint[1])
	sky.material_override = sm
	sky.position = centre
	sky.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(sky)


const GLB_SKY := """
shader_type spatial;
render_mode unshaded, cull_front, depth_draw_opaque, fog_disabled;
uniform vec4 low : source_color = vec4(0.1, 0.1, 0.1, 1.0);
uniform vec4 high : source_color = vec4(0.6, 0.6, 0.6, 1.0);
varying float h;
void vertex() { h = clamp(VERTEX.y / 150.0 * 0.5 + 0.35, 0.0, 1.0); }
void fragment() { ALBEDO = mix(low.rgb, high.rgb, smoothstep(0.1, 0.9, h)); }
"""


static func _rand(i: int, salt: int) -> float:
	return fposmod(sin(float(i) * 12.9898 + float(salt) * 78.233) * 43758.5453, 1.0)


static func _desert_dressing(parent: Node3D, centre: Vector3) -> void:
	var holder := Node3D.new()
	holder.position = centre
	parent.add_child(holder)
	for i in 16:                                           # standing rock towers around the horizon
		var ang := TAU * float(i) / 16.0 + _rand(i, 1) * 0.3
		var r := 95.0 + 35.0 * _rand(i, 2)
		var h := 22.0 + 34.0 * _rand(i, 3)
		var w := 6.0 + 9.0 * _rand(i, 4)
		var shade := 0.85 + 0.3 * _rand(i, 5)
		var m := _mat(Color(0.56 * shade, 0.30 * shade, 0.22 * shade), 1.0)
		_cyl(holder, w * 0.55, w, h, Vector3(cos(ang) * r, h / 2.0, sin(ang) * r), m, Vector3.ZERO, 7)
		if i % 3 == 0:
			_cyl(holder, w * 0.35, w * 0.6, h * 0.5, Vector3(cos(ang + 0.07) * (r - 5.0), h * 0.25, sin(ang + 0.07) * (r - 5.0)), m, Vector3.ZERO, 6)
	for i in 14:                                           # boulders scattered nearer the set
		var ang := TAU * _rand(i, 6)
		var r := 34.0 + 36.0 * _rand(i, 7)
		var s := 2.5 + 4.5 * _rand(i, 8)
		var sp := SphereMesh.new()
		sp.radius = s
		sp.height = s * 2.0
		sp.radial_segments = 12
		sp.rings = 6
		var mi := _mesh(holder, sp, Vector3(cos(ang) * r, s * 0.35, sin(ang) * r), _mat(Color(0.58, 0.42, 0.34), 1.0))
		mi.scale = Vector3(1.0 + _rand(i, 9) * 0.5, 0.6, 1.0 + _rand(i, 10) * 0.4)
	var sun := DirectionalLight3D.new()
	sun.name = "DesertSun"
	sun.light_color = Color(1.0, 0.74, 0.52)
	sun.light_energy = 0.85
	sun.shadow_enabled = false
	holder.add_child(sun)
	sun.rotation_degrees = Vector3(-20.0, 30.0, 0.0)          # low sun from behind and to the left


static func _hangar_dressing(parent: Node3D, centre: Vector3) -> void:
	var holder := Node3D.new()
	holder.position = centre
	parent.add_child(holder)
	var steel := _mat(Color(0.2, 0.21, 0.24), 0.5, 0.6)
	var yellow := _mat(Color(0.95, 0.68, 0.08), 0.6)
	for i in 6:                                            # steel columns with yellow caps around the bay
		var ang := TAU * float(i) / 6.0 + 0.2
		var r := 100.0
		var p := Vector3(cos(ang) * r, 0, sin(ang) * r)
		_box(holder, Vector3(7, 60, 7), p + Vector3(0, 30, 0), steel)
		_box(holder, Vector3(7.4, 3.0, 7.4), p + Vector3(0, 1.5, 0), yellow)
	for i in 5:                                            # cargo cases lined up at the walls
		var ang := 0.4 + 0.5 * float(i) + _rand(i, 11) * 0.2
		var r := 78.0 + 8.0 * _rand(i, 12)
		var p := Vector3(cos(ang) * r, 0, sin(ang) * r)
		var s := Vector3(12, 8 + 4.0 * _rand(i, 13), 9)
		_box(holder, s, p + Vector3(0, s.y / 2.0, 0), _mat(Color(0.24, 0.25, 0.28), 0.55, 0.4), Vector3(0, -rad_to_deg(ang) + 90.0, 0))
		_box(holder, s * Vector3(1.02, 0.12, 1.02), p + Vector3(0, s.y * 0.75, 0), yellow, Vector3(0, -rad_to_deg(ang) + 90.0, 0))


# ------------------------------------------------------------------ platforms and props

## A platform for a model whose footprint is `foot` (cm, x and z). Returns {"node", "height"}; the node stands on y = 0.
static func build_platform(name: String, foot: Vector2) -> Dictionary:
	var root := Node3D.new()
	root.name = "Platform"
	var d := maxf(foot.x, foot.y) + 7.0
	var h := 0.0
	_casts = true
	match name:
		"Round plinth":
			h = 2.4
			_cyl(root, d / 2.0, d / 2.0 + 0.7, h, Vector3(0, h / 2.0, 0), _mat(Color(0.14, 0.15, 0.17), 0.35, 0.6), Vector3.ZERO, 40)
			_cyl(root, d / 2.0 + 0.05, d / 2.0 + 0.05, 0.25, Vector3(0, h - 0.2, 0), _mat(Color(0.95, 0.62, 0.12), 0.4, 0.0, 0.6), Vector3.ZERO, 40)
		"Hex plinth":
			h = 2.6
			_cyl(root, d / 2.0, d / 2.0 + 0.6, h, Vector3(0, h / 2.0, 0), _mat(Color(0.82, 0.83, 0.86), 0.4, 0.1), Vector3.ZERO, 6)
		"Rock slab":
			h = 3.0
			var rock := _mat(Color(0.5, 0.44, 0.4), 1.0)
			_box(root, Vector3(d, h, d * 0.8), Vector3(0, h / 2.0, 0), rock)
			_box(root, Vector3(d * 0.5, h * 0.7, d * 0.4), Vector3(d * 0.32, h * 0.35, d * 0.33), rock, Vector3(0, 18.0, 0))
			_box(root, Vector3(d * 0.35, h * 0.6, d * 0.3), Vector3(-d * 0.36, h * 0.3, -d * 0.3), rock, Vector3(0, -24.0, 0))
		"Steel grate":
			h = 1.8
			_box(root, Vector3(d, h, d * 0.85), Vector3(0, h / 2.0 - 0.2, 0), _mat(Color(0.08, 0.08, 0.1), 0.6, 0.5))
			var bar := _mat(Color(0.32, 0.34, 0.38), 0.4, 0.7)
			for i in 9:
				_box(root, Vector3(d / 14.0, 0.35, d * 0.85), Vector3((float(i) - 4.0) * d / 9.5, h - 0.05, 0), bar)
		"Sand mound":
			h = 3.0
			var sp := SphereMesh.new()
			sp.radius = d / 2.0
			sp.height = d
			sp.radial_segments = 24
			sp.rings = 8
			var mi := _mesh(root, sp, Vector3(0, 0, 0), _mat(Color(0.86, 0.68, 0.48), 1.0))
			mi.scale = Vector3(1.0, 2.0 * h / d, 0.85)
		"Hangar plate":
			h = 1.8
			_box(root, Vector3(d, h, d * 0.8), Vector3(0, h / 2.0, 0), _mat(Color(0.2, 0.21, 0.24), 0.4, 0.6))
			var y := _mat(Color(0.95, 0.68, 0.08), 0.5)
			_box(root, Vector3(d, 0.12, 0.8), Vector3(0, h + 0.02, d * 0.4 - 0.4), y)
			_box(root, Vector3(d, 0.12, 0.8), Vector3(0, h + 0.02, -d * 0.4 + 0.4), y)
			for sx in [-1.0, 1.0]:
				for sz in [-1.0, 1.0]:
					_cyl(root, 0.4, 0.4, 0.2, Vector3(sx * (d / 2.0 - 1.0), h + 0.08, sz * (d * 0.4 - 1.8)), _mat(Color(0.65, 0.67, 0.72), 0.3, 0.9), Vector3.ZERO, 8)
		"Display riser":
			h = 2.8
			var w := _mat(Color(0.94, 0.95, 0.97), 0.25, 0.0)
			_box(root, Vector3(d + 4.0, h * 0.5, d * 0.9 + 3.0), Vector3(0, h * 0.25, 0), w)
			_box(root, Vector3(d, h * 0.5, d * 0.9), Vector3(0, h * 0.75, 0), w)
		"Floor panel":
			h = 1.2
			var plate := _mat(Color(0.34, 0.36, 0.4), 0.45, 0.65)
			_box(root, Vector3(d, h * 0.7, d * 0.85), Vector3(0, h * 0.35, 0), _mat(Color(0.16, 0.17, 0.2), 0.6, 0.4))
			_box(root, Vector3(d - 0.9, 0.4, d * 0.85 - 0.9), Vector3(0, h * 0.7 + 0.2, 0), plate)       # bevelled top plate on a darker base
			for i in 11:                                                                                  # raised anti-slip ribs
				_box(root, Vector3(d - 2.4, 0.12, 0.3), Vector3(0, h * 0.7 + 0.46, (float(i) - 5.0) * (d * 0.85 - 3.0) / 11.0), _mat(Color(0.44, 0.46, 0.5), 0.35, 0.7))
			for sx in [-1.0, 1.0]:
				for sz in [-1.0, 1.0]:
					_cyl(root, 0.45, 0.45, 0.25, Vector3(sx * (d / 2.0 - 1.1), h * 0.7 + 0.5, sz * (d * 0.425 - 1.1)), _mat(Color(0.7, 0.72, 0.76), 0.3, 0.9), Vector3.ZERO, 8)
		_:
			_casts = false
			root.free()
			return {}
	_casts = false
	return {"node": root, "height": h}


## A diorama prop standing on y = 0, 2 - 8 cm across (miniature proportions next to a 1/72 model), built from primitives with bevels,
## ribs and bands. The returned node is scaled by PROP_BASE; the caller multiplies the player's own scale on top.
static func build_prop(name: String) -> Node3D:
	if MINI_SETS.has(name):
		var g := _mini_group(name)
		if g != null:
			return g
	var path := "res://assets/props/photo_%s.glb" % String(PROP_FILES.get(name, ""))
	if PROP_FILES.has(name) and ResourceLoader.exists(path):
		var ps = load(path)
		if ps is PackedScene:
			var m := (ps as PackedScene).instantiate() as Node3D
			m.name = "Prop_" + name
			for mi in m.find_children("*", "MeshInstance3D", true, false):
				(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			return m
	var r := Node3D.new()
	r.name = "Prop_" + name
	_casts = true
	var grey := _mat(Color(0.3, 0.32, 0.36), 0.5, 0.5)
	var yellow := _mat(Color(0.95, 0.68, 0.08), 0.6)
	match name:
		"Crates":
			var steel := _mat(Color(0.27, 0.3, 0.27), 0.55, 0.35)
			var edge := _mat(Color(0.14, 0.15, 0.14), 0.5, 0.6)
			for spec in [[Vector3(3.2, 2.6, 3.2), Vector3(0, 1.3, 0), 0.0], [Vector3(2.4, 2.0, 2.4), Vector3(3.1, 1.0, 0.5), 16.0], [Vector3(2.0, 1.6, 2.0), Vector3(0.1, 3.4, 0), -12.0]]:
				var sz: Vector3 = spec[0]
				var c := Node3D.new()
				c.position = spec[1]
				c.rotation_degrees.y = spec[2]
				r.add_child(c)
				_box(c, sz - Vector3(0.12, 0.12, 0.12), Vector3.ZERO, steel)
				for ex in [-1.0, 1.0]:                          # corner posts and a lid frame bevel the edges
					for ez in [-1.0, 1.0]:
						_box(c, Vector3(0.22, sz.y, 0.22), Vector3(ex * (sz.x / 2.0 - 0.1), 0, ez * (sz.z / 2.0 - 0.1)), edge)
				_box(c, Vector3(sz.x + 0.06, 0.2, sz.z + 0.06), Vector3(0, sz.y / 2.0 - 0.1, 0), edge)
				_box(c, Vector3(sz.x + 0.06, 0.2, sz.z + 0.06), Vector3(0, -sz.y / 2.0 + 0.1, 0), edge)
				_box(c, Vector3(sz.x + 0.02, 0.28, 0.1), Vector3(0, 0, sz.z / 2.0), yellow)           # painted stripe on the front
		"Barrels":
			var orange := _mat(Color(0.7, 0.26, 0.09), 0.45, 0.45)
			var rib := _mat(Color(0.2, 0.09, 0.05), 0.5, 0.5)
			var lid := _mat(Color(0.5, 0.52, 0.55), 0.35, 0.8)
			for p in [Vector3(0, 0, 0), Vector3(2.8, 0, 0.7), Vector3(1.3, 0, -2.3)]:
				_cyl(r, 1.1, 1.1, 3.2, p + Vector3(0, 1.6, 0), orange, Vector3.ZERO, 20)
				for y in [0.45, 1.6, 2.75]:                                                                  # rolled ribs
					_cyl(r, 1.16, 1.16, 0.16, p + Vector3(0, y, 0), rib, Vector3.ZERO, 20)
				_cyl(r, 0.98, 1.05, 0.14, p + Vector3(0, 3.25, 0), lid, Vector3.ZERO, 20)
				_cyl(r, 0.2, 0.2, 0.16, p + Vector3(0.45, 3.38, 0.2), lid, Vector3.ZERO, 8)
		"Cones":
			var oc := _mat(Color(0.95, 0.38, 0.06), 0.55)
			var wh := _mat(Color(0.93, 0.93, 0.9), 0.55)
			var bk := _mat(Color(0.08, 0.08, 0.09), 0.8)
			for i in 3:
				var p := Vector3(float(i) * 2.4, 0, float(i % 2) * 1.5)
				_box(r, Vector3(1.9, 0.12, 1.9), p + Vector3(0, 0.06, 0), bk)
				_box(r, Vector3(1.6, 0.12, 1.6), p + Vector3(0, 0.18, 0), bk)
				_cyl(r, 0.1, 0.62, 2.1, p + Vector3(0, 1.3, 0), oc, Vector3.ZERO, 16)
				_cyl(r, 0.27, 0.41, 0.38, p + Vector3(0, 1.45, 0), wh, Vector3.ZERO, 16)
				_cyl(r, 0.44, 0.5, 0.2, p + Vector3(0, 0.85, 0), wh, Vector3.ZERO, 16)
		"Rocks":
			for i in 3:
				var s := 2.2 + 1.5 * float(i % 2) + 0.6 * float(i)
				var sp := SphereMesh.new()
				sp.radius = s
				sp.height = s * 2.0
				sp.radial_segments = 7
				sp.rings = 4
				var mi := _mesh(r, sp, Vector3(float(i) * 3.8 - 3.0, s * 0.4, float(i) * 0.9), _mat(Color(0.52, 0.4, 0.34).darkened(0.08 * float(i)), 1.0), Vector3(0, 40.0 * float(i), 12.0 * float(i)))
				mi.scale = Vector3(1.2, 0.7, 1.0)
		"Sandbags":
			var sand := _mat(Color(0.7, 0.6, 0.42), 1.0)
			for i in 3:
				var bag := CapsuleMesh.new()
				bag.radius = 1.0
				bag.height = 4.6
				bag.radial_segments = 10
				bag.rings = 3
				var mi := _mesh(r, bag, Vector3(float(i) * 2.3 - 2.3, 1.0, 0), sand, Vector3(0, float(i) * 4.0 - 4.0, 90.0))
				mi.scale = Vector3(1.0, 1.0, 1.35)
			for i in 2:
				var bag := CapsuleMesh.new()
				bag.radius = 1.0
				bag.height = 4.6
				bag.radial_segments = 10
				bag.rings = 3
				var mi := _mesh(r, bag, Vector3(float(i) * 2.3 - 1.15, 2.7, 0.1), sand, Vector3(0, float(i) * 6.0 - 3.0, 90.0))
				mi.scale = Vector3(1.0, 1.0, 1.35)
		"Antenna":
			_box(r, Vector3(3.2, 1.0, 3.2), Vector3(0, 0.5, 0), grey)
			_cyl(r, 0.3, 0.45, 16.0, Vector3(0, 9.0, 0), _mat(Color(0.5, 0.52, 0.56), 0.4, 0.6), Vector3.ZERO, 10)
			_box(r, Vector3(5.0, 0.3, 0.3), Vector3(0, 12.0, 0), grey)
			_box(r, Vector3(3.4, 0.3, 0.3), Vector3(0, 14.0, 0), grey)
			var tip := SphereMesh.new()
			tip.radius = 0.45
			tip.height = 0.9
			tip.radial_segments = 8
			tip.rings = 4
			_mesh(r, tip, Vector3(0, 17.2, 0), _mat(Color(1.0, 0.15, 0.1), 0.4, 0.0, 2.0))
		"Cactus":
			var g := _mat(Color(0.25, 0.5, 0.28), 0.9)
			_cyl(r, 1.0, 1.2, 9.0, Vector3(0, 4.5, 0), g, Vector3.ZERO, 12)
			_cyl(r, 0.7, 0.7, 3.4, Vector3(1.9, 5.2, 0), g, Vector3(0, 0, 0), 10)
			_cyl(r, 0.7, 0.7, 2.6, Vector3(1.1, 3.6, 0), g, Vector3(0, 0, 90), 10)
			_cyl(r, 0.65, 0.65, 3.0, Vector3(-1.9, 6.3, 0), g, Vector3.ZERO, 10)
			_cyl(r, 0.65, 0.65, 2.4, Vector3(-1.1, 4.8, 0), g, Vector3(0, 0, 90), 10)
		"Light bars":
			_box(r, Vector3(0.9, 11.0, 0.9), Vector3(0, 5.5, 0), _mat(Color(1.0, 0.6, 0.15), 0.4, 0.0, 2.2))
			_box(r, Vector3(0.9, 11.0, 0.9), Vector3(3.2, 5.5, 0), _mat(Color(0.4, 0.72, 1.0), 0.4, 0.0, 2.2))
			_box(r, Vector3(5.0, 0.8, 1.6), Vector3(1.6, 0.4, 0), grey)
		_:
			pass
	_casts = false
	r.scale = Vector3.ONE * float(PROP_BASE.get(name, 1.0))
	return r


## Where a prop sits for a slot name, around a model footprint `foot` (cm), as an offset from the model centre.
static func slot_offset(slot: String, foot: Vector2) -> Vector3:
	var sx := foot.x / 2.0 + 9.0
	var sz := foot.y / 2.0 + 8.0
	match slot:
		"Left": return Vector3(sx, 0, 0)          # +x is the viewer's left
		"Right": return Vector3(-sx, 0, 0)
		"Back left": return Vector3(sx * 0.8, 0, sz)
		"Back right": return Vector3(-sx * 0.8, 0, sz)
		"Front left": return Vector3(sx * 0.9, 0, -sz)
		"Front right": return Vector3(-sx * 0.9, 0, -sz)
	return Vector3.ZERO


## Light position for azimuth / elevation (degrees) around `centre` at radius `r`, seen from the camera side (-z).
static func light_pos(centre: Vector3, az: float, el: float, r := 28.0) -> Vector3:
	var a := deg_to_rad(az)
	var e := deg_to_rad(el)
	return centre + Vector3(-sin(a) * r * cos(e), 4.0 + r * sin(e), -cos(a) * r * cos(e))
