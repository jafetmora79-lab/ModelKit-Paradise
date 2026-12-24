class_name BoxScene
extends Node3D
## The kit box on the bench: a lidded cardboard box, the instruction booklet, and one sealed plastic bag per bag in the kit.
## Procedural geometry only (reusable for every kit). Clicking is routed by Workflow through StaticBody3Ds on physics layer 4
## that carry meta "act": "lid" | "booklet" | "bag" (+ "bag": index).

signal lid_opened
signal booklet_removed
signal bag_removed(i: int)
signal bag_opened(i: int)
signal runner_taken(i: int, runner: String)
signal bag_changed

const LAYER := 4
const BOX_W := 16.0
const BOX_D := 11.0
const BOX_H := 5.0
const STD_W := 17.8               # every kit's box has this footprint (40 x 28 cm): bigger kits get taller, never wider
const STD_D := 12.4
const BAG_EDGE := 0.38          # loose film beside the runners
const CARRY_Y := 7.0
const WALL := 0.2                 # cardboard thickness
const CLEAR := 0.08               # play between the two pieces, each side
const STACK_STEP := 1.6          # bags squash into each other a little where they lie on top of one another

var box_w := BOX_W                # this kit's box: big enough for its runners at full size
var box_h := BOX_H
var box_d := BOX_D
var _bag_t: Array[float] = []     # per bag: thickness of the runner stack inside
var _base_parts: Array[MeshInstance3D] = []     # floor, front, back, left, right
var _lid_parts: Array[MeshInstance3D] = []      # top, front, back, left, right
var lid_yaw := 0.0                              # which way round the cover was put on (0 or PI)
const LID_REST := Vector3(0, 0, 0)

var title := "KIT"
var bags_def: Array = []
var kit_id := ""
var _bag_half: Array[float] = []
var _runner_z: Array = []        # per bag: resting length position of each runner
var _drapes: BagDrape
var lid_open := false
var booklet_taken := false
var bag_state: Array = []        # "box" | "table" | "torn" | "open" (emptied) | "gone" (thrown away)
var bag_out: Array = []          # per bag: letters-order indices of the runners already slid out
var table_pos := Vector3(-16, 0.12, 3.0)      # where the booklet lies after it is taken out
var lid_final := Vector3(18, 0, 2)            # relative to the box
var bag_slots: Array[Vector3] = []            # world positions on the bench
var _lid: Node3D
var _prints: Dictionary = {}      # face name -> MeshInstance3D of the sleeve's printed faces
var _bag_w: Array[float] = []
var _bag_proxies: Array = []      # per bag: Array of Node3D runner copies inside the bag
var _proxy_parts: Array = []      # [[copy, part key]] so the copies can follow the chosen finish
var _booklet: Node3D
var _book_slab: MeshInstance3D
var _book_face: MeshInstance3D
var _bags: Array[Node3D] = []
var _sfx: AudioStreamPlayer
var _sounds: Dictionary = {}
var _hint: Label3D


