extends SceneTree
## Shared small-part rule for all kits. Prints the child -> parent map that is stored in scripts/part_merge.gd.
##   godot --headless --path . -s tools/merge_small_parts.gd
## A part is "tiny" by its size relative to its own kit, not by an absolute size:
##   volume < 3% of the kit's median part, or (longest side < 3% of the kit diagonal and volume < 5% of the median).
## Functional parts (eyes, cockpit, canopy, window, core, sensor, lens, hinge, axle) are never merged.
## It folds into the connected part (shared connector marker) of the same module, else the nearest part of the same module.
const KEEP := ["eye", "cockpit", "canopy", "window", "core", "sensor", "lens", "hinge", "axle"]


func _initialize() -> void:
	PartMerge.disabled = true
	var out := {}
	for id in KitDefs.IDS:
		if id == "wolf":
			continue
		var kd := KitDefs.pipeline_data(id)
		var sc: Node3D = (load("res://assets/kits/%s/%s_blockout.glb" % [id, id]) as PackedScene).instantiate()
		var box := {}
		var all := AABB()
		var first := true
		var stack := [sc]
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			for c in n.get_children():
				stack.append(c)
			if n is MeshInstance3D:
				var mi := n as MeshInstance3D
				var t := Transform3D.IDENTITY
				var cur: Node = mi
				while cur != sc and cur != null:
					t = (cur as Node3D).transform * t
					cur = cur.get_parent()
				var b: AABB = t * mi.get_aabb()
				box[String(mi.name)] = b
				all = b if first else all.merge(b)
				first = false
		var vols := []
		for k in box:
			vols.append((box[k] as AABB).get_volume())
		vols.sort()
		var med: float = vols[vols.size() / 2]
		var diag := all.size.length()
		var tiny := []
		for k in box:
			var b: AABB = box[k]
			var vr := b.get_volume() / med
			var md := maxf(b.size.x, maxf(b.size.y, b.size.z)) / diag
			if (vr < 0.03 or (md < 0.03 and vr < 0.05)) and not KEEP.any(func(w): return String(k).to_lower().contains(w)):
				tiny.append(k)
		var map := {}
		for k in tiny:
			var mod: String = kd["modules"].get(k, "")
			var best := ""
			var best_v := -1.0
			for m in kd["markers"]:                       # a connected part of the same module, the biggest one
				var other := ""
				if m["a"] == k:
					other = m["b"]
				elif m["b"] == k:
					other = m["a"]
				if other == "" or tiny.has(other) or kd["modules"].get(other, "") != mod:
					continue
				var v: float = (box[other] as AABB).get_volume()
				if v > best_v:
					best_v = v
					best = other
			if best == "":                                 # else the nearest non-tiny part of the module
				var d := 1e9
				for o in box:
					if o == k or tiny.has(o) or kd["modules"].get(o, "") != mod:
						continue
					var dd: float = ((box[o] as AABB).get_center()).distance_to((box[k] as AABB).get_center())
					if dd < d:
						d = dd
						best = o
			if best != "":
				map[k] = best
		if not map.is_empty():
			out[id] = map
		print("%s: %d tiny -> %s" % [id, tiny.size(), map])
	print("JSON ", JSON.stringify(out))
	quit()
