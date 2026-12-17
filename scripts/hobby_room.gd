class_name HobbyRoom
extends Node3D
## The hobby room around the desk: walls, floor, ceiling, window, furniture and accessories.
## Every furniture piece is a SLOT described in assets/room/manifest.json (size, orientation, function). If
## assets/room/<id>.glb exists it is loaded and fitted to the slot, otherwise a procedural placeholder stands there.
## Replacing a placeholder therefore never touches gameplay code. 1 unit = 1 cm, desk plane y = 0, room floor y = FLOOR.
## Gameplay (collision, held pieces, camera) never depends on anything built here: the desk collision lives in Workbench.

const MANIFEST := "res://assets/room/manifest.json"
const FLOOR := -75.0
const CEIL := 170.0
const X0 := -170.0          # left wall
const X1 := 170.0           # right wall
const Z0 := -190.0          # wall behind the camera
const Z1 := 54.0            # back wall behind the desk
const DESK_HX := 64.0
const DESK_Z0 := -36.0
const DESK_Z1 := 52.0

## Atmosphere presets (day is the default; evening and rain are ready for a later settings option).
const PRESETS := {
	"day": {"ambient": Color(0.66, 0.60, 0.53), "ambient_e": 0.62, "window": Color(1.0, 0.95, 0.82), "window_e": 1.6,
		"fill": Color(1.0, 0.92, 0.80), "fill_e": 0.34, "lamp_e": 0.55},
	"evening": {"ambient": Color(0.55, 0.42, 0.36), "ambient_e": 0.50, "window": Color(1.0, 0.62, 0.35), "window_e": 1.0,
		"fill": Color(1.0, 0.72, 0.5), "fill_e": 0.20, "lamp_e": 0.85},
	"rain": {"ambient": Color(0.50, 0.55, 0.62), "ambient_e": 0.55, "window": Color(0.62, 0.70, 0.80), "window_e": 0.9,
		"fill": Color(0.75, 0.82, 0.95), "fill_e": 0.22, "lamp_e": 0.75},
}

var manifest := {}                 # slot id -> manifest entry
var placed := {}                   # slot id -> Node3D (placeholder or supplied asset)
var from_asset := {}               # slot id -> true when a supplied GLB is in use
var preset := "day"
var _window_mat: StandardMaterial3D
var _wood: StandardMaterial3D
var _wood_dark: StandardMaterial3D
var _metal: StandardMaterial3D
var _cream: StandardMaterial3D
var _mats := {}


func _ready() -> void:
	pass


## Build the whole room. `env`/`fill`/`spot` are the scene lights, restyled by the atmosphere preset.
func build() -> void:
	name = "HobbyRoom"
	_load_manifest()
	_materials()
	_architecture()
	_desk()
	_furniture()
	apply_preset(preset)


func _load_manifest() -> void:
	var txt := FileAccess.get_file_as_string(MANIFEST)
	var d = JSON.parse_string(txt) if txt != "" else null
	if d is Dictionary:
		for s in d["slots"]:
			manifest[String(s["id"])] = s


# ------------------------------------------------------------------ materials

func _mat(c: Color, rough := 0.8, metal := 0.0) -> StandardMaterial3D:
	var key := "%s_%s_%s" % [c.to_html(), rough, metal]
	if not _mats.has(key):
		_mats[key] = Workshop.std(c, rough, metal)
	return _mats[key]


func _materials() -> void:
	var tex := Workshop.wood_texture()
	_wood = Workshop.std(Color(1.0, 0.82, 0.68), 0.62)
	_wood.albedo_texture = tex
	_wood.uv1_triplanar = true
	_wood.uv1_scale = Vector3(0.012, 0.012, 0.012)
	_wood.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_wood_dark = _wood.duplicate() as StandardMaterial3D
	_wood_dark.albedo_color = Color(0.66, 0.5, 0.42)
	_metal = Workshop.std(Color(0.16, 0.16, 0.17), 0.45, 0.6)
	_cream = Workshop.std(Color(0.93, 0.89, 0.8), 0.85)
	_window_mat = Workshop.std(Color(1, 0.95, 0.8), 1.0)
	_window_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED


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


# ------------------------------------------------------------------ slots

func _size_of(id: String) -> Vector3:
	var s: Array = manifest.get(id, {}).get("size", [10, 10, 10])
	return Vector3(s[0], s[2], s[1])           # manifest W x D x H -> (x, y up, z)


