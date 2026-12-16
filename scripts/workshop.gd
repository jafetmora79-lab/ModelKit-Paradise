class_name Workshop
extends Node3D
## The hobby bench: wooden table top, green self-healing cutting mat, back wall, desk lamp and a few tools.
## Pure primitives + generated textures, so it works in the Compatibility (web) renderer and adds nothing to the pck.

static func wood_texture() -> ImageTexture:
	var w := 512
	var img := Image.create(w, w, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var plank_h := 128
	for p in range(4):
		var base := Color(0.46, 0.30, 0.17).lerp(Color(0.55, 0.38, 0.22), rng.randf())
		var ph := rng.randf() * 100.0
		for y in range(plank_h):
			for x in range(w):
				var yy := p * plank_h + y
				# grain: stretched sine rings + fine noise
				var g := 0.5 + 0.5 * sin((float(y) * 0.9 + sin(float(x) * 0.012 + ph) * 9.0 + ph) * 0.6)
				var n := rng.randf() * 0.05
				var c := base * (0.86 + 0.16 * g + n)
				if y < 2 or y > plank_h - 3:
					c *= 0.55    # gap between planks
				img.set_pixel(x, yy, Color(c.r, c.g, c.b))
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
	_box(Vector3(5, 0.3, 0.9), Vector3(px - 1.0, 0.8, pz + 6.0), std(Color(0.7, 0.72, 0.75), 0.25, 0.9), Vector3(0, 12, 0))   # nipper blade
	_box(Vector3(2.6, 0.45, 0.8), Vector3(px + 2.5, 0.85, pz + 6.4), std(Color(0.9, 0.35, 0.1), 0.6), Vector3(0, 12, 0))
	_cyl(1.6, 0.6, Vector3(px + 6.0, 0.3, pz + 1.0), std(Color(0.9, 0.9, 0.2), 0.5))                            # glue tin
	# desk lamp
	_cyl(2.0, 0.5, Vector3(c.x + mat_rect.size.x / 2.0 + 12.0, 0.25, c.y + 3.0), std(Color(0.12, 0.12, 0.14), 0.4, 0.6))
	_box(Vector3(0.5, 16, 0.5), Vector3(c.x + mat_rect.size.x / 2.0 + 12.0, 8.0, c.y + 3.0), std(Color(0.12, 0.12, 0.14), 0.4, 0.6))
	_box(Vector3(5, 1.2, 3), Vector3(c.x + mat_rect.size.x / 2.0 + 13.0, 16.3, c.y + 3.0), std(Color(0.9, 0.5, 0.1), 0.4, 0.3), Vector3(0, 0, -10))
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(c.x + mat_rect.size.x / 2.0 + 9.0, 22.0, c.y - 2.0)
	lamp.light_color = Color(1.0, 0.92, 0.78)
	lamp.light_energy = 1.1
	lamp.omni_range = 120.0
	add_child(lamp)
