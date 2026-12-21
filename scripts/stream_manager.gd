class_name StreamManager
extends Node
## HobbyLive: the simulated livestream. One manager, owned by Main, fed by the workbench's real build events
## (a cut was made, two pieces seated, a gate was sanded clean, a step finished, the model completed).
## Every reward has a unique id and is paid once per build; the session dict is saved inside the workbench save.
## Nothing here records video or touches the network: viewers, chat and donations are small formulas and templates.

signal changed                                   # HUD refresh
signal earned(amount: float, label: String)      # one entry per payment; the HUD merges rapid ones
signal chat_line(user: String, text: String)
signal state_changed                             # live / paused / ended
signal notice(text: String)                      # small news for the HUD (new follower, surge, donation)
signal ended(summary: Dictionary)                # the player stopped a stream (finishing a model has its own card)

const CUT_VALUE := {"perfect": 1.0, "good": 0.5}
const JOIN_VALUE := 2.0
const FIX_VALUE := 0.5
const STEP_VALUE := 3.0
const STREAK_STEPS := [[25, 2.0], [15, 1.75], [10, 1.5], [5, 1.25], [0, 1.0]]
const REPEAT_FACTOR := 0.75                      # a kit built again pays a quarter less at the end
const OFFLINE_FACTOR := 0.35                     # finishing a kit without streaming still pays a little: nobody gets stuck
const NAMES := ["mecha_mia", "sprue_queen", "nippers_ned", "panel_liner", "snap_fit_sam", "topcoat_tina", "plastic_pete", "tiny_turret", "mochi_mecha",
	"ryuji_builds", "grey_primer", "hex_bolt", "kit_witch", "build_bot_9", "lowpoly_leo", "gate_gremlin", "glue_goblin", "decal_dan", "runner_rae", "snapfan_77"]
const MSG_DONATE := ["{u} donated ${d}: \"Great stream!\"", "{u} sent ${d}. Thanks for the show!", "{u} tipped ${d} for the craftsmanship."]

var eco: Economy
var s: Dictionary = {}                           # the saved session (see _fresh)
var chat: Array = []                             # [[user, text], ...] newest last, at most 6
var _rng := RandomNumberGenerator.new()
var _view_t := 0.0
var _chat_t := 4.0
var talk := StreamChat.new()
var _spoke := 0.0
var _event_t := 45.0
var _surge := 1.0                                # a passing crowd, fading back to 1
var _milestone_chat := 0


func _init() -> void:
	_rng.randomize()


static func _fresh(kit: String, parts: int, steps: int) -> Dictionary:
	return {"live": false, "paused": false, "kit": kit, "parts": parts, "steps": steps, "t": 0.0, "paid": {}, "streak": 0, "best": 0,
		"money": 0.0, "paid_out": 0, "actions": 0.0, "donations": 0.0, "payout": 0.0, "fol": 0.0, "fol_paid": 0, "viewers": 0, "peak": 0,
		"joins": 0, "steps_done": 0, "q_sum": 0.0, "q_n": 0, "done": false, "scale": 1.0, "repeat": 0, "bonus_f": 0,
		"followers_start": 0, "money_start": 0, "view_sum": 0.0, "view_t": 0.0, "painted": 0, "progress_start": 0.0, "highlights": []}


# ------------------------------------------------------------------ pure economy maths (also used by the simulation test)

static func ref_cost(kit: String) -> float:
	return maxf(float(KitDefs.get_def(kit)["price"]), 150.0)          # the free starter kit is valued like the cheapest paid one


## Ratio of the kit's cost that a finished stream pays in total (actions, streak, donations and the completion payout together).
static func target_ratio(score: float) -> float:
	var pts := [[0.0, 1.0], [50.0, 1.0], [65.0, 1.08], [75.0, 1.38], [85.0, 1.6], [95.0, 1.95], [100.0, 2.1]]
	for i in range(1, pts.size()):
		if score <= pts[i][0]:
			var a: Array = pts[i - 1]
			var b: Array = pts[i]
			return lerpf(a[1], b[1], (score - a[0]) / (b[0] - a[0]))
	return 2.1


