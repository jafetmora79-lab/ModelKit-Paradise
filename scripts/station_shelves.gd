class_name StationShelves
extends Station
## The storage shelves: sealed kit boxes and stored half-built projects stand here as boxes at their true size.

## box footprint in cm (the boxes BoxScene builds for each kit, see docs/SCALE_AUDIT.md); all are 14 cm high
const BOXES := {"wolf": Vector2(40, 27), "rhino": Vector2(65, 45), "lion": Vector2(61, 42), "scorpion": Vector2(76, 52),
	"cheetah": Vector2(50, 35), "hyena": Vector2(58, 40), "panther": Vector2(54, 37), "bull": Vector2(58, 40),
	"lobster": Vector2(43, 30), "ironjaw": Vector2(65, 45), "rex": Vector2(68, 47), "ironcrest": Vector2(68, 47),
	"riftspine": Vector2(54, 37), "shatterback": Vector2(58, 40), "hellhorn": Vector2(61, 42)}
const HIGH := 14.0

var selected := ""
var _boxes: Array = []          # [{kit, project, node, box}]
var _root: Node3D
var overflow := 0               # boxes that found no room on the shelves


func title() -> String:
	return "Kit storage shelves"


func view() -> Array:
	return [Vector3(300, -12, -70), 135.0, -PI / 2.0, 0.12, 60.0, 220.0]


func enter(arg: Variant) -> void:
	selected = String(arg) if arg is String else ""
	hub.hide_furniture("tool_cabinet")          # it stands between the player and the shelves
	_pull()


func exit() -> void:
	selected = ""
	_pull()


## What belongs on the shelves: each sealed box (except the one on the bench), and every stored unfinished project.
func contents() -> Array:
	var out := []
	var bench := String(hub.kit.def["id"])
	for id in KitDefs.IDS:
		var state := Collection.build_state(id)
		var on_bench: bool = id == bench and not hub.col.bench_empty
		if not state.is_empty() and not Collection.build_finished(state) and hub.col.opened.get(id, false) and not on_bench:
			out.append({"kit": id, "project": true})
		var sealed := int(hub.col.stock.get(id, 0))
		if on_bench and not hub.col.opened.get(id, false):
			sealed -= 1
		for i in maxi(sealed, 0):
			out.append({"kit": id, "project": false})
	return out


func stock_shelves() -> void:
	if is_instance_valid(_root):
		_root.free()
	_boxes.clear()
	overflow = 0
	_root = Node3D.new()
	_root.name = "ShelfStock"
	hub.room.add_child(_root)
	var marks := hub.room.kit_slots()
	if marks.is_empty():
		return
	var used := {}                  # slot index -> boxes stacked there
	for item in contents():
		var id := String(item["kit"])
		var size: Vector2 = BOXES.get(id, Vector2(50, 35))
		var span := 1 if size.y <= 30.0 else 2       # short side along the shelf, long side into it
		var spot := -1
		var level := 0
		for stack in 2:
			for i in marks.size():
				if i % 3 + span > 3:
					continue
				var free := true
				for k in span:
					free = free and int(used.get(i + k, 0)) <= stack
				if free:
					spot = i
					level = stack
					break
			if spot >= 0:
				break
		if spot < 0:
			overflow += 1
			continue
		for k in span:
			used[spot + k] = level + 1
		var at: Vector3 = hub.room.to_local((marks[spot] as Node3D).global_position)
		if span == 2:
			at = (at + hub.room.to_local((marks[spot + 1] as Node3D).global_position)) / 2.0
		at.y += level * (HIGH + 0.3)
		_boxes.append({"kit": id, "project": item["project"], "node": _box(id, size, at, item["project"]),
			"box": AABB(at - Vector3(size.x / 2.0, 0, size.y / 2.0), Vector3(size.x, HIGH, size.y))})


