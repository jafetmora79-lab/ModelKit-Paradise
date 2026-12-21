class_name AppLive
extends OsApp
## HobbyLive: creator profile, stream status and controls, past stream summaries and the photo portfolio (the old Modelgram profile).

const TABS := ["Dashboard", "Past streams", "Portfolio"]

var tab := "Dashboard"


func title() -> String:
	return "HobbyLive"


func _sm() -> StreamManager:
	return hub().main.stream


func build(root: VBoxContainer) -> void:
	var head := OsUi.flow(root)
	head.add_child(OsIcon.make("camera", 31, Color(HobbyOs.APPS["live"][3], 0.15), HobbyOs.APPS["live"][3]))
	OsUi.label(head, "HobbyLive", "Heading")
	for t in TABS:
		OsUi.chip(head, t, t == tab, func():
			tab = t
			os.refresh()).name = "Tab" + t.replace(" ", "")
	var body := OsUi.scroll(root)
	match tab:
		"Past streams": _history(body)
		"Portfolio": (os.apps["modelgram"] as AppModelgram)._profile(body)
		_: _dashboard(body)


func _stat(row: Control, label: String, value: String, amber := false) -> void:
	var box := OsUi.card(row, OsUi.SURFACE, 10)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	var v := OsUi.label(box, value, "Money" if amber else "Heading")
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	OsUi.label(box, label, "Muted").horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _dashboard(body: VBoxContainer) -> void:
	var m := eco().stream_meta
	var row := OsUi.hbox(body, 10)
	var who := OsUi.card(row, OsUi.SURFACE_2, 10)
	OsUi.label(who, String(col().social["name"]), "Heading", true)
	OsUi.label(who, "Creator  ·  %s" % eco().rank_name(), "Muted")
	_stat(row, "Followers", str(eco().followers))
	_stat(row, "Lifetime earnings", "$%.0f" % float(m.get("earned", 0.0)), true)
	_stat(row, "Streams", str(int(m.get("streams", 0))))
	var sm := _sm()
	var kit_id := String(hub().wf.def["id"]) if hub().wf != null else ""
	var title_ := String(KitDefs.get_def(kit_id)["title"]) if kit_id != "" else ""
	var stage := OsUi.card(body, OsUi.SURFACE, 10)
	var line := OsUi.hbox(stage, 18)
	if kit_id != "" and os.size.x >= 910:
		var cover := OsUi.picture(line, AppMarket.art(kit_id), Vector2(320, 166))
		cover.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var st := OsUi.vbox(line, 8)
	st.name = "StreamStatus"
	st.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	st.alignment = BoxContainer.ALIGNMENT_CENTER
	if sm.is_live():
		var s := sm.s
		var t := int(s.get("t", 0.0))
		OsUi.label(st, ("PAUSED" if sm.is_paused() else "LIVE") + "  -  %s" % title_, "Heading")
		OsUi.label(st, "%02d:%02d   %d viewers   $%.2f earned   +%d followers   streak %d (x%s)" % [t / 60, t % 60, int(s["viewers"]), float(s["money"]),
			int(s["fol_paid"]), int(s["streak"]), String.num(StreamManager.streak_mult(int(s["streak"])), 2)], "Muted", true)
		var br := OsUi.flow(st)
		if sm.is_paused():
			OsUi.button(br, "Resume stream", func():
				sm.resume()
				os.refresh(), "Primary").name = "ResumeStream"
		else:
			OsUi.button(br, "Pause stream", func():
				sm.pause()
				os.refresh()).name = "PauseStream"
		OsUi.button(br, "End stream", func():
			sm.end()
			os.refresh(), "Danger").name = "EndStream"
	else:
		OsUi.label(st, "OFFLINE", "Accent")
		OsUi.label(st, title_ if title_ != "" else "No build selected", "Display", true)
		var can: bool = hub().wf != null and not hub().wf.done
		OsUi.label(st, ("Earn money and followers as you cut, connect and finish each section.") if can else "Open a kit at the workbench, then start a stream.", "Muted", true)
		var b := OsUi.button(st, "Start Stream", func():
			hub().wf.stream_start()
			os.refresh(), "Primary", can)
		b.name = "StartStream"
		b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var goal := _next_goal()
	if goal != "":
		OsUi.label(body, goal, "Muted", true)
	OsUi.label(body, "Simulated stream only. No video is recorded or shared. Offline builds earn less.", "Muted", true)


func _next_goal() -> String:
	for id in KitDefs.IDS:
		var need := int(KitDefs.get_def(id)["need_followers"])
		if not eco().has_kit(id) and need > eco().followers:
			return "Next collection: %s unlocks at %d followers (%d to go)." % [KitDefs.get_def(id)["title"], need, need - eco().followers]
	return ""


func _history(body: VBoxContainer) -> void:
	var hist: Array = eco().stream_meta.get("history", [])
	if hist.is_empty():
		OsUi.label(body, "No streams yet. Start one from the Dashboard and build your kit live.", "Muted", true)
		return
	for h in hist:
		var c := OsUi.card(body, OsUi.SURFACE, 12)
		var r := OsUi.flow(c, 16)
		var name_ := String(KitDefs.get_def(String(h["kit"]))["title"]) if KitDefs.IDS.has(String(h["kit"])) else "Stream"
		var left := OsUi.vbox(r, 0)
		OsUi.label(left, name_ + ("" if bool(h.get("done", false)) else "  (not finished)"), "Heading")
		var t := int(h.get("t", 0))
		OsUi.label(left, "%d:%02d  -  %s" % [t / 60, t % 60, ("grade " + String(h["rating"])) if String(h.get("rating", "")) != "" else "stopped early"], "Muted")
		_stat(r, "Earned", "$%.2f" % float(h["money"]), true)
		_stat(r, "Followers", "+%d" % int(h["followers"]))
		_stat(r, "Peak viewers", str(int(h["peak"])))
		_stat(r, "Average", str(int(h.get("average", 0))))
		_stat(r, "Best streak", str(int(h["best"])))
