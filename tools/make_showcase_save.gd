extends SceneTree
## Writes a showcase save (all 15 kits owned and built, in storage, ready for the photo tent) to user://.
##   godot --headless --path <isolated copy> -s tools/make_showcase_save.gd
func _initialize() -> void:
	var ids := []
	for d in DirAccess.get_directories_at("res://assets/kits"):
		if FileAccess.file_exists("res://assets/kits/%s/%s_blockout.glb" % [d, d]):
			ids.append(d)
	ids.sort()
	var eco := Economy.new()
	eco.money = 20000
	eco.followers = 400
	eco.kits_built = ids.size()
	eco.owned = ids.duplicate()
	eco.save()
	var col := Collection.open(eco)
	col.models.clear()
	col.builds.clear()
	for id in ids:
		col.add_model(id, "prepainted", "storage")
	col.save()
	print("showcase save: ", ids.size(), " models ", ids)
	quit()