## Put the slot's content (supplied GLB, else the placeholder from `builder`) at `pos` (bottom centre) turned by `yaw` degrees.
func _slot(id: String, pos: Vector3, yaw: float, builder: Callable) -> Node3D:
	if manifest.has(id) and not bool(manifest[id].get("enabled", true)):
		return null
	var root := Node3D.new()
	root.name = id
	root.position = pos
	root.rotation_degrees.y = yaw
	add_child(root)
	var path := "res://assets/room/%s.glb" % id
	var used := false
	if ResourceLoader.exists(path):
		var ps = load(path)
		if ps is PackedScene:
			var inst := (ps as PackedScene).instantiate() as Node3D
			root.add_child(inst)
			_fit(inst, _size_of(id))
			used = true
	if not used:
		builder.call(root, _size_of(id))
	placed[id] = root
	from_asset[id] = used
	return root


## Scale a supplied asset uniformly to fit the slot, bottom centre on the origin.
func _fit(n: Node3D, size: Vector3) -> void:
	var bb := AABB()
	var first := true
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var a: AABB = (mi as MeshInstance3D).global_transform * (mi as MeshInstance3D).get_aabb()
		bb = a if first else bb.merge(a)
		first = false
	if first or bb.size.x < 0.0001 or bb.size.y < 0.0001 or bb.size.z < 0.0001:
		return
	var k := minf(size.x / bb.size.x, minf(size.y / bb.size.y, size.z / bb.size.z))
	n.scale = Vector3.ONE * k
	n.position = Vector3(-(bb.position.x + bb.size.x * 0.5), -bb.position.y, -(bb.position.z + bb.size.z * 0.5)) * k


# ------------------------------------------------------------------ architecture

func _architecture() -> void:
	var wall := _mat(Color(0.66, 0.70, 0.60), 0.95)             # sage
	var wall_dim := _mat(Color(0.60, 0.64, 0.55), 0.95)
	var floor_m := _wood_dark
	var ceil_m := _mat(Color(0.92, 0.9, 0.84), 0.95)
	var w := X1 - X0
	var d := Z1 - Z0
	var h := CEIL - FLOOR
	# floor, ceiling
	_bx(self, Vector3(w, 1.0, d), Vector3((X0 + X1) / 2.0, FLOOR - 0.5, (Z0 + Z1) / 2.0), floor_m)
	_bx(self, Vector3(w, 1.0, d), Vector3((X0 + X1) / 2.0, CEIL + 0.5, (Z0 + Z1) / 2.0), ceil_m)
	# walls (thin boxes, seen from inside)
	_bx(self, Vector3(w, h, 1.0), Vector3((X0 + X1) / 2.0, (FLOOR + CEIL) / 2.0, Z1 + 0.5), wall)
	_bx(self, Vector3(w, h, 1.0), Vector3((X0 + X1) / 2.0, (FLOOR + CEIL) / 2.0, Z0 - 0.5), wall_dim)
	_bx(self, Vector3(1.0, h, d), Vector3(X0 - 0.5, (FLOOR + CEIL) / 2.0, (Z0 + Z1) / 2.0), wall_dim)
	_bx(self, Vector3(1.0, h, d), Vector3(X1 + 0.5, (FLOOR + CEIL) / 2.0, (Z0 + Z1) / 2.0), wall_dim)
	# skirting boards and a crown moulding, so the room reads as built, not as boxes
	var trim := _cream
	_bx(self, Vector3(w, 9.0, 1.4), Vector3((X0 + X1) / 2.0, FLOOR + 4.5, Z1 - 0.7), trim)
	_bx(self, Vector3(1.4, 9.0, d), Vector3(X0 + 0.7, FLOOR + 4.5, (Z0 + Z1) / 2.0), trim)
	_bx(self, Vector3(1.4, 9.0, d), Vector3(X1 - 0.7, FLOOR + 4.5, (Z0 + Z1) / 2.0), trim)
	_bx(self, Vector3(w, 5.0, 2.0), Vector3((X0 + X1) / 2.0, CEIL - 2.5, Z1 - 1.0), trim)
	_bx(self, Vector3(2.0, 5.0, d), Vector3(X0 + 1.0, CEIL - 2.5, (Z0 + Z1) / 2.0), trim)
	_bx(self, Vector3(2.0, 5.0, d), Vector3(X1 - 1.0, CEIL - 2.5, (Z0 + Z1) / 2.0), trim)
	# a ceiling light fixture (emissive disc; the real light comes from the lamp and the window)
	var fix := _cy(self, 14.0, 2.0, Vector3(0, CEIL - 1.0, 10.0), _window_mat, 20)
	fix.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _desk() -> void:
	# desk plane stays the existing wood floor mesh in main.gd; here: the rear ledge, edge band and the body below it
	var edge := _wood
	var ledge_z := (Z1 + 34.0) / 2.0
	_bx(self, Vector3(DESK_HX * 2.0, 3.0, Z1 - 34.0 - 0.5), Vector3(0, -1.55, ledge_z), edge)         # rear ledge continues the desktop
	_slot("workbench_body", Vector3(0, FLOOR, (DESK_Z0 + DESK_Z1) / 2.0), 180.0, _ph_workbench)
	_slot("workbench_hutch", Vector3(0, 0.0, 44.0), 180.0, _ph_hutch)


