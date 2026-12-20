extends SceneTree
## Headless MagnaFit checks. godot --headless --path . -s res://tests/magnafit_test.gd
var fails := 0
var checks := 0

func ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond:
		fails += 1
		print("FAIL: ", what)

func place_at_seat(b: MagnaFitBench, p: String, off: Vector3 = Vector3.ZERO, rot_deg: float = 0.0, axis: Vector3 = Vector3.UP) -> void:
	var c := b.fit.conn_for_child(p)
	var want := b.fit.seat_xf(c, b.parent_now(c))
	var xf := want
	if rot_deg != 0.0:
		# turn about the connection point, so only the ROTATION error changes
		var pt: Vector3 = c["child_pt"]
		var world_pt: Vector3 = want * pt
		xf.basis = Basis(axis, deg_to_rad(rot_deg)) * want.basis
		xf.origin = world_pt - xf.basis * pt
	xf.origin += off
	(b.parts[p] as MeshInstance3D).transform = xf

func _init() -> void:
	var b := MagnaFitBench.new()
	b.headless = true
	root.add_child(b)
	await process_frame
	var n := b.parts.size()
	print("MFFULL parts ", n, " connections ", b.fit.conns.size(), " roots ", b.fit.roots)
	ok(n == 38, "38 parts")
	ok(b.fit.conns.size() == 37, "37 connections")
	b.set_difficulty("standard")
	b.scatter(5)
	var guard := 0
	while not b.complete() and guard < 60:
		guard += 1
		var c: Dictionary = b.next_step()
		if c.is_empty():
			break
		place_at_seat(b, c["child"], Vector3(0.001, -0.001, 0.001), 4.0, Vector3(0.3, 1, 0.2).normalized())
		var r := b.drop(c["child"])
		ok(r["result"] == "ok", "step %s (%s)" % [c["child"], r["result"]])
	ok(b.complete(), "all parts assembled")
	var maxerr := 0.0
	for p in b.parts:
		maxerr = maxf(maxerr, ((b.parts[p] as MeshInstance3D).transform.origin - (b.fit.rest[p] as Transform3D).origin).length())
	ok(maxerr < 1e-5, "equals master " + str(maxerr))
	print("MFFULL checks ", checks, " fails ", fails)
	print("MFFULL PASS" if fails == 0 else "MFFULL FAIL")
	quit(0 if fails == 0 else 1)
