extends SceneTree
## Frame dump for demo GIFs. godot --path . -s res://tests/magnafit_gif_frames.gd -- kit=res://assets/kits/lion_magnafit_full/ out=<dir>
var out := ""
var n := 0
func snap() -> void:
	await process_frame
	await process_frame
	root.get_viewport().get_texture().get_image().save_png("%s/f%04d.png" % [out, n])
	n += 1

func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.substr(4)
	var b := MagnaFitBench.new()
	root.add_child(b)
	await process_frame
	b.update_cam()
	b.set_difficulty("relaxed")
	for i in 6:
		await snap()
	var steps := 11
	for s in steps:
		var c: Dictionary = b.next_step()
		if c.is_empty():
			break
		var p: String = c["child"]
		var mi: MeshInstance3D = b.parts[p]
		var start := mi.transform
		var want := b.fit.seat_xf(c, b.parent_now(c))
		var up := Vector3(0, 0.12, 0)
		b.held = p
		b.sel = p
		for f in 16:
			var t := float(f) / 15.0
			var e := t * t * (3.0 - 2.0 * t)
			var xf := start.interpolate_with(want, e)
			xf.origin = start.origin.lerp(want.origin, e) + up * sin(PI * e)
			if t > 0.8:
				xf.origin = start.origin.lerp(want.origin, e)
			mi.transform = xf
			b.move_dir = (want.origin - start.origin).normalized() * 0.02
			b._update_marker()
			b._refresh_hud()
			await snap()
		mi.transform = want
		b.drop(p)
		for f in 4:
			await snap()
	# finish the rest instantly, then turntable
	b.headless = true
	var g := 0
	while not b.complete() and g < 60:
		g += 1
		var c2: Dictionary = b.next_step()
		if c2.is_empty():
			break
		(b.parts[c2["child"]] as MeshInstance3D).transform = b.fit.seat_xf(c2, b.parent_now(c2))
		b.drop(c2["child"])
	b.headless = false
	for i in 30:
		await process_frame
	b.focus = b.kit.to_global(Vector3(0.02, 0.0, 0.0)); b.dist = 5.5; b.pitch = -0.3
	var turn_start := n
	for f in 60:
		b.yaw = 0.2 + TAU * f / 60.0
		b.update_cam()
		await snap()
	print("FRAMES ", n, " turn_start ", turn_start)
	quit(0)
