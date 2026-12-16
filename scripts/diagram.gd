class_name Diagram
extends Node
## Renders manual illustrations from the kit's own GLB parts: orthographic line-art views, exploded assemblies with insertion
## arrows, runner layouts, "install here" views, paint zones. Nothing is drawn by hand and nothing is per-model.
## One off-screen SubViewport (own world, transparent background) renders one picture at a time; results are cached.

const OUTLINE := """
shader_type spatial;
render_mode cull_front, unshaded;
uniform float width = 0.03;
void vertex() { VERTEX += NORMAL * width; }
void fragment() { ALBEDO = vec3(0.08, 0.09, 0.12); }
"""

var kit: Kit
var _vp: SubViewport
var _root: Node3D
var _cam: Camera3D
var _cache: Dictionary = {}
var _busy := false
var _outline_shader: Shader
var _plastic: StandardMaterial3D
var _hi: StandardMaterial3D
var _pale: StandardMaterial3D


func _init(k: Kit = null) -> void:
	kit = k


func _ready() -> void:
	_vp = SubViewport.new()
	_vp.size = Vector2i(640, 440)
	_vp.own_world_3d = true
	_vp.transparent_bg = true
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_vp.msaa_3d = Viewport.MSAA_4X
	add_child(_vp)
	_root = Node3D.new()
	_vp.add_child(_root)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.85, 0.85, 0.88)
	env.ambient_light_energy = 0.8
	var we := WorldEnvironment.new()
	we.environment = env
	_vp.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.light_energy = 0.7
	_vp.add_child(sun)
	_cam = Camera3D.new()
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_cam.far = 400.0
	_vp.add_child(_cam)
	_outline_shader = Shader.new()
	_outline_shader.code = OUTLINE
	_plastic = _mat(Color(0.86, 0.87, 0.9))
	_hi = _mat(Color(0.98, 0.98, 0.97))         # new parts: clean white with a black outline
	_pale = _mat(Color(0.70, 0.71, 0.73))       # parts built earlier: light grey


func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.8
	var o := ShaderMaterial.new()
	o.shader = _outline_shader
	m.next_pass = o
	return m


## spec: {"kind": "explode"|"module"|"attach"|"runner"|"paint"|"whole", "module": name, "view": "q"|"side"|"top", "labels": bool}
## Returns an ImageTexture (await it).
func get_picture(spec: Dictionary) -> Texture2D:
	var key := JSON.stringify(spec)
	if _cache.has(key):
		return _cache[key]
	while _busy:
		await get_tree().process_frame
	if _cache.has(key):
		return _cache[key]
	_busy = true
	for c in _root.get_children():
		c.queue_free()
	await get_tree().process_frame
	if _ui != null and is_instance_valid(_ui):
		_ui.queue_free()
		_ui = null
	_vp.size = Vector2i(spec.get("w", 640), spec.get("h", 440))
	_labels.clear()
	_build(spec)
	_place_labels()
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := _vp.get_texture().get_image()
	var tex := ImageTexture.create_from_image(img)
	_cache[key] = tex
	_busy = false
	return tex


