extends SceneTree
## Writes the Azure Emperor review save: career with the kit unlocked and one sealed box on the shelf.
## Run with APPDATA pointing at an empty review folder, never at the real one:
##   godot --headless --path . -s tools/dragon/review_save.gd
func _initialize() -> void:
	Profile.mode = "career"
	var eco := Economy.new()
	eco.money = 5000
	eco.followers = 500
	eco.owned = ["wolf", "rex", "azure_emperor"]
	eco.save()
	var col := Collection.open(eco)
	col.builds.clear()
	col.stock = {"azure_emperor": 1}
	col.save()
	print("review save written: ", ProjectSettings.globalize_path("user://"), " stock ", col.stock)
	quit()
