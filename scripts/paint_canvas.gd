extends Node
## The live paint layer of the model in the booth. Each page is a picture on the graphics card that is never cleared: a dab is
## one pass over the part's area of the page. Two maps made once per kit say where on the model every texel lies and which way
## it faces, so the brush works on the real surface: round on any curve, straight across texture seams, never on the far side,
## and only on the chosen part.

const PaintArt := preload("res://scripts/paint_art.gd")
const TILE := 128
const MAX_PTS := 16

const MAP_CODE := "shader_type canvas_item;
render_mode blend_disabled, unshaded;
uniform float id;
uniform float normals;
varying vec3 v;
void vertex() { v = CUSTOM0.xyz; }
void fragment() { COLOR = normals > 0.5 ? vec4(normalize(v) * 0.5 + 0.5, 1.0) : vec4(v, id); }"

## Texels just outside a piece of the texture take over their neighbour's place on the model: no bare lines along the seams.
const GROW_CODE := "shader_type canvas_item;
render_mode blend_disabled, unshaded;
uniform sampler2D src : filter_nearest, repeat_disable;
void fragment() {
	ivec2 s = textureSize(src, 0);
	ivec2 p = ivec2(UV * vec2(s));
	vec4 c = texelFetch(src, p, 0);
	if (c.a < 0.5) {
		float best = 99.0;
		for (int y = -3; y <= 3; y++) {
			for (int x = -3; x <= 3; x++) {
				float d = float(x * x + y * y);
				vec4 n = texelFetch(src, clamp(p + ivec2(x, y), ivec2(0), s - 1), 0);
				if (n.a > 0.5 && d < best) { best = d; c = n; }
			}
		}
	}
	COLOR = c;
}"

const DAB_CODE := "shader_type canvas_item;
render_mode MODE, unshaded;
uniform sampler2D pos_map : filter_nearest, repeat_disable;
uniform sampler2D nrm_map : filter_nearest, repeat_disable;
uniform float id;
uniform vec3 centre;
uniform float span = 1.0;
uniform bool all = false;
uniform vec4 pts[16];
uniform int count = 0;
uniform vec3 eye;
uniform float outward = 1.0;
uniform float radius = 1.0;
uniform float hard = 0.85;
uniform float flow = 1.0;
uniform vec3 ink = vec3(1.0);
void fragment() {
	ivec2 s = textureSize(pos_map, 0);
	vec4 m = texelFetch(pos_map, ivec2(UV * vec2(s)), 0);
	float a = 0.0;
	if (abs(m.a - id) < 0.25) {
		if (all) {
			a = 1.0;
		} else {
			vec3 p = centre + m.rgb * span;
			vec3 n = texelFetch(nrm_map, ivec2(UV * vec2(s)), 0).rgb * 2.0 - 1.0;
			if (dot(n, eye - p) * outward > 0.0) {
				float d = 1e9;
				for (int i = 0; i < count; i++) {
					vec3 q = pts[i].xyz;
					if (pts[i].w > 0.5) {
						vec3 e = pts[i - 1].xyz - q;
						q += e * clamp(dot(p - q, e) / max(dot(e, e), 1e-12), 0.0, 1.0);
					}
					d = min(d, distance(p, q));
				}
				d /= radius;
				float soft = max(0.0, 1.0 - d * d);
				a = hard > 0.0 ? 1.0 - smoothstep(hard, 1.0, d) : soft * soft * flow;
			}
		}
	}
	COLOR = OUT;
}"

var kit := ""
var side := 2048
var ready_to_paint := false
var info := {}                           # part -> {mesh, page, id, centre, span}
var history: Array = []
var ahead: Array = []
signal plain_changed
var plain := {}                          # part -> {point number: colour}: the plain surfaces that were painted
var _plain_was := {}
var _plain_pts: Array = []
var _plain_of := {}                      # part -> per triangle: point number + 1, or 0
var version := 0                         # counts changes, for the autosave

var _pages: Array = []                   # SubViewport
var _maps: Array = []                    # [positions, normals] textures per page
var _map_nodes: Array = []
var _mirror: Array = []                  # Image: the page as last read back
var _spent: Array = []                   # nodes already drawn
var _mats := {}
var _commit_in := -1
var _touched := {}                       # page -> true since the last read back


