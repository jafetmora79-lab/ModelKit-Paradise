class_name ModelView
extends RefCounted
## A collection model in the room: the kit's assembled GLB as modelled (never scaled, simplified or re-textured), in its
## saved paint. Sizes are bench units; a holder in centimetres space is scaled by Workbench.KIT_SCALE.
## The returned node's origin is the middle of the model's footprint, on the floor it stands on.

const SHADER := """
shader_type spatial;
render_mode cull_disabled;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 tint : source_color = vec3(1.0);
uniform float painted = 0.0;
uniform float metal = 0.0;
uniform float picked = 0.0;
uniform float rough = 0.55;
uniform float coat_rough = -1.0;
uniform vec3 led : source_color = vec3(0.0);
// free paint (PaintArt): the player's own colours over the texture, premultiplied by coverage
uniform sampler2D art_tex : hint_default_transparent, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float art_on = 0.0;
uniform vec2 plain_uv[9];
uniform vec4 plain_ink[9];
uniform float primer = 0.0;
uniform float art_rough = 0.5;
uniform float art_metal = 0.0;
varying vec3 up_n;
void vertex() {
	up_n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
void fragment() {
	vec3 orig = texture(albedo_tex, UV).rgb;
	// paint keeps the moulded shading: the texture's brightness drives the new colour
	float l = dot(orig, vec3(0.299, 0.587, 0.114));
	vec3 coat = tint * clamp(0.35 + l * 1.25, 0.0, 1.35);
	vec3 col = mix(orig, coat, painted);
	ROUGHNESS = mix(0.85, mix(rough, 0.30, metal), painted);
	METALLIC = metal * painted * 0.7;
	if (art_on > 0.5) {
		// only the moulded detail shows through (panel lines, edges): the texture against its own surroundings, not its colour
		float around = dot(textureLod(albedo_tex, UV, 5.0).rgb, vec3(0.299, 0.587, 0.114));
		float relief = clamp((l + 0.06) / (around + 0.06), 0.4, 1.25);
		vec4 a = texture(art_tex, UV);
		if (length(fwidth(UV)) < 0.0000005) {
			// a plain surface: one point of the texture, one colour for all of it
			a = vec4(0.0);
			relief = 1.0;
			for (int i = 0; i < 9; i++) {
				if (distance(UV, plain_uv[i]) < 0.0002) {
					a = plain_ink[i];
				}
			}
		}
		if (primer > 0.5) {
			col = vec3(0.285, 0.314, 0.348) * relief;
		}
		vec3 own = clamp(a.rgb / max(a.a, 0.004), 0.0, 1.0);
		own = mix(pow((own + 0.055) / 1.055, vec3(2.4)), own / 12.92, lessThan(own, vec3(0.04045)));
		col = mix(col, own * relief, a.a);
		ROUGHNESS = mix(ROUGHNESS, art_rough, a.a);
		METALLIC = mix(METALLIC, art_metal, a.a);
	}
	ALBEDO = col;
	if (coat_rough >= 0.0) {
		ROUGHNESS = coat_rough;         // a topcoat covers the whole model
	}
	// the compartment's LED strip is above: surfaces facing up catch more of it
	vec3 glow = col * led * (0.14 + 0.34 * clamp(up_n.y, 0.0, 1.0));
	EMISSION = glow + vec3(1.0, 0.55, 0.1) * picked * 0.35;
}
"""

const PaintArt := preload("res://scripts/paint_art.gd")

static var _shader: Shader

## Display-only scale of finished models in the display cabinet (never saved, never applied at the bench, paint booth, photo stage or packaging).
const CABINET_SCALE := {"phantom": 1.6, "ravager": 1.6, "bastion": 1.6, "velocity": 1.6, "eclipse": 1.6, "seraph": 1.6, "reaper": 1.6, "ronin": 1.6, "chibi_phantom": 2.0, "chibi_eclipse": 2.0}


static func cabinet_scale(kit: String) -> float:
	return float(CABINET_SCALE.get(kit, 1.0))


## The humanoids are modelled facing away from the cabinet front: turn them half a circle for display (their footprint is symmetric, so fit checks are unaffected).
const KitPacks := preload("res://scripts/kit_packs.gd")


static func cabinet_yaw(kit: String) -> float:
	return PI if CABINET_SCALE.has(kit) else 0.0


## Turn of a model in the paint and photo booths, whose cameras stand on the other side: every humanoid shows its face first.
static func booth_yaw(model: Node3D) -> float:
	return PI + cabinet_yaw(String(model.get_meta("kit")))


## size_at() as the cabinet shows it (bench units, including the display scale).
static func cabinet_size(model: Node3D, yaw: float) -> Vector3:
	return size_at(model, yaw) * cabinet_scale(String(model.get_meta("kit")))


static func _make_shader() -> Shader:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER
	return _shader


## The kit's texture; `small` picks the half-size copy (tools/display_textures.py) for models only looked at in the room.
static func albedo(id: String, small := false) -> Texture2D:
	KitPacks.need(id)
	var half := "res://assets/kits/%s/%s_display.png" % [id, id]
	if small and ResourceLoader.exists(half):
		return load(half) as Texture2D
	return load("res://assets/kits/%s/%s_albedo.png" % [id, id]) as Texture2D