func _furniture() -> void:
	_slot("floor_rug", Vector3(-20, FLOOR + 0.02, -70), 0.0, _ph_rug)
	_slot("office_chair", Vector3(-70, FLOOR, -62), 25.0, _ph_chair)
	_slot("window", Vector3(X0 + 3.0, 0.0, -10), 90.0, _ph_window)
	_slot("display_cabinet", Vector3(-105, FLOOR, Z1 - 17.0), 180.0, _ph_cabinet)
	_slot("storage_drawers", Vector3(105, FLOOR, Z1 - 21.0), 180.0, _ph_drawers)
	_slot("wall_shelf", Vector3(-40, 40, Z1 - 9.5), 180.0, _ph_shelf)
	_slot("wall_shelf", Vector3(-40, 64, Z1 - 9.5), 180.0, _ph_shelf)              # second instance: `placed` keeps the last, both are children
	_slot("paint_rack", Vector3(-48, 64 + 2.0, Z1 - 9.5), 180.0, _ph_paint_rack)
	_slot("tool_pegboard", Vector3(55, 45, Z1 - 1.6), 180.0, _ph_pegboard)
	_slot("photo_corner", Vector3(125, FLOOR, -40), -90.0, _ph_photo)


# ------------------------------------------------------------------ placeholders (procedural, replaceable)

func _ph_workbench(r: Node3D, s: Vector3) -> void:
	# s = (128, 75, 88): origin bottom centre, front (drawers) towards +Z, top surface at y = s.y (the desk plane)
	var h := s.y
	var dark := _mat(Color(0.2, 0.2, 0.21), 0.5, 0.5)
	_bx(r, Vector3(s.x, 3.2, s.z), Vector3(0, h - 1.7, 0), _wood)                                       # top slab
	var pw := 32.0
	var pd := 62.0
	var pz := s.z / 2.0 - pd / 2.0 - 2.0                                                              # pedestal depth centre
	for sgn in [-1.0, 1.0]:
		var cx: float = sgn * (s.x / 2.0 - pw / 2.0 - 2.0)
		_bx(r, Vector3(pw, h - 3.4, pd), Vector3(cx, (h - 3.4) / 2.0, pz), dark)
		var dh := (h - 10.0) / 3.0
		for i in 3:
			var dy := 4.0 + dh * (i + 0.5)
			_bx(r, Vector3(pw - 3.0, dh - 1.4, 1.2), Vector3(cx, dy, pz + pd / 2.0 + 0.4), _wood)
			_bx(r, Vector3(14.0, 1.4, 1.6), Vector3(cx, dy + dh * 0.15, pz + pd / 2.0 + 1.6), _metal)
	# modesty panel at the back and a knee shelf between the pedestals
	var iw := s.x - pw * 2.0 - 8.0
	_bx(r, Vector3(iw, h - 14.0, 1.2), Vector3(0, (h - 14.0) / 2.0 + 10.0, pz - pd / 2.0 + 1.0), _mat(Color(0.24, 0.21, 0.2), 0.8))
	_bx(r, Vector3(iw, 2.4, pd - 10.0), Vector3(0, 24.0, pz - 3.0), _wood)


