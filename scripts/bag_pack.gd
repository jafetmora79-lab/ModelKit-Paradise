class_name BagPack
extends Node3D
## The visible plastic of one interactive poly bag: a back sheet, a front sheet draped over the runners (BagDrape) and the
## tear-off strip of each. Set the public values, then call refresh(). Sheets are posed with blend shapes built here; the
## strip is small and is bent on the CPU so it can curl after the tear. Units are bag-local, mouth at +z.

const SEGMENTS := 8            # tear progress steps (one ripping sound each)
const STRIP := 0.55            # depth of the tear-off strip
const STRIP_COLS := 48
const KEYS := ["grab_l", "grab_r", "stretch", "partial_l", "partial_r", "open", "empty"]
# Clear film: almost nothing where it faces the camera squarely; light only where its slope mirrors one of a few soft strip
# lights, so bright shapes follow the real folds and move with the plastic.
const SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;
uniform sampler2D slopes : filter_linear_mipmap, repeat_enable;   // fine creases: rg = surface slope
uniform float strength = 1.0;                                     // back sheet reflects much less
uniform float torn = 0.0;
uniform float body = 0.0;                                         // a loose strip reads a little denser
uniform vec2 offset = vec2(0.0);
uniform sampler2D streaks : filter_linear, repeat_disable;       // r = brightness, g = which view angle lights it
uniform vec2 size = vec2(4.0, 8.0);

float band(float v, float at, float half_width) {
	return 1.0 - smoothstep(half_width * 0.3, half_width, abs(v - at));
}

