class_name StationShelves
extends Station
## The storage shelves: sealed kit boxes and stored half-built projects, each the same size and art as on the bench,
## packed on the measured shelf boards. Nothing is shrunk; what cannot be placed is reported.

## boards of the shelving unit: [top surface y, clear height above it] in room cm; eye level fills first
const LEVELS := [[9.0, 27.7], [-21.4, 26.3], [40.4, 32.0], [-52.6, 26.9]]
const Z_FROM := -113.0           # between the uprights
const Z_TO := -25.0
const X_FRONT := 300.0           # front edge of the boards (the room side)
const DEPTH := 70.0
const GAP := 1.2
const MAX_UPRIGHT := 31.4      # tallest box that can stand normally on the roomiest board

var selected := ""
var hovered := -1
var overflow := 0                # boxes that found no room
var _boxes: Array = []           # [{kit, project, node, box: AABB cm, home: x}]
var _root: Node3D
var _outline: Node3D
var _card: PanelContainer


func title() -> String:
	return "Kit storage"


func view() -> Array:
	return [Vector3(331, -6, -69), 150.0, -PI / 2.0, 0.17, 60.0, 230.0]


func panel_width() -> float:
	return 280.0


func enter(arg: Variant) -> void:
	selected = String(arg) if arg is String else ""
	hub.hide_furniture("tool_cabinet")          # it stands between the player and the shelves
	_card = PanelContainer.new()
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.visible = false
	hub.ui_root().add_child(_card)
	_pull()


func exit() -> void:
	selected = ""
	_hover(-1)
	if is_instance_valid(_card):
		_card.queue_free()
	_card = null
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


## Box dimensions in cm as it lies: {along the shelf, into it, high}.
static func footprint(id: String, end_on: bool) -> Vector3:
	var o := BoxArt.outer(id) * Workbench.KIT_SCALE
	if lying(id):
		return Vector3(o.y, o.x, o.z) if end_on else Vector3(o.x, o.y, o.z)
	return Vector3(o.z, o.x, o.y) if end_on else Vector3(o.x, o.z, o.y)


## A box taller than the boards allow stands on its back (art facing up): its height becomes the short side.
static func lying(id: String) -> bool:
	return BoxArt.outer(id).y * Workbench.KIT_SCALE > MAX_UPRIGHT


## Pack boxes onto the boards: side by side where the width allows, stacked (at most two, never on a smaller one)
## where the height allows. Returns [placements, number left over]; a placement is [item index, level, z centre, y].
static func pack(items: Array, end_on: bool) -> Array:
	var order := range(items.size())
	order.sort_custom(func(a, b):
		var fa := footprint(items[a]["kit"], end_on)
		var fb := footprint(items[b]["kit"], end_on)
		return fa.x * fa.y > fb.x * fb.y)
	var columns := []                 # {level, along, depth, height, items: [[index, y]], at}
	var used := [0.0, 0.0, 0.0, 0.0]
	var left := 0
	for i in order:
		var f := footprint(items[i]["kit"], end_on)
		if f.y > DEPTH or f.x > Z_TO - Z_FROM:
			left += 1
			continue
		var done := false
		for c in columns:
			if c["items"].size() < 2 and f.x <= c["along"] + 0.1 and f.y <= c["depth"] + 0.1 and c["height"] + f.z <= float(LEVELS[c["level"]][1]) - 0.5:
				c["items"].append([i, c["height"]])
				c["height"] += f.z
				done = true
				break
		if done:
			continue
		for l in LEVELS.size():
			var need: float = f.x + (GAP if used[l] > 0.0 else 0.0)
			if used[l] + need <= Z_TO - Z_FROM:
				columns.append({"level": l, "along": f.x, "depth": f.y, "height": f.z, "items": [[i, 0.0]], "at": used[l] + need - f.x})
				used[l] += need
				done = true
				break
		if not done:
			left += 1
	var out := []
	for c in columns:
		var l: int = c["level"]
		var z: float = (Z_FROM + Z_TO) / 2.0 - used[l] / 2.0 + float(c["at"]) + float(c["along"]) / 2.0
		for entry in c["items"]:
			out.append([entry[0], l, z, float(LEVELS[l][0]) + float(entry[1])])
	return [out, left]


func stock_shelves() -> void:
	_hover(-1)
	if is_instance_valid(_root):
		_root.free()
	_boxes.clear()
	_root = Node3D.new()
	_root.name = "ShelfStock"
	hub.room.add_child(_root)
	var items := contents()
	# art to the front if everything fits that way; otherwise turn the boxes end-on to hold more
	var end_on := false
	var plan := pack(items, false)
	if int(plan[1]) > 0:
		var other := pack(items, true)
		if int(other[1]) < int(plan[1]):
			plan = other
			end_on = true
	overflow = int(plan[1])
	for p in plan[0]:
		var item: Dictionary = items[p[0]]
		var f := footprint(item["kit"], end_on)
		var at := Vector3(X_FRONT + f.y / 2.0, float(p[3]), float(p[2]))
		var node := Node3D.new()
		node.position = at
		node.scale = Vector3.ONE * Workbench.KIT_SCALE
		node.rotation.y = PI if end_on else PI / 2.0
		_root.add_child(node)
		var art := BoxArt.build(hub, item["kit"])
		node.add_child(art)
		if lying(item["kit"]):
			art.position = Vector3(0, -BoxArt.outer(item["kit"]).y / 2.0, 0)
			node.position.y += f.z / 2.0
			node.basis = Basis(Vector3.UP, node.rotation.y) * Basis(Vector3.RIGHT, PI / 2.0) * Basis.from_scale(Vector3.ONE * Workbench.KIT_SCALE)
		var sh := ContactShadow.make(_root)          # the box rests on the shelf: a soft footprint shadow under it
		ContactShadow.fit(sh, Vector3(at.x, float(p[3]) + 0.05, at.z), 0.0, Vector2(f.y, f.x), 0.0, 0.45, int(Graphics.s.get("contact", 2)))
		_boxes.append({"kit": item["kit"], "project": item["project"], "node": node, "home": at.x, "shade": sh,
			"box": AABB(at - Vector3(f.y / 2.0, 0, f.x / 2.0), Vector3(f.y, f.z, f.x))})