func _part(k: String, xf: Transform3D, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = (kit.parts[k] as MeshInstance3D).mesh
	mi.material_override = mat
	mi.transform = xf
	_root.add_child(mi)
	return mi


var _labels: Array = []          # [{text, pos}] world-space anchors, laid out in 2D after the camera is set
var _ui: Control


func _label(text: String, pos: Vector3, _size := 0.02) -> void:
	_labels.append({"text": text, "pos": pos})


## 2D part-ID tags with collision-free placement: try several offsets around the anchor, keep inside the picture,
## and draw a thin leader line back to the part when the tag had to move away.
func _place_labels() -> void:
	if _ui != null and is_instance_valid(_ui):
		_ui.queue_free()
	_ui = Control.new()
	_ui.size = Vector2(_vp.size)
	_vp.add_child(_ui)
	var placed: Array[Rect2] = []
	var vs := Vector2(_vp.size)
	for l in _labels:
		var p := _cam.unproject_position(l["pos"])
		var txt: String = l["text"]
		var sz := Vector2(12.0 + txt.length() * 12.5, 26)
		var offs := [Vector2(-sz.x / 2, -sz.y - 6), Vector2(-sz.x / 2, 6), Vector2(8, -sz.y / 2), Vector2(-sz.x - 8, -sz.y / 2),
				Vector2(8, -sz.y - 14), Vector2(-sz.x - 8, -sz.y - 14), Vector2(8, 14), Vector2(-sz.x - 8, 14),
				Vector2(-sz.x / 2, -sz.y - 34), Vector2(-sz.x / 2, 30), Vector2(30, -sz.y / 2), Vector2(-sz.x - 30, -sz.y / 2)]
		var best := Rect2(p + offs[0], sz)
		var best_i := 0
		for i in offs.size():
			var r := Rect2(p + offs[i], sz)
			r.position.x = clampf(r.position.x, 2.0, vs.x - sz.x - 2.0)
			r.position.y = clampf(r.position.y, 2.0, vs.y - sz.y - 2.0)
			var clash := false
			for q in placed:
				if q.grow(3.0).intersects(r):
					clash = true
					break
			if not clash:
				best = r
				best_i = i
				break
			best = r
		placed.append(best)
		if best_i >= 8 or best.position.distance_to(p) > 28.0:
			var ln := Line2D.new()
			ln.width = 1.6
			ln.default_color = Color(0.08, 0.09, 0.12)
			ln.points = PackedVector2Array([p, best.get_center()])
			_ui.add_child(ln)
		var bg := Panel.new()
		bg.position = best.position
		bg.size = best.size
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(1, 1, 1, 0.96)
		sb.border_color = Color(0.08, 0.09, 0.12)
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(5)
		bg.add_theme_stylebox_override("panel", sb)
		_ui.add_child(bg)
		var lb := Label.new()
		lb.text = txt
		lb.position = best.position + Vector2(0, 1)
		lb.size = best.size
		lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lb.add_theme_font_size_override("font_size", 18)
		lb.add_theme_color_override("font_color", Color(0.06, 0.07, 0.1))
		_ui.add_child(lb)
		var dot := Panel.new()
		dot.position = p - Vector2(3, 3)
		dot.size = Vector2(6, 6)
		var ds := StyleBoxFlat.new()
		ds.bg_color = Color(0.08, 0.09, 0.12)
		ds.set_corner_radius_all(3)
		dot.add_theme_stylebox_override("panel", ds)
		_ui.add_child(dot)


func _arrow(from: Vector3, to: Vector3, col: Color, thick: float) -> void:
	var d := to - from
	var len := d.length()
	if len < 0.05:
		return
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var shaft := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = thick
	cm.bottom_radius = thick
	cm.height = len * 0.78
	shaft.mesh = cm
	shaft.material_override = m
	var head := MeshInstance3D.new()
	var hm := CylinderMesh.new()
	hm.top_radius = 0.0
	hm.bottom_radius = thick * 3.0
	hm.height = len * 0.22 + thick * 2.0
	head.mesh = hm
	head.material_override = m
	var dir := d.normalized()
	var up := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var basis := Basis.looking_at(dir, up) * Basis(Vector3.RIGHT, -PI / 2.0)   # cylinder axis (Y) -> direction
	shaft.transform = Transform3D(basis, from + dir * len * 0.39)
	head.transform = Transform3D(basis, from + dir * (len * 0.78 + (len * 0.22 + thick * 2.0) * 0.5))
	_root.add_child(shaft)
	_root.add_child(head)


## dashed insertion line with an arrowhead, like a printed instruction sheet
func _dashed(from: Vector3, to: Vector3, thick := 0.035) -> void:
	var d := to - from
	var len := d.length()
	if len < 0.3:
		return
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.05, 0.05, 0.08)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var dir := d.normalized()
	var up := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var basis := Basis.looking_at(dir, up) * Basis(Vector3.RIGHT, -PI / 2.0)
	var head_len := minf(len * 0.25, 0.9)
	var n := int(maxf((len - head_len) / 0.5, 2.0))
	var seg := (len - head_len) / float(n)
	for i in n:
		var c := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = thick
		cm.bottom_radius = thick
		cm.height = seg * 0.55
		c.mesh = cm
		c.material_override = m
		c.transform = Transform3D(basis, from + dir * (seg * (i + 0.5)))
		_root.add_child(c)
	var h := MeshInstance3D.new()
	var hm := CylinderMesh.new()
	hm.top_radius = 0.0
	hm.bottom_radius = thick * 4.0
	hm.height = head_len
	h.mesh = hm
	h.material_override = m
	h.transform = Transform3D(basis, to - dir * head_len * 0.5)
	_root.add_child(h)


func _look(center: Vector3, size: float, view: String, aspect: float) -> void:
	var yaw := PI * 0.78
	var pitch := 0.5
	match view:
		"side":
			yaw = PI
			pitch = 0.0
		"top":
			yaw = PI
			pitch = 1.5
		"front":
			yaw = PI * 0.5
			pitch = 0.0
	var dir := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
	_cam.size = size
	_cam.global_position = center + dir * 60.0
	_cam.look_at(center, Vector3.UP if view != "top" else Vector3(0, 0, 1))