## Build the model for a collection record. Parts are named children of the node "Parts".
static func build(rec: Dictionary, small := false, small_paint := false) -> Node3D:
	var id := String(rec["kit"])
	KitPacks.need(id)
	var root := Node3D.new()
	root.name = "Model_" + id
	var scene := (load("res://assets/kits/%s/%s_blockout.glb" % [id, id]) as PackedScene).instantiate() as Node3D
	scene.name = "Parts"
	root.add_child(scene)
	var tex := albedo(id, small)
	var bb := AABB()
	var first := true
	for n in scene.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		var m := ShaderMaterial.new()
		m.shader = _make_shader()
		m.set_shader_parameter("albedo_tex", tex)
		mi.material_override = m
		var a: AABB = _to_root(mi, scene) * mi.get_aabb()
		bb = a if first else bb.merge(a)
		first = false
	if bool(rec.get("stickers", false)) and id == "wolf":
		_stickers(scene)
	root.set_meta("rest_centre", Vector2(bb.get_center().x, bb.get_center().z))
	root.set_meta("kit", id)
	root.set_meta("pose", {})
	set_pose(root, rec.get("pose", {}))
	root.set_meta("topcoat", String(rec.get("topcoat", "")))
	paint(root, rec.get("colors", {}))
	PaintArt.show(root, rec, small or small_paint)
	return root


## Put the model in a pose (see Articulation) and stand it on the floor: the footprint stays centred on the unposed model, the
## lowest point of the posed parts touches the floor. Returns the clean pose that was applied.
static func set_pose(model: Node3D, pose: Variant) -> Dictionary:
	var id := String(model.get_meta("kit"))
	var clean := Articulation.sanitize(id, pose)
	var scene := model.get_node("Parts") as Node3D
	Articulation.apply(scene, id, clean)
	model.set_meta("pose", clean)
	var bb := AABB()
	var first := true
	for n in scene.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		var a: AABB = _to_root(mi, scene) * mi.get_aabb()
		bb = a if first else bb.merge(a)
		first = false
	var c: Vector2 = model.get_meta("rest_centre")
	scene.position = -Vector3(c.x, bb.position.y, c.y)
	var half := Vector3(maxf(bb.size.x / 2.0, absf(bb.get_center().x - c.x) + bb.size.x / 2.0), 0, maxf(bb.size.z / 2.0, absf(bb.get_center().z - c.y) + bb.size.z / 2.0))
	model.set_meta("box", AABB(Vector3(-half.x, 0, -half.z), Vector3(half.x * 2.0, bb.size.y, half.z * 2.0)))
	return clean


static func _to_root(n: Node3D, stop: Node) -> Transform3D:
	var t := n.transform
	var p := n.get_parent()
	while p != null and p != stop and p is Node3D:
		t = (p as Node3D).transform * t
		p = p.get_parent()
	return t


## The wolf's sticker sheet is modelled in the finished model's coordinates, so it drops straight on.
static func _stickers(scene: Node3D) -> void:
	var sheet := (load("res://assets/kits/wolf/wolf_stickers.glb") as PackedScene).instantiate() as Node3D
	scene.add_child(sheet)
	for n in sheet.find_children("*", "MeshInstance3D", true, false):
		var bits := String(n.name).split("__")[0].split("_")
		if bits.size() < 3:
			continue
		var mat := StandardMaterial3D.new()
		mat.albedo_texture = load("res://assets/kits/wolf/stickers/%s.png" % bits[2])
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.roughness = 0.4
		(n as MeshInstance3D).material_override = mat


static func parts(model: Node3D) -> Array:
	var out := []
	for n in model.get_node("Parts").find_children("*", "MeshInstance3D", true, false):
		if (n as MeshInstance3D).material_override is ShaderMaterial:
			out.append(n)
	return out


static func set_param(model: Node3D, name: String, value: Variant, part := "") -> void:
	for mi in parts(model):
		if part == "" or String((mi as Node).name) == part:
			((mi as MeshInstance3D).material_override as ShaderMaterial).set_shader_parameter(name, value)


## `colors`: part name -> paint id. A part with no entry shows its factory colours.
static func paint(model: Node3D, colors: Dictionary) -> void:
	for mi in parts(model):
		var m := (mi as MeshInstance3D).material_override as ShaderMaterial
		var id := String(colors.get(String((mi as Node).name), ""))
		var on := PaintShop.PAINTS.has(id)
		m.set_shader_parameter("painted", 1.0 if on else 0.0)
		m.set_shader_parameter("tint", PaintShop.colour(id) if on else Color.WHITE)
		m.set_shader_parameter("metal", PaintShop.PAINTS[id][2] if on else 0.0)
		m.set_shader_parameter("rough", 0.92 if on and PaintShop.finish_of(id) == "Matte" else 0.38)
		var coat := String(model.get_meta("topcoat", ""))
		m.set_shader_parameter("coat_rough", -1.0 if coat == "" else (0.97 if coat == "matte" else 0.18))


## Size of the model turned by `yaw`, in bench units (from the real part bounds, not the turned box).
static func size_at(model: Node3D, yaw: float) -> Vector3:
	var scene := model.get_node("Parts") as Node3D
	var turn := Basis(Vector3.UP, yaw)
	var bb := AABB()
	var first := true
	for mi in parts(model):
		var m := mi as MeshInstance3D
		var a: AABB = Transform3D(turn) * (_to_root(m, scene) * m.get_aabb())
		bb = a if first else bb.merge(a)
		first = false
	return bb.size
