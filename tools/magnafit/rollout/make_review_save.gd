extends SceneTree
## Review build only: a separate save with wolf + the eight MagnaFit kits owned, one sealed box and one finished model of each, money for paints.
##   APPDATA=<review_saves> godot --headless --path <project> -s res://tools/magnafit/rollout/make_review_save.gd   (never run against the real profile)
func _initialize() -> void:
	var ids := ["wolf", "lion", "rhino", "scorpion", "cheetah", "hyena", "panther", "bull", "lobster"]
	var eco := Economy.new()
	eco.money = 20000
	eco.followers = 400
	eco.owned = ids.duplicate()
	eco.save()
	var col := Collection.open(eco)
	col.models.clear()
	col.builds.clear()
	for id in ids:
		col.stock[id] = 1
		col.add_model(id, "prepainted", "storage")
	col.save()
	print("review save: ", ids.size(), " kits, user dir ", ProjectSettings.globalize_path("user://"))
	quit()
