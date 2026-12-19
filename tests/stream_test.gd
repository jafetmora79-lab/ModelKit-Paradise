extends SceneTree
## HobbyLive logic: rewards, streak, no duplicates, save/resume, completion payout and the economy over all 20 kits.
## Headless, no scene: godot --headless --path . -s tests/stream_test.gd

var fails := 0


func ok(c: bool, msg: String) -> void:
	print(("ok   " if c else "FAIL ") + msg)
	if not c:
		fails += 1


func _mk(kit := "wolf", followers := 0) -> StreamManager:
	var m := StreamManager.new()
	m.eco = Economy.new()
	m.eco.followers = followers
	m.eco.money = 100
	var parts := StationComputer.pieces(kit)
	m.start(kit, parts, 6, 0, [])
	m._rng.seed = 7
	return m


func _initialize() -> void:
	# ---- rewards and unique ids
	var m := _mk()
	var sc := float(m.s["scale"])
	m.on_cut("a#0", "perfect")
	ok(is_equal_approx(float(m.s["actions"]), 1.0 * sc), "perfect cut pays $1 x kit scale (%.2f)" % sc)
	m.on_cut("a#0", "perfect")
	ok(is_equal_approx(float(m.s["actions"]), 1.0 * sc), "the same gate cannot pay twice")
	m.on_cut("b#0", "good")
	var after_good := float(m.s["actions"])
	ok(is_equal_approx(after_good, 1.5 * sc), "good cut pays half")
	ok(int(m.s["streak"]) == 1, "perfect +1, good keeps the streak")
	m.on_cut("c#0", "rough")
	ok(is_equal_approx(float(m.s["actions"]), after_good), "rough cut pays nothing")
	ok(int(m.s["streak"]) == 0, "rough cut breaks the streak")
	var wallet := m.eco.money
	ok(wallet >= 100, "money already earned is never taken away")
	m.on_join("x|y")
	m.on_join("x|y")
	ok(int(m.s["joins"]) == 1, "a connection pays once")
	m.on_correct("c#0")
	m.on_correct("c#0")
	ok((m.s["paid"] as Dictionary).has("fix:c#0") and int(m.s["q_n"]) == 3, "a correction is recorded once")
	var before := float(m.s["money"])
	m.on_step("0")
	m.on_step("0")
	ok(float(m.s["money"]) > before and (m.s["paid"] as Dictionary).has("step:0"), "a finished sub-assembly pays once")
	# ---- streak multiplier steps
	ok(StreamManager.streak_mult(4) == 1.0 and StreamManager.streak_mult(5) == 1.25 and StreamManager.streak_mult(10) == 1.5 and StreamManager.streak_mult(15) == 1.75 and StreamManager.streak_mult(25) == 2.0, "streak multipliers 1 / 1.25 / 1.5 / 1.75 / 2")
	var m2 := _mk()
	for i in 26:
		m2.on_join("j%d" % i)
	ok(int(m2.s["streak"]) == 26 and int(m2.s["best"]) == 26, "connections raise the streak")
	# ---- pause and not streaming pay nothing
	var m3 := _mk()
	m3.pause()
	m3.on_cut("z#0", "perfect")
	ok(float(m3.s["actions"]) == 0.0, "nothing is paid while paused")
	m3.resume()
	m3.on_cut("z#0", "perfect")
	ok(float(m3.s["actions"]) > 0.0, "resuming pays new actions; the paused attempt did not burn the id")
	var idle := StreamManager.new()
	idle.eco = Economy.new()
	idle.on_cut("q#0", "perfect")
	ok(idle.s.is_empty(), "no stream, no event handling")
	# ---- save and resume
	var saved := m.export_state()
	var m4 := StreamManager.new()
	m4.eco = m.eco
	m4.import_state(JSON.parse_string(JSON.stringify(saved)))
	ok(m4.is_paused(), "a saved live stream comes back paused")
	m4.resume()
	var money_before := float(m4.s["money"])
	m4.on_cut("a#0", "perfect")
	m4.on_join("x|y")
	m4.on_step("0")
	ok(float(m4.s["money"]) == money_before, "after save+load nothing pays twice")
	m4.end()
	m4.start("wolf", 27, 6, 0, [])
	m4.on_cut("a#0", "perfect")
	ok(float(m4.s["money"]) == money_before, "restarting the stream does not repay old ids")
	# ---- completion
	var m5 := _mk()
	for i in 10:
		m5.on_cut("g%d" % i, "perfect")
	var r := m5.on_complete(97.0, "S", {}, 600)
	var total := float(r["money"])
	var target := StreamManager.target_total("wolf", 97.0, 0)
	ok(absf(total - target) < 1.0 or total > target, "completion tops the stream up to the target (%.1f of %.1f)" % [total, target])
	ok(m5.on_complete(97.0, "S", {}, 600).is_empty(), "the completion payout is paid once")
	# ---- economy over all 20 kits
	print("--- economy simulation (ratio of kit cost, mean of 40 builds)")
	print("kit          price  parts  poor   avg   exc    scale (money per perfect cut)")
	var worst := [9.0, 0.0, 9.0, 0.0, 9.0, 0.0]
	for id in KitDefs.IDS:
		var res := []
		for prof in ["poor", "avg", "exc"]:
			var acc := 0.0
			var accf := 0.0
			var sc_sum := 0.0
			for run in 40:
				var o := _simulate(id, prof, run)
				acc += o[0]
				accf += o[1]
				sc_sum += o[3]
			res.append([acc / 40.0, accf / 40.0, sc_sum / 40.0])
		var ref := StreamManager.ref_cost(id)
		var sc2 := StreamManager.kit_scale(id, StationComputer.pieces(id), 6)
		print("%-12s %5d %5d  %4.0f%% %4.0f%% %4.0f%%   %5.2f" % [id, int(KitDefs.get_def(id)["price"]), StationComputer.pieces(id), res[0][0] / ref * 100, res[1][0] / ref * 100, res[2][0] / ref * 100, sc2])
		for i in 3:
			var ratio: float = res[i][0] / ref
			worst[i * 2] = minf(worst[i * 2], ratio)
			worst[i * 2 + 1] = maxf(worst[i * 2 + 1], ratio)
	ok(worst[0] >= 0.98 and worst[1] <= 1.2, "poor builds pay %.0f-%.0f%% of cost (target ~100-115%%)" % [worst[0] * 100, worst[1] * 100])
	ok(worst[2] >= 1.28 and worst[3] <= 1.65, "average builds pay %.0f-%.0f%% (target ~130-160%%)" % [worst[2] * 100, worst[3] * 100])
	ok(worst[4] >= 1.75 and worst[5] <= 2.25, "excellent builds pay %.0f-%.0f%% (target ~180-220%%)" % [worst[4] * 100, worst[5] * 100])
	# ---- progression: buy the next kit in a chain after each average build
	var money := 100.0
	var fol := 0
	var chain := []
	var stuck := ""
	for id in KitDefs.IDS:
		var need := int(KitDefs.get_def(id)["need_followers"])
		var price := float(KitDefs.get_def(id)["price"])
		var safety := 0
		while (fol < need or money < price) and safety < 30:
			var o := _simulate("wolf", "avg", 1000 + safety, fol)       # replay the starter kit while waiting
			money += o[0] - 50.0
			fol += int(o[2])
			safety += 1
		if safety >= 30:
			stuck = id
			break
		chain.append([id, safety])
		money -= price
		var o2 := _simulate(id, "avg", 77, fol)
		money += o2[0]
		fol += int(o2[2])
	var replays := ""
	for c in chain:
		if int(c[1]) > 0:
			replays += "%s(+%d) " % [c[0], c[1]]
	print("starter-kit replays needed before each kit: ", replays if replays != "" else "none")
	ok(stuck == "", "an average builder can progress through all 20 kits without getting stuck (%s)" % stuck)
	print("sample scores: ", _simulate("wolf", "poor", 1)[3], " ", _simulate("wolf", "avg", 1)[3], " ", _simulate("wolf", "exc", 1)[3])
	print("final money %.0f followers %d" % [money, fol])
	print("RESULT ", "PASS" if fails == 0 else "FAIL (%d)" % fails)
	quit(1 if fails > 0 else 0)


