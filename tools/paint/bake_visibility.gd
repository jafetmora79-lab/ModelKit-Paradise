extends SceneTree
## Bakes the per-module visibility maps (v<i>.bin) and the "find" viewpoints (a<i>.bin) of a kit from its real geometry.
## Needs a GPU (not headless):
##   godot --path . --resolution 960x720 -s tools/paint/bake_visibility.gd -- <kit id> <output folder> [exposed]
## Module order = the kit's assembly_order (Chassis -> "Body" first), the order PaintData expects.
## For every module and each of 12 viewpoints the module is rendered alone with a pick shader (every pixel encodes the UV texel
## it shows). With "exposed" it is also rendered inside the complete kit (the other modules as black occluders) and a texel only
## counts when it can be seen from outside the finished model: hidden joints, mating faces and inner surfaces are ignored.
## The output folder is then given to make_paint_data.gd. Never run this on production folders; it writes only to <output folder>.

const N := 262144
const W := 880
const H := 720

var vp: SubViewport
var cam: Camera3D
var decode := 0
var calibrated := false


func _initialize() -> void:
	create_timer(900.0).timeout.connect(func():
		push_error("bake watchdog: giving up")
		quit(1))
	_run()


func _run() -> void:
	await process_frame
	var a := OS.get_cmdline_user_args()
	var id: String = a[0]
	var out: String = a[1]
	var exposed := a.size() > 2 and a[2] == "exposed"
	DirAccess.make_dir_recursive_absolute(out)
	var inp := PaintData.inputs_for(id)
	var mods: Array = inp["modules"]
	var pick := load("res://assets/shaders/paint_pick.gdshader") as Shader
	var occ := Shader.new()
	occ.code = "shader_type spatial;\nrender_mode unshaded, cull_disabled, fog_disabled;\nvoid fragment() { ALBEDO = vec3(0.0); }\n"
	vp = SubViewport.new()
	vp.size = Vector2i(W, H)
	vp.own_world_3d = true
	vp.world_3d = World3D.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	vp.world_3d.environment = env
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(vp)
	cam = Camera3D.new()
	vp.add_child(cam)
	cam.position = Vector3(0, 28, 53)
	cam.look_at(Vector3(0, 17, 8.58))
	cam.fov = 38
	var scene := inp["scene"] as Node3D
	vp.add_child(scene)
	var meshes := {}
	for n in scene.find_children("*", "MeshInstance3D", true, false):
		meshes[String(n.name)] = n
	var module_of := {}
	for m in mods:
		for p in m["parts"]:
			module_of[String(p)] = String(m["name"])
	var pick_mat := ShaderMaterial.new()
	pick_mat.shader = pick
	var occ_mat := ShaderMaterial.new()
	occ_mat.shader = occ
	var whole := AABB()
	var first := true
	for k in meshes:
		var mi := meshes[k] as MeshInstance3D
		var b: AABB = mi.global_transform * mi.get_aabb()
		whole = b if first else whole.merge(b)
		first = false
	await process_frame
	for i in mods.size():
		var name: String = mods[i]["name"]
		scene.transform = Transform3D.IDENTITY          # the previous module's pose must not leak into this module's bounds
		var box := AABB()
		first = true
		for k in mods[i]["parts"]:
			var mi := meshes[k] as MeshInstance3D
			var b: AABB = mi.global_transform * mi.get_aabb()
			box = b if first else box.merge(b)
			first = false
		var vis := PackedByteArray()
		vis.resize(N)
		var ang := FileAccess.open(out + "/a%d.bin" % i, FileAccess.WRITE)
		var expo := PackedByteArray()
		expo.resize(N)
		for j in 12:
			var pose := PaintData.angle_pose(j)
			# 1. the module alone
			for k in meshes:
				var mi := meshes[k] as MeshInstance3D
				mi.visible = module_of[k] == name
				mi.material_override = pick_mat
			_pose(scene, box, pose)
			var look := await _grab()
			if OS.get_environment("PAINT_BAKE_DEBUG") != "" and (j == 0 or j == 7):
				vp.get_texture().get_image().save_png("%s/dbg_%d_%d.png" % [OS.get_environment("PAINT_BAKE_DEBUG"), i, j])
			var views := PackedInt32Array()
			for k in look:
				if k >= 0:
					vis[k] = 1
			for k in range(0, N, 5):
				if vis[k] != 0 and _seen(look, k):
					views.append(k)
			for k in views:
				ang.store_32(k)
			ang.store_32(N)
			# 2. inside the finished kit: only this module's texels are encoded, everything else occludes
			if exposed:
				for k in meshes:
					var mi := meshes[k] as MeshInstance3D
					mi.visible = true
					mi.material_override = pick_mat if module_of[k] == name else occ_mat
				_pose(scene, whole, pose)
				var seen := await _grab()
				for k in seen:
					if k >= 0:
						expo[k] = 1
		ang.close()
		if exposed:
			# both maps are sparse samples (a pixel can cover several texels): a texel counts as exposed when a texel within 3 cells
			# was seen from outside the finished kit
			var grown := PackedByteArray()
			grown.resize(N)
			for k in N:
				if expo[k] != 0:
					var kx := k % 512
					var ky := k / 512
					for dy in range(-3, 4):
						for dx in range(-3, 4):
							var nx := kx + dx
							var ny := ky + dy
							if nx >= 0 and ny >= 0 and nx < 512 and ny < 512:
								grown[ny * 512 + nx] = 1
			expo = grown
		var res := PackedByteArray()
		res.resize(N)
		var count := 0
		for k in N:
			if vis[k] != 0 and (not exposed or expo[k] != 0):
				res[k] = 1
				count += 1
		var f := FileAccess.open(out + "/v%d.bin" % i, FileAccess.WRITE)
		f.store_buffer(res)
		f.close()
		print("module ", name, " eligible texels ", count, " (alone ", vis.count(1), ")")
	quit()