static func target_total(kit: String, score: float, built_before: int) -> float:
	var t := ref_cost(kit) * target_ratio(score)
	return t * (REPEAT_FACTOR if built_before > 0 else 1.0)


## What one beginner-kit action is multiplied by so a kit's per-action money suits its price and size.
static func kit_scale(kit: String, parts: int, steps: int) -> float:
	var base := parts * 0.8 + (parts - 1) * JOIN_VALUE + steps * STEP_VALUE        # expected unscaled actions of a good build
	return minf(ref_cost(kit) * 1.45 * 0.55 / (base * 1.4), 5.0)


static func streak_mult(n: int) -> float:
	for r in STREAK_STEPS:
		if n >= int(r[0]):
			return float(r[1])
	return 1.0


static func follower_target(parts: int, score: float, followers_now: int) -> int:
	var sf := 1.6 if score >= 95.0 else (1.25 if score >= 85.0 else (1.0 if score >= 70.0 else 0.6))
	return int(round((8.0 + parts * 0.3) * sf + followers_now * 0.03))


# ------------------------------------------------------------------ session control

func is_live() -> bool:
	return bool(s.get("live", false))


func is_paused() -> bool:
	return is_live() and bool(s.get("paused", false))


func is_active() -> bool:
	return is_live() and not bool(s.get("paused", false))


## Begin (or resume a saved) stream for the build in front of the player.
func start(kit: String, parts: int, steps: int, built_before: int, seeded: Array) -> void:
	if is_live():
		resume()
		return
	if s.is_empty() or String(s.get("kit", "")) != kit or bool(s.get("done", false)):
		s = _fresh(kit, parts, steps)
	elif not (s["paid"] as Dictionary).is_empty():
		pass                                      # a stopped stream of this build: its paid ids stay paid (no duplicate rewards)
	s["live"] = true
	s["paused"] = false
	s["parts"] = parts
	s["steps"] = steps
	s["scale"] = kit_scale(kit, parts, steps)
	s["repeat"] = built_before
	if s["t"] == 0.0:
		s["followers_start"] = eco.followers
		s["money_start"] = eco.money
		s["progress_start"] = progress()
	for id in seeded:                             # things already finished before going live are not paid retroactively
		s["paid"][id] = true
	_retarget(true)
	_event_t = _rng.randf_range(35.0, 60.0)
	_talk("start")
	state_changed.emit()
	changed.emit()


func pause() -> void:
	if is_active():
		s["paused"] = true
		state_changed.emit()
		changed.emit()


func resume() -> void:
	if is_paused():
		s["paused"] = false
		state_changed.emit()
		changed.emit()


## Ends the stream without finishing the model. The paid ids are kept, so restarting cannot pay anything twice.
func end(save_history := true) -> Dictionary:
	if not is_live():
		return {}
	s["live"] = false
	s["paused"] = false
	var r := summary()
	if save_history and float(s["t"]) > 20.0:
		_log_history(r, false)
	state_changed.emit()
	changed.emit()
	ended.emit(r)
	return r


func export_state() -> Dictionary:
	return s.duplicate(true)


## Restoring a save: a stream that was live comes back paused (nothing runs while the game is closed).
func import_state(d: Dictionary) -> void:
	s = d.duplicate(true) if not d.is_empty() else {}
	if s.is_empty():
		return
	for k in ["paid"]:
		if not (s.get(k) is Dictionary):
			s[k] = {}
	var base := _fresh(String(s.get("kit", "")), int(s.get("parts", 1)), int(s.get("steps", 1)))
	for k in base:
		if not s.has(k):
			s[k] = base[k]
	if bool(s["live"]):
		s["paused"] = true
	state_changed.emit()
	changed.emit()


