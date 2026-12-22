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


## Largest font size up to `size` at which `txt` fits in `width` pixels (long kit names).
static func _fit_size(txt: String, size: int, width: float) -> int:
	var w := ThemeDB.fallback_font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	return size if w <= width else int(size * width / w)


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


## Composes the box artwork in SubViewports (children of `host`): returns {"cover", "side", "end"} textures.
## Pictures come from the Blender renders assets/kits/<id>/<id>_cover.jpg and _side.jpg (tools/blender/render_box_art.py);
## all lettering is drawn here from kit data. A kit without renders gets a live render of its model instead.
## `meta`: title, designation, collection, scale, difficulty, parts. `models`: Array of {mesh: Mesh, xf: Transform3D, mats: Array}.
## `box`: outer size of the closed box; the side and end panels are drawn at its proportions so nothing is stretched.
static func make_art(host: Node, models: Array, meta: Dictionary, id := "", box := Vector3.ZERO) -> Dictionary:
	# Match the printed part count and retain procedural art for other revisions.
	const PRINT_COUNTS := {
		"wolf": 27,
		"rhino": 50,
		"lion": 38,
		"scorpion": 45,
		"cheetah": 38,
		"hyena": 30,
		"panther": 38,
		"bull": 24,
		"lobster": 37,
		"ironjaw": 46,
		"rex": 53,
		"ironcrest": 50,
		"riftspine": 55,
		"shatterback": 55,
		"hellhorn": 52,
		"azure_emperor": 48,
		"ronin": 64,
		"reaper": 64,
		"seraph": 64,
		"chibi_phantom": 19,
		"chibi_eclipse": 19,
		"phantom": 33,
		"ravager": 33,
		"bastion": 33,
		"velocity": 29,
		"eclipse": 29,
	}
	if PRINT_COUNTS.has(id) and str(meta.get("parts", "")) == str(PRINT_COUNTS[id]):
		var printed := {}
		for face in ["cover", "side", "end"]:
			var path := "res://assets/kits/%s/retail/%s.jpg" % [id, face]
			var label := _printed_face(path)
			if label == null:
				break
			printed[face] = label
		if printed.size() == 3:
			return printed
	var vp := SubViewport.new()
	vp.size = Vector2i(COVER_W, COVER_H)
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	vp.msaa_3d = Viewport.MSAA_4X
	host.add_child(vp)
	var hero := "res://assets/kits/%s/%s_cover.jpg" % [id, id]
	if ResourceLoader.exists(hero):
		_picture(vp, load(hero), Rect2(0, 0, COVER_W, COVER_H))
	else:
		_render_cover(vp, models, meta)
	_cover_text(vp, meta)
	var side_path := "res://assets/kits/%s/%s_side.jpg" % [id, id]
	var profile: Texture2D = load(side_path) if ResourceLoader.exists(side_path) else null
	var side_w := 1280 if box.y <= 0.0 else clampi(roundi(408.0 * box.x / box.y), 700, 3000)
	var end_w := 892 if box.y <= 0.0 else clampi(roundi(408.0 * box.z / box.y), 640, 2200)
	return {"cover": vp.get_texture(), "side": _strip(host, side_w, profile, meta), "end": _strip(host, end_w, profile, meta)}


## The booklet's front cover (same proportions as the booklet). The booklet on the bench and page 1 of the manual
## both show this one texture, kept per kit id.
static var manual_covers := {}


static func make_manual_cover(host: Node, meta: Dictionary, id: String) -> Texture2D:
	var vp := SubViewport.new()
	vp.size = Vector2i(740, 1000)
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	host.add_child(vp)
	var ui := Control.new()
	vp.add_child(ui)
	var orange := Color(0.95, 0.5, 0.1)
	_rect(ui, Rect2(0, 0, 740, 1000), Color(0.06, 0.08, 0.14))
	var hero := "res://assets/kits/%s/%s_cover.jpg" % [id, id]
	if ResourceLoader.exists(hero):
		_picture(ui, load(hero), Rect2(0, 250, 740, 518))
	_rect(ui, Rect2(0, 0, 740, 14), orange)
	_label(ui, "MODELKIT PARADISE", Vector2(40, 40), 34, orange)
	_label(ui, String(meta.get("collection", "")), Vector2(40, 86), 24, Color(0.8, 0.85, 0.95))
	var title := String(meta.get("title", "")).to_upper()
	_label(ui, title, Vector2(40, 134), _fit_size(title, 82, 660.0), Color.WHITE)
	_label(ui, "%s  |  %s SCALE  |  %s PARTS" % [meta.get("designation", ""), meta.get("scale", ""), meta.get("parts", "")], Vector2(40, 796), 30, Color(0.95, 0.75, 0.4))
	_rect(ui, Rect2(40, 846, 660, 6), orange)
	_label(ui, "ASSEMBLY MANUAL", Vector2(40, 866), 58, Color.WHITE)
	_label(ui, "%s   |   Snap-fit, no glue" % meta.get("difficulty", ""), Vector2(40, 946), 26, Color(0.7, 0.74, 0.85))
	manual_covers[id] = vp.get_texture()
	return manual_covers[id]


