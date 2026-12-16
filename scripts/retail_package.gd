class_name RetailPackage
extends RefCounted
## Reusable retail-package generators shared by every kit: cardboard material, pillow-shaped poly bag meshes
## (sealed / opened / empty) and the auto-generated box artwork (cover + side strip) rendered from the real model.

const COVER_W := 1100
const COVER_H := 770


static func card_material(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	var img := Image.create(128, 128, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for y in 128:
		for x in 128:
			var n := rng.randf_range(-0.035, 0.035) + sin(y * 0.9) * 0.012      # fine board grain + faint flutes
			img.set_pixel(x, y, Color(c.r + n, c.g + n, c.b + n))
	img.generate_mipmaps()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.uv1_scale = Vector3(6, 6, 1)
	m.roughness = 0.95
	return m


static func bag_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.88, 0.95, 1.0, 0.26)
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.07
	m.metallic_specular = 1.0
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.rim_enabled = true
	m.rim = 0.5
	m.rim_tint = 0.6
	return m


## Pillow-shaped poly bag lying on the bench. state: "sealed" (inflated, sealed edges), "opened" (flatter, mouth gaping at +z),
## "empty" (flat, crumpled). Subtle noise wrinkles; sealed edges are opaque-ish strips (vertex colour).
static func bag_mesh(w: float, l: float, state: String) -> ArrayMesh:
	var h := {"sealed": 1.25, "opened": 0.6, "empty": 0.1}[state] as float
	var seal := 0.42
	var nx := 20
	var nz := 34
	var noise := FastNoiseLite.new()
	noise.seed = 5 if state != "empty" else 9
	noise.frequency = 0.9 if state != "empty" else 1.6
	var amp := {"sealed": 0.05, "opened": 0.07, "empty": 0.06}[state] as float
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side in 2:
		var sgn := 1.0 if side == 0 else -1.0
		for iz in nz:
			for ix in nx:
				var q := [[ix, iz], [ix + 1, iz], [ix, iz + 1], [ix + 1, iz], [ix + 1, iz + 1], [ix, iz + 1]]
				for v in q:
					var u := float(v[0]) / nx
					var t := float(v[1]) / nz
					var x := (u - 0.5) * w
					var z := (t - 0.5) * l
					var ex := minf(x + w * 0.5, w * 0.5 - x)
					var ez := minf(z + l * 0.5, l * 0.5 - z)
					var edge := clampf(minf(ex, ez) / (seal * 1.4), 0.0, 1.0)
					var dome := sin(edge * PI * 0.5)
					var y := sgn * h * 0.5 * dome
					y += noise.get_noise_2d(x * 2.0, z * 2.0) * amp * (0.3 + dome)
					if state == "opened" and side == 0:
						# the top film peels back from the seam at +z
						var peel := smoothstep(l * 0.5 - 3.2, l * 0.5, z)
						y += peel * 0.9 * clampf(minf(ex, 1.5) / 1.5, 0.0, 1.0)
					var sealed_edge := minf(ex, ez) < seal
					var col := Color(1, 1, 1, 0.95) if sealed_edge else Color(1, 1, 1, 1)
					if sealed_edge:
						col = Color(0.95, 0.97, 1.0, 2.2)
					st.set_color(col)
					st.set_uv(Vector2(u, t))
					st.add_vertex(Vector3(x, y, z))
	st.generate_normals()
	return st.commit()


# ---------------------------------------------------------------------------- artwork

static func _label(parent: Control, txt: String, pos: Vector2, size: int, col: Color, outline := 0, outline_col := Color.BLACK) -> Label:
	var l := Label.new()
	l.text = txt
	l.position = pos
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	if outline > 0:
		l.add_theme_constant_override("outline_size", outline)
		l.add_theme_color_override("font_outline_color", outline_col)
	parent.add_child(l)
	return l


static func _rect(parent: Control, r: Rect2, col: Color) -> ColorRect:
	var c := ColorRect.new()
	c.position = r.position
	c.size = r.size
	c.color = col
	parent.add_child(c)
	return c


const BURST_SHADER := """
shader_type spatial;
render_mode unshaded;
uniform vec3 c1 = vec3(0.10, 0.16, 0.32);
uniform vec3 c2 = vec3(0.95, 0.55, 0.14);
void fragment() {
	vec2 p = UV - vec2(0.62, 0.52);
	float a = atan(p.y, p.x);
	float r = length(p);
	float rays = 0.5 + 0.5 * sin(a * 14.0);
	vec3 col = mix(c1, c2, smoothstep(0.75, 0.05, r) * (0.55 + 0.45 * rays));
	col *= 1.0 - 0.35 * smoothstep(0.4, 0.9, r);
	ALBEDO = col;
}
"""


## Renders the box artwork in two SubViewports (children of `host`): returns {"cover": Texture2D, "side": Texture2D}.
## `meta`: title, designation, collection, scale, difficulty, parts. `models`: Array of {mesh: Mesh, xf: Transform3D, mats: Array}.
static func make_art(host: Node, models: Array, meta: Dictionary) -> Dictionary:
	# --- cover
	var vp := SubViewport.new()
	vp.size = Vector2i(COVER_W, COVER_H)
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	vp.msaa_3d = Viewport.MSAA_4X
	host.add_child(vp)
	var bb := AABB()
	var first := true
	for m in models:
		var b: AABB = (m["xf"] as Transform3D) * (m["mesh"] as Mesh).get_aabb()
		bb = b if first else bb.merge(b)
		first = false
	var c := bb.get_center()
	var root := Node3D.new()
	vp.add_child(root)
	for m in models:
		var mi := MeshInstance3D.new()
		mi.mesh = m["mesh"]
		mi.transform = m["xf"]
		mi.material_override = m.get("mat")
		root.add_child(mi)
	var cam := Camera3D.new()
	cam.fov = 32.0
	vp.add_child(cam)
	var span := maxf(bb.size.x, maxf(bb.size.y * 1.6, bb.size.z))
	var yaw := deg_to_rad(float(meta.get("cover_yaw", 38.0)))
	var dir := Vector3(sin(yaw) * cos(0.2), sin(0.2), cos(yaw) * cos(0.2))
	cam.position = c + dir * span * 1.25
	cam.look_at(c + Vector3(span * 0.04, -bb.size.y * 0.08, 0), Vector3.UP)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-42, -35, 0)
	key.light_energy = 1.25
	vp.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-20, 140, 0)
	fill.light_energy = 0.5
	vp.add_child(fill)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.1, 0.15, 0.3)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.8, 0.85, 1.0)
	env.ambient_light_energy = 0.55
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var back := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(span * 6.0, span * 6.0 * COVER_H / COVER_W)
	back.mesh = q
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = BURST_SHADER
	sm.shader = sh
	back.material_override = sm
	back.position = c + (c - cam.position).normalized() * span * 2.4
	back.look_at_from_position(back.position, cam.position, Vector3.UP)
	vp.add_child(back)
	var ui := Control.new()
	ui.size = Vector2(COVER_W, COVER_H)
	vp.add_child(ui)
	var white := Color(1, 1, 1)
	_rect(ui, Rect2(0, 0, COVER_W, 86), Color(0.06, 0.08, 0.14, 0.92))
	_rect(ui, Rect2(0, 86, COVER_W, 8), Color(0.95, 0.5, 0.1))
	_label(ui, "MODELKIT PARADISE", Vector2(34, 14), 46, white)
	_label(ui, String(meta.get("collection", "")), Vector2(COVER_W - 440, 28), 28, Color(0.95, 0.7, 0.3))
	_rect(ui, Rect2(0, COVER_H - 190, COVER_W, 190), Color(0.05, 0.07, 0.12, 0.88))
	_rect(ui, Rect2(0, COVER_H - 190, COVER_W, 7), Color(0.95, 0.5, 0.1))
	_label(ui, String(meta.get("designation", "")), Vector2(38, COVER_H - 178), 34, Color(0.95, 0.7, 0.3))
	_label(ui, String(meta.get("title", "")).to_upper(), Vector2(34, COVER_H - 148), 92, white, 8, Color(0.02, 0.03, 0.06))
	_label(ui, "MECHANICAL ANIMAL PLASTIC MODEL KIT", Vector2(38, COVER_H - 46), 26, Color(0.8, 0.85, 0.95))
	var bx := COVER_W - 330
	for i in 3:
		var txt: Array = [String(meta.get("scale", "")) + " SCALE", String(meta.get("parts", "")) + " PARTS", "SNAP-FIT / NO GLUE"]
		_rect(ui, Rect2(bx, COVER_H - 176 + i * 54, 292, 44), Color(0.95, 0.5, 0.1) if i == 0 else Color(0.14, 0.18, 0.3))
		_label(ui, txt[i], Vector2(bx + 14, COVER_H - 172 + i * 54), 28, white)
	_label(ui, String(meta.get("difficulty", "")), Vector2(COVER_W - 460, 108), 26, white, 5, Color(0.02, 0.03, 0.06))
	# --- side strip (wide skirt of the lid)
	var sp := SubViewport.new()
	sp.size = Vector2i(1280, 100)
	sp.render_target_update_mode = SubViewport.UPDATE_ONCE
	host.add_child(sp)
	var sui := Control.new()
	sp.add_child(sui)
	_rect(sui, Rect2(0, 0, 1280, 100), Color(0.06, 0.08, 0.14))
	_rect(sui, Rect2(0, 0, 1280, 8), Color(0.95, 0.5, 0.1))
	_label(sui, "MODELKIT PARADISE", Vector2(24, 22), 40, white)
	_label(sui, String(meta.get("title", "")).to_upper() + "   " + String(meta.get("designation", "")), Vector2(430, 14), 44, Color(0.95, 0.7, 0.3))
	_label(sui, "%s SCALE  |  %s PARTS  |  %s" % [meta.get("scale", ""), meta.get("parts", ""), meta.get("difficulty", "")], Vector2(430, 62), 24, Color(0.8, 0.85, 0.95))
	_label(sui, "AGES 8+", Vector2(1130, 30), 30, white)
	return {"cover": vp.get_texture(), "side": sp.get_texture()}
