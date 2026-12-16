class_name Workshop
extends Node3D
## The hobby bench: wooden table top, green self-healing cutting mat, back wall, desk lamp and a few tools.
## Pure primitives + generated textures, so it works in the Compatibility (web) renderer and adds nothing to the pck.

static func wood_texture() -> ImageTexture:
	# 8 planks of different widths, tones and grain; butt joints at different places, a few knots: far less repetitive than a stripe
	var w := 512
	var img := Image.create(w, w, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	var y0 := 0
	var heights := [74, 52, 88, 60, 78, 48, 70, 42]
	for p in range(heights.size()):
		var ph: int = heights[p]
		var base := Color(0.40, 0.25, 0.14).lerp(Color(0.60, 0.42, 0.25), rng.randf())
		base = base.lerp(Color(0.5, 0.34, 0.2), rng.randf() * 0.3)
		var seed_a := rng.randf() * 100.0
		var freq := 0.35 + rng.randf() * 0.5
		var joint := rng.randi_range(80, w - 80)
		var knot := Vector2(rng.randf() * w, ph * (0.3 + rng.randf() * 0.4))
		var tone2 := 0.9 + rng.randf() * 0.18
		for y in range(ph):
			for x in range(w):
				var yy := (y0 + y) % w
				var g := 0.5 + 0.5 * sin((float(y) * 1.1 + sin(float(x) * 0.009 + seed_a) * 11.0 + seed_a) * freq)
				var fine := 0.5 + 0.5 * sin(float(y) * 4.1 + sin(float(x) * 0.05 + seed_a) * 2.0)
				var n := rng.randf() * 0.045
				var kd := Vector2(x, y).distance_to(knot)
				var kn := 0.0
				if kd < 16.0:
					kn = (1.0 - kd / 16.0) * 0.35
					g = 0.5 + 0.5 * sin(kd * 0.8)
				var c := base * (0.80 + 0.14 * g + 0.05 * fine + n - kn) * (tone2 if x > joint else 1.0)
				if y < 2 or y > ph - 3:
					c *= 0.5     # gap between planks
				if absi(x - joint) < 2:
					c *= 0.55    # butt joint
				img.set_pixel(x, yy, Color(c.r, c.g, c.b))
		y0 += ph
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func mat_texture() -> ImageTexture:
	var w := 512
	var img := Image.create(w, w, false, Image.FORMAT_RGB8)
	img.fill(Color(0.12, 0.34, 0.26))
	var step := 32
	for i in range(0, w, step):
		var bold := (i / step) % 4 == 0
		var col := Color(0.8, 0.9, 0.85) if bold else Color(0.3, 0.52, 0.43)
		for j in range(w):
			img.set_pixel(i, j, col)
			img.set_pixel(j, i, col)
			if bold:
				img.set_pixel(mini(i + 1, w - 1), j, col)
				img.set_pixel(j, mini(i + 1, w - 1), col)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func std(c: Color, rough := 0.7, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m


func _box(size: Vector3, pos: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot
	add_child(mi)
	return mi


func _cyl(r: float, h: float, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = h
	c.radial_segments = 20
	mi.mesh = c
	mi.material_override = mat
	mi.position = pos
	add_child(mi)
	return mi


## `mat_rect` is the area (x, z) the cutting mat covers; the wall stands behind it.
func build(mat_rect: Rect2) -> void:
	name = "Workshop"
	var c := mat_rect.get_center()
	# cutting mat (slightly raised, with a darker edge)
	var tex := mat_texture()
	var mm := std(Color.WHITE, 0.85)
	mm.albedo_texture = tex
	mm.uv1_scale = Vector3(mat_rect.size.x / 16.0, mat_rect.size.y / 16.0, 1)
	mm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_box(Vector3(mat_rect.size.x + 1.0, 0.08, mat_rect.size.y + 1.0), Vector3(c.x, 0.0, c.y), std(Color(0.05, 0.16, 0.12), 0.9))
	var mat_top := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = mat_rect.size
	mat_top.mesh = pm
	mat_top.material_override = mm
	mat_top.position = Vector3(c.x, 0.045, c.y)
	add_child(mat_top)
	_rulers(mat_rect)
	# back wall with a pegboard feel
	var wall_z := mat_rect.end.y + 14.0
	_box(Vector3(260, 70, 0.5), Vector3(c.x, 35, wall_z), std(Color(0.30, 0.34, 0.38), 0.95))
	_box(Vector3(260, 1.0, 1.2), Vector3(c.x, 17, wall_z - 0.5), std(Color(0.35, 0.24, 0.14), 0.7))   # shelf
	var jar_cols := [Color(0.85, 0.2, 0.15), Color(0.2, 0.45, 0.85), Color(0.95, 0.75, 0.15), Color(0.9, 0.9, 0.9), Color(0.2, 0.2, 0.22)]
	for i in range(jar_cols.size()):
		var x: float = c.x - 14.0 + i * 3.2
		_cyl(1.0, 2.2, Vector3(x, 18.6, wall_z - 0.6), std(Color(0.85, 0.85, 0.88), 0.3, 0.2))
		_cyl(1.02, 1.1, Vector3(x, 19.3, wall_z - 0.6), std(jar_cols[i], 0.5))
	# props on the bench, off to the front-right of the mat
	var px := mat_rect.end.x + 5.0
	var pz := mat_rect.position.y + 4.0
	_box(Vector3(10, 0.6, 3.2), Vector3(px, 0.3, pz + 6.0), std(Color(0.2, 0.2, 0.22), 0.4, 0.5))               # tool roll
	_nippers(Vector3(px - 0.5, 0.62, pz + 6.0), 12.0)
	blob_shadow(self, Vector3(px, 0.02, pz + 6.0), Vector2(12, 5))
	blob_shadow(self, Vector3(px + 6.0, 0.02, pz + 1.0), Vector2(4.4, 4.4))
	_cyl(1.6, 0.6, Vector3(px + 6.0, 0.3, pz + 1.0), std(Color(0.9, 0.9, 0.2), 0.5))                            # glue tin
	# desk lamp
	_cyl(2.0, 0.5, Vector3(c.x + mat_rect.size.x / 2.0 + 12.0, 0.25, c.y + 3.0), std(Color(0.12, 0.12, 0.14), 0.4, 0.6))
	_box(Vector3(0.5, 16, 0.5), Vector3(c.x + mat_rect.size.x / 2.0 + 12.0, 8.0, c.y + 3.0), std(Color(0.12, 0.12, 0.14), 0.4, 0.6))
	_box(Vector3(5, 1.2, 3), Vector3(c.x + mat_rect.size.x / 2.0 + 13.0, 16.3, c.y + 3.0), std(Color(0.9, 0.5, 0.1), 0.4, 0.3), Vector3(0, 0, -10))
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(c.x + mat_rect.size.x / 2.0 + 9.0, 22.0, c.y - 2.0)
	lamp.light_color = Color(1.0, 0.92, 0.78)
	lamp.light_energy = 0.7
	lamp.omni_range = 120.0
	add_child(lamp)
	# the desk lamp itself: a warm spot with real soft shadows (the sun casts none)
	var spot := SpotLight3D.new()
	spot.position = Vector3(c.x + mat_rect.size.x / 2.0 + 13.0, 26.0, c.y + 3.0)
	spot.look_at_from_position(spot.position, Vector3(c.x - 4.0, 0.0, c.y), Vector3.UP)
	spot.light_color = Color(1.0, 0.86, 0.62)
	spot.light_energy = 1.5
	spot.spot_range = 90.0
	spot.spot_angle = 52.0
	spot.spot_attenuation = 0.6
	spot.shadow_enabled = true
	spot.shadow_blur = 2.5
	add_child(spot)


## Soft dark radial blob under an object: a cheap contact shadow that works in the Compatibility renderer.
static func blob_shadow(parent: Node3D, pos: Vector3, size: Vector2) -> void:
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var d := Vector2(x - 31.5, y - 31.5).length() / 32.0
			img.set_pixel(x, y, Color(0, 0, 0, clampf(1.0 - d, 0.0, 1.0) * 0.5))
	var m := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = size * 1.25
	m.mesh = q
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = ImageTexture.create_from_image(img)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.rotation_degrees = Vector3(-90, 0, 0)
	m.position = pos
	parent.add_child(m)


## Hobby nippers lying on the tool roll: two tapered handles with orange grips crossing at a pivot screw, flat jaws.
func _nippers(at: Vector3, yaw: float) -> void:
	var root := Node3D.new()
	root.position = at
	root.rotation_degrees = Vector3(0, yaw, 0)
	add_child(root)
	var steel := std(Color(0.74, 0.76, 0.8), 0.22, 0.95)
	var grip := std(Color(0.92, 0.38, 0.1), 0.55)
	for side in [-1.0, 1.0]:
		var h := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(4.2, 0.22, 0.32)
		h.mesh = bm
		h.material_override = steel
		h.position = Vector3(-2.4, 0, side * 0.35)
		h.rotation_degrees = Vector3(0, -side * 6.0, 0)
		root.add_child(h)
		var g := MeshInstance3D.new()
		var gm := BoxMesh.new()
		gm.size = Vector3(2.6, 0.34, 0.42)
		g.mesh = gm
		g.material_override = grip
		g.position = Vector3(-4.2, 0.04, side * 0.62)
		g.rotation_degrees = Vector3(0, -side * 6.0, 0)
		root.add_child(g)
		var j := MeshInstance3D.new()
		var jm := BoxMesh.new()
		jm.size = Vector3(1.5, 0.2, 0.3)
		j.mesh = jm
		j.material_override = steel
		j.position = Vector3(0.9, 0, side * 0.17)
		j.rotation_degrees = Vector3(0, side * 4.0, 0)
		root.add_child(j)
	var pivot := MeshInstance3D.new()
	var pc := CylinderMesh.new()
	pc.top_radius = 0.22
	pc.bottom_radius = 0.22
	pc.height = 0.5
	pivot.mesh = pc
	pivot.material_override = std(Color(0.3, 0.3, 0.34), 0.3, 0.9)
	pivot.position = Vector3(0, 0.05, 0)
	root.add_child(pivot)


## Ruler strips along the front and left edges of the cutting mat (cm ticks, numbered every 5).
func _rulers(r: Rect2) -> void:
	var img := Image.create(512, 16, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.95, 0.95, 0.9, 0.0))
	for i in range(0, 512, 16):
		var long_tick := (i / 16) % 5 == 0
		for y in range(0, 16 if long_tick else 8):
			img.set_pixel(i, y, Color(0.96, 0.96, 0.92, 0.95))
			if long_tick:
				img.set_pixel(mini(i + 1, 511), y, Color(0.96, 0.96, 0.92, 0.95))
	var tex := ImageTexture.create_from_image(img)
	var mat := std(Color.WHITE, 0.9)
	mat.albedo_texture = tex
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.texture_repeat = true
	for side in 2:
		var m := MeshInstance3D.new()
		var q := PlaneMesh.new()
		var len := r.size.x if side == 0 else r.size.y
		q.size = Vector2(len - 1.0, 0.5)
		m.mesh = q
		var mm := mat.duplicate() as StandardMaterial3D
		mm.uv1_scale = Vector3((len - 1.0) / 16.0, 1, 1)
		m.material_override = mm
		if side == 0:
			m.position = Vector3(r.get_center().x, 0.055, r.position.y + 0.45)
		else:
			m.position = Vector3(r.position.x + 0.45, 0.055, r.get_center().y)
			m.rotation_degrees = Vector3(0, 90, 0)
		add_child(m)
		var n := int(len / 5.0)
		for i in range(0, n + 1):
			var l := Label3D.new()
			l.text = str(i * 5)
			l.pixel_size = 0.0055
			l.font_size = 48
			l.modulate = Color(0.95, 0.95, 0.9, 0.9)
			l.shaded = false
			l.rotation_degrees = Vector3(-90, 180, 0)
			if side == 0:
				l.position = Vector3(r.position.x + 0.5 + i * 5.0, 0.06, r.position.y + 1.1)
			else:
				l.position = Vector3(r.position.x + 1.3, 0.06, r.position.y + 0.5 + i * 5.0)
			add_child(l)