func _ph_hutch(r: Node3D, s: Vector3) -> void:
	# s = (124, 24, 16); front +Z in slot space (the slot is turned 180 degrees so it faces the player)
	var wd := _wood
	var back := _mat(Color(0.5, 0.33, 0.22), 0.8)
	_bx(r, Vector3(s.x, s.y, 1.0), Vector3(0, s.y / 2.0, -s.z / 2.0 + 0.5), back)
	for sgn in [-1.0, 1.0]:
		_bx(r, Vector3(1.6, s.y, s.z), Vector3(sgn * (s.x / 2.0 - 0.8), s.y / 2.0, 0), wd)
	for i in 5:
		_bx(r, Vector3(1.2, s.y * 0.5, s.z), Vector3(-s.x / 2.0 + (i + 1) * s.x / 6.0, s.y * 0.25, 0), wd)
	_bx(r, Vector3(s.x, 1.2, s.z), Vector3(0, s.y * 0.52, 0), wd)
	_bx(r, Vector3(s.x, 1.2, s.z), Vector3(0, s.y - 0.6, 0), wd)
	# a pair of small drawers and a caddy with tools
	var cad := _mat(Color(0.45, 0.38, 0.34), 0.7)
	_bx(r, Vector3(12, 8, 9), Vector3(-6, 4, 1.0), cad)
	_bx(r, Vector3(5.2, 3.0, 0.6), Vector3(-9.5, 5.0, 5.7), _metal)
	_bx(r, Vector3(5.2, 3.0, 0.6), Vector3(-2.5, 5.0, 5.7), _metal)


func _ph_rug(r: Node3D, s: Vector3) -> void:
	_bx(r, Vector3(s.x, 0.8, s.z), Vector3(0, 0.4, 0), _mat(Color(0.34, 0.27, 0.24), 1.0))
	_bx(r, Vector3(s.x - 16.0, 0.9, s.z - 16.0), Vector3(0, 0.4, 0), _mat(Color(0.45, 0.4, 0.32), 1.0))


func _ph_chair(r: Node3D, s: Vector3) -> void:
	var lea := _mat(Color(0.26, 0.15, 0.10), 0.55)
	var blk := _mat(Color(0.12, 0.1, 0.1), 0.5, 0.1)
	for i in 5:                                           # five-star base
		var a := i * TAU / 5.0
		var leg := _bx(r, Vector3(3.2, 2.6, 30.0), Vector3(sin(a) * 15.0, 7.0, cos(a) * 15.0), blk)
		leg.rotation.y = a
		_cy(r, 2.4, 4.0, Vector3(sin(a) * 29.0, 2.5, cos(a) * 29.0), blk, 10)
	_cy(r, 3.0, 30.0, Vector3(0, 22.0, 0), blk, 10)
	_bx(r, Vector3(52.0, 9.0, 50.0), Vector3(0, 43.0, 0), lea)                                   # seat
	_bx(r, Vector3(48.0, 62.0, 10.0), Vector3(0, 78.0, -24.0), lea)                               # back
	_bx(r, Vector3(24.0, 14.0, 8.0), Vector3(0, 114.0 - 4.0, -24.0), lea)                         # headrest
	for sgn in [-1.0, 1.0]:
		_bx(r, Vector3(5.0, 26.0, 5.0), Vector3(sgn * 27.0, 58.0, -2.0), blk)
		_bx(r, Vector3(7.0, 3.0, 28.0), Vector3(sgn * 27.0, 72.0, 2.0), blk)


func _ph_window(r: Node3D, s: Vector3) -> void:
	# s = (96, 110, 6): wall mounted, glass pane emits the daylight colour
	var cy := s.y * 0.5 + 8.0
	_bx(r, Vector3(s.x - 4.0, s.y - 4.0, 0.6), Vector3(0, cy, 1.2), _window_mat)
	var fr := _cream
	_bx(r, Vector3(s.x, 4.0, 4.0), Vector3(0, cy + s.y / 2.0 - 2.0, 1.5), fr)
	_bx(r, Vector3(s.x, 4.0, 4.0), Vector3(0, cy - s.y / 2.0 + 2.0, 1.5), fr)
	for sgn in [-1.0, 1.0]:
		_bx(r, Vector3(4.0, s.y, 4.0), Vector3(sgn * (s.x / 2.0 - 2.0), cy, 1.5), fr)
	_bx(r, Vector3(3.0, s.y - 4.0, 3.0), Vector3(0, cy, 1.5), fr)                                 # mullions
	_bx(r, Vector3(s.x - 4.0, 3.0, 3.0), Vector3(0, cy, 1.5), fr)
	_bx(r, Vector3(s.x + 8.0, 3.0, 9.0), Vector3(0, cy - s.y / 2.0 - 1.0, 4.0), fr)               # sill


