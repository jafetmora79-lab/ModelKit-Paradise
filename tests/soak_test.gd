extends SceneTree
## Unattended long run: stations, manual, streams, storage and bench, cabinet lights, computer apps, saving, reloading and
## switching Career/Sandbox through the title screen. One CSV line per cycle. Needs a window for frame times and an empty
## throwaway save folder.
##   godot --resolution 1280x720 --path . -s tests/soak_test.gd -- <minutes> <out.csv>
var main: Node
var csv: FileAccess
var cycle := 0
var problems := 0
var _worst := 0.0
var _sum := 0.0
var _frames := 0
var _last := 0
var _step := ""
var _worst_at := ""


func wait(s: float) -> void:
	await create_timer(s).timeout


func _tick() -> void:
	var now := Time.get_ticks_usec()
	if _last > 0 and not FrameBudget.loading:
		var ms := (now - _last) / 1000.0
		if ms > _worst:
			_worst = ms
			_worst_at = _step
		_sum += ms
		_frames += 1
	_last = now


func expect(c: bool, what: String) -> void:
	if not c:
		problems += 1
		print("SOAK PROBLEM cycle %d: %s" % [cycle, what])


func settle() -> void:
	for i in 8000:
		if main.get("wf") != null and main.wf != null and main.wf.box != null and main.hub != null and not FrameBudget.loading:
			break
		await process_frame
	await wait(1.0)


func boot(kit: String) -> void:
	KitDefs.selected = kit
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await settle()


## Quit to the title screen and come back in the other game, as the pause menu's "Title screen" does.
func switch_mode() -> void:
	main.save_all()
	main.free()
	await wait(0.5)
	root.remove_meta("title_seen")
	KitDefs.selected = ""
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await wait(2.0)
	var title: TitleScreen = null
	for c in main.get_children():
		if c is TitleScreen:
			title = c
	expect(title != null, "title screen shown")
	if title == null:
		return
	var mode := Profile.SANDBOX if Profile.mode == Profile.CAREER else Profile.CAREER
	title._fresh = not Profile.has_save(mode)
	title._choose(mode)
	root.set_meta("title_seen", true)
	await settle()
	expect(Profile.mode == mode, "switched to %s" % mode)


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var minutes := float(args[0]) if args.size() > 0 else 30.0
	csv = FileAccess.open(args[1] if args.size() > 1 else "user://soak.csv", FileAccess.WRITE)
	csv.store_line("cycle,minute,mode,kit,static_mb,vram_mb,nodes,orphans,objects,avg_frame_ms,worst_frame_ms,draws,problems,worst_during")
	root.set_meta("title_seen", true)
	for mode in [Profile.CAREER, Profile.SANDBOX]:
		Profile.mode = mode
		Economy.new().reset_all()
	Profile.mode = Profile.CAREER
	process_frame.connect(_tick)
	await boot("wolf")
	var start := Time.get_ticks_msec()
	var money_seen := {}
	while Time.get_ticks_msec() - start < minutes * 60000.0:
		cycle += 1
		var hub: StationHub = main.hub
		var wb: Workbench = main.wf
		if main.col.models.size() < 3:
			main.col.add_model(KitDefs.IDS[cycle % KitDefs.IDS.size()], "prepainted", "storage")
			main.col.save()
		var uid: String = main.col.models[cycle % main.col.models.size()]["uid"]
		# stations
		_step = "stations"
		hub.show_room()
		await wait(1.0)
		for id in ["computer", "shelves", "organizer", "cabinet"]:
			hub.go(id)
			await wait(1.2)
			expect(hub.current == id, "station %s (%s)" % [id, hub.current])
		# cabinet: place, change the lighting, take down
		_step = "cabinet"
		var slot := Collection.slot_id(cycle % hub.room.display_slots().size())
		if main.col.in_slot(slot).is_empty() and main.col.move(uid, "cabinet", slot):
			hub.refresh_world()
		main.col.leds["0"] = {"on": cycle % 2 == 0, "color": ["83f5ff", "ff741a", "ffffff"][cycle % 3], "level": 0.4 + 0.2 * (cycle % 3)}
		hub.room.set_compartment_light(1 + cycle % 18, cycle % 2 == 0)
		hub.refresh_world()
		await wait(1.0)
		# computer applications
		_step = "computer"
		hub.go("computer", "market")
		await wait(1.0)
		var pc := hub.station as StationComputer
		if pc != null:
			for app in pc.os.apps.keys():
				_step = "app " + app
				pc.os.open(app)
				await wait(0.3)
		# painting and photography with a stored model
		_step = "paint and photo"
		main.col.move(uid, "storage")
		_step = "claim"
		hub.claim(uid, "paint")
		_step = "paint station"
		hub.go("paint", uid)
		await wait(1.5)
		_step = "photo station"
		hub.go("photo", uid)
		await wait(2.0)
		_step = "send home"
		hub.send_home(uid)
		_step = "to bench"
		hub.to_bench()
		await wait(1.5)
		# manual, stream, pause menu
		_step = "manual and stream"
		if wb.finish == "":
			wb.choose_finish("prepainted")
		if not wb.lid_on or wb.unwrap == null:
			wb.toggle_manual()
			await wait(0.8)
			wb.manual.turn(1)
			await wait(0.4)
			wb.toggle_manual()
		wb.stream_start()
		for i in 10:
			main.stream._process(3.0)
		await wait(2.0)
		var paid: Dictionary = main.stream.end()
		expect(not main.stream.is_live(), "stream ended")
		expect(main.stream.end().is_empty(), "a stream is only summed up once")
		# save and reload
		_step = "save and reload"
		var before := [main.economy.money, main.economy.followers, main.col.models.size()]
		main.save_all()
		var fresh := Economy.new()
		fresh.load_save()
		expect(fresh.money == before[0] and fresh.followers == before[1] and Collection.open(fresh).models.size() == before[2], "save reads back as written")
		if cycle % 3 == 0:
			await switch_mode()
		elif cycle % 4 == 0:
			main.free()
			await wait(0.3)
			await boot(["wolf", "rhino"][cycle / 4 % 2] if Profile.sandbox() else "wolf")
		var line := [cycle, snappedf((Time.get_ticks_msec() - start) / 60000.0, 0.1), Profile.mode, String(main.kit.def["id"]),
			int(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0), int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0),
			int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)), int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
			int(Performance.get_monitor(Performance.OBJECT_COUNT)), snappedf(_sum / maxi(_frames, 1), 0.1), snappedf(_worst, 0.1),
			int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)), problems, _worst_at]
		csv.store_line(",".join(line.map(func(v): return str(v))))
		csv.flush()
		_sum = 0.0
		_worst = 0.0
		_frames = 0
	print("SOAK done: %d cycles, %d problems" % [cycle, problems])
	quit(0 if problems == 0 else 1)