func reset_session() -> void:
	s = {}
	_surge = 1.0
	talk = StreamChat.new()
	chat.clear()
	state_changed.emit()
	changed.emit()


# ------------------------------------------------------------------ build events

func on_cut(id: String, result: String) -> void:
	if not _can_pay("cut:" + id):
		return
	match result:
		"perfect", "good":
			_pay(CUT_VALUE[result], "cut", result == "perfect")
			s["q_sum"] += 1.0 if result == "perfect" else 0.9
			if result == "perfect":
				_streak_up()
			_talk("cut_good", 0.45)
		_:
			s["q_sum"] += {"rough": 0.55, "close": 0.5}.get(result, 0.3)
			if result == "rough" or result == "close" or result == "damage":
				_streak_break()
			_talk("cut_bad", 0.6)
	s["q_n"] += 1
	_retarget(false)


func on_correct(id: String) -> void:
	if not _can_pay("fix:" + id):
		return
	_pay(FIX_VALUE, "fix", false)
	s["q_sum"] += 0.25                            # a corrected nub makes up some of the lost craftsmanship
	_talk("fix", 0.5)
	_retarget(false)


func on_join(id: String) -> void:
	if not _can_pay("join:" + id):
		return
	_pay(JOIN_VALUE, "join", true)
	s["joins"] += 1
	_streak_up()
	_talk("join", 0.35)
	_retarget(false)
	var pc := int(progress() * 100.0)
	for mark in [75, 50, 25]:
		if pc >= mark and _can_pay("mark:%d" % mark):
			_talk("progress", 1.0, {"n": str(mark)})
			_highlight("Reached %d percent" % mark)
			break


func on_step(id: String, part_name := "") -> void:
	if not _can_pay("step:" + id):
		return
	_pay(STEP_VALUE, "step", true, 0.4)
	s["steps_done"] += 1
	var part := part_name.to_lower() if part_name != "" else "build"
	if "leg" in part:
		_talk("legs")
	elif "head" in part:
		_talk("head")
	else:
		_talk("step", 1.0, {"part": part})
	_highlight("Finished the %s" % part)
	_retarget(false)


## A module was fully sprayed while live. Company and an audience, no money.
func on_paint(id: String, part_name: String, colour: String, colours_used: int) -> void:
	if not _can_pay("paint:" + id):
		return
	s["painted"] = int(s.get("painted", 0)) + 1
	_talk("paint_many" if colours_used >= 3 and _rng.randf() < 0.6 else "paint", 1.0, {"part": part_name.to_lower(), "colour": colour})
	_highlight("Painted the %s" % part_name.to_lower())
	_retarget(false)


## The last piece is on. Finishes the stream, pays the completion payout. `score` is the build score 0-100.
func on_complete(score: float, rating: String, quality: Dictionary, secs: int) -> Dictionary:
	var kit := String(s.get("kit", ""))
	if not is_live() or bool(s.get("done", false)) or kit == "":
		return {}
	s["done"] = true
	var target := target_total(kit, score, int(s["repeat"]))
	var got := float(s["actions"]) + float(s["donations"])
	var payout := maxf(ref_cost(kit) * 0.06, target - got)
	s["payout"] = payout
	_credit(payout)
	var ft := follower_target(int(s["parts"]), score, int(s["followers_start"]))
	var bonus := maxi(0, ft - int(s["fol_paid"]))
	if score >= 95.0:
		bonus += 2                                 # excellent craftsmanship: a few viewers follow on the spot
	_give_followers(bonus)
	s["bonus_f"] = bonus
	s["live"] = false
	s["paused"] = false
	var r := summary()
	r["score"] = int(round(score))
	r["rating"] = rating
	r["secs"] = secs
	s["result"] = r.duplicate()
	_highlight("Completed the model")
	r = summary().merged(r)
	_talk("complete" if talk.flags.has("repeat") else "first_complete")
	_log_history(r, true)
	state_changed.emit()
	changed.emit()
	return r