func setup(model: Node3D, start: Array) -> void:
	kit = String(model.get_meta("kit"))
	side = PaintArt.size()
	_plain_pts = PaintArt.plain_points(kit)
	_plain_was = plain.duplicate(true)
	var id := 1
	for mi in ModelView.parts(model):
		var mesh := (mi as MeshInstance3D).mesh
		var bb := mesh.get_aabb()
		info[String((mi as Node).name)] = {"mesh": mesh, "page": PaintArt.page_of(kit, String((mi as Node).name)), "id": id,
			"centre": bb.get_center(), "span": maxf(bb.get_longest_axis_size() * 0.5, 1e-4),
			"outward": _outward(mesh, bb.get_center())}
		id += 1
	for p in PaintArt.pages(kit):
		var im: Image = start[p] if p < start.size() else Image.create(side, side, false, Image.FORMAT_RGBA8)
		_mirror.append(im)
		var vp := _viewport(false)
		vp.render_target_clear_mode = SubViewport.CLEAR_MODE_ONCE
		_pages.append(vp)
		_upload(p)
	RenderingServer.frame_post_draw.connect(_drawn)
	await _bake()


## -1 for a mirrored piece whose surface directions point inwards (the wolf's right pod).
static func _outward(mesh: Mesh, c: Vector3) -> float:
	var sum := 0.0
	for s in mesh.get_surface_count():
		var a := mesh.surface_get_arrays(s)
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var n: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
		for i in range(0, v.size(), maxi(v.size() / 2000, 1)):
			sum += n[i].dot(v[i] - c)
	return -1.0 if sum < 0.0 else 1.0


func _exit_tree() -> void:
	if RenderingServer.frame_post_draw.is_connected(_drawn):
		RenderingServer.frame_post_draw.disconnect(_drawn)


func textures() -> Array:
	return _pages.map(func(v): return (v as SubViewport).get_texture())


func _viewport(hdr: bool) -> SubViewport:
	var vp := SubViewport.new()
	vp.size = Vector2i(side, side)
	vp.disable_3d = true
	vp.transparent_bg = true
	vp.use_hdr_2d = hdr
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(vp)
	return vp


# ------------------------------------------------------------------ the maps

func _bake() -> void:
	var jobs := []
	for p in _pages.size():
		for kind in 2:                        # 0 where, 1 facing
			var raw := _viewport(kind == 0)
			for part in info:
				var i: Dictionary = info[part]
				if i["page"] == p:
					_unwrap(raw, i, kind)
			jobs.append(raw)
	await _frames(2)
	var grown := []
	for raw in jobs:
		var vp := _viewport((raw as SubViewport).use_hdr_2d)
		var r := _rect(GROW_CODE)
		(r.material as ShaderMaterial).set_shader_parameter("src", (raw as SubViewport).get_texture())
		vp.add_child(r)
		grown.append(vp)
	await _frames(2)
	for raw in jobs:
		(raw as Node).queue_free()
	for p in _pages.size():
		for vp in [grown[p * 2], grown[p * 2 + 1]]:
			for c in (vp as Node).get_children():
				c.queue_free()
		_maps.append([(grown[p * 2] as SubViewport).get_texture(), (grown[p * 2 + 1] as SubViewport).get_texture()])
	_map_nodes = grown
	ready_to_paint = true


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame
		await RenderingServer.frame_post_draw


func _unwrap(vp: SubViewport, i: Dictionary, kind: int) -> void:
	var mesh := i["mesh"] as Mesh
	var c: Vector3 = i["centre"]
	var k: float = 1.0 / float(i["span"])
	for s in mesh.get_surface_count():
		var a := mesh.surface_get_arrays(s)
		var uv: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
		if uv.is_empty():
			continue
		var from: PackedVector3Array = a[Mesh.ARRAY_NORMAL if kind == 1 else Mesh.ARRAY_VERTEX]
		if kind == 0:
			from = Transform3D(Basis.from_scale(Vector3.ONE * k), -c * k) * from
		var b := []
		b.resize(Mesh.ARRAY_MAX)
		b[Mesh.ARRAY_VERTEX] = Transform2D(0.0, Vector2.ONE * side, 0.0, Vector2.ZERO) * uv
		b[Mesh.ARRAY_CUSTOM0] = from.to_byte_array().to_float32_array()
		b[Mesh.ARRAY_INDEX] = a[Mesh.ARRAY_INDEX]
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, b, [], {},
			Mesh.ARRAY_FLAG_USE_2D_VERTICES | (Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT))
		var q := MeshInstance2D.new()
		q.mesh = m
		q.material = _material(MAP_CODE)
		(q.material as ShaderMaterial).set_shader_parameter("id", float(i["id"]))
		(q.material as ShaderMaterial).set_shader_parameter("normals", float(kind))
		vp.add_child(q)


func _material(code: String) -> ShaderMaterial:
	if not _mats.has(code):
		_mats[code] = Shader.new()
		(_mats[code] as Shader).code = code
	var m := ShaderMaterial.new()
	m.shader = _mats[code]
	return m


func _rect(code: String) -> ColorRect:
	var r := ColorRect.new()
	r.size = Vector2(side, side)
	r.material = _material(code)
	return r


