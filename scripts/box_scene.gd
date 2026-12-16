class_name BoxScene
extends Node3D
## The kit box on the bench: a lidded cardboard box, the instruction booklet, and one sealed plastic bag per bag in the kit.
## Procedural geometry only (reusable for every kit). Clicking is routed by Workflow through StaticBody3Ds on physics layer 4
## that carry meta "act": "lid" | "booklet" | "bag" (+ "bag": index).

signal lid_opened
signal booklet_removed
signal bag_removed(i: int)
signal bag_opened(i: int)

const LAYER := 4
const BOX_W := 16.0
const BOX_D := 11.0
const BOX_H := 5.0
const LID_REST := Vector3(0, 0, 0)

var title := "KIT"
var bags_def: Array = []
var lid_open := false
var booklet_taken := false
var bag_state: Array = []        # "box" | "table" | "open"
var table_pos := Vector3(-16, 0.12, 3.0)      # where the booklet lies after it is taken out
var lid_final := Vector3(18, 0, 2)            # relative to the box
var bag_slots: Array[Vector3] = []            # world positions on the bench
var _lid: Node3D
var _booklet: Node3D
var _bags: Array[Node3D] = []
var _sfx: AudioStreamPlayer
var _sounds: Dictionary = {}
var _hint: Label3D


func build(k_title: String, bags: Array) -> void:
	title = k_title
	bags_def = bags
	for i in bags.size():
		bag_state.append("box")
		bag_slots.append(Vector3(-36 + i * 6.2, 0.4, 2.0) - position + position)
	var card := _std(Color(0.74, 0.55, 0.33), 0.95)
	var card_in := _std(Color(0.62, 0.45, 0.27), 0.95)
	# box body: floor + four walls
	_slab(self, card, Vector3(0, 0.15, 0), Vector3(BOX_W, 0.3, BOX_D))
	_slab(self, card, Vector3(0, BOX_H / 2, BOX_D / 2 - 0.15), Vector3(BOX_W, BOX_H, 0.3))
	_slab(self, card, Vector3(0, BOX_H / 2, -BOX_D / 2 + 0.15), Vector3(BOX_W, BOX_H, 0.3))
	_slab(self, card, Vector3(BOX_W / 2 - 0.15, BOX_H / 2, 0), Vector3(0.3, BOX_H, BOX_D))
	_slab(self, card, Vector3(-BOX_W / 2 + 0.15, BOX_H / 2, 0), Vector3(0.3, BOX_H, BOX_D))
	_slab(self, card_in, Vector3(0, 0.32, 0), Vector3(BOX_W - 0.6, 0.05, BOX_D - 0.6))
	# lid: printed top + skirts (a Node3D so it can be lifted off as one piece)
	_lid = Node3D.new()
	_lid.name = "Lid"
	_lid.position = Vector3(0, BOX_H + 0.2, 0)
	add_child(_lid)
	var lid_mat := _std(Color(0.95, 0.94, 0.9), 0.7)
	_slab(_lid, lid_mat, Vector3(0, 0.1, 0), Vector3(BOX_W + 0.7, 0.3, BOX_D + 0.7))
	_slab(_lid, lid_mat, Vector3(0, -0.5, (BOX_D + 0.7) / 2 - 0.1), Vector3(BOX_W + 0.7, 1.2, 0.2))
	_slab(_lid, lid_mat, Vector3(0, -0.5, -(BOX_D + 0.7) / 2 + 0.1), Vector3(BOX_W + 0.7, 1.2, 0.2))
	_slab(_lid, lid_mat, Vector3((BOX_W + 0.7) / 2 - 0.1, -0.5, 0), Vector3(0.2, 1.2, BOX_D + 0.7))
	_slab(_lid, lid_mat, Vector3(-(BOX_W + 0.7) / 2 + 0.1, -0.5, 0), Vector3(0.2, 1.2, BOX_D + 0.7))
	_slab(_lid, _std(Color(0.93, 0.45, 0.12), 0.7), Vector3(0, 0.27, -BOX_D / 2 + 1.6), Vector3(BOX_W + 0.7, 0.04, 1.4))
	var lt := _text("MODELKIT PARADISE", Vector3(0, 0.32, -BOX_D / 2 + 1.6), 0.016, Color.WHITE)
	lt.rotation_degrees = Vector3(-90, 180, 0)
	_lid.add_child(lt)
	var lt2 := _text(k_title.to_upper(), Vector3(0, 0.32, 0.6), 0.034, Color(0.1, 0.11, 0.14))
	lt2.rotation_degrees = Vector3(-90, 180, 0)
	_lid.add_child(lt2)
	var lt3 := _text("MECHANICAL ANIMAL PLASTIC MODEL KIT", Vector3(0, 0.32, 3.2), 0.013, Color(0.3, 0.3, 0.35))
	lt3.rotation_degrees = Vector3(-90, 180, 0)
	_lid.add_child(lt3)
	_add_click(_lid, Vector3(0, 0, 0), Vector3(BOX_W + 0.7, 1.6, BOX_D + 0.7), {"act": "lid"})
	# booklet lying on the bags
	_booklet = Node3D.new()
	_booklet.name = "Booklet"
	_booklet.position = Vector3(0, 3.1, 0)
	add_child(_booklet)
	_slab(_booklet, _std(Color(0.97, 0.95, 0.89), 0.8), Vector3(0, 0, 0), Vector3(7.4, 0.22, 10.0))
	_slab(_booklet, _std(Color(0.93, 0.45, 0.12), 0.8), Vector3(0, 0.12, -4.4), Vector3(7.4, 0.04, 1.2))
	var bt := _text("ASSEMBLY\nMANUAL", Vector3(0, 0.15, 0.3), 0.022, Color(0.1, 0.11, 0.14))
	bt.rotation_degrees = Vector3(-90, 180, 0)
	_booklet.add_child(bt)
	_add_click(_booklet, Vector3(0, 0, 0), Vector3(7.4, 0.6, 10.0), {"act": "booklet"})
	# one sealed bag per bag of runners
	var plastic := StandardMaterial3D.new()
	plastic.albedo_color = Color(0.85, 0.93, 1.0, 0.34)
	plastic.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	plastic.roughness = 0.1
	plastic.metallic_specular = 0.9
	var n := bags.size()
	for i in n:
		var bag := Node3D.new()
		bag.name = "Bag_%d" % i
		var x := -BOX_W / 2 + 0.6 + (BOX_W - 1.2) * (i + 0.5) / n
		bag.position = Vector3(x, 1.0, 0)
		add_child(bag)
		_bags.append(bag)
		var w := (BOX_W - 1.6) / n - 0.3
		var shell := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(w, 1.3, 9.0)
		shell.mesh = bm
		shell.material_override = plastic
		shell.name = "Shell"
		bag.add_child(shell)
		# the runners you can see through the plastic
		var rn := _std(Color(0.55, 0.58, 0.63), 0.5)
		for j in (bags[i]["runners"] as Array).size():
			var z := -2.4 + j * 4.2
			_slab(bag, rn, Vector3(0, -0.1, z), Vector3(w - 0.5, 0.12, 0.12))
			_slab(bag, rn, Vector3(0, -0.1, z + 3.0), Vector3(w - 0.5, 0.12, 0.12))
			_slab(bag, rn, Vector3(-(w - 0.5) / 2, -0.1, z + 1.5), Vector3(0.12, 0.12, 3.0))
			_slab(bag, rn, Vector3((w - 0.5) / 2, -0.1, z + 1.5), Vector3(0.12, 0.12, 3.0))
			for q in 3:
				_slab(bag, rn, Vector3(-w * 0.25 + q * w * 0.25, -0.05, z + 1.5), Vector3(0.7, 0.22, 0.9))
		var tag := _text("%s\nruners %s" % [bags[i]["name"], " ".join(bags[i]["runners"])], Vector3(0, 0.68, 3.1), 0.014, Color(0.05, 0.07, 0.12))
		tag.rotation_degrees = Vector3(-90, 180, 0)
		tag.name = "Tag"
		bag.add_child(tag)
		_add_click(bag, Vector3.ZERO, Vector3(w, 1.3, 9.0), {"act": "bag", "bag": i})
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
	add_child(_sfx)
	_sounds = {"box": _noise(0.18, 140.0, 0.05, 0.6), "rustle": _noise(0.35, 0.0, 0.0, 0.5), "tear": _tear()}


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
					tear_bag(i, true)


