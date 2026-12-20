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
	print("MFTEST parts ", n, " connections ", b.fit.conns.size(), " roots ", b.fit.roots)
	ok(n == 12, "12 parts loaded")
	ok(b.fit.conns.size() == 10, "10 connections")
	var mesh_ids := {}
	for p in b.parts:
		mesh_ids[p] = (b.parts[p] as MeshInstance3D).mesh.get_rid()
	# 1. every child has a parent and chain depth is consistent
	for c in b.fit.conns:
		ok(b.fit.rest.has(c["child"]) and b.fit.rest.has(c["parent"]), "conn parts exist " + c["id"])
	# 2. correct part, small offset, standard: accepted and lands EXACTLY on the rest transform
	b.set_difficulty("standard")
	var first: Dictionary = b.next_step()
	var child: String = first["child"]
	place_at_seat(b, child, Vector3(0.002, 0.0, 0.0))
	var j := b.drop(child)
	ok(j["result"] == "ok", "correct part within tolerance accepted (%s)" % j["result"])
	var want := b.fit.seat_xf(first, b.parent_now(first))
	ok((b.parts[child] as MeshInstance3D).transform.is_equal_approx(want), "seated transform exact")
	ok((b.parts[child] as MeshInstance3D).transform.origin.distance_to(want.origin) < 1e-6, "no accumulated error")
	# 3. wrong orientation rejected
	b.scatter(3)
	var c0: Dictionary = b.next_step()
	place_at_seat(b, c0["child"], Vector3.ZERO, 40.0)
	j = b.drop(c0["child"])
	ok(j["result"] == "wrong_orientation", "40 deg twist rejected (%s)" % j["result"])
	ok(not b.is_seated[c0["child"]], "rejected part not seated")
	# 3b. small twist inside tolerance accepted, but expert rejects
	b.set_difficulty("expert")
	place_at_seat(b, c0["child"], Vector3.ZERO, 8.0)
	j = b.judge(c0["child"])
	ok(j["result"] == "wrong_orientation", "8 deg twist rejected at expert (%s)" % j["result"])
	b.set_difficulty("relaxed")
	place_at_seat(b, c0["child"], Vector3.ZERO, 20.0)
	j = b.judge(c0["child"])
	ok(j["result"] == "ok", "20 deg twist accepted at relaxed (%s)" % j["result"])
	# 3c. position tolerance ordering
	b.set_difficulty("expert")
	place_at_seat(b, c0["child"], Vector3(0.008, 0, 0))
	ok(b.judge(c0["child"])["result"] != "ok", "8 mm off rejected at expert")
	b.set_difficulty("relaxed")
	place_at_seat(b, c0["child"], Vector3(0.008, 0, 0))
	ok(b.judge(c0["child"])["result"] == "ok", "8 mm off accepted at relaxed")
	b.set_difficulty("standard")
	# 4. wrong part in an open seat
	var others: Array = []
	for c in b.fit.conns:
		if c["child"] != c0["child"] and not b.is_seated[c["child"]] and not b.is_seated[c["parent"]]:
			others.append(c["child"])
	var wrong: String = others[0]
	var seat0 := b.fit.seat_xf(c0, b.parent_now(c0))
	var wc: Vector3 = (b.parts[wrong] as MeshInstance3D).get_aabb().get_center()
	var wxf := Transform3D(Basis(), Vector3.ZERO)
	var target_c: Vector3 = seat0 * (b.parts[c0["child"]] as MeshInstance3D).get_aabb().get_center()
	wxf.origin = target_c - wc
	(b.parts[wrong] as MeshInstance3D).transform = wxf
	j = b.judge(wrong)
	ok(j["result"] == "wrong_part" or j["result"] == "locked", "wrong part in a seat rejected (%s)" % j["result"])
	# 5. prerequisite: a deeper part cannot seat before its parent
	b.scatter(5)
	var deep: Dictionary = b.fit.conns[b.fit.conns.size() - 1]
	var dchild: String = deep["child"]
	var dparent: String = deep["parent"]
	ok(not b.is_seated[dparent], "deepest parent not seated yet")
	place_at_seat(b, dchild)
	j = b.drop(dchild)
	ok(j["result"] == "locked", "prerequisite enforced (%s)" % j["result"])
	# 5b. approach direction (standard): pulling away from the seat is rejected, expert/standard only
	b.scatter(6)
	var c1: Dictionary = b.next_step()
	place_at_seat(b, c1["child"])
	b.move_dir = -(c1["approach"] as Vector3) * 0.01
	b.set_difficulty("standard")
	j = b.judge(c1["child"])
	ok(j["result"] == "wrong_approach", "pulling away rejected at standard (%s)" % j["result"])
	b.set_difficulty("relaxed")
	ok(b.judge(c1["child"])["result"] == "ok", "approach not enforced at relaxed")
	b.set_difficulty("standard")
	b.move_dir = Vector3.ZERO
	# 6. full assembly in order, each from a slightly off pose
	b.scatter(9)
	var guard := 0
	while not b.complete() and guard < 30:
		guard += 1
		var c: Dictionary = b.next_step()
		if c.is_empty():
			break
		place_at_seat(b, c["child"], Vector3(0.0015, -0.001, 0.001), 5.0, Vector3(0.3, 1, 0.2).normalized())
		var r := b.drop(c["child"])
		ok(r["result"] == "ok", "step %s ok (%s)" % [c["child"], r["result"]])
	ok(b.complete(), "all parts assembled")
	# all seated parts sit exactly on the stored rest transforms (root parts are at rest)
	var maxerr := 0.0
	for p in b.parts:
		var d := ((b.parts[p] as MeshInstance3D).transform.origin - (b.fit.rest[p] as Transform3D).origin).length()
		maxerr = maxf(maxerr, d)
	ok(maxerr < 1e-5, "assembled model equals master (max error " + str(maxerr) + ")")
	# 7. disassembly cascades to dependents and reassembly works
	var removed := b.detach("shoulder_plate_L")
	ok(removed.size() >= 2 and removed.has("shoulder_plate_L"), "detach cascades (%d)" % removed.size())
	ok(b.seated_count() == n - removed.size(), "seated count updated")
	ok(not b.complete(), "model incomplete after detach")
	guard = 0
	while not b.complete() and guard < 30:
		guard += 1
		var c: Dictionary = b.next_step()
		place_at_seat(b, c["child"], Vector3(0.001, 0, 0))
		b.drop(c["child"])
	ok(b.complete(), "reassembled")
	# 7b. mouse-only helpers: Straighten turns a twisted part to the right orientation, turn_held rotates about the centre
	b.detach("toe_armor_L")
	b.scatter(11)
	var sc: Dictionary = b.next_step()
	var sp: String = sc["child"]
	b.held = sp
	var ctr0 := b.part_center(sp)
	b.turn_held(Vector3.UP, 0.5)
	ok(b.part_center(sp).distance_to(ctr0) < 1e-5, "turn_held keeps the part centre")
	b.held = ""
	b.straighten(sp)
	ok(b.fit.rot_error_deg(sc, (b.parts[sp] as MeshInstance3D).transform.basis, b.fit.seat_xf(sc, b.parent_now(sc)).basis) < 0.01, "Straighten gives the correct orientation")
	ok(b.part_center(sp).distance_to(ctr0) < 1e-5, "Straighten keeps the part centre")
	# 8. roots cannot be removed
	ok(b.detach("head_core").is_empty(), "root part cannot be detached")
	# 9. no mesh swapping: every part keeps the very same mesh resource
	var same := true
	for p in b.parts:
		if (b.parts[p] as MeshInstance3D).mesh.get_rid() != mesh_ids[p]:
			same = false
	ok(same, "no mesh replacement during assembly")
	print("MFTEST checks ", checks, " fails ", fails)
	print("MFTEST ", "PASS" if fails == 0 else "FAIL")
	quit()
