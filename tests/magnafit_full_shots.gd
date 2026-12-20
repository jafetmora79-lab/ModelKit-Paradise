extends SceneTree
## Windowed screenshots of the full lion kit: scattered and assembled. godot --path . -s res://tests/magnafit_full_shots.gd -- kit=res://assets/kits/lion_magnafit_full/
const OUT := "C:/Users/Themo/Documents/ModelKit-Paradise/docs/magnafit/"
func shot(name: String) -> void:
	for i in 4:
		await process_frame
	root.get_viewport().get_texture().get_image().save_png(OUT + "phase5_" + name + ".png")

func _init() -> void:
	var b := MagnaFitBench.new()
	root.add_child(b)
	await process_frame
	b.update_cam()
	await shot("1_scattered")
	b.scatter(3)
	b.headless = true   # instant seating: the 0.14 s tween would make children seat against a parent that has not arrived yet
	var g := 0
	while not b.complete() and g < 60:
		g += 1
		var c: Dictionary = b.next_step()
		if c.is_empty():
			break
		b.straighten(c["child"])
		var want := b.fit.seat_xf(c, b.parent_now(c))
		(b.parts[c["child"]] as MeshInstance3D).transform = want
		b.drop(c["child"])
	b.headless = false
	for i in 40:
		await process_frame
	b.focus = b.kit.to_global(Vector3(0.02, 0.0, 0.0))
	for v in [[0.6, -0.25, 6.0], [-0.9, -0.2, 6.0], [1.57, -0.05, 6.0], [0.0, -1.3, 6.0]]:
		b.yaw = v[0]; b.pitch = v[1]; b.dist = v[2]; b.update_cam()
		await shot("2_assembled_%d" % int(v[0] * 10))
	quit(0)