## A kit box: cover art on top, the side art and name on the face turned to the room.
func _box(id: String, size: Vector2, at: Vector3, project: bool) -> Node3D:
	var n := Node3D.new()
	n.position = at
	_root.add_child(n)
	var body := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = Vector3(size.x, HIGH, size.y)
	body.mesh = b
	body.position.y = HIGH / 2.0
	var card := StandardMaterial3D.new()
	card.albedo_color = Color(0.08, 0.09, 0.13)
	card.roughness = 0.8
	body.material_override = card
	n.add_child(body)
	for spec in [["cover", Vector2(size.y - 1.0, size.x - 1.0), Vector3(0, HIGH + 0.05, 0), Vector3(-PI / 2.0, -PI / 2.0, 0)],
			["side", Vector2(size.y - 1.0, HIGH - 1.0), Vector3(-size.x / 2.0 - 0.05, HIGH / 2.0, 0), Vector3(0, -PI / 2.0, 0)]]:
		var path := "res://assets/kits/%s/%s_%s.jpg" % [id, id, spec[0]]
		if not ResourceLoader.exists(path):
			continue
		var face := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = spec[1]
		face.mesh = q
		var m := StandardMaterial3D.new()
		m.albedo_texture = load(path)
		m.roughness = 0.6
		face.material_override = m
		face.position = spec[2]
		face.rotation = spec[3]
		n.add_child(face)
	var name := Label3D.new()
	name.text = String(KitDefs.get_def(id)["title"]) + ("  (in progress)" if project else "")
	name.font_size = 40
	name.pixel_size = 0.06
	name.outline_size = 12
	name.position = Vector3(-size.x / 2.0 - 0.4, 2.5, 0)
	name.rotation.y = -PI / 2.0
	n.add_child(name)
	return n


func _pull() -> void:
	var done := false
	for e in _boxes:
		if is_instance_valid(e["node"]):
			var out: bool = not done and e["kit"] == selected
			done = done or out
			(e["node"] as Node3D).position.x = (e["box"] as AABB).get_center().x - (9.0 if out else 0.0)


func click(pos: Vector2) -> void:
	var near := 1e18
	var hit := ""
	for e in _boxes:
		var d := ray_cm(pos, e["box"])
		if d >= 0.0 and d < near:
			near = d
			hit = e["kit"]
	if hit != "":
		selected = hit
		_pull()
		hub.refresh_panel()


## Put the sealed box on the workbench back on the shelf.
func put_back() -> String:
	var id := String(hub.kit.def["id"])
	if hub.col.opened.get(id, false) or not hub.wf.lid_on:
		return "That box is already opened: it stays on the bench as your open project"
	hub.col.bench_empty = true
	hub.col.save()
	hub.refresh_world()
	return ""


func panel(box: VBoxContainer) -> void:
	var list := contents()
	if list.is_empty():
		StationHub.label(box, "The shelves are empty. Buy kits at the computer.", true)
	var seen := {}
	for e in list:
		var id := String(e["kit"])
		var key := id + str(e["project"])
		if seen.has(key):
			continue
		seen[key] = true
		var n := list.filter(func(o): return o["kit"] == id and o["project"] == e["project"]).size()
		StationHub.button(box, "%s%s%s" % [KitDefs.get_def(id)["title"], " (in progress)" if e["project"] else "", "  x %d" % n if n > 1 else ""], func():
			selected = id
			_pull()
			hub.refresh_panel())
	if overflow > 0:
		StationHub.label(box, "%d more boxes are in the back: the shelves are full." % overflow, true)
	if selected != "":
		box.add_child(HSeparator.new())
		var def := KitDefs.get_def(selected)
		var cover := "res://assets/kits/%s/%s_cover.jpg" % [selected, selected]
		if ResourceLoader.exists(cover):
			var tr := TextureRect.new()
			tr.texture = load(cover)
			tr.custom_minimum_size = Vector2(270, 160)
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			box.add_child(tr)
		var size: Vector2 = BOXES.get(selected, Vector2(50, 35))
		StationHub.label(box, "%s\n%d pieces, level %d, box %d x %d cm" % [def["title"], StationComputer.pieces(selected), StationComputer.level_of(selected), size.x, size.y])
		StationHub.button(box, "Bring to the workbench", func():
			var why := hub.start_kit(selected)
			if why != "":
				hub.say(why))
	var bench := String(hub.kit.def["id"])
	box.add_child(HSeparator.new())
	if hub.col.bench_empty:
		StationHub.label(box, "The workbench is empty.", true)
	elif not hub.col.opened.get(bench, false):
		StationHub.button(box, "Return the box on the workbench", func():
			hub.say(put_back())
			hub.refresh_panel())
	else:
		StationHub.label(box, "On the workbench: " + String(KitDefs.get_def(bench)["title"]), true)
