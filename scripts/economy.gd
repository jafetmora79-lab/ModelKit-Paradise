class_name Economy
extends RefCounted
## The money / followers loop. Photos become posts; a post's likes, comments, followers and cash
## arrive over REAL time (so the feed keeps growing, even between visits).

const SAVE_PATH := "user://save.json"
const TAU := 40.0            # seconds: a post has earned ~63% of its final reach after this long
const MAX_POSTS := 24
const USERS := ["mecha_mia", "sprue_queen", "nippers_ned", "panel_liner", "snap_fit_sam", "topcoat_tina", "plastic_pete",
	"tiny_turret", "mochi_mecha", "ryuji_builds", "grey_primer", "hex_bolt", "kit_witch", "build_bot_9", "lowpoly_leo"]
const GREAT := ["Those panel lines are SO clean.", "Okay this is unreal.", "Instant follow.", "The lighting on this is perfect.",
	"Where do I get this kit?!", "Display shelf material.", "This belongs in a catalogue.", "Heavy respect for that finish."]
const GOOD := ["Looks great!", "Love the colours.", "Nice build, nice angle.", "Clean snap fit, well done.", "That pose though.", "Solid work."]
const MEH := ["Cool kit!", "Nice start - try a different angle next time.", "Needs better lighting but I like it.",
	"Paint it next time, it will pop!", "Not bad!", "Welcome to the hobby :)"]

var money := 100
var followers := 0
var kits_built := 0
var job_rep := 0             # reputation earned from commissions
var owned: Array = ["wolf"]
var posts: Array = []        # newest first
var stream_meta := {"name": "Builder", "earned": 0.0, "followers": 0, "streams": 0, "history": []}   # HobbyLive lifetime numbers
var legacy_modelgram_income := false        # the old photo post payouts; off while HobbyLive is the income (posts are kept)
var _dirty := false
var _save_timer := 0.0


## Build a post from a finished photo. `thumb_b64` is a base64 JPG, `info` carries kit/backdrop/angle/score data.
func add_post(info: Dictionary) -> Dictionary:
	var stars := int(info.get("stars", 1))
	var mult: float = [0.4, 0.7, 1.0, 1.6, 2.6][clampi(stars, 1, 5) - 1]
	var likes := int(round((15.0 + followers * 0.35) * mult * randf_range(0.8, 1.25)))
	var follow := int(round(likes * 0.18)) + (3 if stars >= 4 else 0)
	var cash := stars * 15 + int(likes * 0.4)
	var reward := float(info.get("reward", 1.0))           # 0 for a repeat of a picture already on the feed
	likes = int(round(likes * maxf(reward, 0.1)))
	follow = int(round(follow * reward))
	cash = int(round(cash * reward))
	var post := {
		"id": Time.get_ticks_usec(), "t": Time.get_unix_time_from_system(),
		"kit": info.get("kit", ""), "caption": info.get("caption", ""), "stars": stars, "score": info.get("score", 0),
		"breakdown": info.get("breakdown", []), "backdrop": info.get("backdrop", 0), "angle": info.get("angle", 0),
		"env": info.get("env", ""), "platform": info.get("platform", "None"), "posed": bool(info.get("posed", false)),
		"thumb": info.get("thumb", ""), "tags": info.get("tags", ""), "gt": info.get("gt", 0.0),
		"likes_final": likes, "follow_final": follow, "money_final": cash,
		"credited_f": 0, "credited_m": 0, "comments": info.get("reactions", _make_comments(stars, bool(info.get("painted", false)))),
	}
	posts.push_front(post)
	if posts.size() > MAX_POSTS:
		posts.resize(MAX_POSTS)
	if reward > 0.0 and bool(info.get("first", true)):
		kits_built += 1
	_dirty = true
	save()
	return post


func _make_comments(stars: int, painted: bool) -> Array:
	var pool: Array = GREAT if stars >= 5 else (GOOD if stars >= 3 else MEH)
	var n := clampi(stars + randi_range(0, 2), 2, 6)
	var out: Array = []
	var users := USERS.duplicate()
	users.shuffle()
	for i in n:
		var text: String = pool[randi() % pool.size()]
		if not painted and stars <= 3 and i == 0:
			text = "Paint it next time, it will pop!"
		out.append({"u": users[i], "text": text, "at": randf_range(4.0, 110.0)})
	out.sort_custom(func(a, b): return a["at"] < b["at"])
	return out


