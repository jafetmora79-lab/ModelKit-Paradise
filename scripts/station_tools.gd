class_name StationTools
extends Station
## The precision tool organizer on the bench and the rolling tool cabinet: owned tools sit in their places. The nippers
## can be put away and taken out; other tools are equipment on show until their mechanics exist.

var on_cart := false
var _root: Node3D


func title() -> String:
	return "Rolling tool cabinet" if on_cart else "Precision tool organizer"


func view() -> Array:
	if on_cart:
		return [Vector3(192, -18, -42), 120.0, PI, 0.6, 60.0, 220.0]
	return [Vector3(-82, 7, 37), 52.0, PI, 0.55, 30.0, 120.0]


## Organizer: every owned tool at an anchor of its kind (the spare nippers and, when put away, the working pair).
## Cabinet top: one of each extra tool laid out in a row.
func lay_out_tools() -> void:
	if is_instance_valid(_root):
		_root.free()
	_root = Node3D.new()
	_root.name = "OwnedTools"
	hub.room.add_child(_root)
	var used := {}
	var list := []
	if hub.nippers_away:
		list.append("nippers")
	list.append_array(hub.col.tools)
	for id in list:
		var kind := "nipper" if id == "nippers" else String(PaintShop.TOOLS[id][2])
		var anchors := hub.room.tool_anchors(kind)
		var i := int(used.get(kind, 0))
		if i < anchors.size():
			used[kind] = i + 1
			var t := _tool(String(id))
			t.position = hub.room.to_local((anchors[i] as Node3D).global_position)
			_root.add_child(t)
	var cart := hub.room.placed.get("tool_cabinet") as Node3D
	if cart == null:
		return
	var bb := hub.bounds("tool_cabinet")
	var top := bb.end.y * Workbench.KIT_SCALE
	var top_tray := Node3D.new()
	top_tray.name = "CartTools"
	_root.add_child(top_tray)
	var n := 0
	for id in hub.col.tools:
		var t := _tool(String(id))
		t.position = Vector3(bb.get_center().x * Workbench.KIT_SCALE - 30.0 + n * 20.0, top + 0.2, bb.get_center().z * Workbench.KIT_SCALE)
		t.rotation_degrees.x = -90.0              # lying down
		top_tray.add_child(t)
		n += 1


## Simple stand-up shapes (13 cm nippers, 14 cm files and so on).
func _tool(id: String) -> Node3D:
	var n := Node3D.new()
	n.name = "Tool_" + id
	var steel := _mat(Color(0.62, 0.65, 0.70), 0.8, 0.3)
	match id:
		"nippers", "spare_nippers":
			var grip := _mat(Color(0.80, 0.12, 0.10) if id == "nippers" else Color(0.10, 0.45, 0.80), 0.0, 0.5)
			for s in [-1.0, 1.0]:
				_bar(n, Vector3(0.8, 8.0, 0.9), Vector3(s * 0.8, 4.0, 0), grip, s * 0.07)
				_bar(n, Vector3(0.6, 4.6, 0.6), Vector3(s * 0.25, 10.2, 0), steel, -s * 0.1)
		"file_set":
			for i in 3:
				_bar(n, Vector3(0.7, 6.0, 0.7), Vector3((i - 1) * 1.1, 3.0, 0), _mat(Color(0.12, 0.12, 0.14), 0.0, 0.6), 0.0)
				_bar(n, Vector3(0.3, 7.0, 0.3), Vector3((i - 1) * 1.1, 9.5, 0), steel, 0.0)
		"tweezers":
			for s in [-1.0, 1.0]:
				_bar(n, Vector3(0.35, 12.0, 0.5), Vector3(s * 0.45, 6.0, 0), steel, s * 0.05)
		"sanding_sticks":
			var grits := [Color(0.85, 0.35, 0.30), Color(0.30, 0.55, 0.85), Color(0.35, 0.70, 0.40)]
			for i in 3:
				_bar(n, Vector3(1.3, 11.0, 0.35), Vector3((i - 1) * 1.6, 5.5, 0), _mat(grits[i], 0.0, 0.9), 0.0)
	return n


func _mat(c: Color, metal: float, rough: float) -> StandardMaterial3D:
	return Workshop.std(c, rough, metal)


func _bar(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, lean: float) -> void:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.position = pos
	mi.rotation.z = lean
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


func panel(box: VBoxContainer) -> void:
	StationHub.label(box, "Nippers (the tool that cuts gates)")
	StationHub.button(box, "Take the nippers out" if hub.nippers_away else "Put the nippers away", func():
		hub.nippers_away = not hub.nippers_away
		hub.refresh_world()
		hub.refresh_panel(), hub.wf.mode == "bench")
	StationHub.label(box, "They are on the workbench." if not hub.nippers_away else "They are in the organizer. Cutting takes them out again.", true)
	box.add_child(HSeparator.new())
	StationHub.label(box, "Other equipment")
	if hub.col.tools.is_empty():
		StationHub.label(box, "None yet - the computer's store sells tools.", true)
	for id in hub.col.tools:
		StationHub.label(box, "%s - %s" % [Supplies.ITEMS[id]["name"], Supplies.ITEMS[id]["text"]], true)
	StationHub.button(box, "Tool store", hub.go.bind("computer", "Tools and paints"))
