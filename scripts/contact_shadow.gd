class_name ContactShadow
extends RefCounted
## Soft contact shadows: one unlit, alpha-blended quad per object lying on its resting surface. They are shaped like the object's
## footprint (a rounded rectangle turned with the object, not a round blob), darkest where it touches and lighter and wider as it
## is lifted. They sit under the real shadow maps (the desk lamp, the studio lights) and only fill the thin dark line a shadow map
## cannot resolve. Compatibility-safe: no decals, no extra lights, no extra render passes (one shared texture, one cheap quad each).

## Where the main light is (the desk lamp head, bench units). Shadows are pushed away from it, the way a real one falls.
static var light_at := Vector3(-15.0, 28.0, 5.0)
static var _tex: ImageTexture
static var _tex_round: ImageTexture


## Soft rounded rectangle, alpha only: solid core, long smooth falloff.
static func texture(round := false) -> ImageTexture:
	var cache: ImageTexture = _tex_round if round else _tex
	if cache != null:
		return cache
	var n := 64
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var half := Vector2(0.52, 0.52)
	var r := 0.52 if round else 0.18
	for y in n:
		for x in n:
			var p := Vector2((x + 0.5) / n * 2.0 - 1.0, (y + 0.5) / n * 2.0 - 1.0).abs()
			var q := p - (half - Vector2(r, r))
			var d := Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0) - r     # signed distance
			var a := 1.0 - smoothstep(-0.30, 0.46, d)
			img.set_pixel(x, y, Color(1, 1, 1, a * a * (3.0 - 2.0 * a)))
	var t := ImageTexture.create_from_image(img)
	if round:
		_tex_round = t
	else:
		_tex = t
	return t


const SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled;
uniform vec3 tint = vec3(0.02, 0.03, 0.05);
uniform vec2 quad = vec2(1.0);         // full size of the quad
uniform vec2 half_size = vec2(0.5);    // half extents of the object's footprint
uniform float margin = 1.0;            // how far the shadow reaches past the footprint
uniform float corner = 0.2;
uniform float strength = 0.5;
uniform float oval = 0.0;
void fragment() {
	vec2 p = (UV - 0.5) * quad;
	vec2 q = abs(p) - (half_size - vec2(corner));
	float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - corner;      // distance outside the rounded footprint
	float a = 1.0 - smoothstep(-margin * 0.55, margin, d);
	vec2 ep = p / max(quad * 0.5, vec2(0.001));
	float soft_oval = 1.0 - smoothstep(0.30, 1.0, length(ep));
	a = mix(a, soft_oval, oval);
	ALBEDO = tint;
	ALPHA = a * a * (3.0 - 2.0 * a) * strength;
}
"""
static var _shader: Shader


## A quad lying on the XZ plane, drawn by one small shader: a soft rounded footprint with an absolute margin (see `fit`).
## `tint` is the shadow colour (cool, slightly blue black). One shared shader, one material per quad.
static func make(parent: Node, round := false, tint := Color(0.02, 0.03, 0.05)) -> MeshInstance3D:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER
	var q := MeshInstance3D.new()
	var m := QuadMesh.new()
	m.orientation = PlaneMesh.FACE_Y
	q.mesh = m
	var mat := ShaderMaterial.new()
	mat.shader = _shader
	mat.set_shader_parameter("tint", Vector3(tint.r, tint.g, tint.b))
	mat.set_shader_parameter("strength", 0.0)
	mat.set_shader_parameter("oval", 1.0 if round else 0.35)
	mat.set_meta("round", round)
	q.material_override = mat
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	q.name = "ContactShadow"
	q.set_meta("strength", 0.0)
	if parent != null:
		parent.add_child(q)
	return q


static func set_strength(q: MeshInstance3D, a: float) -> void:
	if is_instance_valid(q) and q.material_override is ShaderMaterial:
		(q.material_override as ShaderMaterial).set_shader_parameter("strength", a)
		q.set_meta("strength", a)
		q.visible = a > 0.01


## Place the quad: `centre` and `yaw` (radians, about +Y) are in the parent's space, `size` the footprint (x, z), `height` the
## distance of the object's underside above the surface, `strength` the alpha at contact, `level` the preset's contact level.
## Higher objects cast a wider, fainter shadow; level 3 is a little wider and darker (Ultra). `top` is the object's height and
## `from_light` pushes the shadow away from the main light the way a real one falls.
static func fit(q: MeshInstance3D, centre: Vector3, yaw: float, size: Vector2, height: float, strength := 0.5, level := 2, reach := 6.0, top := 0.0, from_light := false) -> void:
	var h := maxf(height, 0.0)
	var lift := clampf(h / reach, 0.0, 1.0)
	var foot := Vector2(maxf(size.x, 0.05), maxf(size.y, 0.05))
	var margin := clampf(minf(foot.x, foot.y) * 0.22, 0.3, 5.0) * (1.0 + lift * 2.5) * (1.12 if level >= 3 else 1.0)
	var a := strength * (1.0 - lift * lift * 0.85) * (1.15 if level >= 3 else 1.0)
	if from_light and top > 0.0:
		var away := Vector2(centre.x - light_at.x, centre.z - light_at.z)
		if away.length() > 0.01:
			away = away.normalized()
			var throw := minf(top * 0.4, 4.0) * (1.0 - lift * 0.5)
			centre += Vector3(away.x, 0.0, away.y) * throw
			margin += minf(top, 6.0) * 0.12
			a = minf(a * (1.0 + minf(top, 6.0) * 0.05), 0.62)
	q.position = centre
	q.rotation = Vector3(0.0, yaw, 0.0)
	var full := foot + Vector2.ONE * margin * 2.4
	q.scale = Vector3(full.x, 1.0, full.y)
	var mat := q.material_override as ShaderMaterial
	if mat != null:
		var rnd: bool = mat.get_meta("round", false)
		mat.set_shader_parameter("quad", full)
		mat.set_shader_parameter("half_size", foot * 0.5)
		mat.set_shader_parameter("margin", margin)
		mat.set_shader_parameter("corner", minf(foot.x, foot.y) * 0.5 if rnd else minf(minf(foot.x, foot.y) * 0.18, 2.0))
		mat.set_shader_parameter("strength", a)
	q.set_meta("strength", a)
	q.visible = a > 0.01


static var _vig: ImageTexture


## Inverse of the contact texture: clear in the middle, darker toward the edges and corners (ambient shading inside a compartment).
static func vignette() -> ImageTexture:
	if _vig != null:
		return _vig
	var n := 64
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var p := Vector2((x + 0.5) / n * 2.0 - 1.0, (y + 0.5) / n * 2.0 - 1.0).abs()
			var d := maxf(p.x, p.y) * 0.65 + p.length() * 0.35
			var a := smoothstep(0.35, 1.15, d)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	_vig = ImageTexture.create_from_image(img)
	return _vig


## A quad with the vignette texture (a flat dark wash), `facing` "floor" (XZ plane) or "back" (faces +Z).
static func shade(parent: Node, size: Vector2, alpha: float, floor_plane := true) -> MeshInstance3D:
	var q := MeshInstance3D.new()
	var m := QuadMesh.new()
	m.orientation = PlaneMesh.FACE_Y if floor_plane else PlaneMesh.FACE_Z
	m.size = size
	q.mesh = m
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = vignette()
	mat.albedo_color = Color(0.015, 0.02, 0.03, alpha)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	q.material_override = mat
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	q.name = "Shade"
	if parent != null:
		parent.add_child(q)
	return q


## Contact shadows under the lowest parts of a model (its feet, claws, belly) in `holder`'s space, scaled with the holder. The
## quads become children of `holder` so they leave with it. Returns how many were made (at most `cap`).
static func under_model(holder: Node3D, model: Node3D, strength := 0.5, cap := 8, tol := 0.6) -> int:
	var to_h := holder.global_transform.affine_inverse()
	var boxes: Array[AABB] = []
	var low := 1e9
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null or not m.visible:
			continue
		var a: AABB = to_h * m.global_transform * m.get_aabb()
		boxes.append(a)
		low = minf(low, a.position.y)
	var n := 0
	for a in boxes:
		if a.position.y > low + tol or n >= cap:
			continue
		var q := make(holder)
		q.name = "FootContact"
		fit(q, Vector3(a.get_center().x, low + 0.03, a.get_center().z), 0.0, Vector2(a.size.x, a.size.z), a.position.y - low, strength, 2, 3.0)
		n += 1
	return n
