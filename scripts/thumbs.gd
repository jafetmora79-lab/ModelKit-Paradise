class_name Thumbs
extends RefCounted
## Small renders of finished models in their own paint, one SubViewport each, drawn once.

static var _cache := {}


static func model(host: Node, rec: Dictionary, size := Vector2i(360, 240)) -> Texture2D:
	var key := "%s|%s|%s|%s" % [rec.get("uid", rec["kit"]), JSON.stringify(rec.get("colors", {})), rec.get("stickers", false), JSON.stringify(rec.get("art", {}))]
	if _cache.has(key) and is_instance_valid(_cache[key]):
		return (_cache[key] as SubViewport).get_texture()
	var vp := SubViewport.new()
	vp.size = size
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	host.get_tree().root.add_child(vp)
	var m := ModelView.build(rec, false, true)
	vp.add_child(m)
	var bb: AABB = m.get_meta("box")
	var c := bb.get_center()
	var cam := Camera3D.new()
	cam.fov = 26.0
	vp.add_child(cam)
	var span := maxf(bb.size.x, maxf(bb.size.y * 1.5, bb.size.z * 1.2))
	cam.position = c + Vector3(sin(0.65) * cos(0.22), sin(0.22), -cos(0.65) * cos(0.22)) * span * 2.3
	cam.look_at_from_position(cam.position, c, Vector3.UP)
	for spec in [[Vector3(-40, 150, 0), 1.3], [Vector3(-20, -60, 0), 0.6]]:
		var l := DirectionalLight3D.new()
		l.rotation_degrees = spec[0]
		l.light_energy = spec[1]
		vp.add_child(l)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.85, 0.9, 1.0)
	env.ambient_light_energy = 0.5
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	_cache[key] = vp
	return vp.get_texture()
