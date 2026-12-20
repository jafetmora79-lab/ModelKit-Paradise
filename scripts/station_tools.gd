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


# Stored poses are in the organizer GLB's local coordinates.
const STORED_TOOLS := {
	"file_set": preload("res://assets/props/organized/file_set.glb"),
	"sanding_sticks": preload("res://assets/props/organized/sanding_sticks.glb"),
	"tweezers": preload("res://assets/props/organized/tweezers.glb"),
	"nippers": preload("res://assets/props/nippers_basic.glb"),
	"spare_nippers": preload("res://assets/props/nippers_precision.glb"),
}


func _stored(id: String) -> Node3D:
	var scene: PackedScene = STORED_TOOLS[id]
	var holder := Node3D.new()
	holder.name = "Stored_" + id
	holder.add_child(scene.instantiate())
	if id == "nippers" or id == "spare_nippers":
		var x := -11.75 if id == "nippers" else -7.55
		var axes := Basis(Vector3.FORWARD, Vector3.LEFT, Vector3.UP)
		holder.transform = Transform3D(axes.scaled(Vector3.ONE * 3.4), Vector3(x, 15.34, -5.4))
	return holder



## Cabinet top: one of each extra tool laid out in a row.
func lay_out_tools() -> void:
	if is_instance_valid(_root):
		_root.free()
	_root = Node3D.new()
	_root.name = "OwnedTools"
	hub.room.add_child(_root)
	var rack := hub.room.placed.get("tool_organizer") as Node3D
	var list := []
	if hub.nippers_away:
		list.append("nippers")
	list.append_array(hub.col.tools)
	for id in list:
		if rack == null or not STORED_TOOLS.has(id):
			continue
		var kind := "nipper" if id == "nippers" else String(PaintShop.TOOLS[id][2])
		var anchors: Array = hub.room.tool_anchors(kind)
		if not anchors.is_empty():
			var t := _stored(String(id))
			_root.add_child(t)
			t.global_transform = rack.global_transform * t.transform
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
		t.position = Vector3(bb.get_center().x * Workbench.KIT_SCALE - 30.0 + n * 20.0, top + float({"file_set": 0.435, "tweezers": 0.228, "sanding_sticks": 0.204}.get(id, 0.2)), bb.get_center().z * Workbench.KIT_SCALE)
		t.rotation_degrees.x = -90.0              # lying down
		top_tray.add_child(t)
		n += 1


const TOOL_MODELS := {
	"file_set": preload("res://assets/props/shop/file_set.glb"),
	"tweezers": preload("res://assets/props/shop/tweezers.glb"),
	"sanding_sticks": preload("res://assets/props/shop/sanding_sticks.glb"),
}

func _tool(id: String) -> Node3D:
	if TOOL_MODELS.has(id):
		var scene: PackedScene = TOOL_MODELS[id]
		var tool := scene.instantiate() as Node3D
		tool.name = "Tool_" + id
		return tool
	var n := Node3D.new()
	n.name = "Tool_" + id
	var steel := _mat(Color(0.62, 0.65, 0.70), 0.8, 0.3)
	match id:
		"nippers", "spare_nippers":
			var grip := _mat(Color(0.80, 0.12, 0.10) if id == "nippers" else Color(0.10, 0.45, 0.80), 0.0, 0.5)
			for s in [-1.0, 1.0]:
				_bar(n, Vector3(0.8, 8.0, 0.9), Vector3(s * 0.8, 4.0, 0), grip, s * 0.07)
				_bar(n, Vector3(0.6, 4.6, 0.6), Vector3(s * 0.25, 10.2, 0), steel, -s * 0.1)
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