func _pull() -> void:
	var done := false
	for e in _boxes:
		if is_instance_valid(e["node"]):
			var out: bool = not done and e["kit"] == selected
			done = done or out
			(e["node"] as Node3D).position.x = float(e["home"]) - (6.0 if out else 0.0)
			if is_instance_valid(e["shade"]):
				(e["shade"] as Node3D).position.x = float(e["home"]) - (6.0 if out else 0.0)


func box_at(pos: Vector2) -> int:
	var near := 1e18
	var hit := -1
	for i in _boxes.size():
		var d := ray_cm(pos, _boxes[i]["box"])
		if d >= 0.0 and d < near:
			near = d
			hit = i
	return hit


## A thin lit edge round the box under the pointer.
func _hover(i: int) -> void:
	hovered = i
	if is_instance_valid(_outline):
		_outline.free()
	_outline = null
	if i < 0 or i >= _boxes.size():
		return
	var b: AABB = (_boxes[i]["box"] as AABB).grow(0.25)
	b.position.x += (_boxes[i]["node"] as Node3D).position.x - float(_boxes[i]["home"])
	_outline = Node3D.new()
	hub.room.add_child(_outline)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = OsUi.ACCENT
	for axis in 3:
		for u in 2:
			for v in 2:
				var size := Vector3.ONE * 0.45
				size[axis] = b.size[axis]
				var at := b.position
				at[axis] += b.size[axis] / 2.0
				at[(axis + 1) % 3] += b.size[(axis + 1) % 3] * u
				at[(axis + 2) % 3] += b.size[(axis + 2) % 3] * v
				var mi := MeshInstance3D.new()
				var mesh := BoxMesh.new()
				mesh.size = size
				mi.mesh = mesh
				mi.position = at
				mi.material_override = mat
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				_outline.add_child(mi)


func describe(i: int) -> Array:
	var e: Dictionary = _boxes[i]
	var state := "Unopened"
	if e["project"]:
		state = "In progress - %d%% built" % roundi(AppCollection.progress(e["kit"]) * 100.0)
	return [String(KitDefs.get_def(e["kit"])["title"]), state, "Click to select"]


func process(_dt: float) -> void:
	if not is_instance_valid(_card):
		return
	var vp := hub.get_viewport()
	var pos := vp.get_mouse_position()
	var i := -1 if vp.gui_get_hovered_control() != null else box_at(pos)
	if i != hovered:
		_hover(i)
		OsUi.clear(_card)
		if i >= 0:
			var v := OsUi.vbox(_card, 2)
			var d := describe(i)
			OsUi.label(v, d[0], "Heading")
			OsUi.label(v, d[1])
			OsUi.label(v, d[2], "Muted")
	_card.visible = i >= 0
	if i >= 0:
		_card.reset_size()
		_card.position = pos + Vector2(18, 12)


func click(pos: Vector2) -> void:
	var i := box_at(pos)
	if i >= 0:
		selected = _boxes[i]["kit"]
		_pull()
		_hover(-1)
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
		StationHub.label(box, "The shelves are empty. KitMarket on the computer delivers here.", true)
	else:
		StationHub.label(box, "%d boxes stored" % (list.size() - overflow), true)
	var seen := {}
	for e in list:
		var id := String(e["kit"])
		var key := id + str(e["project"])
		if seen.has(key):
			continue
		seen[key] = true
		var n := list.filter(func(o): return o["kit"] == id and o["project"] == e["project"]).size()
		StationHub.button(box, "%s%s%s" % [KitDefs.get_def(id)["title"], "  (in progress)" if e["project"] else "", "  x %d" % n if n > 1 else ""], func():
			selected = id
			_pull()
			hub.refresh_panel())
	if overflow > 0:
		StationHub.label(box, "Shelves full: %d more box%s cannot be shown. They are still yours and are listed in MyCollection." % [overflow, "es" if overflow > 1 else ""], true)
	if selected != "":
		box.add_child(HSeparator.new())
		OsUi.picture(box, AppMarket.art(selected), Vector2(240, 135))
		var o := BoxArt.outer(selected) * Workbench.KIT_SCALE
		StationHub.label(box, "%s\n%d pieces, level %d, box %d x %d x %d cm" % [KitDefs.get_def(selected)["title"], StationComputer.pieces(selected),
			StationComputer.level_of(selected), roundi(o.x), roundi(o.z), roundi(o.y)])
		OsUi.button(box, "Bring to the workbench", func():
			var why := hub.start_kit(selected)
			if why != "":
				hub.say(why), "Primary")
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
