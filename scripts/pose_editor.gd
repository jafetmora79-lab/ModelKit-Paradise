class_name PoseEditor
extends RefCounted
## Pose panel for a collection model: presets, per-joint sliders limited by each joint's range, mirror, reset and three saved
## poses per owned model. The pose is stored on the model record (`pose`, `poses`) so the cabinet, the photo tent and the thumbnails
## all show it. It is a physical-model pose: only whole parts turn about their joints, nothing is deformed.

const SLOTS := 3

var hub: StationHub
var uid := ""
var group := ""              # the part group whose sliders are shown
var model_fn: Callable       # () -> Node3D, the model node being shown (to re-pose live)
var on_change: Callable      # called after every pose change


func _init(h: StationHub, model_uid: String, get_model: Callable, changed := Callable()) -> void:
	hub = h
	uid = model_uid
	model_fn = get_model
	on_change = changed


func rec() -> Dictionary:
	return hub.col.model(uid)


func pose() -> Dictionary:
	var r := rec()
	return (r.get("pose", {}) as Dictionary) if not r.is_empty() else {}


func set_pose(p: Dictionary, persist := true) -> void:
	var r := rec()
	if r.is_empty():
		return
	var clean := Articulation.sanitize(String(r["kit"]), p)
	r["pose"] = clean
	var m = model_fn.call()
	if m is Node3D and is_instance_valid(m):
		ModelView.set_pose(m, clean)
	if persist:
		hub.col.save()
	if on_change.is_valid():
		on_change.call()


func groups() -> Array:
	var out := []
	var r := rec()
	if r.is_empty():
		return out
	for j in Articulation.joints(String(r["kit"])):
		var m := String(j["module"])
		if not out.has(m):
			out.append(m)
	return out


func panel(box: VBoxContainer) -> void:
	var r := rec()
	if r.is_empty():
		return
	var kit := String(r["kit"])
	StationHub.label(box, "Pose: only whole parts turn at their joints", true)
	var pr := StationHub.row(box)
	for name in Articulation.PRESETS:
		StationHub.button(pr, name, func():
			set_pose(Articulation.preset(kit, name))
			hub.refresh_panel())
	var mr := StationHub.row(box)
	StationHub.button(mr, "Copy left to right", func():
		set_pose(Articulation.mirror_pose(kit, pose(), "L"))
		hub.refresh_panel())
	StationHub.button(mr, "Copy right to left", func():
		set_pose(Articulation.mirror_pose(kit, pose(), "R"))
		hub.refresh_panel())
	StationHub.button(mr, "Reset", func():
		set_pose({})
		hub.refresh_panel())
	StationHub.label(box, "My poses", true)
	var sr := StationHub.row(box)
	var saved: Dictionary = r.get("poses", {})
	for i in SLOTS:
		var key := "Pose %d" % (i + 1)
		var have := saved.has(key)
		StationHub.button(sr, ("Load " if have else "Empty ") + str(i + 1), func():
			if have:
				set_pose(saved[key])
				hub.refresh_panel(), have)
	var wr := StationHub.row(box)
	for i in SLOTS:
		var key := "Pose %d" % (i + 1)
		StationHub.button(wr, "Save " + str(i + 1), func():
			var all: Dictionary = rec().get("poses", {})
			all[key] = pose().duplicate(true)
			rec()["poses"] = all
			hub.col.save()
			hub.say("Saved as " + key)
			hub.refresh_panel())
	var gl := groups()
	if gl.is_empty():
		return
	if group == "" or not gl.has(group):
		group = gl[0]
	StationHub.label(box, "Part group", true)
	var gr := StationHub.row(box)
	for g in gl:
		StationHub.button(gr, ("> " if g == group else "") + String(g), func():
			group = g
			hub.refresh_panel())
	for j in Articulation.joints(kit):
		if String(j["module"]) != group:
			continue
		var cur := Articulation.angles_of(pose(), j)
		for i in (j["axes"] as Array).size():
			var a: Dictionary = j["axes"][i]
			var jid := String(j["id"])
			var s := StationHub.slider(box, "%s %s (%d to %d deg)" % [String(j["kind"]).replace("_", " "), a["label"], int(a["min"]), int(a["max"])],
				float(cur[i]), float(a["min"]), float(a["max"]), func(v):
					var p := pose().duplicate(true)
					var ang := Articulation.angles_of(p, Articulation.joint(kit, jid))
					ang[i] = v
					p[jid] = ang
					set_pose(p, false))
			s.step = 0.5
			s.drag_ended.connect(func(_changed): hub.col.save())