void fragment() {
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 v = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	if (dot(n, v) < 0.0) n = -n;
	vec2 s = texture(slopes, UV * vec2(0.27, 0.11) + offset).rg * 2.0 - 1.0;
	n = normalize(n + vec3(s.x, 0.0, s.y * 0.4) * 0.14);
	vec3 r = reflect(-v, n);
	float fres = pow(1.0 - clamp(dot(n, v), 0.0, 1.0), 4.0);
	// broad soft sheen off the steep parts, different lamps in different directions
	float sheen = band(dot(r, normalize(vec3(1.0, 0.15, 0.45))), 0.24, 0.2) * smoothstep(-0.5, 0.3, r.z + r.x);
	sheen += 0.7 * band(dot(r, normalize(vec3(-1.0, 0.3, -0.35))), 0.14, 0.18);
	// the folds: each lights up over its own range of angles and slides in brightness with the view
	vec2 at = UV / size + 0.5;
	if (strength < 0.5) at = vec2(1.0 - at.x, at.y);
	vec2 m = texture(streaks, at).rg;
	float turn = dot(r, vec3(2.1, 0.7, 1.6)) + m.g * 6.283;
	float flash = 0.45 + 0.55 * smoothstep(-0.4, 0.8, sin(turn * 1.7));
	float fold = m.r * flash;
	float light = clamp((fold * 0.95 + sheen * 0.13) * strength, 0.0, 1.0);
	float shade = band(dot(r, normalize(vec3(0.8, 0.2, -0.6))), 0.05, 0.22) * strength;   // a slope mirroring the dark room
	float seal = COLOR.r * (0.05 + 0.09 * step(0.5, fract(COLOR.b * 2.0)));
	float lip = COLOR.g * torn * 0.6;
	float a = body + 0.006 * strength + fres * 0.22 * strength + seal + lip + light * 0.85 + shade * 0.14;
	// feathered sides pick up a little colour from the room
	vec3 rim = m.g > 0.6 ? vec3(1.0, 0.90, 0.78) : vec3(0.62, 0.78, 1.0);
	vec3 glint = mix(rim, vec3(1.0), smoothstep(0.1, 0.55, fold));
	ALBEDO = mix(glint, vec3(0.03, 0.035, 0.05), clamp(shade * 0.14 / max(a, 0.001), 0.0, 1.0));
	ALPHA = clamp(a, 0.0, 0.93);
}
"""

var side := 1              # which mouth corner was grabbed / torn from: -1 or +1 (x)
var grab := 0.0
var stretch := 0.0
var tear := 0.0            # 0 sealed .. 1 the whole strip is off
var emptied := 0.0
var pull := Vector3.ZERO   # where the player's hand is (bag space) while tearing

var width := 4.0
var half := 4.0
var _drape: Dictionary
var _sheets: Array[MeshInstance3D] = []      # back, front
var _strips: Array[MeshInstance3D] = []      # back, front
var _materials: Array[ShaderMaterial] = []   # back, front
var _noise := FastNoiseLite.new()
var _grid := "y"           # which drape grid _height reads: "y" for positions, "n" for reflection normals

static var _shader: Shader
static var _slopes: ImageTexture


## `drape` from BagDrape.compute().
func setup(drape: Dictionary, seed_: int) -> void:
	_drape = drape
	width = drape["w"]
	half = drape["h"]
	_noise.seed = seed_
	_noise.frequency = 0.8
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER
		_slopes = _slope_map()
	# the heavy part (vertex and normal arrays for every pose) is pure arithmetic: worker thread while the screen keeps drawing
	var data: Array = await FrameBudget.offload(func(): return [_sheet_data(-1), _sheet_data(1)])
	for s in [-1, 1]:
		var mat := ShaderMaterial.new()
		mat.shader = _shader
		mat.render_priority = 1 if s < 0 else 2        # after the runners, back before front
		mat.set_shader_parameter("slopes", _slopes)
		mat.set_shader_parameter("strength", 0.22 if s < 0 else 1.0)
		mat.set_shader_parameter("offset", Vector2(seed_ * 0.173 + s * 0.31, seed_ * 0.291))
		mat.set_shader_parameter("streaks", ImageTexture.create_from_image(
			Image.create_from_data(drape["sw"], drape["sh"], false, Image.FORMAT_RG8, drape["s"])))
		mat.set_shader_parameter("size", Vector2(width, 2.0 * half))
		_materials.append(mat)
		var sheet := MeshInstance3D.new()
		sheet.mesh = _sheet_mesh(data[0 if s < 0 else 1])
		var strip := MeshInstance3D.new()
		strip.mesh = ArrayMesh.new()
		var loose := mat.duplicate() as ShaderMaterial
		loose.set_shader_parameter("body", 0.07)
		loose.set_shader_parameter("torn", 1.0)
		for mi in [sheet, strip]:
			mi.material_override = mat if mi == sheet else loose
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)
		_sheets.append(sheet)
		_strips.append(strip)
	refresh()


## How many tear steps are done.
func segments_off() -> int:
	return clampi(int(floor(tear * SEGMENTS + 0.5)), 0, SEGMENTS)


# ------------------------------------------------------------------ the resting shape

func _height(u: float, z: float) -> float:
	var y: PackedFloat32Array = _drape.get(_grid, _drape["y"])
	var nz: int = _drape["nz"]
	var fx := clampf(u, 0.0, 1.0) * BagDrape.NX
	var fz := clampf((z + half) / (2.0 * half), 0.0, 1.0) * nz
	var ix := mini(int(fx), BagDrape.NX - 1)
	var iz := mini(int(fz), nz - 1)
	var c := BagDrape.NX + 1
	var a := lerpf(y[iz * c + ix], y[iz * c + ix + 1], fx - ix)
	var b := lerpf(y[(iz + 1) * c + ix], y[(iz + 1) * c + ix + 1], fx - ix)
	return lerpf(a, b, fz - iz)


## s = +1 front, -1 back.
func _rest(u: float, z: float, s: int) -> Vector3:
	var edge := minf(u, 1.0 - u) * width
	var x := (u - 0.5) * width * (1.0 + 0.035 * _noise.get_noise_2d(z * 1.3, 4.0))     # loose, slightly wavy sides
	var y := _height(u, z)
	if s < 0:
		y = BagDrape.FLOOR + 0.025 * _noise.get_noise_2d(x * 2.0, z * 1.4) * clampf(edge * 3.0, 0.0, 1.0) + 0.012
	var lift := 0.07 * maxf(0.0, _noise.get_noise_2d(z * 2.1, u * 3.0 + 9.0)) * (1.0 - clampf(edge * 2.5, 0.0, 1.0))
	y += lift
	# the torn line is never perfectly straight; both sheets share it until they part
	var near := 1.0 - clampf(absf(z - (half - STRIP)) / 0.25, 0.0, 1.0)
	var jag := 0.09 * _noise.get_noise_2d(u * 17.0, 2.0) + 0.05 * _noise.get_noise_2d(u * 71.0, 8.0)
	if absf(z - (half - STRIP)) < 0.02:
		jag += 0.022 * _noise.get_noise_2d(u * 190.0, 5.0)
	return Vector3(x, y, z + jag * near)


func _corner_lift(p: Vector3, c: float) -> Vector3:
	var d := Vector2(p.x - c * width * 0.5, p.z - half).length()
	var w := exp(-pow((p.x - c * width * 0.5) / (width * 0.45), 2.0)) * exp(-pow((p.z - half) / 2.3, 2.0))
	p.y += 1.55 * w + 0.09 * sin(d * 5.5) * exp(-d / 1.8)
	p.x -= c * 0.3 * w
	p.z += 0.25 * w
	return p


func _stretched(p: Vector3, u: float) -> Vector3:
	var s := smoothstep(-half * 0.3, half, p.z)
	p.x *= 1.0 - 0.14 * sin(PI * s * 0.8)
	p.y += 0.11 * sin((u - 0.5) * width * 7.0 + p.z * 0.9 + _noise.get_noise_1d(p.x * 4.0)) * s * (1.0 - 0.45 * s)
	p.z += 0.65 * s * s
	return p


func _mouth(z: float) -> float:
	return smoothstep(half - STRIP - 2.1, half - STRIP, z)


func _deform(key: String, u: float, z: float, s: int) -> Vector3:
	var p := _rest(u, z, s)
	match key:
		"grab_l":
			return _corner_lift(p, -1.0)
		"grab_r":
			return _corner_lift(p, 1.0)
		"stretch":
			return _stretched(p, u)
		"partial_l", "partial_r", "open":
			var a := pow(maxf(sin(PI * u), 0.0), 0.55)
			if key != "open":
				a *= smoothstep(-0.2, 0.28, (-1.0 if key == "partial_l" else 1.0) * (u - 0.5))
			var m := _mouth(z) * a
			if s > 0:
				p.y += 1.3 * m + 0.12 * m * sin(u * 11.0 + _noise.get_noise_1d(u * 30.0))
				p.z -= 1.55 * m * m
			else:
				p.y -= 0.02 * m
			p.x *= 1.0 - 0.05 * _mouth(z)
			return p
		"empty":
			return _collapsed(u, z, s, p)
	return p


## Flat, slumped and creased: pinched sides, a skewed outline and one corner folded back on itself.
func _collapsed(u: float, z: float, s: int, p: Vector3) -> Vector3:
	var x := (u - 0.5) * width
	x *= 1.0 - 0.30 * absf(_noise.get_noise_2d(z * 0.55, 12.0)) - 0.10 * maxf(0.0, sin(z * 1.1 + 1.0))
	x += 0.28 * sin(z * 0.75) + 0.12 * _noise.get_noise_2d(z * 1.7, 3.0)
	var zz := z * 0.9 + 0.45 * _noise.get_noise_2d(p.x * 1.1, z * 0.5)
	var y := BagDrape.FLOOR + 0.03 + (0.02 if s > 0 else 0.0)
	for f in 7:      # sharp ridges left by the folds
		var at := Vector2(_noise.get_noise_1d(f * 17.0) * width, _noise.get_noise_1d(f * 31.0 + 5.0) * half * 2.0)
		var dir := Vector2.from_angle(f * 1.37 + _noise.get_noise_1d(f * 7.0) * 2.0)
		var rel := Vector2(x, zz) - at
		var d := absf(rel.dot(dir.orthogonal()))
		var run := exp(-pow(rel.dot(dir) / 1.6, 2.0))
		y += (0.17 if s > 0 else 0.07) * exp(-d / 0.17) * run
	var fold := Vector2(1.0, 0.75).normalized()
	var from_fold := Vector2(x - width * 0.12, zz + half * 0.72).dot(-fold)
	if from_fold > 0.0:      # the far corner is turned over
		var back := Vector2(x, zz) + fold * from_fold * 1.8
		x = back.x
		zz = back.y
		y += 0.10 + 0.08 * exp(-from_fold / 0.2) + (0.02 if s < 0 else 0.0)
	return Vector3(x, y, zz)


# ------------------------------------------------------------------ meshes

## Everything the sheet mesh needs, as plain arrays (no nodes, no engine objects: safe off the main thread).
func _sheet_data(s: int) -> Dictionary:
	var z1 := half - STRIP
	var nz := int(ceil((z1 + half) / BagDrape.CELL))
	var cols := BagDrape.NX + 1
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var params: Array[Vector2] = []
	for iz in nz + 1:
		var z := -half + (z1 + half) * float(iz) / nz
		for ix in cols:
			var u := float(ix) / BagDrape.NX
			params.append(Vector2(u, z))
			uvs.append(Vector2((u - 0.5) * width, z))
			var end_seal := 1.0 - smoothstep(0.26, 0.34, z + half)
			var side_seal := 1.0 - smoothstep(0.03, 0.09, minf(u, 1.0 - u) * width)
			var lip := 1.0 if iz == nz else 0.0
			colors.append(Color(maxf(end_seal, side_seal * 0.8), lip, fposmod((z + half) * 4.5, 1.0)))
	for iz in nz:
		for ix in cols - 1:
			var a := iz * cols + ix
			indices.append_array([a, a + cols, a + cols + 1, a, a + cols + 1, a + 1])
	var shapes: Array = []
	for key in KEYS:
		shapes.append(_blend_arrays(_surface(key, params, s), _normals(_lit(key, params, s), cols)))
	var base := _surface("", params, s)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = base
	arrays[Mesh.ARRAY_NORMAL] = _normals(_lit("", params, s), cols)
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	return {"arrays": arrays, "shapes": shapes}


## The mesh itself (main thread).
func _sheet_mesh(data: Dictionary) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for key in KEYS:
		mesh.add_blend_shape(key)
	mesh.blend_shape_mode = Mesh.BLEND_SHAPE_MODE_NORMALIZED
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data["arrays"], data["shapes"])
	return mesh


## Vertex positions of one pose ("" = resting).
func _surface(key: String, params: Array[Vector2], s: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	for p in params:
		out.append(_deform(key, p.x, p.y, s))
	return out


## The same pose over the calmer reflection surface; only its normals are used.
func _lit(key: String, params: Array[Vector2], s: int) -> PackedVector3Array:
	_grid = "n"
	var out := _surface(key, params, s)
	_grid = "y"
	return out


func _blend_arrays(verts: PackedVector3Array, normals: PackedVector3Array) -> Array:
	var a: Array = []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = verts
	a[Mesh.ARRAY_NORMAL] = normals
	return a


func _normals(v: PackedVector3Array, cols: int) -> PackedVector3Array:
	var rows := v.size() / cols
	var out := PackedVector3Array()
	out.resize(v.size())
	for iz in rows:
		for ix in cols:
			var k := iz * cols + ix
			var across := v[iz * cols + mini(ix + 1, cols - 1)] - v[iz * cols + maxi(ix - 1, 0)]
			var along := v[mini(iz + 1, rows - 1) * cols + ix] - v[maxi(iz - 1, 0) * cols + ix]
			var n := along.cross(across)
			out[k] = n.normalized() if n.length_squared() > 1e-10 else Vector3.UP
	return out


var _strip_rest: Array[PackedVector3Array] = []
var _strip_colors := PackedColorArray()
var _strip_uvs := PackedVector2Array()
var _strip_indices := PackedInt32Array()


## Drape, topology and shading attributes stay fixed throughout a tear.
func _prepare_strip(rows: int, cols: int) -> void:
	_strip_colors.resize(cols * rows)
	_strip_uvs.resize(cols * rows)
	var z0 := half - STRIP
	for n in cols:
		var u := float(n) / STRIP_COLS
		var edge := minf(u, 1.0 - u) * width
		for r in rows:
			var z := z0 + STRIP * float(r) / (rows - 1)
			var k := r * cols + n
			_strip_colors[k] = Color(maxf(smoothstep(STRIP - 0.34, STRIP - 0.26, z - z0), 1.0 - smoothstep(0.03, 0.09, edge)),
				1.0 if r == 0 else 0.0, fposmod((z + half) * 4.5, 1.0))
			_strip_uvs[k] = Vector2((u - 0.5) * width, z)
	for r in rows - 1:
		for n in cols - 1:
			var a := r * cols + n
			_strip_indices.append_array([a, a + cols, a + cols + 1, a, a + cols + 1, a + 1])
	for s in [-1, 1]:
		var rest := PackedVector3Array()
		for k in _strip_uvs.size():
			rest.append(_rest(float(k % cols) / STRIP_COLS, _strip_uvs[k].y, s))
		_strip_rest.append(rest)


## The strip: columns ahead of the tear front stay on the bag; torn ones form a ribbon from the front that arcs after the
## hand, twists and curls, then settles on the bench once it is free.
func _build_strip(s: int) -> void:
	var rows := 6
	var cols := STRIP_COLS + 1
	var verts := PackedVector3Array()
	verts.resize(cols * rows)
	if _strip_rest.is_empty():
		_prepare_strip(rows, cols)
	var rest := _strip_rest[0 if s < 0 else 1]
	var z0 := half - STRIP
	var front := tear * 1.04
	var lying := clampf(1.0 - grab * 4.0, 0.0, 1.0) if tear >= 0.999 else 0.0
	# columns run in x order; `along` is the distance (0..1) from the corner the tear started at
	for n in cols:
		var u := float(n) / STRIP_COLS
		var along := 1.0 - u if side > 0 else u
		if along < front:
			continue
		for r in rows:
			var k := r * cols + n
			verts[k] = _pose_point(rest[k], u)
	# the ribbon, walked outwards from the front so it keeps its length
	var u_front := clampf(1.0 - front if side > 0 else front, 0.0, 1.0)
	var at := _posed(u_front, z0, s)
	var aim := pull - at
	var heading := atan2(clampf(aim.z, 0.3, 3.0), 1.4)
	var prev_d := 0.0
	for i in cols:
		# i counts from the column nearest the front outwards to the starting corner
		var along_i: int = clampi(int(floor(front * STRIP_COLS)), 0, STRIP_COLS) - i
		if along_i < 0:
			break
		var along := float(along_i) / STRIP_COLS
		if along >= front:
			continue
		var n := STRIP_COLS - along_i if side > 0 else along_i
		var d := (front - along) * width
		var step := d - prev_d
		prev_d = d
		var turn := heading + 0.75 * d + 0.3 * sin(d * 1.9)          # curls as it gets longer
		var climb := lerpf(1.3 * cos(minf(d * 1.15, 4.4)), 0.0, lying)
		var dir := Vector3(cos(turn) * float(side), climb, sin(turn) * 0.8).normalized()
		at += dir * step
		at.y = maxf(at.y, BagDrape.FLOOR + 0.05 + 0.08 * absf(sin(d * 2.3)))
		var twist := lerpf(0.95 * d, 0.3 * sin(d * 2.0), lying)
		var across := Vector3(0.0, sin(twist), cos(twist))
		var drop := Vector3.ZERO
		if lying > 0.0:
			drop = Vector3(0.0, (BagDrape.FLOOR + 0.05 - at.y) * lying, 0.35 * lying)
		for r in rows:
			var v := STRIP * float(r) / (rows - 1)
			var rag := Vector3(0, 0, 0.06 * _noise.get_noise_2d(along * 23.0, r * 3.0) if r == 0 else 0.0)
			var p := at + drop + across * v + rag
			p.y = maxf(p.y, BagDrape.FLOOR + 0.03) + (0.006 if s > 0 else 0.0)
			verts[r * cols + n] = p
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = _normals(verts, cols)
	arrays[Mesh.ARRAY_TEX_UV] = _strip_uvs
	arrays[Mesh.ARRAY_COLOR] = _strip_colors
	arrays[Mesh.ARRAY_INDEX] = _strip_indices
	var mesh := _strips[0 if s < 0 else 1].mesh as ArrayMesh
	mesh.clear_surfaces()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)


## A strip point that is still attached, with the current grab and stretch.
func _posed(u: float, z: float, s: int) -> Vector3:
	return _pose_point(_rest(u, z, s), u)


func _pose_point(p: Vector3, u: float) -> Vector3:
	var q := p
	if stretch > 0.0:
		q += (_stretched(p, u) - p) * stretch
	if grab > 0.0:
		q += (_corner_lift(p, float(side)) - p) * grab
	return q


func refresh() -> void:
	if _sheets.is_empty():
		return
	var gone := emptied >= 1.0
	var partial := clampf(tear * 2.0, 0.0, 1.0) if tear <= 0.5 else clampf(2.0 - tear * 2.0, 0.0, 1.0)
	var opened := clampf(tear * 2.0 - 1.0, 0.0, 1.0)
	var left := 1.0 - emptied
	var values := {"grab_l": grab * left if side < 0 else 0.0, "grab_r": grab * left if side > 0 else 0.0,
		"stretch": stretch * left, "partial_l": partial * left if side < 0 else 0.0,
		"partial_r": partial * left if side > 0 else 0.0, "open": opened * left, "empty": emptied}
	for i in 2:
		for key in KEYS:
			_sheets[i].set_blend_shape_value(_sheets[i].find_blend_shape_by_name(key), values[key])
		_materials[i].set_shader_parameter("torn", clampf(tear * 5.0, 0.0, 1.0))
		_strips[i].visible = not gone
		if not gone:
			_build_strip(-1 if i == 0 else 1)


## Fine creases drawn once: long, uneven, sharp-edged folds of many sizes, stored as surface slope.
static func _slope_map() -> ImageTexture:
	var n := 256
	var h := PackedFloat32Array()
	h.resize(n * n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 23
	for i in 46:
		var p := Vector2(rng.randf() * n, rng.randf() * n)
		var angle := PI / 2.0 + rng.randfn(0.0, 0.7)
		var length := rng.randf_range(30, 130)
		var reach := rng.randf_range(2.5, 13.0)
		var amp := reach * rng.randf_range(0.10, 0.34) * (1.0 if rng.randf() < 0.6 else -1.0)
		var parts := 4
		for seg in parts:
			angle += rng.randfn(0.0, 0.28)
			var q := p + Vector2.from_angle(angle) * (length / parts)
			var ab := q - p
			var lo := p.min(q) - Vector2.ONE * reach * 2.0
			var hi := p.max(q) + Vector2.ONE * reach * 2.0
			for y in range(int(lo.y), int(hi.y)):
				for x in range(int(lo.x), int(hi.x)):
					var pt := Vector2(x, y)
					var t := clampf((pt - p).dot(ab) / ab.length_squared(), 0.0, 1.0)
					var d := pt.distance_to(p + ab * t)
					if d < reach * 2.0:
						var whole := (seg + t) / parts
						var v := amp * (1.0 - d / (reach * 2.0)) * sin(PI * clampf(whole * 0.9 + 0.05, 0.0, 1.0))
						var k := posmod(y, n) * n + posmod(x, n)
						if absf(v) > absf(h[k]):
							h[k] = v
			p = q
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	for y in n:
		for x in n:
			var sx := h[y * n + posmod(x + 1, n)] - h[y * n + posmod(x - 1, n)]
			var sy := h[posmod(y + 1, n) * n + x] - h[posmod(y - 1, n) * n + x]
			img.set_pixel(x, y, Color(clampf(0.5 - sx * 0.55, 0.0, 1.0), clampf(0.5 - sy * 0.55, 0.0, 1.0), 0.5))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