static func _picture(parent: Node, tex: Texture2D, r: Rect2) -> void:
	var t := TextureRect.new()
	t.texture = tex
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	t.position = r.position
	t.size = r.size
	parent.add_child(t)


## Side panel of the sleeve: title block and the side profile, on the same navy as the renders' backdrop.
static func _strip(host: Node, w: int, profile: Texture2D, meta: Dictionary) -> Texture2D:
	var sp := SubViewport.new()
	sp.size = Vector2i(w, 408)
	sp.render_target_update_mode = SubViewport.UPDATE_ONCE
	host.add_child(sp)
	var ui := Control.new()
	sp.add_child(ui)
	var wide := w > 1000
	var orange := Color(0.95, 0.5, 0.1)
	_rect(ui, Rect2(0, 0, w, 408), Color(0.06, 0.08, 0.14))
	if profile != null:
		_picture(ui, profile, Rect2(w - 700, 100, 700, 273) if wide else Rect2((w - 620) / 2.0, 118, 620, 242))
	_rect(ui, Rect2(0, 0, w, 10), orange)
	_rect(ui, Rect2(0, 374, w, 34), orange)
	var title := String(meta.get("title", "")).to_upper()
	_label(ui, title, Vector2(30, 22), _fit_size(title, 66, w - 250.0), Color.WHITE)
	_label(ui, "%s  |  %s SCALE  |  %s PARTS" % [meta.get("designation", ""), meta.get("scale", ""), meta.get("parts", "")], Vector2(34, 106), 24, Color(0.95, 0.7, 0.3))
	_label(ui, "AGES 8+", Vector2(w - 170, 36), 34, Color.WHITE)
	if wide:
		_label(ui, "%s\nPLASTIC MODEL KIT\n\nSNAP-FIT / NO GLUE\n%s" % [_kind(meta), meta.get("difficulty", "")], Vector2(34, 160), 28, Color(0.8, 0.85, 0.95))
	_label(ui, "MODELKIT PARADISE", Vector2(30, 374), 24, Color(0.06, 0.08, 0.14))
	return sp.get_texture()


## "MECHANICAL ANIMAL", or "HUMANOID MECHA" for the Neural Frame series.
static func _kind(meta: Dictionary) -> String:
	return "HUMANOID MECHA" if String(meta.get("collection", "")).begins_with("NEURAL FRAME") else "MECHANICAL ANIMAL"


static func _render_cover(vp: SubViewport, models: Array, meta: Dictionary) -> void:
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


static func _cover_text(vp: SubViewport, meta: Dictionary) -> void:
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
	var title := String(meta.get("title", "")).to_upper()
	_label(ui, title, Vector2(34, COVER_H - 148), _fit_size(title, 92, COVER_W - 390), white, 8, Color(0.02, 0.03, 0.06))
	_label(ui, "%s PLASTIC MODEL KIT" % _kind(meta), Vector2(38, COVER_H - 46), 26, Color(0.8, 0.85, 0.95))
	var bx := COVER_W - 330
	for i in 3:
		var txt: Array = [String(meta.get("scale", "")) + " SCALE", String(meta.get("parts", "")) + " PARTS", "SNAP-FIT / NO GLUE"]
		_rect(ui, Rect2(bx, COVER_H - 176 + i * 54, 292, 44), Color(0.95, 0.5, 0.1) if i == 0 else Color(0.14, 0.18, 0.3))
		_label(ui, txt[i], Vector2(bx + 14, COVER_H - 172 + i * 54), 28, white)
	_label(ui, String(meta.get("difficulty", "")), Vector2(34, 108), 26, white, 5, Color(0.02, 0.03, 0.06))


## The printed box art ships as the original JPG (importer "keep"): as an imported lossless texture it took three times the space.
## Same pixels; the WeakRef lets every box of one kit share the texture while any of them is alive.
static var _faces := {}


static func _printed_face(path: String) -> Texture2D:
	if _faces.has(path):
		var alive: Texture2D = (_faces[path] as WeakRef).get_ref()
		if alive != null:
			return alive
	if not FileAccess.file_exists(path):
		return null
	var img := Image.new()
	if img.load_jpg_from_buffer(FileAccess.get_file_as_bytes(path)) != OK:
		return null
	var tex := ImageTexture.create_from_image(img)
	_faces[path] = weakref(tex)
	return tex