static func progress(age: float) -> float:
	return 1.0 - exp(-maxf(age, 0.0) / TAU)


## Current visible numbers of one post.
static func live(post: Dictionary, now: float) -> Dictionary:
	var age := now - float(post["t"])
	var p := progress(age)
	var shown: Array = []
	for c in post["comments"]:
		if age >= float(c["at"]):
			shown.append(c)
	return {"likes": int(post["likes_final"] * p), "followers": int(post["follow_final"] * p),
		"money": int(post["money_final"] * p), "comments": shown, "age": age, "done": p > 0.985}


## Credits the followers / money earned so far. Call about once a second. Returns true if anything changed.
func tick(delta: float) -> bool:
	var now := Time.get_unix_time_from_system()
	var changed := false
	for post in (posts if legacy_modelgram_income else []):
		var l := live(post, now)
		var df: int = l["followers"] - int(post["credited_f"])
		var dm: int = l["money"] - int(post["credited_m"])
		if df > 0 or dm > 0:
			followers += maxi(df, 0)
			money += maxi(dm, 0)
			post["credited_f"] = l["followers"]
			post["credited_m"] = l["money"]
			changed = true
			_dirty = true
	_save_timer += delta
	if _dirty and _save_timer > 5.0:
		save()
	return changed


func mark_dirty() -> void:
	_dirty = true


## Builder reputation and rank. PROVISIONAL (phase 10 owns the real career rules): reputation grows with finished kits and followers.
const RANKS := [[0, "Beginner"], [30, "Hobbyist"], [100, "Experienced Builder"], [250, "Collector"], [600, "Master Builder"]]


func reputation() -> int:
	return kits_built * 10 + followers / 5 + job_rep


func rank_name() -> String:
	var name: String = RANKS[0][1]
	for r in RANKS:
		if reputation() >= int(r[0]):
			name = r[1]
	return name


## Erase all progress (title screen "New game", after a confirmation).
func reset_all() -> void:
	money = 100
	followers = 0
	kits_built = 0
	job_rep = 0
	owned = ["wolf"]
	posts = []
	stream_meta = {"name": "Builder", "earned": 0.0, "followers": 0, "streams": 0, "history": []}
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Profile.path("save.json")))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Profile.path("collection.json")))
	for id in KitDefs.IDS:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Profile.build(id)))
	_dirty = false


static func has_save() -> bool:
	return Profile.has_save(Profile.mode)


func has_kit(id: String) -> bool:
	return Profile.sandbox() or owned.has(id)


## Sandbox has no prices and no follower gates: these three are the only places that know it.
func afford(price: int) -> bool:
	return Profile.sandbox() or money >= price


func spend(price: int) -> void:
	if not Profile.sandbox():
		money -= price


func meets(need_followers: int) -> bool:
	return Profile.sandbox() or followers >= need_followers


## Returns "" on success, else the reason it failed.
func buy_kit(id: String, price: int, need_followers: int) -> String:
	if has_kit(id):
		return "Already yours"
	if followers < need_followers:
		return "Needs %d followers" % need_followers
	if money < price:
		return "Needs $%d" % price
	money -= price
	owned.append(id)
	save()
	return ""


func save() -> void:
	_save_timer = 0.0
	_dirty = false
	var f := FileAccess.open(Profile.path("save.json"), FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"money": money, "followers": followers, "kits_built": kits_built, "job_rep": job_rep, "owned": owned, "posts": posts, "stream": stream_meta}))


func load_save() -> void:
	if not FileAccess.file_exists(Profile.path("save.json")):
		return
	var f := FileAccess.open(Profile.path("save.json"), FileAccess.READ)
	var data = JSON.parse_string(f.get_as_text())
	if data is Dictionary:
		money = int(data.get("money", money))
		followers = int(data.get("followers", followers))
		kits_built = int(data.get("kits_built", kits_built))
		job_rep = int(data.get("job_rep", 0))
		var o = data.get("owned", ["wolf"])
		if o is Array and not o.is_empty():
			owned = o
		var sm = data.get("stream", {})
		if sm is Dictionary:
			for k in sm:
				stream_meta[k] = sm[k]
		var p = data.get("posts", [])
		if p is Array:
			posts = p
