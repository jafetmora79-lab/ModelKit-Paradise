class_name PhotoSet
extends RefCounted
## What stands around the model in the photography tent: studio paper backdrops, two data-driven environments (Industrial Hangar,
## Desert Frontier), platforms and diorama props. Everything is plain meshes with simple materials (Compatibility renderer, no
## decals); sizes are centimetres in room space. Adding a backdrop or environment means adding a row to BACKDROPS.

const TONES := [["Warm", Color(1.0, 0.80, 0.60)], ["Neutral", Color(1.0, 0.98, 0.95)], ["Cool", Color(0.74, 0.85, 1.0)]]

## Studio paper rows keep their old indices (saved photographs refer to them); new ones are appended.
## `env` rows are whole places: "need" is the follower count that unlocks them.
const BACKDROPS := [
	{"name": "Tent white", "need": 0}, {"name": "Studio grey", "need": 0, "floor": Color(0.55, 0.56, 0.58), "wall": Color(0.62, 0.63, 0.66)},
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
]

## Light presets: key, fill, rim as [on, level, tone index, azimuth deg (0 = from the camera, + = to the viewer's right), elevation deg].
const LIGHT_PRESETS := {
	"Soft studio": [[true, 0.9, 1, -40.0, 40.0], [true, 0.55, 1, 45.0, 18.0], [true, 0.4, 2, 170.0, 38.0]],
	"Dramatic": [[true, 1.25, 0, -62.0, 22.0], [true, 0.12, 2, 50.0, 10.0], [true, 0.95, 2, 150.0, 30.0]],
	"Product": [[true, 0.85, 1, 0.0, 62.0], [true, 0.8, 1, 0.0, 12.0], [false, 0.0, 1, 180.0, 30.0]],
	"Golden hour": [[true, 1.2, 0, -75.0, 12.0], [true, 0.3, 2, 55.0, 25.0], [true, 0.8, 0, 160.0, 18.0]],
	"Night": [[true, 0.6, 2, -35.0, 35.0], [true, 0.35, 0, 60.0, 15.0], [true, 1.0, 2, 180.0, 45.0]],
}
const LIGHT_NAMES := ["Key", "Fill", "Rim"]

const PLATFORMS := ["None", "Round plinth", "Hex plinth", "Rock slab", "Steel grate", "Sand mound", "Hangar plate", "Display riser"]
const PROPS := ["Crates", "Barrels", "Cones", "Rocks", "Sandbags", "Antenna", "Cactus", "Light bars"]
const PROP_SLOTS := ["Off", "Left", "Right", "Back left", "Back right", "Front left", "Front right"]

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


static func _mesh(parent: Node3D, mesh: Mesh, pos: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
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

## Studio paper: a floor and a back wall. Returns the nodes (children of `parent`).
static func build_paper(parent: Node3D, centre: Vector3, b: Dictionary) -> void:
	for spec in [[b["floor"], Vector2(60, 48), Vector3(0, -0.5, 0), -PI / 2.0], [b["wall"], Vector2(60, 44), Vector3(0, 21.5, 23.0), 0.0]]:
		var mi := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = spec[1]
		mi.mesh = q
		mi.material_override = _mat(spec[0], 0.8)
		(mi.material_override as StandardMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED
		mi.position = centre + (spec[2] as Vector3)
		mi.rotation.x = spec[3]
		parent.add_child(mi)


## A whole place around the tent: a dome, a floor, set dressing and (desert) a low sun. `kind` is "hangar" or "desert".
static func build_env(parent: Node3D, centre: Vector3, kind: String) -> void:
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
		"Display riser":
			h = 2.8
			var w := _mat(Color(0.94, 0.95, 0.97), 0.25, 0.0)
			_box(root, Vector3(d + 4.0, h * 0.5, d * 0.9 + 3.0), Vector3(0, h * 0.25, 0), w)
			_box(root, Vector3(d, h * 0.5, d * 0.9), Vector3(0, h * 0.75, 0), w)
		_:
			root.free()
			return {}
	return {"node": root, "height": h}


## A diorama prop standing on y = 0, about 4 - 16 cm across, built from primitives.
static func build_prop(name: String) -> Node3D:
	var r := Node3D.new()
	r.name = "Prop_" + name
	var grey := _mat(Color(0.3, 0.32, 0.36), 0.55, 0.4)
	var yellow := _mat(Color(0.95, 0.68, 0.08), 0.6)
	match name:
		"Crates":
			_box(r, Vector3(6, 5, 6), Vector3(0, 2.5, 0), grey)
			_box(r, Vector3(6.05, 0.8, 6.05), Vector3(0, 4.2, 0), yellow)
			_box(r, Vector3(5, 4, 5), Vector3(5.8, 2, 0.8), grey, Vector3(0, 14, 0))
			_box(r, Vector3(4, 3, 4), Vector3(0.2, 6.5, 0), grey, Vector3(0, -10, 0))
		"Barrels":
			var orange := _mat(Color(0.78, 0.3, 0.1), 0.5, 0.3)
			var dark := _mat(Color(0.2, 0.08, 0.04), 0.5, 0.3)
			for p in [Vector3(0, 0, 0), Vector3(4.8, 0, 1.2), Vector3(2.2, 0, -3.8)]:
				_cyl(r, 2.2, 2.2, 5.6, p + Vector3(0, 2.8, 0), orange)
				_cyl(r, 2.28, 2.28, 0.4, p + Vector3(0, 1.4, 0), dark)
				_cyl(r, 2.28, 2.28, 0.4, p + Vector3(0, 4.2, 0), dark)
		"Cones":
			for i in 3:
				var p := Vector3(float(i) * 3.4, 0, float(i % 2) * 2.0)
				_cyl(r, 0.15, 1.4, 3.4, p + Vector3(0, 1.7, 0), _mat(Color(0.95, 0.4, 0.08), 0.6), Vector3.ZERO, 14)
				_cyl(r, 0.55, 0.9, 0.7, p + Vector3(0, 1.8, 0), _mat(Color(0.95, 0.95, 0.95), 0.6), Vector3.ZERO, 14)
				_box(r, Vector3(3.0, 0.3, 3.0), p + Vector3(0, 0.15, 0), _mat(Color(0.1, 0.1, 0.1), 0.8))
		"Rocks":
			for i in 3:
				var s := 2.2 + 1.5 * float(i % 2) + 0.6 * float(i)
				var sp := SphereMesh.new()
				sp.radius = s
				sp.height = s * 2.0
				sp.radial_segments = 12
				sp.rings = 6
				var mi := _mesh(r, sp, Vector3(float(i) * 3.8 - 3.0, s * 0.4, float(i) * 0.9), _mat(Color(0.52, 0.4, 0.34), 1.0))
				mi.scale = Vector3(1.2, 0.7, 1.0)
		"Sandbags":
			var sand := _mat(Color(0.7, 0.6, 0.42), 1.0)
			for i in 3:
				_box(r, Vector3(5.2, 2.0, 2.8), Vector3(float(i) * 5.4 - 5.4, 1.0, 0), sand, Vector3(0, float(i) * 4.0 - 4.0, 0))
			for i in 2:
				_box(r, Vector3(5.2, 2.0, 2.8), Vector3(float(i) * 5.4 - 2.7, 3.0, 0.2), sand, Vector3(0, float(i) * 6.0 - 3.0, 0))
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
static func light_pos(centre: Vector3, az: float, el: float, r := 40.0) -> Vector3:
	var a := deg_to_rad(az)
	var e := deg_to_rad(el)
	return centre + Vector3(-sin(a) * r * cos(e), 6.0 + r * sin(e), -cos(a) * r * cos(e))