## One simulated build. Returns [total money, followers gained, followers gained as int, ...]. Skill decides the cut results.
func _simulate(id: String, prof: String, seed_: int, followers := 0) -> Array:
	var m := StreamManager.new()
	m.eco = Economy.new()
	m.eco.followers = followers if followers > 0 else int(KitDefs.get_def(id)["need_followers"])
	m._rng.seed = seed_ * 31 + 5
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_ * 17 + 3
	var parts := StationComputer.pieces(id)
	var steps := 6
	m.start(id, parts, steps, 0, [])
	var pr: Array = {"poor": [0.05, 0.15, 0.40, 0.40], "avg": [0.10, 0.30, 0.40, 0.20], "exc": [0.90, 0.09, 0.01, 0.0]}[prof]     # perfect, good, rough, close/damage
	var fixp: float = {"poor": 0.3, "avg": 0.6, "exc": 1.0}[prof]
	var gsum := 0.0
	var joins_per_step := float(parts) / steps
	var stp := 0
	for i in parts:
		var r := rng.randf()
		var res := "perfect" if r < pr[0] else ("good" if r < pr[0] + pr[1] else ("rough" if r < pr[0] + pr[1] + pr[2] else "damage"))
		m.on_cut("p%d#0" % i, res)
		var gs: float = {"perfect": 100.0, "good": 91.0, "damage": 46.0}.get(res, 60.0)
		if res == "rough" and rng.randf() < fixp:
			m.on_correct("p%d#0" % i)
			gs = 94.0
		gsum += gs
		if i > 0:
			m.on_join("j%d" % i)
		if float(i + 1) >= joins_per_step * (stp + 1) and stp < steps - 1:
			m.on_step("s%d" % stp)
			stp += 1
	var score := gsum / parts
	var out := m.on_complete(score, "", {}, 900)
	return [float(out["money"]), float(out["followers"]), int(out["followers"]), score]