## Finishing a kit without a stream: a small payout only, and the player is told about it.
static func offline_payout(kit: String, score: float, built_before: int) -> int:
	return int(round(target_total(kit, score, built_before) * OFFLINE_FACTOR))


func summary() -> Dictionary:
	return {"kit": s.get("kit", ""), "t": int(float(s.get("t", 0.0))), "money": float(s.get("money", 0.0)), "actions": float(s.get("actions", 0.0)),
		"donations": float(s.get("donations", 0.0)), "payout": float(s.get("payout", 0.0)), "followers": int(s.get("fol_paid", 0)),
		"peak": int(s.get("peak", 0)), "best": int(s.get("best", 0)), "streak": int(s.get("streak", 0)), "viewers": int(s.get("viewers", 0)),
		"steps": int(s.get("steps_done", 0)), "joins": int(s.get("joins", 0)),
		"average": int(round(float(s.get("view_sum", 0.0)) / maxf(float(s.get("view_t", 0.0)), 0.001))), "done": bool(s.get("done", false)),
		"progress_start": int(round(float(s.get("progress_start", 0.0)) * 100.0)), "progress": int(round(progress() * 100.0)),
		"painted": int(s.get("painted", 0)), "highlights": (s.get("highlights", []) as Array).duplicate()}


# ------------------------------------------------------------------ rewards

func _can_pay(id: String) -> bool:
	if not is_active() or eco == null:
		return false
	if (s["paid"] as Dictionary).has(id):
		return false
	s["paid"][id] = true
	return true


func _pay(base: float, kind: String, donate_ok: bool, donate_chance := 0.0) -> void:
	if Profile.sandbox():
		return
	var amt: float = base * float(s["scale"]) * streak_mult(int(s["streak"]))
	if amt <= 0.0:
		return
	s["actions"] += amt
	_credit(amt)
	earned.emit(amt, kind)
	# followers arrive with progress, in proportion to what the action was worth
	var expected := float(s["parts"]) * 0.8 + (float(s["parts"]) - 1.0) * JOIN_VALUE + float(s["steps"]) * STEP_VALUE
	var score_guess := 60.0 + 40.0 * _quality()
	var ft := float(follower_target(int(s["parts"]), score_guess, int(s["followers_start"])))
	s["fol"] += ft * 0.55 * base / expected
	var whole := int(s["fol"]) - int(s["fol_paid"])
	if whole > 0:
		_give_followers(whole)
	if donate_ok:
		var p := (0.03 + 0.0004 * int(s["viewers"])) * (1.0 if int(s["streak"]) >= 5 else 0.6)
		_donate(maxf(p, donate_chance))


func _donate(chance: float) -> void:
	if Profile.sandbox() or _rng.randf() > minf(chance, 0.5):
		return
	var cap := target_total(String(s["kit"]), 100.0, 0) * 0.08 * (0.75 if int(s["repeat"]) > 0 else 1.0)
	if float(s["donations"]) >= cap:
		return
	var unit := float(s["scale"]) * 1.0
	var d: float = snappedf(unit * [1.0, 1.0, 2.0, 3.0, 5.0][_rng.randi() % 5], 0.5)
	d = minf(d, cap - float(s["donations"]))
	if d < 0.5:
		return
	s["donations"] += d
	_credit(d)
	earned.emit(d, "donation")
	_highlight("A viewer donated $%d" % int(ceil(d)))
	_note("Donation received")
	var line: String = MSG_DONATE[_rng.randi() % MSG_DONATE.size()]
	_say("system", line.replace("{u}", NAMES[_rng.randi() % NAMES.size()]).replace("{d}", ("%.2f" % d) if d != floorf(d) else "%d" % int(d)))