func _bounds(list: Array) -> AABB:
	var b := AABB()
	var first := true
	for e in list:
		var bb: AABB = e
		b = bb if first else b.merge(bb)
		first = false
	return b


func _fit(b: AABB, view: String) -> void:
	var c := b.get_center()
	var r := b.size.length() * 0.62
	var aspect := float(_vp.size.x) / _vp.size.y
	_look(c, maxf(r * 1.7, 1.5), view, aspect)
	# tight fit: measure the box corners in camera space and size the orthographic view to them
	var inv := _cam.global_transform.affine_inverse()
	var ext := 0.01
	for i in 8:
		var q := inv * b.get_endpoint(i)
		ext = maxf(ext, maxf(absf(q.y), absf(q.x) / aspect))
	_cam.size = maxf(ext * 2.0 * 1.14, 1.2)


func _build(spec: Dictionary) -> void:
	var kind: String = spec["kind"]
	var view: String = spec.get("view", "q")
	var labels: bool = spec.get("labels", false)
	var boxes: Array = []
	match kind:
		"joint":
			_joint(spec["joint"])
		"runner":
			# the runners exactly as they lie on the mat, seen from above, with their part IDs
			var names: Array = spec["parts"]
			for k in names:
				var xf: Transform3D = kit.tray_xf[k]
				_part(k, xf, _plastic)
				boxes.append(xf * (kit.parts[k] as MeshInstance3D).get_aabb())
				if labels:
					_label(String(kit.def["numbers"].get(k, k)), (xf * (kit.parts[k] as MeshInstance3D).get_aabb()).get_center() + Vector3(0, 1.5, 0.0), 0.012)
			var b := _bounds(boxes).grow(0.5)
			_cam.size = maxf(b.size.x / (float(_vp.size.x) / _vp.size.y), b.size.z) * 0.62 + 0.4
			_cam.global_position = b.get_center() + Vector3(0, 40, 0)
			_cam.look_at(b.get_center(), Vector3(0, 0, 1))
			_cam.size = maxf(b.size.x / (float(_vp.size.x) / _vp.size.y), b.size.z) + 0.8
		"whole", "paint":
			var pal := [Color(0.95, 0.55, 0.25), Color(0.35, 0.65, 0.95), Color(0.5, 0.8, 0.45), Color(0.85, 0.45, 0.75), Color(0.95, 0.85, 0.3)]
			for k in kit.parts:
				var mat: Material = _plastic
				if kind == "paint":
					mat = _mat(pal[kit.paint_group(k) % pal.size()])
				var xf: Transform3D = kit.targets[k]
				_part(k, xf, mat)
				boxes.append(xf * (kit.parts[k] as MeshInstance3D).get_aabb())
			_fit(_bounds(boxes), view)
			if kind == "paint" and spec.get("decals", false):
				var i := 1
				for e in kit._stk:
					_label(str(i), kit.sticker_target(i - 1) + Vector3(0, 0.4, 0), 0.016)
					i += 1
		"module", "explode", "attach":
			var m: Kit.Mod = null
			for mm in kit.modules:
				if mm.name == spec["module"]:
					m = mm
			var done_names := {}
			if kind == "attach":
				# the model so far (earlier steps) pale, this module orange and lifted off along its approach direction
				var order := kit.steps()
				for mm in order:
					if mm == m:
						break
					for k in mm.part_names:
						done_names[k] = true
				for k in done_names:
					var xf: Transform3D = kit.targets[k]
					_part(k, xf, _pale)
					boxes.append(xf * (kit.parts[k] as MeshInstance3D).get_aabb())
			var center := m.center
			var names: Array = m.part_names
			var ref := center
			var dist := maxf(m.size.length() * 0.45, 1.2)
			if kind == "explode" and spec.has("sub"):
				# a sub-step of a big module: earlier sub-steps stand grey in place, the new parts hover next to them
				names = spec["sub"]
				var sbb := AABB()
				var f1 := true
				for k in names:
					var bq: AABB = (kit.targets[k] as Transform3D) * (kit.parts[k] as MeshInstance3D).get_aabb()
					sbb = bq if f1 else sbb.merge(bq)
					f1 = false
				dist = maxf(sbb.size.length() * 0.55, 1.2)
				ref = sbb.get_center()
				var bbb := AABB()
				var f2 := true
				for k in spec.get("before", []):
					var xfb: Transform3D = kit.targets[k]
					_part(k, xfb, _pale)
					var bq2: AABB = xfb * (kit.parts[k] as MeshInstance3D).get_aabb()
					boxes.append(bq2)
					bbb = bq2 if f2 else bbb.merge(bq2)
					f2 = false
				if not f2:
					ref = bbb.get_center()
			var away := (center - _model_center()).normalized()
			if away.length() < 0.1:
				away = Vector3.UP
			var lift := maxf(m.size.length() * 0.7, 2.0)
			for k in names:
				var xf: Transform3D = kit.targets[k]
				var off := Vector3.ZERO
				if kind == "attach":
					off = away * lift
				elif kind == "explode":
					var pc := (xf * (kit.parts[k] as MeshInstance3D).get_aabb()).get_center()
					var dir := (pc - ref)
					if dir.length() < 0.05:
						dir = Vector3.UP * 0.1
					off = dir.normalized() * dist
				var xf2 := xf
				xf2.origin += off
				_part(k, xf2, _hi)
				var bb := xf2 * (kit.parts[k] as MeshInstance3D).get_aabb()
				boxes.append(bb)
				if kind == "attach":
					_dashed(bb.get_center() - off * 0.1, bb.get_center() - off * 0.92, 0.05)
				if kind == "explode":
					var pc2 := bb.get_center()
					_dashed(pc2 - off * 0.12, pc2 - off * 0.95)
					if labels:
						_label(String(kit.def["numbers"].get(k, k)), pc2 + Vector3(0, 0.9, 0), 0.016)
				elif labels and kind == "module":
					_label(String(kit.def["numbers"].get(k, k)), bb.get_center() + Vector3(0, 0.9, 0), 0.016)
			if kind == "attach":
				boxes.append(AABB(center - m.size / 2.0, m.size))
			_fit(_bounds(boxes), view)


