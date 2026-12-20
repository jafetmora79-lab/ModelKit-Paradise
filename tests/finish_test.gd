extends SceneTree
## Headless check of the pre-painted / unpainted choice on every kit:
##   godot --headless --path . -s tests/finish_test.gd [-- wolf hyena ...]
## Unpainted: plastic before the build, paint coat after it, original material once sprayed, state survives a reload.
## Pre-painted: no override anywhere, nothing to paint, survives a reload.

var fails: Array = []
var main: Node


func _initialize() -> void:
	PaintStudio.force_classic = true            # this test is about the classic whole-model paint step
	_run()


func _check(ok: bool, what: String) -> void:
	if not ok:
		fails.append(what)
		print("FAIL ", what)


func _start(id: String) -> void:
	if main != null:
		main.queue_free()
		await process_frame
	KitDefs.selected = id
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await create_timer(0.3).timeout


## How many parts wear: nothing (original texture), flat plastic, or the paint shader.
func _count() -> Array:
	var n := [0, 0, 0]
	for k in main.kit.parts:
		var m = (main.kit.parts[k] as MeshInstance3D).material_override
		n[0 if m == null else (2 if m is ShaderMaterial else 1)] += 1
	return n


func _original(kit) -> bool:
	for k in kit.parts:
		if (kit.parts[k] as MeshInstance3D).get_surface_override_material(0) != kit._albedo_mat:
			return false
	return true


func _kit(id: String) -> void:
	var save := "user://build_%s.json" % id
	for choice in ["unpainted", "prepainted"]:
		if FileAccess.file_exists(save):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(save))
		await _start(id)
		var kit = main.kit
		var wf = main.wf
		var total: int = kit.total()
		var tag := "%s/%s: " % [id, choice]
		_check(wf.finish == "" and wf._ask != null, tag + "a new kit asks for the finish")
		_check(not wf.box.lid_open, tag + "box cannot be opened before answering")
		wf.choose_finish(choice)
		await process_frame
		_check(wf._ask == null and _original(kit), tag + "dialog closed, textured surface material in place")
		var colours: Array = []
		for rn in kit.runner_color:
			colours.append((kit.runner_color[rn] as Color).to_html(false))
		if choice == "unpainted":
			_check(_count() == [0, total, 0], tag + "all plastic before the build %s" % str(_count()))
			_check(not wf.box._proxy_parts.is_empty() and (wf.box._proxy_parts[0][0] as MeshInstance3D).material_override != null, tag + "bag copies are plastic")
			print(id, " runner colours ", colours)
		else:
			_check(_count() == [total, 0, 0], tag + "no overrides %s" % str(_count()))
			_check((wf.box._proxy_parts[0][0] as MeshInstance3D).material_override == null, tag + "bag copies are textured")
		# reload: the choice stays, no dialog
		await _start(id)
		kit = main.kit
		wf = main.wf
		_check(wf.finish == choice and wf._ask == null, tag + "choice restored after reload")
		_check(_count() == ([0, total, 0] if choice == "unpainted" else [total, 0, 0]), tag + "materials restored %s" % str(_count()))
		kit.auto_place_all()
		await create_timer(0.6).timeout
		if choice == "unpainted":
			_check(kit.paint_pending() and _count() == [0, 0, total], tag + "paint coat on the finished build %s" % str(_count()))
			kit.debug_finish_coat()
			var sprayed: int = _count()[0]
			_check(sprayed > 0, tag + "first coat restores original parts")
			# half-way save and reload keeps sprayed parts original
			wf.save()
			await _start(id)
			kit = main.kit
			wf = main.wf
			await create_timer(0.3).timeout
			_check(_count()[0] == sprayed, tag + "sprayed parts stay original after reload (%d, %s)" % [sprayed, str(_count())])
			var guard := 0
			while kit.paint_pending() and guard < 20:
				kit.debug_finish_coat()
				guard += 1
			_check(_count() == [total, 0, 0] and _original(kit) and not kit.finish_pending(), tag + "fully painted = original %s" % str(_count()))
		else:
			_check(not kit.finish_pending() and _count() == [total, 0, 0], tag + "nothing to paint")
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save))


func _run() -> void:
	var ids: Array = OS.get_cmdline_user_args()
	if ids.is_empty():
		ids = KitDefs.IDS
	for id in ids:
		await _kit(String(id))
	print("RESULT ", "PASS" if fails.is_empty() else "FAIL %d" % fails.size())
	quit(0 if fails.is_empty() else 1)