## Money is kept fractional in the session and credited to the wallet in whole dollars, so cents are never lost or paid twice.
func _credit(amount: float) -> void:
	if Profile.sandbox():                       # streaming in Sandbox is company, not income
		return
	s["money"] += amount
	var whole := int(floor(float(s["money"]))) - int(s["paid_out"])
	if whole > 0:
		eco.money += whole
		s["paid_out"] += whole
		eco.stream_meta["earned"] = float(eco.stream_meta.get("earned", 0.0)) + whole
		eco.mark_dirty()


func _give_followers(n: int) -> void:
	if n <= 0 or Profile.sandbox():
		return
	s["fol_paid"] += n
	var before := eco.followers
	eco.followers += n
	_note("+%d follower%s" % [n, "" if n == 1 else "s"])
	_talk("follow", 0.15)
	for mark in [10, 25, 50, 100, 200, 400]:
		if before < mark and eco.followers >= mark:
			_note("Community milestone: %d followers" % mark)
			_highlight("Reached %d followers" % mark)
	eco.stream_meta["followers"] = int(eco.stream_meta.get("followers", 0)) + n
	eco.mark_dirty()


func _streak_up() -> void:
	s["streak"] += 1
	s["best"] = maxi(int(s["best"]), int(s["streak"]))
	if int(s["streak"]) in [5, 10, 15, 25]:
		_talk("streak", 1.0, {"n": str(int(s["streak"]))})
		if int(s["streak"]) >= 10:
			_highlight("Streak of %d" % int(s["streak"]))
		_donate(0.3)


func _streak_break() -> void:
	s["streak"] = 0                                # money already earned is never touched


func _quality() -> float:
	return 0.85 if int(s["q_n"]) == 0 else clampf(float(s["q_sum"]) / float(s["q_n"]), 0.0, 1.0)


func progress() -> float:
	var denom := maxf(float(int(s.get("parts", 2)) - 1), 1.0)
	return clampf(float(s.get("joins", 0)) / denom, 0.0, 1.0)


# ------------------------------------------------------------------ audience

## Viewers follow followers, difficulty, progress, quality, streak and milestones; time alone adds nothing.
func viewer_target() -> float:
	var base := 2.0 + eco.followers * 0.3
	var diff := 1.0 + float(s.get("parts", 30)) / 100.0 * 0.3
	var pr := 0.7 + 0.6 * progress()
	var q := 0.8 + 0.4 * _quality()
	var st := 1.0 + 0.04 * minf(float(s.get("streak", 0)), 25.0)
	var ms := 1.0 + 0.04 * float(s.get("steps_done", 0))
	# popularity of the kit, the streamer's standing, a long friendly stream, paintwork and variety; time never takes away
	var pop := 1.0 + 0.1 * clampf((ref_cost(String(s.get("kit", "wolf"))) - 150.0) / 200.0, 0.0, 2.0) if s.get("kit", "") != "" else 1.0
	var rep := 1.0 + minf(eco.reputation() / 1000.0, 0.3)
	var dur := 1.0 + 0.15 * clampf(float(s.get("t", 0.0)) / 900.0, 0.0, 1.0)
	var paint := 1.0 + 0.03 * minf(float(s.get("painted", 0)), 6.0)
	var kinds := {}
	for h in eco.stream_meta.get("history", []):
		kinds[h.get("kit", "")] = true
	var variety := 1.0 + 0.02 * minf(float(kinds.size()), 8.0)
	return base * diff * pr * q * st * ms * pop * rep * dur * paint * variety * _surge


func _retarget(instant: bool) -> void:
	var tgt := viewer_target()
	var cur := float(s.get("viewers", 0))
	var v := tgt if instant or cur == 0.0 else lerpf(cur, tgt, 0.35)
	s["viewers"] = maxi(1, int(round(v * _rng.randf_range(0.94, 1.06))))
	s["peak"] = maxi(int(s["peak"]), int(s["viewers"]))
	changed.emit()