# ------------------------------------------------------------------ painting

## One pass on a part. `pts`: part space, w = 1 when joined to the point before it. `ink.a` = 0 takes paint off.
func dab(part: String, pts: Array, eye: Vector3, radius: float, hard: float, flow: float, ink: Color) -> void:
	if not ready_to_paint or pts.is_empty():
		return
	var m := _pass(part, ink)
	var arr := PackedVector4Array(pts)
	var n := arr.size()
	arr.resize(MAX_PTS)
	m.set_shader_parameter("pts", arr)
	m.set_shader_parameter("count", mini(n, MAX_PTS))
	m.set_shader_parameter("eye", eye)
	m.set_shader_parameter("radius", radius)
	m.set_shader_parameter("hard", hard)
	m.set_shader_parameter("flow", flow)


## Covers (or strips) whole parts.
func fill(names: Array, ink: Color) -> void:
	if not ready_to_paint:
		return
	for n in names:
		_pass(n, ink).set_shader_parameter("all", true)
		for k in _plain_pts.size():
			if _faces(n).has(k + 1):
				_set_plain(n, k, ink)
	commit_soon()


## Which plain surface a triangle belongs to (-1: it has a picture and takes the brush).
func plain_at(part: String, face: int) -> int:
	var f := _faces(part)
	return f[face] - 1 if face >= 0 and face < f.size() else -1


func touch_plain(part: String, point: int, ink: Color) -> void:
	_set_plain(part, point, ink)


func _set_plain(part: String, point: int, ink: Color) -> void:
	var d: Dictionary = (plain.get(part, {}) as Dictionary).duplicate()
	var now := ink.to_html(false) if ink.a > 0.5 else ""
	if String(d.get(str(point), "")) == now:
		return
	if now == "":
		d.erase(str(point))
	else:
		d[str(point)] = now
	plain[part] = d
	plain_changed.emit()


func _faces(part: String) -> PackedByteArray:
	if _plain_of.has(part):
		return _plain_of[part]
	var out := PackedByteArray()
	var mesh := info[part]["mesh"] as Mesh
	for s in mesh.get_surface_count():
		var a := mesh.surface_get_arrays(s)
		var u: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
		var ix: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		for i in range(0, ix.size() - 2, 3):
			var q := u[ix[i]]
			var n := 0
			if q.distance_squared_to(u[ix[i + 1]]) < 1e-10 and q.distance_squared_to(u[ix[i + 2]]) < 1e-10:
				for k in _plain_pts.size():
					if q.distance_squared_to(_plain_pts[k]) < 4e-8:
						n = k + 1
						break
			out.append(n)
	_plain_of[part] = out
	return out


func _pass(part: String, ink: Color) -> ShaderMaterial:
	var i: Dictionary = info[part]
	var p := int(i["page"])
	var code := DAB_CODE.replace("MODE", "blend_premul_alpha").replace("OUT", "vec4(ink * a, a)") if ink.a > 0.5 \
		else DAB_CODE.replace("MODE", "blend_mul").replace("OUT", "vec4(1.0 - a)")
	var r := _rect(code)
	var m := r.material as ShaderMaterial
	m.set_shader_parameter("pos_map", _maps[p][0])
	m.set_shader_parameter("nrm_map", _maps[p][1])
	m.set_shader_parameter("id", float(i["id"]))
	m.set_shader_parameter("centre", i["centre"])
	m.set_shader_parameter("span", i["span"])
	m.set_shader_parameter("outward", i["outward"])
	m.set_shader_parameter("ink", Vector3(ink.r, ink.g, ink.b))
	_draw(p, r)
	_touched[p] = true
	return m


func _draw(p: int, n: Node) -> void:
	var vp := _pages[p] as SubViewport
	vp.add_child(n)
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	_spent.append(n)


func _drawn() -> void:
	for n in _spent:
		(n as Node).queue_free()
	_spent.clear()
	for vp in _pages:                          # wiped once, on its first frame; paint stays from then on
		if (vp as SubViewport).render_target_clear_mode != SubViewport.CLEAR_MODE_NEVER:
			(vp as SubViewport).render_target_clear_mode = SubViewport.CLEAR_MODE_NEVER
	if _commit_in > 0:
		_commit_in -= 1
		if _commit_in == 0:
			commit()


func _upload(p: int) -> void:
	var t := TextureRect.new()
	t.texture = ImageTexture.create_from_image(_mirror[p])
	t.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	t.size = Vector2(side, side)
	t.material = _material("shader_type canvas_item;\nrender_mode blend_disabled, unshaded;\nvoid fragment() { COLOR = texture(TEXTURE, UV); }")
	_draw(p, t)


# ------------------------------------------------------------------ steps back and forward

## The stroke is over: it becomes one step once it has been drawn.
func commit_soon() -> void:
	_commit_in = 2


