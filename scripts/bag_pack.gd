class_name BagPack
extends Node3D
## The visible plastic of one interactive poly bag (tools/blender/bag_film.py): film sheets plus a tear strip cut into
## segments, posed with blend shapes. Set the public values, then call refresh(). The game scales x to the runner width.

const PATH := "res://assets/props/bag_film.glb"
const SEGMENTS := 8
const SHADER := """
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, specular_schlick_ggx;
uniform vec3 tint : source_color = vec3(0.78, 0.84, 0.90);
uniform sampler2D creases : filter_linear_mipmap, repeat_enable;   // r = bright fold, g = shaded side of a fold
uniform float peel = 0.0;        // tear strip only: how far the tear has travelled (0..1)
uniform float peel_side = 1.0;
varying vec2 cuv;
void vertex() {
	cuv = vec2(VERTEX.x + 0.5, VERTEX.z / 9.4 + 0.5);                    // follows the plastic as it deforms
	float along = peel_side > 0.0 ? 0.5 - VERTEX.x : VERTEX.x + 0.5;     // 0 at the corner the tear started from
	float off = smoothstep(0.0, 0.3, peel * 1.3 - along);
	float lying = smoothstep(0.75, 1.0, peel);                          // once it is free it drops to the bench
	VERTEX.y += off * mix(1.1, -0.15, lying);
	VERTEX.z += off * mix(0.45, 1.3, lying);
}
void fragment() {
	vec3 n = normalize(NORMAL);
	float edge = pow(1.0 - abs(dot(n, VIEW)), 3.0);
	vec3 r = reflect(-VIEW, n);
	vec3 key = normalize((VIEW_MATRIX * vec4(0.35, 0.8, 0.5, 0.0)).xyz);
	float gloss = pow(max(dot(r, key), 0.0), 40.0);
	vec2 c = texture(creases, cuv + vec2(FRONT_FACING ? 0.0 : 0.37)).rg;
	float fold = c.r * (0.75 + 0.5 * pow(max(dot(r, key), 0.0), 4.0));   // folds flash as the view or plastic moves
	float film = max(COLOR.a - 0.3, 0.0) * 0.8 + 0.035;                  // the heat seals are denser
	ALBEDO = mix(mix(tint, vec3(0.04, 0.05, 0.07), c.g), vec3(1.0), clamp(fold, 0.0, 1.0));
	ROUGHNESS = 0.08;
	SPECULAR = 0.5;
	EMISSION = vec3(fold * 0.34 + gloss * 0.25);
	ALPHA = clamp(film + edge * 0.3 + fold * 0.46 + c.g * 0.22 + gloss * 0.25, 0.0, 0.92);
}
"""

var side := 1              # which mouth corner was grabbed / torn from: -1 or +1 (x)
var grab := 0.0
var stretch := 0.0
var tear := 0.0            # 0 sealed .. 1 the whole strip is off
var emptied := 0.0

static var _material: ShaderMaterial
var _film: MeshInstance3D
var _strip: Array[MeshInstance3D] = []
var _strip_material: ShaderMaterial


static func material() -> ShaderMaterial:
	if _material == null:
		var s := Shader.new()
		s.code = SHADER
		_material = ShaderMaterial.new()
		_material.shader = s
		_material.set_shader_parameter("creases", _crease_map())
		_material.render_priority = 1          # after the runners and their printed numbers
	return _material


## Crumpled cellophane reflections, drawn once: long tapered slivers (bright on one hard edge, fading across, with a shaded
## strip beside them) and many hair-thin fold lines, mostly running along the bag.
static func _crease_map() -> ImageTexture:
	var w := 256
	var h := 512
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 41
	for i in 110:
		var broad := i < 26
		var centre := Vector2(rng.randf_range(0, w), rng.randf_range(0, h))
		var axis := Vector2.from_angle(PI / 2 + rng.randfn(0.0, 0.45))
		var half := rng.randf_range(35, 110) if broad else rng.randf_range(10, 70)
		var width := rng.randf_range(12, 46) if broad else rng.randf_range(0.8, 2.2)
		var bright := rng.randf_range(0.7, 1.0) if broad else rng.randf_range(0.25, 0.75)
		var bend := rng.randf_range(-0.18, 0.18)
		var steps := int(half * 4.0)
		for k in steps:
			var t := float(k) / steps * 2.0 - 1.0
			var taper := 1.0 - t * t
			var at := centre + axis * (t * half) + axis.orthogonal() * (bend * half * t * t)
			var wide := maxf(1.0, width * taper)
			for jj in range(int(-wide) - 2, int(wide * 2.0) + 2):
				var j := jj * 0.5
				var q := at + axis.orthogonal() * j
				var x := posmod(int(q.x), w)
				var y := posmod(int(q.y), h)
				var px := img.get_pixel(x, y)
				if j >= 0:
					px.r = maxf(px.r, bright * sqrt(taper) * pow(1.0 - j / (wide + 1.0), 1.15))
				elif broad:
					px.g = maxf(px.g, 0.7 * taper)
				img.set_pixel(x, y, px)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _init() -> void:
	var scene := (load(PATH) as PackedScene).instantiate()
	add_child(scene)
	_film = scene.find_child("film", true, false) as MeshInstance3D
	for i in SEGMENTS:
		_strip.append(scene.find_child("tear_%d" % i, true, false) as MeshInstance3D)
	_strip_material = material().duplicate() as ShaderMaterial
	for mi in [_film] + _strip:
		(mi as MeshInstance3D).material_override = material() if mi == _film else _strip_material
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _shape(mi: MeshInstance3D, key: String, v: float) -> void:
	var i := mi.find_blend_shape_by_name(key)
	if i >= 0:
		mi.set_blend_shape_value(i, v)


## How many strip segments have come off.
func segments_off() -> int:
	return clampi(int(floor(tear * SEGMENTS + 0.5)), 0, SEGMENTS)


func refresh() -> void:
	var gone := emptied >= 1.0
	var partial := clampf(tear * 2.0, 0.0, 1.0) if tear <= 0.5 else clampf(2.0 - tear * 2.0, 0.0, 1.0)
	var opened := clampf(tear * 2.0 - 1.0, 0.0, 1.0)
	var left := 1.0 - emptied
	_shape(_film, "grab_l", grab * left if side < 0 else 0.0)
	_shape(_film, "grab_r", grab * left if side > 0 else 0.0)
	_shape(_film, "stretch", stretch * left)
	_shape(_film, "partial_l", partial * left if side < 0 else 0.0)
	_shape(_film, "partial_r", partial * left if side > 0 else 0.0)
	_shape(_film, "open", opened * left)
	_shape(_film, "empty", emptied)
	_strip_material.set_shader_parameter("peel", tear)
	_strip_material.set_shader_parameter("peel_side", float(side))
	for mi in _strip:          # same pose on every segment, so the strip stays one ribbon; the shader peels it
		mi.visible = not gone
		_shape(mi, "grab_l", grab if side < 0 else 0.0)
		_shape(mi, "grab_r", grab if side > 0 else 0.0)
		_shape(mi, "stretch", stretch)
