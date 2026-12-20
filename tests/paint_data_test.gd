extends SceneTree
## Painting data and coat logic, headless: godot --headless --path . -s tests/paint_data_test.gd -- lion
var fails := 0


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _init() -> void:
	var id := "lion"
	for a in OS.get_cmdline_user_args():
		id = a
	var inp := PaintData.inputs_for(id)
	var d := PaintData.load_for(id, inp["modules"], inp["meshes"], inp["tex"])
	check(d != null, "data loads and matches the kit (%s)" % PaintData.last_error)
	if d == null:
		quit(1)
		return
	check(d.modules.size() == (inp["modules"] as Array).size(), "module count follows the kit (%d)" % d.modules.size())
	# a changed module split, geometry or texture is refused
	var bad: Array = (inp["modules"] as Array).duplicate(true)
	var moved: String = bad[0]["parts"].pop_back()
	bad[1]["parts"].append(moved)
	check(PaintData.load_for(id, bad, inp["meshes"], inp["tex"]) == null, "a different module split is refused: " + PaintData.last_error)
	check(PaintData.load_for(id, inp["modules"], inp["meshes"], ImageTexture.create_from_image(Image.create(1024, 1024, false, Image.FORMAT_RGB8))) == null, "a different texture size is refused: " + PaintData.last_error)
	var other := Image.create(int(inp["tex"].get_width()), int(inp["tex"].get_height()), false, Image.FORMAT_RGB8)
	other.fill(Color(0.3, 0.2, 0.1))
	check(PaintData.load_for(id, inp["modules"], inp["meshes"], ImageTexture.create_from_image(other)) == null, "a different texture (material hash) is refused: " + PaintData.last_error)
	var fewer: Dictionary = (inp["meshes"] as Dictionary).duplicate()
	fewer.erase(fewer.keys()[0])
	check(PaintData.load_for(id, inp["modules"], fewer, inp["tex"]) == null, "a missing part is refused")
	# coat logic on every module: a fake pick map that shows every eligible texel straight on
	for i in d.modules.size():
		var c := PaintCoat.new(d, i)
		var req := c.required()
		check(req.size() <= PaintData.COLORS and c.progress() < 1.0 or req.is_empty(), "%s: %d required colours, fresh coat not finished" % [d.modules[i]["name"], req.size()])
		var w := 512
		var lookup := PackedInt32Array()
		lookup.resize(w * w)
		lookup.fill(-1)
		for k in PaintData.N:
			if c.ref[k] != 0:
				lookup[k] = k
		# colour by colour: a normal stroke only touches the selected bottle
		if req.size() >= 2:
			var j0: int = req[0]
			var j1: int = req[1]
			c.spray(lookup, w, w, Vector2(256, 256), 400, 255, j0)
			check(c.complete[j0] or c.percent(j0) > 0.0, "%s: bottle %d took paint" % [d.modules[i]["name"], j0])
			var leak := 0
			for k in PaintData.N:
				if c.data.labels[k] != j0 and c.state[2 * k + 1] != 0 and not c.complete[c.data.labels[k]]:
					leak += 1
			check(leak == 0, "%s: no leakage onto other colours" % d.modules[i]["name"])
			check(not c.complete[j1] or c.total[j1] == 0, "%s: other bottle untouched" % d.modules[i]["name"])
		for j in req:
			c.spray(lookup, w, w, Vector2(256, 256), 400, 255, j)
			c.spray(lookup, w, w, Vector2(128, 128), 400, 255, j)
		check(c.is_finished(), "%s: finishes after every bottle is sprayed" % d.modules[i]["name"])
		var rec := c.save()
		check(bool(rec.get("done", false)), "%s: a finished coat saves as a flag" % d.modules[i]["name"])
	# partial coat: save / load round trip and undo
	var c2 := PaintCoat.new(d, 0)
	var req2 := c2.required()
	var look := PackedInt32Array()
	look.resize(512 * 512)
	look.fill(-1)
	var mid: Array = []
	for k in PaintData.N:
		if c2.ref[k] != 0 and d.labels[k] == req2[0]:
			look[k] = k
			mid.append(k)
	var centre: int = mid[mid.size() / 2]
	c2.snapshot()
	c2.spray(look, 512, 512, Vector2(centre % 512, centre / 512), 30, 40, req2[0])
	var before := c2.amount[req2[0]]
	check(before > 0, "a small dab adds paint (%d)" % before)
	var rec2 := c2.save()
	var c3 := PaintCoat.new(d, 0)
	check(c3.load_saved(rec2) and c3.amount[req2[0]] == before, "partial coat survives save and load")
	check(c2.undo() and c2.amount[req2[0]] == 0, "undo restores the stroke")
	print("FAILS ", fails)
	quit(1 if fails > 0 else 0)
