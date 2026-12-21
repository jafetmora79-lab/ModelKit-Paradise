extends SceneTree
## Offline generator for the loading-screen box thumbnails (never run during play).
## Renders each sealed retail box (the game's own BoxArt: same size, same printed panels) at a fixed three-quarter
## product angle on a transparent background with a soft contact shadow, framed automatically so tall boxes are
## never cropped, and writes a lossy transparent WebP per kit.
##   godot --path . --rendering-method gl_compatibility --resolution 640x480 -s tools/box_thumbs/render_box_thumbs.gd -- <out dir> [id,id,...]
## No ids = every kit in assets/kits that has a box (legacy "_legacy" copies are skipped). A new kit needs no change here.
const W := 640
const H := 480
const FILL := 0.92                                    # share of the frame the box and its shadow may use
const DIR := Vector3(0.58, 0.52, -0.95)               # camera direction: front panel, end panel and cover all visible
const QUALITY := 0.9


func _initialize() -> void:
	_run()


func _shadow_tex() -> ImageTexture:
	var img := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	for y in 128:
		for x in 128:
			var d := Vector2(x - 63.5, y - 63.5).length() / 64.0
			img.set_pixel(x, y, Color(0, 0, 0, clampf(1.0 - d, 0.0, 1.0) * 0.55 * clampf(1.0 - d * 0.2, 0, 1)))
	return ImageTexture.create_from_image(img)


## Pixel bounds of the box corners and the shadow disc for a camera.
func _bounds(cam: Camera3D, o: Vector3, sh_c: Vector3, sh_s: Vector2) -> Rect2:
	var pts := []
	for sx in [-0.5, 0.5]:
		for sy in [0.0, 1.0]:
			for sz in [-0.5, 0.5]:
				pts.append(Vector3(o.x * sx, o.y * sy, o.z * sz))
	for sx in [-0.5, 0.5]:
		for sz in [-0.5, 0.5]:
			pts.append(sh_c + Vector3(sh_s.x * sx * 0.62, 0, sh_s.y * sz * 0.62))
	var r := Rect2(cam.unproject_position(pts[0]), Vector2.ZERO)
	for p in pts:
		r = r.expand(cam.unproject_position(p))
	return r


func _run() -> void:
	await process_frame
	await process_frame
	var args := OS.get_cmdline_user_args()
	var out: String = args[0]
	var ids: Array = []
	if args.size() > 1:
		ids = Array(String(args[1]).split(","))
	else:
		for d in DirAccess.get_directories_at("res://assets/kits"):
			if not d.ends_with("_legacy") and FileAccess.file_exists("res://assets/kits/%s/%s_blockout.glb" % [d, d]):
				ids.append(d)
		ids.sort()
	DirAccess.make_dir_recursive_absolute(out)
	for id in ids:
		var vp := SubViewport.new()
		vp.size = Vector2i(W, H)
		vp.transparent_bg = true
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		root.add_child(vp)
		var box := BoxArt.build(vp, id)
		vp.add_child(box)
		var o := BoxArt.outer(id)
		var sh := MeshInstance3D.new()
		var qm := QuadMesh.new()
		var sh_s := Vector2(o.x * 1.75, o.z * 2.1)
		qm.size = sh_s
		qm.orientation = PlaneMesh.FACE_Y
		sh.mesh = qm
		var sm := StandardMaterial3D.new()
		sm.albedo_texture = _shadow_tex()
		sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sh.material_override = sm
		var sh_c := Vector3(o.x * 0.04, -0.02, -o.z * 0.12)
		sh.position = sh_c
		vp.add_child(sh)
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = Vector3(-48, 28, 0)
		sun.light_energy = 0.9
		vp.add_child(sun)
		var env := WorldEnvironment.new()
		env.environment = Environment.new()
		env.environment.background_mode = Environment.BG_CLEAR_COLOR
		env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.environment.ambient_light_color = Color(1, 1, 1)
		env.environment.ambient_light_energy = 0.75
		vp.add_child(env)
		var cam := Camera3D.new()
		cam.fov = 24.0
		vp.add_child(cam)
		# automatic framing: same angle for every box, distance and aim fitted so nothing is cropped
		var aim := Vector3(0, o.y * 0.42, 0)
		var dist := (o.x * 3.35 + o.y * 0.6)
		var dir := DIR.normalized()
		for pass_i in 4:
			cam.position = aim + dir * dist
			cam.look_at(aim, Vector3.UP)
			var r := _bounds(cam, o, sh_c, sh_s)
			dist *= maxf(r.size.x / (W * FILL), r.size.y / (H * FILL))
			var per_px := 2.0 * dist * tan(deg_to_rad(cam.fov) * 0.5) / float(H)
			cam.position = aim + dir * dist
			cam.look_at(aim, Vector3.UP)
			r = _bounds(cam, o, sh_c, sh_s)
			var off := r.get_center() - Vector2(W, H) * 0.5
			aim += cam.global_transform.basis.x * off.x * per_px - cam.global_transform.basis.y * off.y * per_px
		cam.position = aim + dir * dist
		cam.look_at(aim, Vector3.UP)
		for i in 6:
			await RenderingServer.frame_post_draw
		var img := vp.get_texture().get_image()
		# the soft shadow tail of wide boxes can reach the frame: fade the last pixels so it never shows a hard edge
		for y in H:
			for x in W:
				var e := float(mini(mini(x, W - 1 - x), mini(y, H - 1 - y)))
				if e < 20.0:
					var c := img.get_pixel(x, y)
					c.a *= smoothstep(0.0, 20.0, e)
					img.set_pixel(x, y, c)
		img.save_webp("%s/%s.webp" % [out, id], true, QUALITY)
		print("BOX ", id, " outer ", o, " bytes ", FileAccess.get_file_as_bytes("%s/%s.webp" % [out, id]).size())
		vp.queue_free()
		await process_frame
	quit()