func build(k_title: String, bags: Array) -> void:
	title = k_title
	bags_def = bags
	for i in bags.size():
		bag_state.append("box")
		bag_out.append([])
		bag_slots.append(Vector3(-36 + i * 6.2, 0.4, 2.0) - position + position)
	var card_in := RetailPackage.card_material(Color(0.60, 0.44, 0.27))
	var wall := 0.22
	# lower container (Blender prop) plus one divider rib between neighbouring bags
	var card_floor := RetailPackage.card_material(Color(0.50, 0.36, 0.21))
	for i in 5:
		_base_parts.append(_slab(self, card_floor if i == 0 else card_in, Vector3.ZERO, Vector3.ONE))
	# outer art box: a printed sleeve around the inner box (the two together are the closed kit). "lid" is its
	# name in clicks and save data.
	_lid = Node3D.new()
	_lid.name = "Sleeve"
	add_child(_lid)
	var card_lid := _std(Color(0.92, 0.91, 0.87), 0.8)
	for i in 5:
		_lid_parts.append(_slab(_lid, card_lid, Vector3.ZERO, Vector3.ONE))
	for face in ["top", "front", "back", "left", "right"]:
		var mi := MeshInstance3D.new()
		mi.name = "print_" + face
		mi.material_override = _std(Color(0.07, 0.09, 0.16), 0.6)
		_lid.add_child(mi)
		_prints[face] = mi
	_add_click(_lid, Vector3.ZERO, Vector3.ONE, {"act": "lid"})
	_shape_shells()
	# booklet lying on the bags
	_booklet = Node3D.new()
	_booklet.name = "Booklet"
	_booklet.position = Vector3(0, 3.1, 0)
	add_child(_booklet)
	_book_slab = _slab(_booklet, _std(Color(0.97, 0.95, 0.89), 0.8), Vector3(0, 0, 0), Vector3(7.4, 0.22, 10.0))
	_book_face = MeshInstance3D.new()          # the printed front cover, set in set_art
	var plane := PlaneMesh.new()
	plane.size = Vector2(7.4, 10.0)
	_book_face.mesh = plane
	_book_face.position = Vector3(0, 0.115, 0)
	_book_face.rotation.y = PI
	var face_mat := _std(Color(0.06, 0.08, 0.14), 0.7)
	_book_face.material_override = face_mat
	_booklet.add_child(_book_face)
	_add_click(_booklet, Vector3(0, 0, 0), Vector3(7.4, 0.6, 10.0), {"act": "booklet"})
	# one sealed poly bag (BagPack) per bag of runners
	var n := bags.size()
	for i in n:
		var bag := Node3D.new()
		bag.name = "Bag_%d" % i
		var x := -BOX_W / 2 + 0.6 + (BOX_W - 1.2) * (i + 0.5) / n
		bag.position = Vector3(x, 1.0, 0)
		add_child(bag)
		_bags.append(bag)
		bag.rotation.y = PI               # the mouth faces the player
		var w := (BOX_W - 1.6) / n - 0.3
		_bag_w.append(w)
		var tag := _text("%s - %s" % [bags[i]["name"], " ".join(bags[i]["runners"])], Vector3(0, 0.7, -4.45), 0.006, Color(0.05, 0.07, 0.12))
		tag.rotation_degrees = Vector3(-90, 0, 0)
		tag.name = "Tag"
		bag.add_child(tag)
		_add_click(bag, Vector3.ZERO, Vector3(w, 1.3, 9.4), {"act": "bag", "bag": i})
	_hint = Label3D.new()
	_hint.pixel_size = 0.02
	_hint.font_size = 40
	_hint.outline_size = 14
	_hint.modulate = Color(1.0, 0.85, 0.3)
	_hint.no_depth_test = true
	_hint.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_hint.visible = false
	add_child(_hint)
	_sfx = AudioStreamPlayer.new()
	_sfx.volume_db = -3.0
	_sfx.bus = "SFX"
	add_child(_sfx)
	_sounds = {"box": _noise(0.18, 140.0, 0.05, 0.6), "open": _noise(0.18, 140.0, 0.05, 0.6), "rustle": _noise(0.35, 0.0, 0.0, 0.5), "tear": _tear(),
		"crinkle": _crackle(0.22, 90, 3), "crinkle2": _crackle(0.16, 60, 11), "rip": _crackle(0.10, 130, 21)}