func open_lid(animate: bool) -> void:
	if lid_open:
		return
	lid_open = true
	_set_clickable(_lid, false)
	if animate:
		_play("box")
		var tw := create_tween()
		tw.tween_property(_lid, "position:y", BOX_H + 5.0, 0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(_lid, "position", lid_final + Vector3(0, 0.75, 0), 0.5).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
		tw.tween_callback(func(): _play("box"))
		tw.tween_callback(func(): lid_opened.emit())
	else:
		_lid.position = lid_final + Vector3(0, 0.75, 0)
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
	if bag_state[i] != "table":
		return
	bag_state[i] = "open"
	var bag := _bags[i]
	_set_clickable(bag, false)
	var tag := bag.get_node_or_null("Tag") as Label3D
	if tag:
		tag.text = "%s\n(open)" % bags_def[i]["name"]
	# runners leave the bag: hide its see-through contents, keep the torn, flattened plastic
	for c in bag.get_children():
		if c is MeshInstance3D and c.name != "Shell":
			c.visible = false
	var shell := bag.get_node("Shell") as MeshInstance3D
	if animate:
		_play("tear")
		var tw := create_tween()
		for j in 6:
			tw.tween_property(bag, "rotation:z", 0.12 * (1 if j % 2 == 0 else -1), 0.04)
		tw.tween_property(bag, "rotation:z", 0.0, 0.04)
		tw.tween_property(shell, "scale", Vector3(1.0, 0.1, 1.1), 0.3)
		tw.tween_callback(func(): bag_opened.emit(i))
	else:
		shell.scale = Vector3(1.0, 0.1, 1.1)
		bag_opened.emit(i)


func apply_state(d: Dictionary) -> void:
	if d.get("lid_open", false):
		open_lid(false)
	if d.get("booklet_taken", false):
		take_booklet(false)
	var bs: Array = d.get("bags", [])
	for i in mini(bs.size(), bag_state.size()):
		if bs[i] == "table" or bs[i] == "open":
			remove_bag(i, false)
		if bs[i] == "open":
			tear_bag(i, false)


func export_state() -> Dictionary:
	return {"lid_open": lid_open, "booklet_taken": booklet_taken, "bags": bag_state.duplicate()}


# ----------------------------------------------------------------------------- sound

func _play(name: String) -> void:
	_sfx.stream = _sounds[name]
	_sfx.play()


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


func _wav(data: PackedByteArray, rate: int) -> AudioStreamWAV:
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	return w
