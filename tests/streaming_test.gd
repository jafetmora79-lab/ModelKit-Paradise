extends SceneTree
## HobbyLive audience: truthful chat, averages, summary, no duplicate rewards. No save folder needed.
var ok := true


func _initialize() -> void:
	_run()


func check(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	ok = ok and cond


func _run() -> void:
	await process_frame
	var talk := StreamChat.new()
	talk.context(["newkit"], {"kit": "Wolf"})
	var bad := []
	for ev in StreamChat.LINES:
		for i in 60:
			var line := talk.pick(ev, {"part": "tail", "colour": "red paint", "n": "5"}, i * 200.0)
			if line.is_empty():
				continue
			var t := String(line[1])
			if "{" in t or "remember when" in t or "going to paint" in t or "relax to" in t:
				bad.append(t)
	check(bad.is_empty(), "no line claims what did not happen %s" % str(bad.slice(0, 3)))
	var a := talk.pick("join", {}, 100000.0)
	var b := talk.pick("join", {}, 100001.0)
	check(a[1] != b[1], "no immediate repeat")
	var ascii := true
	for ev in StreamChat.LINES:
		for l in StreamChat.LINES[ev]:
			for ch in String(l[1]):
				ascii = ascii and ch.unicode_at(0) < 128
	check(ascii, "chat is ASCII")

	var eco := Economy.new()
	var sm := StreamManager.new()
	sm.eco = eco
	root.add_child(sm)
	var ends := []
	sm.ended.connect(func(r): ends.append(r))
	sm.start("wolf", 30, 6, 0, [])
	for i in 29:
		sm.on_join("a%d" % i)
	sm.on_step("0", "Front legs")
	sm.on_paint("Head", "Head", "red paint", 3)
	sm.on_paint("Head", "Head", "red paint", 3)
	for i in 600:
		sm._process(0.5)
	var money := eco.money
	var r: Dictionary = sm.end()
	check(ends.size() == 1 and int(r["average"]) > 0 and int(r["average"]) <= int(r["peak"]) and int(r["painted"]) == 1, "summary: average %d, peak %d, painted once" % [r["average"], r["peak"]])
	check(int(r["progress"]) == 100 and (r["highlights"] as Array).size() > 1, "summary: progress and highlights")
	check(sm.end().is_empty() and ends.size() == 1, "ending twice does nothing")
	sm.import_state(sm.export_state())
	sm.start("wolf", 30, 6, 0, [])
	for i in 29:
		sm.on_join("a%d" % i)
	sm.on_step("0", "Front legs")
	check(eco.money == money, "nothing is paid twice after stop, reload and restart")
	var slow := sm.viewer_target()
	for i in 2400:
		sm._process(0.5)
	check(sm.viewer_target() >= slow * 0.99, "taking time never loses viewers")
	print("STREAMING " + ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
