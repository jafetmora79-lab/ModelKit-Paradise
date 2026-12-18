extends SceneTree
## Headless report: box footprint, bag and runner sizes per kit (usage: -s tests/packaging_report.gd -- wolf rex ...). Footprint must read 40 x 28 cm.
func _initialize() -> void:
	_run()
func _run() -> void:
	var ids: Array = OS.get_cmdline_user_args()
	for id in ids:
		KitDefs.selected = id
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://build_%s.json" % id))
		var main: Node = load("res://scenes/main.tscn").instantiate()
		root.add_child(main)
		var t := 0
		while (main.get("wf") == null or main.wf.box == null) and t < 3000:
			await process_frame
			t += 1
		var b = main.wf.box
		print("SIZE %s Vector3(%.3f, %.3f, %.3f)" % [id, b.box_w, b.box_h, b.box_d])
		var bags := []
		for i in b.bags_def.size():
			bags.append("%.0fx%.0f" % [b._bag_w[i] * 2.25, b._bag_half[i] * 2.0 * 2.25])
		print("BOX %-11s box %.0f x %.0f x %.0f cm  lid %.0f x %.0f  bags %s  bag_t %s" % [id, b.box_w * 2.25, b.box_d * 2.25, b.box_h * 2.25, b.lid_size().x * 2.25, b.lid_size().z * 2.25, bags, b._bag_t.map(func(t): return snappedf(t * 2.25, 0.1))])
		var big := []
		for rn in main.wf.kit.runner_nodes:
			var meshes: Array = []
			b._collect(main.wf.kit.runner_nodes[rn] as Node3D, Transform3D.IDENTITY, meshes)
			for k in main.wf.kit.runner_parts[rn]:
				meshes.append([(main.wf.kit.parts[k] as MeshInstance3D).mesh, main.wf.kit.tray_xf[k]])
			var bb := AABB()
			var first := true
			for m in meshes:
				var a: AABB = (m[1] as Transform3D) * (m[0] as Mesh).get_aabb()
				bb = a if first else bb.merge(a)
				first = false
			big.append("%s:%.0fx%.0f(%dp)" % [rn, bb.size.x * 2.25, bb.size.z * 2.25, main.wf.kit.runner_parts[rn].size()])
		print("RUN %-11s %s" % [id, " ".join(big)])
		main.queue_free()
		await process_frame
	quit(0)