func _ph_cabinet(r: Node3D, s: Vector3) -> void:
	# s = (72, 120, 32). Open display shelves behind glass; ModelSlot markers for the future collection display
	var wd := _wood
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.75, 0.85, 0.9, 0.16)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.roughness = 0.1
	_bx(r, Vector3(s.x, s.y, 1.0), Vector3(0, s.y / 2.0, -s.z / 2.0 + 0.5), _mat(Color(0.42, 0.28, 0.2), 0.8))
	for sgn in [-1.0, 1.0]:
		_bx(r, Vector3(2.0, s.y, s.z), Vector3(sgn * (s.x / 2.0 - 1.0), s.y / 2.0, 0), wd)
	for i in 5:
		var y := 1.0 + i * (s.y - 2.0) / 4.0
		_bx(r, Vector3(s.x, 2.0, s.z), Vector3(0, y, 0), wd)
		if i < 4:
			var m := Marker3D.new()
			m.name = "ModelSlot_%d" % (i * 2 + 1)
			m.position = Vector3(-s.x * 0.2, y + 1.0, 0)
			r.add_child(m)
			var m2 := Marker3D.new()
			m2.name = "ModelSlot_%d" % (i * 2 + 2)
			m2.position = Vector3(s.x * 0.2, y + 1.0, 0)
			r.add_child(m2)
	var g := _bx(r, Vector3(s.x - 4.0, s.y - 4.0, 0.4), Vector3(0, s.y / 2.0, s.z / 2.0 - 0.4), glass)
	g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# interior light strip
	var strip := _bx(r, Vector3(s.x - 6.0, 0.8, 1.0), Vector3(0, s.y - 3.0, s.z / 2.0 - 3.0), _window_mat)
	strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _ph_drawers(r: Node3D, s: Vector3) -> void:
	# s = (44, 96, 40)
	var wd := _wood
	_bx(r, Vector3(s.x, s.y, s.z), Vector3(0, s.y / 2.0, 0), _mat(Color(0.3, 0.3, 0.3), 0.7))
	var n := 4
	var dh := (s.y - 6.0) / n
	for i in n:
		_bx(r, Vector3(s.x - 3.0, dh - 1.2, 1.0), Vector3(0, 3.0 + dh * (i + 0.5), s.z / 2.0 + 0.3), wd)
		_bx(r, Vector3(12.0, 1.2, 1.6), Vector3(0, 3.0 + dh * (i + 0.5) + dh * 0.2, s.z / 2.0 + 1.3), _metal)


func _ph_shelf(r: Node3D, s: Vector3) -> void:
	# s = (90, 4, 18): the board with two brackets; origin is the board's bottom centre
	_bx(r, Vector3(s.x, s.y, s.z), Vector3(0, s.y / 2.0, 0), _wood)
	for sgn in [-1.0, 1.0]:
		_bx(r, Vector3(1.6, 7.0, s.z - 2.0), Vector3(sgn * s.x * 0.38, -3.5, 0), _metal)


func _ph_paint_rack(r: Node3D, s: Vector3) -> void:
	# s = (44, 30, 10): a tiered rack with a MultiMesh of bottles (one draw call)
	for t in 3:
		var y := 0.0 + t * 7.5
		_bx(r, Vector3(s.x, 0.8, s.z), Vector3(0, y + 0.4 + 3.0, 0), _wood_dark)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var cyl := CylinderMesh.new()
	cyl.top_radius = 1.0
	cyl.bottom_radius = 1.0
	cyl.height = 3.2
	cyl.radial_segments = 10
	cyl.rings = 1
	mm.mesh = cyl
	var cols := [Color(0.8, 0.2, 0.15), Color(0.2, 0.42, 0.8), Color(0.95, 0.75, 0.15), Color(0.9, 0.9, 0.9), Color(0.15, 0.15, 0.17), Color(0.2, 0.55, 0.3), Color(0.55, 0.3, 0.6), Color(0.85, 0.5, 0.15)]
	var per := 8
	mm.instance_count = per * 3
	for t in 3:
		for i in per:
			var idx := t * per + i
			mm.set_instance_transform(idx, Transform3D(Basis(), Vector3(-s.x / 2.0 + 3.2 + i * (s.x - 6.4) / (per - 1), t * 7.5 + 0.8 + 3.0 + 1.6, 0)))
			mm.set_instance_color(idx, cols[(i + t * 3) % cols.size()])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	var mat := Workshop.std(Color.WHITE, 0.4)
	mat.vertex_color_use_as_albedo = true
	mmi.material_override = mat
	r.add_child(mmi)


