class_name PaintStudio
extends RefCounted
## "Paint It Myself" workflow of ONE build: build the modules on the real mat, move them to the painting station, paint each
## module on its own, bring them back and finish the final connections. This object only holds state and rules; the bench,
## the booth and the manual read it. It is saved inside the build's own file (user://build_<kit>.json, key "studio"), so a build
## keeps one identity from the box to the finished model.
##
##   stage "build"  every connection between modules is held back (Assembly.defer_cross)
##   stage "paint"  the module tray is at the painting station
##   stage "final"  painted modules are back on the mat; only the held-back connections remain

const VERSION := 1

var kit_id := ""
var data: PaintData
var stage := "build"
var selected := ""
var own_way := false                     # factory painting skipped: the finished model waits in primer for free paint
var stale := ""                          # why saved paint was dropped (revision / mask version mismatch)
var _saved := {}                         # module name -> saved coat record
var _live := {}                          # module name -> PaintCoat


## "" when this build can use the new workflow, otherwise why not (the kit then keeps its classic paint step).
static var force_classic := false          # tests of the old whole-model paint step switch the studio off

static func unsupported_reason(wb: Workbench) -> String:
	if force_classic:
		return "disabled for this run"
	var id := String(wb.def["id"])
	if not PaintData.has_data(id):
		return "no painting data for this kit"
	if KitDefs.effective_id(id) != id:
		return "unfinished build made before a re-manufacture (legacy parts)"
	if wb.kit.modules.size() < 1:
		return "kit has no modules"
	var mods: Array = []
	var meshes := {}
	for m in wb.kit.modules:
		mods.append({"name": m.name, "parts": m.part_names.duplicate()})
	for k in wb.kit.parts:
		meshes[k] = (wb.kit.parts[k] as MeshInstance3D).mesh
	var tex := load("res://assets/kits/%s/%s_albedo.png" % [id, id]) as Texture2D
	if tex == null:
		return "no albedo texture"
	if PaintData.load_for(id, mods, meshes, tex) == null:
		return PaintData.last_error
	for m in wb.kit.modules:
		if not wb.asm.module_connected(m.name):
			return "module %s cannot be built from its own connections" % m.name
	return ""


static func create(wb: Workbench) -> PaintStudio:
	var s := PaintStudio.new()
	s.kit_id = String(wb.def["id"])
	s._load_data(wb)
	return s


func _load_data(wb: Workbench) -> void:
	var mods: Array = []
	var meshes := {}
	for m in wb.kit.modules:
		mods.append({"name": m.name, "parts": m.part_names.duplicate()})
	for k in wb.kit.parts:
		meshes[k] = (wb.kit.parts[k] as MeshInstance3D).mesh
	var tex := load("res://assets/kits/%s/%s_albedo.png" % [kit_id, kit_id]) as Texture2D
	data = PaintData.load_for(kit_id, mods, meshes, tex)


## Module names in the order of the data (the kit's own build order).
func module_names() -> Array:
	return data.modules.map(func(m): return String(m["name"]))


func parts_of(name: String) -> Array:
	return data.modules[data.module_index(name)]["parts"]


func coat(name: String) -> PaintCoat:
	if not _live.has(name):
		var c := PaintCoat.new(data, data.module_index(name))
		if _saved.has(name):
			c.load_saved(_saved[name])
		_live[name] = c
	return _live[name]


func record(name: String) -> Dictionary:
	if _live.has(name):
		return (_live[name] as PaintCoat).save()
	return _saved.get(name, {})


func module_finished(name: String) -> bool:
	if _live.has(name):
		return (_live[name] as PaintCoat).is_finished()
	return bool((_saved.get(name, {}) as Dictionary).get("done", false))


## 0..1 without building the coat when it was never touched.
func module_progress(name: String) -> float:
	if module_finished(name):
		return 1.0
	if _live.has(name):
		return (_live[name] as PaintCoat).progress()
	if (_saved.get(name, {}) as Dictionary).is_empty():
		return 0.0
	return coat(name).progress()


func all_finished() -> bool:
	if own_way:
		return true
	for n in module_names():
		if not module_finished(n):
			return false
	return true


func finished_count() -> int:
	return module_names().filter(func(n): return module_finished(n)).size()


func export_state() -> Dictionary:
	var coats := {}
	for n in module_names():
		var r := record(n)
		if not r.is_empty():
			coats[n] = r
	return {"v": VERSION, "stage": stage, "selected": selected, "own_way": own_way, "rev": String(data.info.get("revision", "")),
		"mask": PaintData.MASK_VERSION, "coats": coats}


## Restores a saved workflow. Paint made against another kit revision or mask version is dropped (the stage is kept) and the
## reason is reported in `stale`; the build is never lost.
func import_state(d: Dictionary) -> void:
	stage = String(d.get("stage", "build"))
	if not ["build", "paint", "final"].has(stage):
		stage = "build"
	selected = String(d.get("selected", ""))
	own_way = bool(d.get("own_way", false))
	_saved.clear()
	_live.clear()
	if String(d.get("rev", "")) != String(data.info.get("revision", "")) or int(d.get("mask", 0)) != PaintData.MASK_VERSION:
		if not (d.get("coats", {}) as Dictionary).is_empty():
			stale = "Saved paint belonged to a different version of this kit and was cleared"
			if stage == "final":
				stale += " (the modules count as painted)"
		return
	var coats: Dictionary = d.get("coats", {})
	for n in coats:
		if data.module_index(String(n)) >= 0:
			_saved[String(n)] = coats[n]