func commit() -> void:
	_commit_in = -1
	var step := []
	for p in _touched:
		var now := ((_pages[p] as SubViewport).get_texture()).get_image()
		if now == null or now.is_empty():
			continue
		now.convert(Image.FORMAT_RGBA8)
		var was := _mirror[p] as Image
		for y in range(0, side, TILE):
			for x in range(0, side, TILE):
				var r := Rect2i(x, y, TILE, TILE)
				var a := was.get_region(r)
				var b := now.get_region(r)
				if a.get_data() != b.get_data():
					step.append([p, Vector2i(x, y), a, b])
		_mirror[p] = now
	_touched.clear()
	if plain != _plain_was:
		step.append([-1, null, _plain_was, plain.duplicate(true)])
		_plain_was = plain.duplicate(true)
	if step.is_empty():
		return
	history.append(step)
	ahead.clear()
	version += 1
	var room := 700 if OS.has_feature("web") else 2400          # tiles kept, 128 KB each
	var n := 0
	for i in range(history.size() - 1, -1, -1):
		n += (history[i] as Array).size()
		if n > room and i < history.size() - 1:
			history = history.slice(i + 1)
			break


func busy() -> bool:
	return _commit_in > 0


func undo() -> bool:
	return _step(history, ahead, 2)


func redo() -> bool:
	return _step(ahead, history, 3)


func _step(from: Array, to: Array, which: int) -> bool:
	if busy():
		commit()
	if from.is_empty():
		return false
	var step: Array = from.pop_back()
	to.append(step)
	var pages := {}
	for t in step:
		if t[0] < 0:
			plain = (t[which] as Dictionary).duplicate(true)
			_plain_was = plain.duplicate(true)
			plain_changed.emit()
			continue
		(_mirror[t[0]] as Image).blit_rect(t[which], Rect2i(0, 0, TILE, TILE), t[1])
		pages[t[0]] = true
	for p in pages:
		_upload(p)
	version += 1
	return true


func images() -> Array:
	if busy() or not _touched.is_empty() or plain != _plain_was:
		commit()
	return _mirror


## The colour that covers most of each part: {part: Color}, alpha 0 where most of it is bare or no colour leads.
func main_colours() -> Dictionary:
	var out := {}
	for part in info:
		if not _spots.has(part):
			_spots[part] = _spread(part)
		var sum := {}                                    # rough colour -> [area, colour]
		var total := 0.0
		for s in _spots[part]:
			total += s[1]
			var c := at(part, s[0])
			if c.a > 0.5:
				_tally(sum, Color(c, 1.0), s[1])
		if total <= 0.0:                                 # nothing but plain surfaces (a sword)
			var d: Dictionary = plain.get(part, {})
			for k in _plain_pts.size():
				if _faces(part).has(k + 1):
					total += 1.0
					if d.has(str(k)):
						_tally(sum, Color(String(d[str(k)])), 1.0)
		out[part] = Color(0, 0, 0, 0)
		for e in sum.values():
			if e[0] * 2.0 >= total:
				out[part] = e[1]
	return out


static func _tally(sum: Dictionary, c: Color, area: float) -> void:
	var id := PaintShop.nearest(c)
	var key := id if id != "" else c.to_html(false).left(1) + c.to_html(false).substr(2, 1) + c.to_html(false).substr(4, 1)
	if sum.has(key):
		sum[key][0] += area
	else:
		sum[key] = [area, c]


var _spots := {}                         # part -> [[texture position, area]]


## A few hundred spots over a part's surface, plain surfaces left out.
func _spread(part: String) -> Array:
	var out := []
	var flat := _faces(part)
	var mesh := info[part]["mesh"] as Mesh
	var face := 0
	var step := maxi(flat.size() / 300, 1)
	for s in mesh.get_surface_count():
		var a := mesh.surface_get_arrays(s)
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var u: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
		var ix: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		for i in range(0, ix.size() / 3, step):
			if flat[face + i] == 0:
				var p := ix[i * 3]
				var q := ix[i * 3 + 1]
				var r := ix[i * 3 + 2]
				out.append([(u[p] + u[q] + u[r]) / 3.0, (v[q] - v[p]).cross(v[r] - v[p]).length()])
		face += ix.size() / 3
	return out


## The paint at a texture position of a part (alpha = coverage).
func at(part: String, uv: Vector2) -> Color:
	var im := _mirror[int(info[part]["page"])] as Image
	var c := im.get_pixelv(Vector2i((uv * side).clamp(Vector2.ZERO, Vector2.ONE * (side - 1))))
	return Color(c.r / c.a, c.g / c.a, c.b / c.a, c.a) if c.a > 0.01 else Color(0, 0, 0, 0)