func _process(delta: float) -> void:
	if not is_active():
		return
	s["t"] += delta
	s["view_sum"] = float(s.get("view_sum", 0.0)) + float(s.get("viewers", 0)) * delta
	s["view_t"] = float(s.get("view_t", 0.0)) + delta
	_surge = move_toward(_surge, 1.0, delta * 0.012)
	_event_t -= delta
	if _event_t <= 0.0:
		_event_t = _rng.randf_range(55.0, 110.0)
		_happening()
	_view_t -= delta
	_chat_t -= delta
	if _view_t <= 0.0:
		_view_t = 2.5
		_retarget(false)
	if _chat_t <= 0.0:
		_chat_t = _rng.randf_range(9.0, 18.0)
		_talk("ambient")
	if int(s["t"]) != int(float(s["t"]) - delta):
		changed.emit()


## The workshop cat showed up or was petted: one viewer remarks on it. False when nobody is watching.
func cat_moment(pet_name: String, petted: bool) -> bool:
	if not is_active():
		return false
	var lines := ["aww, %s gets pets", "%s is purring, I can hear it", "best moderator: %s"] if petted \
		else ["is that a cat?? hi %s", "%s spotted!", "%s just stole the show", "the carton belongs to %s now"]
	var users := ["mika_builds", "nubline", "GateTrimmer", "softbrush", "kitstack"]
	var line: String = lines[_rng.randi() % (lines.size() - (0 if petted else 1))]
	_push(users[_rng.randi() % users.size()], line % pet_name)
	return true


# ------------------------------------------------------------------ chat

## A line from the audience about something that just happened. Small talk keeps a gap between lines; news does not.
func _talk(event: String, chance := 1.0, extra := {}) -> void:
	if _rng.randf() > chance:
		return
	var now := Time.get_ticks_msec() / 1000.0
	if event in ["cut_good", "cut_bad", "join", "ambient", "fix"] and now - _spoke < 2.5:
		return
	var line := talk.pick(event, extra, now)
	if not line.is_empty():
		_spoke = now
		_push(line[0], line[1])


func _say(_kind: String, text: String) -> void:
	_push("HobbyLive", text)


func _push(user: String, text: String) -> void:
	chat.append([user, text])
	if chat.size() > 6:
		chat.pop_front()
	chat_line.emit(user, text)


func _note(text: String) -> void:
	notice.emit(text)


func _highlight(text: String) -> void:
	var h: Array = s.get("highlights", [])
	if not h.has(text):
		h.append(text)
	while h.size() > 6:
		h.pop_front()
	s["highlights"] = h


## Something unexpected every minute or two. None of these pay anything.
func _happening() -> void:
	var meta := eco.stream_meta
	var kinds := ["question", "surge", "follow_chat"]
	if int(meta.get("streams", 0)) > 0:
		kinds.append_array(["return", "return"])
	if talk.vars.has("want"):
		kinds.append("request")
	match kinds[_rng.randi() % kinds.size()]:
		"surge":
			_surge = 1.4
			_retarget(false)
			_note("Audience surge")
			_talk("surge")
			_highlight("Audience surge at %d:%02d" % [int(s["t"]) / 60, int(s["t"]) % 60])
		"return":
			_note("A regular is back")
			_talk("return")
		"request":
			_note("Viewer request")
			_talk("request", 1.0, {"other": talk.vars["want"]})
		"follow_chat":
			_talk("ambient")
		_:
			_talk("question")


func _log_history(r: Dictionary, finished: bool) -> void:
	var meta := eco.stream_meta
	meta["streams"] = int(meta.get("streams", 0)) + 1
	var hist: Array = meta.get("history", [])
	hist.push_front({"kit": r.get("kit", ""), "money": snappedf(float(r.get("money", 0.0)), 0.01), "followers": r.get("followers", 0), "peak": r.get("peak", 0),
		"best": r.get("best", 0), "average": r.get("average", 0), "t": r.get("t", 0), "done": finished, "rating": r.get("rating", ""), "at": Time.get_unix_time_from_system()})
	if hist.size() > 10:
		hist.resize(10)
	meta["history"] = hist
	eco.mark_dirty()
