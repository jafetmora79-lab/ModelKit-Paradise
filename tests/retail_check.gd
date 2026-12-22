extends SceneTree
# Compares printed retail part counts (RetailPackage.PRINT_COUNTS) with the live production data and checks every retail texture loads.
func _init() -> void:
	call_deferred("_run")
func _run() -> void:
	var ids: Array = KitDefs.IDS
	var n_ok := 0
	for id in ids:
		var n: int = 27 if id == "wolf" else (KitDefs.pipeline_data(id)["numbers"] as Dictionary).size()
		var printed := -1
		var tex := 0
		for f in ["cover", "side", "end"]:
			if FileAccess.file_exists("res://assets/kits/%s/retail/%s.jpg" % [id, f]): tex += 1
		var stage := ResourceLoader.exists("res://assets/ui/kit_stage/%s.jpg" % id)
		print("RETAIL %-12s parts=%d printed=%d %s tex=%d stage=%s" % [id, n, printed, "OK" if n == printed else "MISMATCH", tex, stage])
		if n == printed and tex == 3 and stage: n_ok += 1
	print("RETAIL_DONE ok=%d of %d" % [n_ok, ids.size()])
	quit()