func _std(c: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m


func _slab(parent: Node3D, mat: Material, pos: Vector3, size: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _text(t: String, pos: Vector3, px: float, col: Color) -> Label3D:
	var l := Label3D.new()
	l.text = t
	l.pixel_size = px
	l.font_size = 64
	l.modulate = col
	l.position = pos
	l.shaded = false
	return l


func _add_click(parent: Node3D, center: Vector3, size: Vector3, meta: Dictionary) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = LAYER
	body.collision_mask = 0
	for k in meta:
		body.set_meta(k, meta[k])
	var sh := CollisionShape3D.new()
	var bx := BoxShape3D.new()
	bx.size = size
	sh.shape = bx
	sh.position = center
	body.add_child(sh)
	parent.add_child(body)


func _set_clickable(node: Node, on: bool) -> void:
	for c in node.get_children():
		if c is StaticBody3D:
			for s in c.get_children():
				if s is CollisionShape3D:
					(s as CollisionShape3D).disabled = not on


# ----------------------------------------------------------------------------- actions

## Which clickable thing is the player meant to use next? (Workflow tells us, we show a floating hint above it.)
func show_hint(text: String, at: Vector3) -> void:
	_hint.visible = text != ""
	_hint.text = text
	_hint.global_position = at


func bag_node(i: int) -> Node3D:
	return _bags[i]


func bag_width(i: int) -> float:
	return _bag_w[i]


func bag_half(i: int) -> float:
	return _bag_half[i]


## Collision drape of bag i over its runners (used offline by tools/bake_bags.gd, and as a fallback here).
func drape_bag(i: int) -> Dictionary:
	var meshes: Array = []
	for proxy in _bag_proxies[i]:
		_collect(proxy as Node3D, (proxy as Node3D).transform, meshes)
	return BagDrape.compute(meshes, _bag_w[i], _bag_half[i], 11 + i * 5 + hash(kit_id) % 97)


func _collect(n: Node3D, xf: Transform3D, out: Array) -> void:
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		out.append([(n as MeshInstance3D).mesh, xf])
	for c in n.get_children():
		if c is Node3D:
			_collect(c as Node3D, xf * (c as Node3D).transform, out)


var _shells_pending := 0


func _make_shell(i: int) -> void:
	_shells_pending += 1
	var d: Dictionary = {}
	if _drapes != null and i < _drapes.bags.size():
		d = _drapes.bags[i]
	# a stale bake (runners changed since) is ignored rather than used
	if d.is_empty() or not d.has("s") or absf(float(d["w"]) - _bag_w[i]) > 0.05 or absf(float(d["h"]) - _bag_half[i]) > 0.05:
		# same result as drape_bag(), with the triangles read here and the arithmetic on a worker thread
		var meshes: Array = []
		for proxy in _bag_proxies[i]:
			_collect(proxy as Node3D, (proxy as Node3D).transform, meshes)
		for m in meshes:
			m[0] = (m[0] as Mesh).get_faces()
		var w: float = _bag_w[i]
		var h: float = _bag_half[i]
		var seed_ := 11 + i * 5 + hash(kit_id) % 97
		d = await FrameBudget.offload(func(): return BagDrape.compute(meshes, w, h, seed_))
	var shell := BagPack.new()
	shell.name = "Shell"
	await shell.setup(d, 11 + i)
	_bags[i].add_child(shell)
	var tag := _bags[i].get_node_or_null("Tag") as Label3D
	if tag:
		tag.position = Vector3(0, 0.6, -_bag_half[i] + 0.22)
	_shells_pending -= 1


func pack(i: int) -> BagPack:
	return _bags[i].get_node("Shell") as BagPack


func runner_proxy(i: int, j: int) -> Node3D:
	return _bag_proxies[i][j]


## The runner of a torn bag under a bag-local point (the nearest one still inside), or -1.
func runner_at(i: int, local: Vector3) -> int:
	for j in range((_bag_proxies[i] as Array).size() - 1, -1, -1):
		if not (bag_out[i] as Array).has(j):
			return j
	return -1


## The strip is off: the bag is open, its runners still inside.
func finish_tear(i: int) -> void:
	if bag_state[i] != "table":
		return
	bag_state[i] = "torn"
	var p := pack(i)
	_set_clickable(_bags[i], false)
	var tw := create_tween()
	tw.tween_method(func(v: float): p.grab = v; p.stretch = 0.0; p.tear = 1.0; p.refresh(), p.grab, 0.0, 0.25)
	bag_changed.emit()


## The player let go before the strip was off: the plastic springs back, the torn part stays torn.
func relax(i: int) -> void:
	var p := pack(i)
	var g := p.grab
	var st := p.stretch
	var tw := create_tween()
	tw.tween_method(func(v: float): p.grab = g * v; p.stretch = st * v; p.refresh(), 1.0, 0.0, 0.2)
	bag_changed.emit()


func take_runner(i: int, j: int, animate: bool) -> void:
	if (bag_out[i] as Array).has(j):
		return
	bag_out[i].append(j)
	var proxy := runner_proxy(i, j)
	var rn := String(proxy.name).trim_prefix("Runner_")
	if animate:
		_play("rustle")
		var tw := create_tween()
		tw.tween_property(proxy, "position:z", proxy.position.z + 2.0, 0.2)
		tw.tween_callback(func(): proxy.visible = false)
	else:
		proxy.visible = false
	runner_taken.emit(i, rn)
	if (bag_out[i] as Array).size() >= (_bag_proxies[i] as Array).size():
		_empty(i, animate)
	else:
		bag_changed.emit()


func _empty(i: int, animate: bool) -> void:
	bag_state[i] = "open"
	var p := pack(i)
	p.tear = 1.0
	p.grab = 0.0
	p.stretch = 0.0
	var tag := _bags[i].get_node_or_null("Tag") as Label3D
	if tag:
		tag.visible = false
	if animate:
		var tw := create_tween()
		tw.tween_method(func(v: float): p.emptied = v; p.refresh(), 0.0, 1.0, 0.45)
		tw.tween_interval(0.3)
		tw.tween_callback(func(): bag_opened.emit(i))
	else:
		p.emptied = 1.0
		p.refresh()
		bag_opened.emit(i)


func discard(i: int, animate: bool) -> void:
	if bag_state[i] != "open":
		return
	bag_state[i] = "gone"
	var bag := _bags[i]
	if animate:
		_play("rustle")
		var tw := create_tween()
		tw.tween_property(bag, "scale", Vector3.ONE * 0.08, 0.3).set_ease(Tween.EASE_IN)
		tw.parallel().tween_property(bag, "position:y", bag.position.y + 3.0, 0.3)
		tw.tween_callback(func(): bag.visible = false)
	else:
		bag.visible = false
	bag_changed.emit()


func play_crinkle() -> void:
	_play("crinkle" if randf() < 0.5 else "crinkle2")


func play_rip() -> void:
	_play("rip")


func act(meta: Dictionary) -> void:
	match String(meta.get("act", "")):
		"lid":
			open_lid(true)
		"booklet":
			take_booklet(true)
		"bag":
			var i := int(meta["bag"])
			match bag_state[i]:
				"box":
					remove_bag(i, true)
				"table":
					pass               # tearing is a drag (Workbench), never a click


func open_lid(animate: bool) -> void:
	if lid_open:
		return
	lid_open = true
	_set_clickable(_lid, false)
	var rest := lid_final + Vector3(0, 0.2, 0)
	if animate:
		_play("open")
		var tw := create_tween()
		# the sleeve slides off along the inner box, then is set aside
		tw.tween_property(_lid, "position:x", BOX_W + 0.8, 0.8).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tw.tween_property(_lid, "position", rest, 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_callback(func(): _play("box"))
		tw.tween_callback(func(): lid_opened.emit())
	else:
		_lid.position = rest
		lid_opened.emit()


func take_booklet(animate: bool) -> void:
	if booklet_taken or not lid_open:
		return
	booklet_taken = true
	var dest := to_local(table_pos)
	if animate:
		_play("rustle")
		var tw := create_tween()
		tw.tween_property(_booklet, "position", Vector3(_booklet.position.x, 7.0, _booklet.position.z), 0.3)
		tw.tween_property(_booklet, "position", dest + Vector3(0, 0.12, 0), 0.4).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_callback(func(): booklet_taken_done())
	else:
		_booklet.position = dest + Vector3(0, 0.12, 0)
		booklet_taken_done()


func booklet_taken_done() -> void:
	booklet_removed.emit()


func booklet_world_pos() -> Vector3:
	return _booklet.global_position


func remove_bag(i: int, animate: bool) -> void:
	if not lid_open or bag_state[i] != "box":
		return
	bag_state[i] = "table"
	var dest := to_local(bag_slots[i])
	var bag := _bags[i]
	if animate:
		_play("rustle")
		var tw := create_tween()
		tw.tween_property(bag, "position:y", 5.5, 0.25)
		tw.tween_property(bag, "position", dest, 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_callback(func(): bag_removed.emit(i))
	else:
		bag.position = dest
		bag_removed.emit(i)


func tear_bag(i: int, animate: bool) -> void:
	if bag_state[i] == "table":
		_auto_tear(i, animate)


## Tear and empty a bag without the mouse (tests).
func _auto_tear(i: int, animate: bool) -> void:
	var p := pack(i)
	_set_clickable(_bags[i], false)
	bag_state[i] = "torn"
	if not animate:
		p.tear = 1.0
		for j in (_bag_proxies[i] as Array).size():
			take_runner(i, j, false)
		return
	_play("tear")
	var tw := create_tween()
	tw.tween_method(func(v: float): p.tear = v; p.refresh(), 0.0, 1.0, 0.5)
	for j in (_bag_proxies[i] as Array).size():
		tw.tween_callback(take_runner.bind(i, j, true))
		tw.tween_interval(0.25)


## Generated box artwork from the real model; `meta` from KitPlan.meta().
func set_art(kit: Kit, meta: Dictionary) -> void:          # after fill_bags: the box has its real size by then
	var models: Array = []
	for k in kit.parts:
		if kit.targets.has(k):
			models.append({"mesh": (kit.parts[k] as MeshInstance3D).mesh, "xf": kit.targets[k], "mat": kit.get("_albedo_mat")})
	var art := RetailPackage.make_art(self, models, meta, KitDefs.selected, Vector3(lid_size().x, box_h, lid_size().z))
	var cover := _book_face.material_override as StandardMaterial3D
	cover.albedo_texture = RetailPackage.make_manual_cover(self, meta, KitDefs.selected)
	cover.albedo_color = Color.WHITE
	cover.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var by_face := {"top": art["cover"], "front": art["side"], "back": art["side"], "left": art["end"], "right": art["end"]}
	for face in by_face:
		var m := (_prints[face] as MeshInstance3D).material_override as StandardMaterial3D
		m.albedo_texture = by_face[face]
		m.albedo_color = Color(0.92, 0.92, 0.92)
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		m.roughness = 0.5
		m.emission_enabled = true
		m.emission_texture = by_face[face]
		m.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
		m.emission = Color.WHITE
		m.emission_energy_multiplier = 0.12


## The booklet on the bench wears page 1 of the printed booklet, in that page's proportions (null keeps the classic cover).
func set_booklet_cover(tex: Texture2D) -> void:
	if tex == null:
		return
	(_book_face.material_override as StandardMaterial3D).albedo_texture = tex
	var k := 7.4 * tex.get_height() / tex.get_width() / 10.0
	_book_face.scale.z = k
	_book_slab.scale.z = k


## Puts scaled copies of the real moulded runners inside their bags (visible through the plastic).
func fill_bags(kit: Kit) -> void:
	_bag_proxies.clear()
	_proxy_parts.clear()
	_bag_half.clear()
	_bag_t.clear()
	_runner_z.clear()
	var baked := "res://assets/bags/%s.res" % (kit_id + "_legacy" if bool(kit.def.get("legacy", false)) else kit_id)
	_drapes = (await FrameBudget.load_async(baked)) as BagDrape if ResourceLoader.exists(baked) else null
	_shells_pending = 0
	for i in bags_def.size():
		await FrameBudget.breathe()
		FrameBudget.progress(lerpf(FrameBudget.span_from, FrameBudget.span_to, 0.5 * float(i) / maxf(bags_def.size(), 1)))
		var list: Array = []
		var zs: Array = []
		var letters: Array = bags_def[i]["runners"]
		var found: Array = []        # [runner name, bounds, scale]
		for letter in letters:
			var rn := ""
			for r in kit.runner_nodes:
				if String(kit.def.get("runners", {}).get(r, {}).get("letter", r)) == String(letter):
					rn = String(r)
			if rn == "":
				continue
			var meshes: Array = []       # everything that goes in: frame, letter plate, number tabs and parts
			_collect(kit.runner_nodes[rn] as Node3D, Transform3D.IDENTITY, meshes)
			for k in kit.runner_parts[rn]:
				meshes.append([(kit.parts[k] as MeshInstance3D).mesh, kit.tray_xf[k]])
			var bb := AABB()
			var first := true
			for m in meshes:
				var b: AABB = (m[1] as Transform3D) * (m[0] as Mesh).get_aabb()
				bb = b if first else bb.merge(b)
				first = false
			found.append([rn, bb, 1.0])             # full size: the same runner in the bag and on the bench
		# the bag is cut to its contents: a margin at the sides, a seal at the far end and room for the tear strip
		var wide := 1.0
		var long := 0.0
		for f in found:
			wide = maxf(wide, (f[1] as AABB).size.x * float(f[2]))
			long = maxf(long, (f[1] as AABB).size.z)        # runners lie on top of one another
		_bag_w[i] = wide + 2.0 * BAG_EDGE
		var half := (long + 0.45 + 0.95) / 2.0
		_bag_half.append(half)
		var y_at := BagDrape.FLOOR + 0.04
		for f in found:
			var rn: String = f[0]
			var bb: AABB = f[1]
			var sc: float = f[2]
			var depth := bb.size.z * sc
			var z := -half + 0.45 + depth / 2.0
			zs.append(z)
			var proxy := Node3D.new()
			proxy.name = "Runner_" + rn
			proxy.scale = Vector3.ONE * sc
			var c := bb.get_center()
			proxy.rotation.y = PI             # keep the runner's numbers the right way up inside the turned bag
			# lying on the back sheet
			proxy.position = Vector3(c.x * sc, y_at - bb.position.y, z + c.z * sc)
			(_bags[i] as Node3D).add_child(proxy)
			var g := (kit.runner_nodes[rn] as Node3D).duplicate() as Node3D
			g.position = Vector3.ZERO
			proxy.add_child(g)
			for k in kit.runner_parts[rn]:
				var src := kit.parts[k] as MeshInstance3D
				var d := MeshInstance3D.new()
				d.mesh = src.mesh
				_dress(d, src)
				_proxy_parts.append([d, k])
				proxy.add_child(d)
				d.transform = kit.tray_xf[k]
				for ch in src.get_children():
					if ch.has_meta("gate_half"):
						var gd := ch.duplicate() as Node3D
						d.add_child(gd)
						gd.transform = _rel(ch as Node3D, src, d)
			_strip(proxy)
			list.append(proxy)
			await FrameBudget.breathe()
			y_at += bb.size.y + 0.02
		_bag_t.append(maxf(y_at - BagDrape.FLOOR, 0.6))
		_bag_proxies.append(list)
		_runner_z.append(zs)
		_make_shell(i)          # not awaited: the bag meshes are computed on worker threads, all bags at once
		if bag_state[i] == "open" or bag_state[i] == "gone":
			for pr in list:
				(pr as Node3D).visible = false
	var shells := bags_def.size()
	while _shells_pending > 0:
		FrameBudget.progress(lerpf(FrameBudget.span_from, FrameBudget.span_to, 0.5 + 0.5 * (1.0 - float(_shells_pending) / maxf(shells, 1))))
		await FrameBudget.wait_frame()
	_layout_box()


## Every kit ships in the standard 40 x 28 cm footprint; bags stack in layers and only the height follows the contents.
## (A bag that cannot fit the footprint at all, which the runner splitting in KitPlan should make impossible, widens the box.)
func _layout_box() -> void:
	var order: Array = range(bags_def.size())
	order.sort_custom(func(a, b): return _bag_w[a] * _bag_half[a] > _bag_w[b] * _bag_half[b])     # big ones underneath
	var w := STD_W
	var d := STD_D
	var best := _pack_bags(w, d, order)
	var grow := 1.0
	while best.is_empty() and grow < 3.0:
		grow += 0.1
		w = STD_W * grow
		d = STD_D * grow
		best = _pack_bags(w, d, order)
	if grow > 1.0:
		push_warning("box for %s outgrew the standard footprint (x%.1f)" % [kit_id, grow])
	box_w = w
	box_d = d
	box_h = maxf(BOX_H, float(best["top"]) + 1.3)          # room for the booklet on top
	_shape_shells()
	for n in bags_def.size():
		var bag := _bags[n]
		var at: Vector3 = best["at"][n]
		bag.position = Vector3(at.x, WALL + at.y - BagDrape.FLOOR, at.z)
		bag.rotation.y = -PI / 2.0                        # long side along the box
		_set_click(bag, Vector3(0, BagDrape.FLOOR + _bag_t[n] / 2.0, 0), Vector3(_bag_w[n], _bag_t[n], _bag_half[n] * 2.0))
	_booklet.position = Vector3(0, WALL + float(best["top"]) + 0.2, 0)


## Drop each bag onto the lowest spot of a height map of the box floor. {} if one does not fit this box.
func _pack_bags(box_wide: float, box_deep: float, order: Array) -> Dictionary:
	var inner := Vector2(box_wide - 2.0 * WALL, box_deep - 2.0 * WALL)
	var nx := int(inner.x)
	var nz := int(inner.y)
	var cell := Vector2(inner.x / nx, inner.y / nz)
	var high := PackedFloat32Array()
	high.resize(nx * nz)
	var at: Array = []
	at.resize(bags_def.size())
	var top := 0.0
	for i in order:
		var fx := int(ceil(_bag_half[i] * 2.0 / cell.x))
		var fz := int(ceil(_bag_w[i] / cell.y))
		if fx > nx or fz > nz:
			return {}
		var spot := Vector2i.ZERO
		var floor_h := 1e9
		for z in nz - fz + 1:
			for x in nx - fx + 1:
				var h := 0.0
				for dz in fz:
					for dx in fx:
						h = maxf(h, high[(z + dz) * nx + x + dx])
					if h >= floor_h:
						break
				if h < floor_h:
					floor_h = h
					spot = Vector2i(x, z)
		var up: float = floor_h + _bag_t[i] + 0.35            # the film stands a little proud of its runner
		for dz in fz:
			for dx in fx:
				high[(spot.y + dz) * nx + spot.x + dx] = up
		top = maxf(top, up)
		at[i] = Vector3(-inner.x / 2.0 + (spot.x + fx / 2.0) * cell.x, floor_h, -inner.y / 2.0 + (spot.y + fz / 2.0) * cell.y)
	return {"top": top, "at": at}


## Outer size of the cover: the bottom piece plus clearance and its own walls.
func lid_size() -> Vector3:
	return Vector3(box_w + 2.0 * (CLEAR + WALL), box_h + WALL, box_d + 2.0 * (CLEAR + WALL))


func _place_slab(mi: MeshInstance3D, pos: Vector3, size: Vector3) -> void:
	(mi.mesh as BoxMesh).size = size
	mi.position = pos


## Two four-walled cardboard trays: the open bottom (box_w x box_h x box_d) and the inverted cover that slides over it.
func _shape_shells() -> void:
	var t := WALL
	var wall_h := box_h - t
	_place_slab(_base_parts[0], Vector3(0, t / 2, 0), Vector3(box_w, t, box_d))
	_place_slab(_base_parts[1], Vector3(0, t + wall_h / 2, -box_d / 2 + t / 2), Vector3(box_w, wall_h, t))
	_place_slab(_base_parts[2], Vector3(0, t + wall_h / 2, box_d / 2 - t / 2), Vector3(box_w, wall_h, t))
	_place_slab(_base_parts[3], Vector3(-box_w / 2 + t / 2, t + wall_h / 2, 0), Vector3(t, wall_h, box_d - 2 * t))
	_place_slab(_base_parts[4], Vector3(box_w / 2 - t / 2, t + wall_h / 2, 0), Vector3(t, wall_h, box_d - 2 * t))
	var o := lid_size()
	var low := 0.05                   # the cover's rim stops just short of the desk
	var h := box_h - low
	_place_slab(_lid_parts[0], Vector3(0, box_h + t / 2, 0), Vector3(o.x, t, o.z))
	_place_slab(_lid_parts[1], Vector3(0, low + h / 2, -o.z / 2 + t / 2), Vector3(o.x, h, t))
	_place_slab(_lid_parts[2], Vector3(0, low + h / 2, o.z / 2 - t / 2), Vector3(o.x, h, t))
	_place_slab(_lid_parts[3], Vector3(-o.x / 2 + t / 2, low + h / 2, 0), Vector3(t, h, o.z - 2 * t))
	_place_slab(_lid_parts[4], Vector3(o.x / 2 - t / 2, low + h / 2, 0), Vector3(t, h, o.z - 2 * t))
	# the printed wraps, just proud of the cardboard. Corners are listed as seen: top-left, top-right, bottom-right, bottom-left
	var x := o.x / 2
	var z := o.z / 2
	var y := box_h + t
	var e := 0.012
	_wrap("top", [Vector3(x, y + e, z), Vector3(-x, y + e, z), Vector3(-x, y + e, -z), Vector3(x, y + e, -z)], Vector3.UP)
	_wrap("front", [Vector3(x, y, -z - e), Vector3(-x, y, -z - e), Vector3(-x, low, -z - e), Vector3(x, low, -z - e)], Vector3.FORWARD)
	_wrap("back", [Vector3(-x, y, z + e), Vector3(x, y, z + e), Vector3(x, low, z + e), Vector3(-x, low, z + e)], Vector3.BACK)
	_wrap("left", [Vector3(x + e, y, z), Vector3(x + e, y, -z), Vector3(x + e, low, -z), Vector3(x + e, low, z)], Vector3.RIGHT)
	_wrap("right", [Vector3(-x - e, y, -z), Vector3(-x - e, y, z), Vector3(-x - e, low, z), Vector3(-x - e, low, -z)], Vector3.LEFT)
	_set_click(_lid, Vector3(0, y / 2, 0), Vector3(o.x, y, o.z))


func _wrap(face: String, c: Array, out: Vector3) -> void:
	var uv := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for tri in [[0, 1, 2], [0, 2, 3]]:
		var order: Array = tri
		if ((c[tri[1]] - c[tri[0]]) as Vector3).cross(c[tri[2]] - c[tri[0]]).dot(out) > 0.0:
			order = [tri[0], tri[2], tri[1]]           # Godot's front faces wind clockwise
		for i in order:
			st.set_normal(out)
			st.set_uv(uv[i])
			st.add_vertex(c[i])
	st.generate_tangents()
	(_prints[face] as MeshInstance3D).mesh = st.commit()


func _set_click(parent: Node3D, center: Vector3, size: Vector3) -> void:
	for c in parent.get_children():
		if c is StaticBody3D:
			var cs := c.get_child(0) as CollisionShape3D
			(cs.shape as BoxShape3D).size = size
			cs.position = center


func bag_thickness(i: int) -> float:
	return _bag_t[i]


## Height of the top of the film above the bag's origin.
func bag_top(i: int) -> float:
	return BagDrape.FLOOR + _bag_t[i]


## The bagged copy wears what the part wears. Factory paint is a per-surface override, so those are copied too.
func _dress(copy: MeshInstance3D, src: MeshInstance3D) -> void:
	copy.material_override = src.material_override
	for i in mini(copy.mesh.get_surface_count(), src.get_surface_override_material_count()):
		copy.set_surface_override_material(i, src.get_surface_override_material(i))


func refresh_proxy_materials(kit: Kit) -> void:
	for pair in _proxy_parts:
		_dress(pair[0] as MeshInstance3D, kit.parts[pair[1]] as MeshInstance3D)


func _rel(ch: Node3D, src: Node3D, dst: Node3D) -> Transform3D:
	return ch.transform          # local to the part, the copy sits in the same relation


func _strip(n: Node) -> void:
	for c in n.get_children():
		if c is StaticBody3D or c is Area3D:
			c.queue_free()
		else:
			_strip(c)
	if n is Node3D:
		(n as Node3D).visible = true


func apply_state(d: Dictionary) -> void:
	if d.get("lid_open", false):
		open_lid(false)
	if d.get("booklet_taken", false):
		take_booklet(false)
	var bs: Array = d.get("bags", [])
	var tears: Array = d.get("tear", [])
	var sides: Array = d.get("side", [])
	var outs: Array = d.get("out", [])
	for i in mini(bs.size(), bag_state.size()):
		if bs[i] != "box":
			remove_bag(i, false)
		var p := pack(i)
		p.side = int(sides[i]) if i < sides.size() else 1
		p.tear = float(tears[i]) if i < tears.size() else 0.0
		p.refresh()
		if bs[i] == "torn" or bs[i] == "open" or bs[i] == "gone":
			_set_clickable(_bags[i], false)
			bag_state[i] = "torn"
			p.tear = 1.0
			p.refresh()
			var gone_out: Array = outs[i] if i < outs.size() else []
			if bs[i] != "torn":
				gone_out = range((_bag_proxies[i] as Array).size())
			for j in gone_out:
				take_runner(i, int(j), false)
			if bs[i] == "gone":
				discard(i, false)


func export_state() -> Dictionary:
	var tears: Array = []
	var sides: Array = []
	for i in bag_state.size():
		tears.append(pack(i).tear)
		sides.append(pack(i).side)
	return {"lid_open": lid_open, "booklet_taken": booklet_taken, "bags": bag_state.duplicate(), "tear": tears, "side": sides,
		"out": bag_out.duplicate(true)}


# ----------------------------------------------------------------------------- sound

func _play(name: String) -> void:
	var rec := AudioManager.sample({"box": "cardboard", "open": "box_open", "crinkle2": "crinkle"}.get(name, name))
	_sfx.stream = rec if rec != null else _sounds[name]
	AudioManager.play(_sfx)


func _noise(dur: float, tone: float, tone_dec: float, vol: float) -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * dur)
	var data := PackedByteArray()
	data.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i in n:
		var t := float(i) / rate
		var env := exp(-t / (dur * 0.3))
		var v := rng.randf_range(-1, 1) * env * vol
		if tone > 0.0:
			v += sin(TAU * tone * t) * exp(-t / 0.05) * 0.8
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 28000.0))
	return _wav(data, rate)


func _tear() -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * 0.7)
	var data := PackedByteArray()
	data.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	for i in n:
		var t := float(i) / rate
		var env := (1.0 - t / 0.7) * (0.5 + 0.5 * sin(t * 90.0))
		var v := rng.randf_range(-1, 1) * env * 0.7
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 28000.0))
	return _wav(data, rate)


## Thin plastic: a scatter of very short, bright clicks.
func _crackle(dur: float, clicks: int, seed_: int) -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * dur)
	var vals := PackedFloat32Array()
	vals.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_
	for c in clicks:
		var at := rng.randi_range(0, n - 80)
		var amp := rng.randf_range(0.15, 0.7) * (1.0 - float(at) / n)
		var prev := 0.0
		for k in rng.randi_range(12, 70):
			var r := rng.randf_range(-1.0, 1.0)
			vals[at + k] += (r - prev) * amp * exp(-k / 14.0)
			prev = r
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		data.encode_s16(i * 2, int(clampf(vals[i], -1.0, 1.0) * 24000.0))
	return _wav(data, rate)


func _wav(data: PackedByteArray, rate: int) -> AudioStreamWAV:
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	return w
