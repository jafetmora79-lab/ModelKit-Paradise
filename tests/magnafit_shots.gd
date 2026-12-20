extends SceneTree
## Real (windowed) Godot screenshots of the MagnaFit bench -> docs/magnafit/phase4_*.png
const OUT := "C:/Users/Themo/Documents/ModelKit-Paradise/docs/magnafit/"
func shot(name: String) -> void:
	for i in 4:
		await process_frame
	root.get_viewport().get_texture().get_image().save_png(OUT + "phase4_" + name + ".png")

func at_seat(b: MagnaFitBench, p: String, off: Vector3, rot: float = 0.0) -> void:
	var c := b.fit.conn_for_child(p)
	var want := b.fit.seat_xf(c, b.parent_now(c))
	var pt: Vector3 = c["child_pt"]
	var xf := want
	xf.basis = Basis(Vector3.UP, deg_to_rad(rot)) * want.basis
	xf.origin = want * pt - xf.basis * pt + off
	(b.parts[p] as MeshInstance3D).transform = xf

func _init() -> void:
	var b := MagnaFitBench.new()
	root.add_child(b)
	await process_frame
	b.update_cam()
	await shot("1_start")
	b.focus = b.kit.to_global(Vector3(-0.30, 0.02, -0.02)); b.dist = 3.0; b.yaw = 1.57; b.pitch = -0.15; b.update_cam()
	# nearby valid target: hold the first step's part close to its seat
	var c: Dictionary = b.next_step()
	b.held = c["child"]
	at_seat(b, c["child"], Vector3(0.012, 0.01, 0.0))
	b.move_dir = -(c["approach"] as Vector3) * -0.01
	b._update_marker()
	b._refresh_hud()
	await shot("2_target_nearby")
	# wrong orientation rejection
	at_seat(b, c["child"], Vector3.ZERO, 45.0)
	b.drop(c["child"])
	b._refresh_hud()
	await shot("3_rejected_twist")
	b.focus = b.kit.to_global(Vector3(-0.30, -0.05, -0.02)); b.dist = 5.0; b.yaw = 1.2; b.pitch = -0.25; b.update_cam()
	# assemble about half
	var n := 0
	b.move_dir = Vector3.ZERO
	while not b.complete() and n < 20:
		var s: Dictionary = b.next_step()
		at_seat(b, s["child"], Vector3(0.001, 0.0, 0.0))
		b.headless = true
		b.drop(s["child"])
		b.headless = false
		n += 1
		if n == 5:
			b.say("Midway: %d / %d" % [b.seated_count(), b.parts.size()])
			await shot("4_midway")
	for p in b.parts:
		(b.parts[p] as MeshInstance3D).transform = b.rest_xf(p)
	b.say("Finished")
	b._refresh_hud()
	await shot("5_complete")
	quit()
