class_name Workshop
extends Node3D
## The hobby bench: wooden table top, green self-healing cutting mat, back wall, desk lamp and a few tools.
## Props are small untextured GLBs (Props) plus generated textures; works in the Compatibility (web) renderer.

const LAMP_ASSET := "res://assets/room/desk_lamp.glb"

var room: HobbyRoom
var fill_light: OmniLight3D
var lamp_spot: SpotLight3D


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


## Light grey matte laminate for the workbench top (fine speckle, very faint brushed lines); 256 px tile, repeats every 24 cm.
static func laminate_texture() -> ImageTexture:
	var w := 256
	var img := Image.create(w, w, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 33
	var base := Color(0.40, 0.41, 0.42)
	for y in w:
		var line := 1.0 + (rng.randf() - 0.5) * 0.02
		for x in w:
			var k := line + (rng.randf() - 0.5) * 0.035
			img.set_pixel(x, y, Color(base.r * k, base.g * k, base.b * k))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## The hobby room's desktop: satin white laminate with a very faint grain.
static func satin_texture() -> ImageTexture:
	var w := 256
	var img := Image.create(w, w, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 41
	for y in w:
		var line := 1.0 + (rng.randf() - 0.5) * 0.012
		for x in w:
			var k := line + (rng.randf() - 0.5) * 0.018
			img.set_pixel(x, y, Color(0.74 * k, 0.75 * k, 0.765 * k))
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


## The professional hobby cutting mat: muted green rubber, 1 cm grid with 5 and 10 cm emphasis, white border with a 45-degree
## corner, angle guides (protractor arcs and 15 degree rays from the lower-left corner), fine rubber speckle. 20 px per cm.
static func mat_texture_pro(size: Vector2) -> ImageTexture:
	var ppc := 20
	var w := int(size.x * ppc)
	var h := int(size.y * ppc)
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	var base := Color(0.17, 0.33, 0.27)
	img.fill(base)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for _i in int(w * h / 90.0):                       # rubber speckle: tiny lighter and darker flecks
		var x := rng.randi_range(0, w - 1)
		var y := rng.randi_range(0, h - 1)
		var k := rng.randf_range(0.88, 1.12)
		img.set_pixel(x, y, Color(base.r * k, base.g * k, base.b * k))
	var fine := Color(0.27, 0.45, 0.38)
	var mid := Color(0.50, 0.68, 0.60)
	var bold := Color(0.86, 0.93, 0.88)
	for i in range(0, int(size.x) + 1):                # vertical lines (x), every cm
		var px := mini(i * ppc, w - 1)
		var col := bold if i % 10 == 0 else (mid if i % 5 == 0 else fine)
		var tw := 2 if i % 10 == 0 else 1
		img.fill_rect(Rect2i(px, 0, tw, h), col)
		for q in 1:                                    # half-cm ticks between cm lines
			img.fill_rect(Rect2i(px + ppc / 2, 0, 1, h), Color(0.2, 0.38, 0.31))
	for j in range(0, int(size.y) + 1):
		var py := mini(j * ppc, h - 1)
		var col2 := bold if j % 10 == 0 else (mid if j % 5 == 0 else fine)
		var th := 2 if j % 10 == 0 else 1
		img.fill_rect(Rect2i(0, py, w, th), col2)
		img.fill_rect(Rect2i(0, py + ppc / 2, w, 1), Color(0.2, 0.38, 0.31))
	# angle guides from the lower-left corner (image y grows downwards): rays every 15 degrees and arcs at 6, 10, 14 cm
	var o := Vector2(0, h - 1)
	for a in range(15, 90, 15):
		var dir := Vector2(cos(deg_to_rad(a)), -sin(deg_to_rad(a)))
		var len := minf(size.x, size.y) * ppc * 0.6
		var step := 0
		while step < len:
			var pnt := o + dir * step
			if pnt.x >= 0 and pnt.y >= 0 and pnt.x < w - 1 and pnt.y < h - 1:
				var ix := int(pnt.x)
				var iy := int(pnt.y)
				img.fill_rect(Rect2i(ix, iy, 2, 2), Color(0.95, 0.85, 0.45) if a == 45 else Color(0.78, 0.88, 0.8))
			step += 2
	for rad in [10, 20, 30]:
		var rpx: int = rad * ppc
		for a2 in range(0, 900):                       # 0.1 degree steps over 90 degrees
			var ang := deg_to_rad(a2 * 0.1)
			var pnt2: Vector2 = Vector2(cos(ang), -sin(ang)) * float(rpx) + o
			if pnt2.x >= 0 and pnt2.y >= 0 and pnt2.x < w - 1 and pnt2.y < h - 1:
				img.fill_rect(Rect2i(int(pnt2.x), int(pnt2.y), 2, 2), Color(0.78, 0.88, 0.8))
	# border: white frame 0.6 cm from the edge, thick corner marks, and a 45 degree chamfer mark in the top-right corner
	var inset := int(0.6 * ppc)
	var bw := 3
	var white := Color(0.94, 0.96, 0.92)
	img.fill_rect(Rect2i(inset, inset, w - inset * 2, bw), white)
	img.fill_rect(Rect2i(inset, h - inset - bw, w - inset * 2, bw), white)
	img.fill_rect(Rect2i(inset, inset, bw, h - inset * 2), white)
	img.fill_rect(Rect2i(w - inset - bw, inset, bw, h - inset * 2), white)
	for c in [Vector2i(inset, inset), Vector2i(w - inset, inset), Vector2i(inset, h - inset), Vector2i(w - inset, h - inset)]:
		img.fill_rect(Rect2i(c.x - 6, c.y - 6, 12, 12), Color(0.95, 0.85, 0.45))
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
func build(mat_rect: Rect2, spare_nippers := true, desk := Rect2()) -> void:
	name = "Workshop"
	await FrameBudget.breathe()
	var c := mat_rect.get_center()
	await FrameBudget.breathe()
	# cutting mat (slightly raised, with a darker edge)
	var mm := std(Color.WHITE, 0.82)
	await FrameBudget.breathe()
	if desk != Rect2():
		mm.albedo_texture = mat_texture_pro(mat_rect.size * Workbench.KIT_SCALE)       # drawn in real cm, so the grid stays true
	else:
		mm.albedo_texture = mat_texture()
		mm.uv1_scale = Vector3(mat_rect.size.x / 16.0, mat_rect.size.y / 16.0, 1)
	mm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	await FrameBudget.breathe()
	var slab := MeshInstance3D.new()
	await FrameBudget.breathe()
	slab.mesh = Props.stretched_mat(mat_rect.size.x + 1.0, mat_rect.size.y + 1.0)
	await FrameBudget.breathe()
	slab.position = Vector3(c.x, 0.0, c.y)
	await FrameBudget.breathe()
	add_child(slab)
	await FrameBudget.breathe()
	var mat_top := MeshInstance3D.new()
	await FrameBudget.breathe()
	var pm := PlaneMesh.new()
	await FrameBudget.breathe()
	pm.size = mat_rect.size
	await FrameBudget.breathe()
	mat_top.mesh = pm
	await FrameBudget.breathe()
	mat_top.material_override = mm
	await FrameBudget.breathe()
	# Keep grid above the actual rubber surface. Only the slab casts.
	mat_top.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	await FrameBudget.breathe()
	mat_top.position = Vector3(c.x, maxf(0.045, slab.get_aabb().end.y + 0.005), c.y)
	await FrameBudget.breathe()
	add_child(mat_top)
	await FrameBudget.breathe()
	_rulers(mat_rect)
	await FrameBudget.breathe()
	# back wall with a pegboard feel
	var around := desk if desk.size != Vector2.ZERO else mat_rect      # keep scenery outside the usable desk
	await FrameBudget.breathe()
	var wall_z := around.end.y + 14.0 if desk == Rect2() else HobbyRoom.Z1 / Workbench.KIT_SCALE - 1.0
	await FrameBudget.breathe()
	if desk == Rect2():
		_box(Vector3(260, 70, 0.5), Vector3(c.x, 35, wall_z), std(Color(0.30, 0.34, 0.38), 0.95))
		_box(Vector3(260, 1.0, 1.2), Vector3(c.x, 17, wall_z - 0.5), std(Color(0.35, 0.24, 0.14), 0.7))   # shelf
	var jar_cols := [Color(0.85, 0.2, 0.15), Color(0.2, 0.45, 0.85), Color(0.95, 0.75, 0.15), Color(0.9, 0.9, 0.9), Color(0.2, 0.2, 0.22)]
	await FrameBudget.breathe()
	for i in range(jar_cols.size() if desk == Rect2() else 0):
		var x: float = c.x - 14.0 + i * 3.2
		_cyl(1.0, 2.2, Vector3(x, 18.6, wall_z - 0.6), std(Color(0.85, 0.85, 0.88), 0.3, 0.2))
		_cyl(1.02, 1.1, Vector3(x, 19.3, wall_z - 0.6), std(jar_cols[i], 0.5))
	# props on the bench, off to the front-right of the mat
	var px := (mat_rect.end.x + 18.0) if desk != Rect2() else (around.end.x + 5.0)         # workflow: tools sit beside the mat, on the desk
	await FrameBudget.breathe()
	var pz := mat_rect.position.y + 4.0
	await FrameBudget.breathe()
	if desk != Rect2():                # behind the mat: the sides hold the box and the tray
		px = -52.0 / Workbench.KIT_SCALE
		pz = 42.0 / Workbench.KIT_SCALE - 7.0
	Props.spawn(self, "toolroll", Vector3(px + 0.5, 0.0, pz + 7.0), 6.0)
	await FrameBudget.breathe()
	if spare_nippers:                  # the physical bench has its own working pair
		Props.spawn(self, "nippers", Vector3(px, 0.02, pz + 2.0), 12.0)
	blob_shadow(self, Vector3(px + 0.5, 0.01, pz + 7.0), Vector2(12, 5))
	await FrameBudget.breathe()
	if spare_nippers:
		blob_shadow(self, Vector3(px - 1.0, 0.01, pz + 2.0), Vector2(7, 2.6))
	blob_shadow(self, Vector3(px + 6.0, 0.02, pz + 1.0), Vector2(4.4, 4.4))
	await FrameBudget.breathe()
	_cyl(1.6, 0.6, Vector3(px + 6.0, 0.3, pz + 1.0), std(Color(0.75, 0.72, 0.2), 0.5))                            # glue tin
	await FrameBudget.breathe()
	# desk lamp
	var lamp_at := Vector3(40.0, 0.0, 46.0) / Workbench.KIT_SCALE if desk != Rect2() else Vector3(around.end.x + 4.0, 0.0, c.y + 14.0)   # back corner
	await FrameBudget.breathe()
	var lamp_asset := desk != Rect2() and ResourceLoader.exists(LAMP_ASSET)
	await FrameBudget.breathe()
	var lamp_node: Node3D
	await FrameBudget.breathe()
	if lamp_asset:
		lamp_node = (load(LAMP_ASSET) as PackedScene).instantiate() as Node3D
		lamp_node.scale = Vector3.ONE / Workbench.KIT_SCALE
		add_child(lamp_node)
		lamp_node.position = lamp_at
	else:
		lamp_node = Props.spawn(self, "lamp", lamp_at)
	set_meta("lamp_at", lamp_at)
	await FrameBudget.breathe()
	_solids(lamp_node, wall_z, c.x)
	await FrameBudget.breathe()
	blob_shadow(self, lamp_at + Vector3(0, 0.01, 0), Vector2(14, 12) / Workbench.KIT_SCALE if lamp_asset else Vector2(5.5, 5.5))
	await FrameBudget.breathe()
	if desk != Rect2():
		_stream_gear()
	var fill := OmniLight3D.new()
	await FrameBudget.breathe()
	fill.position = Vector3(c.x - mat_rect.size.x / 2.0, 20.0, c.y - 8.0)
	await FrameBudget.breathe()
	fill.light_color = Color(0.95, 0.97, 1.0)
	await FrameBudget.breathe()
	fill.light_energy = 0.18
	await FrameBudget.breathe()
	fill_light = fill
	await FrameBudget.breathe()
	fill.omni_range = 110.0
	await FrameBudget.breathe()
	add_child(fill)
	await FrameBudget.breathe()
	# the desk lamp itself: a warm spot with real soft shadows (the sun casts none)
	var spot := SpotLight3D.new()
	await FrameBudget.breathe()
	var head := lamp_node.find_child("LightPoint", true, false) as Node3D      # under the model's own lamp head
	await FrameBudget.breathe()
	spot.position = lamp_node.position + head.global_position - lamp_node.global_position if head != null else lamp_at + Vector3(-5.0, 20.0, 0)
	await FrameBudget.breathe()
	spot.look_at_from_position(spot.position, Vector3(c.x - 4.0, 0.0, c.y), Vector3.UP)
	await FrameBudget.breathe()
	spot.light_color = Color(1.0, 0.99, 0.96)          # neutral white task light: plastic colours stay accurate
	await FrameBudget.breathe()
	spot.light_energy = 0.55
	await FrameBudget.breathe()
	spot.spot_range = 90.0
	await FrameBudget.breathe()
	spot.spot_angle = 52.0
	await FrameBudget.breathe()
	spot.spot_attenuation = 0.8
	await FrameBudget.breathe()
	spot.shadow_enabled = true
	await FrameBudget.breathe()
	Graphics.tune_spot(spot, 2.0, 0.35)          # soft penumbra that widens with distance where the renderer has it, small bias
	await FrameBudget.breathe()
	Graphics.listen(_retune_lamp)
	await FrameBudget.breathe()
	add_child(spot)
	await FrameBudget.breathe()
	lamp_spot = spot
	await FrameBudget.breathe()
	ContactShadow.light_at = spot.position
	await FrameBudget.breathe()
	if desk != Rect2():
		room = HobbyRoom.new()
		add_child(room)
		await room.build()
		room.scale = Vector3.ONE / Workbench.KIT_SCALE


var _rec_mat: StandardMaterial3D
var _led_mat: StandardMaterial3D
var _rec_tw: Tween


## HobbyLive's tripod, camera and LED light (a Blender placeholder): in the back-right corner of the desk, outside the mat, aimed at the work.
func _stream_gear() -> void:
	var path := "res://assets/props/stream_gear.glb"
	if not ResourceLoader.exists(path):
		return
	var at := Vector3(100.0, 0.0, 36.0) / Workbench.KIT_SCALE
	var yaw := atan2(100.0, 52.0)                 # the lens faces -z; turn it toward the middle of the mat
	var g := (load(path) as PackedScene).instantiate() as Node3D
	g.name = "StreamGear"
	g.scale = Vector3.ONE / Workbench.KIT_SCALE
	g.position = at
	g.rotation.y = yaw
	add_child(g)
	var rec := g.find_child("RecLight", true, false) as MeshInstance3D
	var led := g.find_child("LedPanel", true, false) as MeshInstance3D
	if rec != null and rec.get_active_material(0) is StandardMaterial3D:
		_rec_mat = (rec.get_active_material(0) as StandardMaterial3D).duplicate()
		rec.material_override = _rec_mat
	if led != null and led.get_active_material(0) is StandardMaterial3D:
		_led_mat = (led.get_active_material(0) as StandardMaterial3D).duplicate()
		led.material_override = _led_mat
	# solid boxes on the bench's collision layer so nothing is pushed through the gear
	var body := StaticBody3D.new()
	body.name = "StreamGearSolids"
	body.collision_layer = PhysObj.LAYER_FLOOR
	body.collision_mask = 0
	body.position = at
	body.rotation.y = yaw
	add_child(body)
	for b in [[Vector3(0, 13.0, 0), Vector3(17, 26, 17)], [Vector3(17, 9.0, 0), Vector3(10, 18, 8)]]:
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = (b[1] as Vector3) / Workbench.KIT_SCALE
		cs.shape = sh
		cs.position = (b[0] as Vector3) / Workbench.KIT_SCALE
		body.add_child(cs)
	set_streaming(false)


## Red REC light blinks and the LED panel brightens while a stream is running.
func set_streaming(on: bool) -> void:
	if _rec_tw != null and _rec_tw.is_valid():
		_rec_tw.kill()
	if _rec_mat != null:
		_rec_mat.emission_enabled = on
		_rec_mat.emission = Color(1.0, 0.05, 0.05)
		_rec_mat.emission_energy_multiplier = 3.0 if on else 0.0
		if on:
			_rec_tw = create_tween().set_loops()
			_rec_tw.tween_property(_rec_mat, "emission_energy_multiplier", 0.4, 0.55)
			_rec_tw.tween_property(_rec_mat, "emission_energy_multiplier", 3.0, 0.55)
	if _led_mat != null:
		_led_mat.emission_enabled = true
		_led_mat.emission = Color(0.9, 0.96, 1.0)
		_led_mat.emission_energy_multiplier = 1.6 if on else 0.15


func _retune_lamp() -> void:
	if is_instance_valid(lamp_spot):
		Graphics.tune_spot(lamp_spot, 2.0, 0.35)


## Simple solid boxes for the lamp, tool roll, back wall and shelf, on the bench's collision layer (held pieces are checked against them).
func _solids(lamp: Node3D, wall_z: float, cx: float) -> void:
	var body := StaticBody3D.new()
	body.name = "Solids"
	body.collision_layer = PhysObj.LAYER_FLOOR
	body.collision_mask = 0
	add_child(body)
	var boxes: Array = [[Vector3(cx, 35, wall_z), Vector3(260, 70, 0.5)], [Vector3(cx, 17, wall_z - 0.5), Vector3(260, 1.0, 1.2)]]
	var bb := AABB()
	var first := true
	for mi in lamp.find_children("*", "MeshInstance3D", true, false):
		var a: AABB = (mi as MeshInstance3D).global_transform * (mi as MeshInstance3D).get_aabb()
		bb = a if first else bb.merge(a)
		first = false
	if lamp.find_child("LightPoint", true, false) != null:      # the articulated lamp: one box per part, so the space under the arm stays free
		for mi in lamp.find_children("*", "MeshInstance3D", true, false):
			var a: AABB = (mi as MeshInstance3D).global_transform * (mi as MeshInstance3D).get_aabb()
			boxes.append([a.get_center(), a.size])
	elif not first:
		var h := bb.size.y
		var cen := bb.get_center()
		# base slab, upright post and the head: three boxes instead of one that would wall off the space under the arm
		boxes.append([Vector3(cen.x, bb.position.y + h * 0.08, cen.z), Vector3(bb.size.x * 0.7, h * 0.16, bb.size.z * 0.7)])
		boxes.append([Vector3(bb.position.x + bb.size.x * 0.5, bb.position.y + h * 0.5, cen.z), Vector3(maxf(bb.size.x * 0.2, 1.0), h, maxf(bb.size.z * 0.2, 1.0))])
		boxes.append([Vector3(cen.x, bb.position.y + h * 0.88, cen.z), Vector3(bb.size.x, h * 0.24, bb.size.z * 0.8)])
	for b in boxes:
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = b[1]
		cs.shape = sh
		cs.position = b[0] - global_position
		body.add_child(cs)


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
		mm.uv1_scale = Vector3((len - 1.0) * Workbench.KIT_SCALE / 32.0, 1, 1)        # a tick every cm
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