func _seen(_look: PackedInt32Array, _k: int) -> bool:
	return true


func _pose(scene: Node3D, box: AABB, pose: Vector2) -> void:
	var mag := 19.5 / box.size.length()
	var rot := (Basis(Vector3.RIGHT, pose.y) * Basis(Vector3.UP, pose.x)).scaled(Vector3.ONE * mag)
	scene.transform = Transform3D(rot, Vector3(0, 19, 8.58) - rot * box.get_center())


## One pick render, decoded to the list of texel indices that were seen (the colour space is calibrated on the first render).
func _grab() -> PackedInt32Array:
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	var raw := img.get_data()
	var n := W * H
	if not calibrated:
		var best := -1
		for mode in 3:
			var hits := 0
			for i in range(0, n, 7):
				var b := _map(raw[i * 3 + 2], mode)
				if b >= 25 and (absi(b - 40) <= 3 or absi(b - 85) <= 3 or absi(b - 130) <= 3 or absi(b - 175) <= 3):
					hits += 1
			if hits > best:
				best = hits
				decode = mode
		calibrated = true
	var out := PackedInt32Array()
	out.resize(n)
	for i in n:
		var b := _map(raw[i * 3 + 2], decode)
		if b < 25:
			out[i] = -1
			continue
		var t := roundi((b - 40) / 45.0)
		out[i] = (_map(raw[i * 3 + 1], decode) + 256 * ((t >> 1) & 1)) * 512 + _map(raw[i * 3], decode) + 256 * (t & 1)
	return out


func _map(v: int, mode: int) -> int:
	var f := v / 255.0
	match mode:
		1: return clampi(roundi(pow(f, 2.2) * 255.0), 0, 255)
		2: return clampi(roundi(pow(f, 1.0 / 2.2) * 255.0), 0, 255)
	return v