func _ph_pegboard(r: Node3D, s: Vector3) -> void:
	# s = (64, 46, 3): board + hanging hobby tools
	_bx(r, Vector3(s.x, s.y, 1.2), Vector3(0, 0, 0), _mat(Color(0.82, 0.78, 0.68), 0.9))
	var tools := [[-22.0, 12.0, Color(0.85, 0.2, 0.15)], [-14.0, 10.0, Color(0.15, 0.15, 0.17)], [-6.0, 13.0, Color(0.8, 0.8, 0.82)],
		[2.0, 11.0, Color(0.9, 0.7, 0.2)], [10.0, 13.0, Color(0.2, 0.45, 0.8)], [18.0, 9.0, Color(0.15, 0.15, 0.17)]]
	for t in tools:
		_bx(r, Vector3(2.2, t[1], 1.6), Vector3(t[0], 6.0 - t[1] / 2.0 + 8.0, 1.4), _mat(t[2], 0.5, 0.2))
	_bx(r, Vector3(s.x - 6.0, 1.0, 5.0), Vector3(0, -12.0, 3.0), _wood)                           # little shelf for tins
	for i in 3:
		_cy(r, 2.2, 3.5, Vector3(-14.0 + i * 11.0, -12.0 + 2.2, 3.0), _mat([Color(0.75, 0.72, 0.2), Color(0.3, 0.3, 0.32), Color(0.6, 0.2, 0.2)][i], 0.5, 0.3), 12)


func _ph_photo(r: Node3D, s: Vector3) -> void:
	# s = (70, 90, 60): small table, collapsible light tent (translucent), tripod with a camera
	var tb := _bx(r, Vector3(s.x, 2.4, s.z * 0.7), Vector3(0, 52.0, 0), _wood)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_bx(r, Vector3(3.0, 52.0, 3.0), Vector3(sx * (s.x / 2.0 - 4.0), 26.0, sz * (s.z * 0.35 - 4.0)), _metal)
	var tent := StandardMaterial3D.new()
	tent.albedo_color = Color(0.96, 0.95, 0.9, 0.55)
	tent.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_bx(r, Vector3(30.0, 28.0, 30.0), Vector3(-8.0, 54.0 + 14.0, 0), tent).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for i in 3:
		var a := i * TAU / 3.0
		var leg := _bx(r, Vector3(1.4, 46.0, 1.4), Vector3(22.0 + sin(a) * 4.0, 23.0, -6.0 + cos(a) * 4.0), _metal)
		leg.rotation = Vector3(sin(a) * 0.12, 0, cos(a) * 0.12)
	_bx(r, Vector3(7.0, 5.0, 4.0), Vector3(22.0, 48.0, -6.0), _mat(Color(0.12, 0.12, 0.13), 0.4, 0.4))
	_cy(r, 1.6, 2.4, Vector3(22.0, 48.0, -3.0), _mat(Color(0.2, 0.25, 0.3), 0.2, 0.5)).rotation.x = PI / 2.0
	tb.name = "Table"


# ------------------------------------------------------------------ atmosphere

## Restyle the scene lights for "day", "evening" or "rain". Safe to call any time after the room is in the tree.
func apply_preset(p: String, env: Environment = null, fill: OmniLight3D = null, spot: SpotLight3D = null) -> void:
	if not PRESETS.has(p):
		return
	preset = p
	var d: Dictionary = PRESETS[p]
	_window_mat.albedo_color = (d["window"] as Color) * float(d["window_e"]) * 0.6
	if env != null:
		env.ambient_light_color = d["ambient"]
		env.ambient_light_energy = d["ambient_e"]
	if fill != null:
		fill.light_color = d["fill"]
		fill.light_energy = d["fill_e"]
	if spot != null:
		spot.light_energy = d["lamp_e"]


## Free positions for completed models in the display cabinet (global transforms), for the collection phase.
func display_slots() -> Array:
	var out := []
	if placed.has("display_cabinet"):
		for c in placed["display_cabinet"].get_children():
			if c is Marker3D and String(c.name).begins_with("ModelSlot_"):
				out.append(c)
	return out