## Physical connectors (marker_data entries) that become possible with `names`: both parts are in hand or built
## (`built`), and at least one of them is new.
func joints_for(names: Array, built: Array) -> Array:
	var out: Array = []
	for d in kit.marker_data:
		if d.has("geometry") and not bool(d["geometry"]):
			continue
		if not (kit.parts.has(String(d["a"])) and kit.parts.has(String(d["b"]))):
			continue
		var a := String(d["a"])
		var b := String(d["b"])
		var new_a := names.has(a)
		var new_b := names.has(b)
		if (new_a or new_b) and (new_a or built.has(a)) and (new_b or built.has(b)):
			out.append(d)
	return out


## Close-up of one connector: the pin part (blue ring) drawn pulled out of the socket part (orange ring), seen side on.
func _joint(d: Dictionary) -> void:
	var a := String(d["a"])
	var b := String(d["b"])
	var p: Array = d["p"]
	var dv: Array = d["d"]
	var at := Vector3(p[0], p[2], -p[1])            # Blender Z-up -> Godot Y-up
	var dir := Vector3(dv[0], dv[2], -dv[1]).normalized()
	var r := maxf(float(d["r"]), 0.08)
	var ac := ((kit.targets[a] as Transform3D) * (kit.parts[a] as MeshInstance3D).get_aabb()).get_center()
	var away := dir if (ac - at).dot(dir) >= 0.0 else -dir
	var gap := maxf(r * 5.0, 0.7)
	var xa: Transform3D = kit.targets[a]
	xa.origin += away * gap
	_part(a, xa, _hi)
	_part(b, kit.targets[b], _pale)
	var tip := at
	if d.has("tip"):
		var t: Array = d["tip"]
		tip = Vector3(t[0], t[2], -t[1])
	_ring(tip + away * gap, away, r, Color(0.05, 0.42, 0.95))
	_ring(at, away, r, Color(0.95, 0.45, 0.05))
	_dashed(at + away * gap * 0.85, at + away * r, r * 0.14)
	var side := away.cross(Vector3.UP if absf(away.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT).normalized()
	if side.dot(at - _model_center()) < 0.0:
		side = -side
	var eye := (side + Vector3.UP * 0.45 - away * 0.35).normalized()
	var mid := at + away * gap * 0.5
	_cam.size = maxf(gap * 2.4, r * 9.0)
	_cam.global_position = mid + eye * 60.0
	_cam.look_at(mid, Vector3.UP)


func _ring(at: Vector3, axis: Vector3, r: float, col: Color) -> void:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.no_depth_test = true
	var t := TorusMesh.new()
	t.inner_radius = r * 1.15
	t.outer_radius = r * 1.5
	var mi := MeshInstance3D.new()
	mi.mesh = t
	mi.material_override = m
	var x := axis.cross(Vector3.UP if absf(axis.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT).normalized()
	mi.transform = Transform3D(Basis(x, axis, x.cross(axis)), at)
	_root.add_child(mi)


func _model_center() -> Vector3:
	var b := AABB()
	var first := true
	for k in kit.targets:
		var o: Vector3 = (kit.targets[k] as Transform3D).origin
		b = AABB(o, Vector3.ZERO) if first else b.expand(o)
		first = false
	return b.get_center()
