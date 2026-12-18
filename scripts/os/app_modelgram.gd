class_name AppModelgram
extends OsApp
## Modelgram: the hobby's photo network. A small simulated community (see Community) posts as game time passes; the
## player publishes photographs taken at the photography station. Everything is local.

## handle -> [name, interest, avatar colour]
const PEOPLE := {
	"fossil_fern": ["Fern", "dinosaur collector", Color("#7a9e5c")], "gunmetal_gus": ["Gus", "custom painter", Color("#7d8799")],
	"beastframe_bea": ["Bea", "mechanical animals", Color("#c2774b")], "nippers_ned": ["Ned", "clean cuts, every time", Color("#4f8fb3")],
	"sprue_queen": ["Ada", "kit stash keeper", Color("#a062a8")], "topcoat_tina": ["Tina", "matte everything", Color("#b85c6e")],
	"kitbash_kai": ["Kai", "kitbashing", Color("#c9a23f")], "pegleg_pia": ["Pia", "tight joints", Color("#4fa38f")],
	"glossy_gabe": ["Gabe", "gloss and light", Color("#5f7fd1")], "newbuilder_noor": ["Noor", "first kits", Color("#d1756f")],
}
## [author, kit, picture, game minutes before the game began, likes, caption, tags, comments]
const POSTS := [
	["fossil_fern", "rex", "cover", 95, 214, "Finally finished the big one. The jaw poses better than I hoped.", "#dinokit #rexhavoc #snapfit", [["sprue_queen", "That stance is perfect."], ["beastframe_bea", "Need this on my shelf."]]],
	["beastframe_bea", "panther", "cover", 260, 143, "Night hunter on the prowl.", "#beastframe #panther", [["nippers_ned", "Not a single gate mark. Respect."]]],
	["gunmetal_gus", "rhino", "side", 410, 98, "Side profile day. Thinking about a two tone repaint.", "#custompaint #wip", [["topcoat_tina", "Go matte. Trust me."]]],
	["nippers_ned", "wolf", "cover", 700, 187, "Started where everyone starts. Still love this wolf.", "#firstkit #wolfmech", [["fossil_fern", "The classic."], ["sprue_queen", "I have three of them."]]],
	["sprue_queen", "scorpion", "cover", 1500, 120, "Six legs, zero regrets.", "#arthropod #snapfit", [["gunmetal_gus", "Those pincers though."]]],
	["topcoat_tina", "hellhorn", "cover", 2100, 165, "Purple and bone. No notes.", "#dinokit #paintjob", [["fossil_fern", "Gorgeous."]]],
	["fossil_fern", "shatterback", "side", 3000, 88, "Armour plates on. Slow and unbothered.", "#dinokit", []],
	["beastframe_bea", "lion", "cover", 4300, 201, "Mane event.", "#beastframe #lion", [["nippers_ned", "Ha. Great build."]]],
]
const TAG_IDEAS := ["#snapfit", "#modelkit", "#firstbuild", "#custompaint", "#dinokit", "#beastframe", "#shelfdisplay", "#studioshot"]
const REPLIES := ["Great build!", "Love the colours.", "What a pose.", "Shelf goals."]
const TABS := ["Feed", "Explore", "Create", "Activity", "Profile"]
const ICONS := {"Feed": "home", "Explore": "search", "Create": "plus", "Activity": "bell", "Profile": "user"}

var page := "feed"
var chosen := ""                 # photo id being posted
var caption := ""
var tags := []
var draft_comment := ""


func title() -> String:
	return "Modelgram"


func back() -> bool:
	if page == "create" and chosen != "":
		chosen = ""
		return true
	if page != "feed":
		page = "feed"
		return true
	return false


static func decode(b64: String) -> Texture2D:
	var img := Image.new()
	if b64 == "" or img.load_jpg_from_buffer(Marshalls.base64_to_raw(b64)) != OK:
		return null
	return ImageTexture.create_from_image(img)


func _go(p: String) -> void:
	page = p
	chosen = ""
	os.refresh()


func build(root: VBoxContainer) -> void:
	var head := OsUi.flow(root)
	head.add_child(OsIcon.make("camera", 30, HobbyOs.APPS["modelgram"][3]))
	OsUi.label(head, "Modelgram", "Heading")
	for t in TABS:
		var b := OsUi.chip(head, t, page == t.to_lower(), _go.bind(t.to_lower()))
		b.icon = OsIcon.texture(ICONS[t], OsUi.TEXT, 16)
		b.name = "Tab" + t
	var body := OsUi.scroll(root)
	match page:
		"explore": _explore(body)
		"create": _create(body)
		"activity": _activity(body)
		"profile": _profile(body)
		_: _feed(body)


# ------------------------------------------------------------------ posts

## The player's posts and the community's, newest first, in one shape.
func posts() -> Array:
	var out := []
	var now := Time.get_unix_time_from_system()
	var s: Dictionary = col().social
	for p in eco().posts:
		var live := Economy.live(p, now)
		var key := "me%s" % str(p.get("id", 0))
		out.append({"key": key, "who": s["name"], "mine": true, "tex": decode(String(p.get("thumb", ""))), "likes": int(live["likes"]),
			"caption": String(p.get("caption", "")), "tags": String(p.get("tags", "")), "stamp": float(p.get("gt", 0.0)),
			"scene": ", ".join(PackedStringArray([String(p.get("env", "")), "" if String(p.get("platform", "None")) == "None" else String(p.get("platform", "")), "posed" if bool(p.get("posed", false)) else ""].filter(func(x): return x != ""))),
			"comments": (live["comments"] as Array).map(func(c): return [c["u"], c["text"]])})
	for i in POSTS.size():
		var d: Array = POSTS[i]
		out.append({"key": "c%d" % i, "who": d[0], "mine": false, "tex": AppMarket.art(d[1], d[2]), "likes": int(d[4]),
			"caption": d[5], "tags": d[6], "stamp": -float(d[3]), "comments": d[7]})
	for p in Community.posts(col().clock):
		p["tex"] = AppMarket.art(p["kit"], p["art"])
		out.append(p)
	out.sort_custom(func(a, b): return a["stamp"] > b["stamp"])
	return out


func _avatar(parent: Node, who: String, size_px: float) -> void:
	var c: Color = PEOPLE[who][2] if PEOPLE.has(who) else OsUi.ACCENT_DIM
	var a := Control.new()
	a.custom_minimum_size = Vector2(size_px, size_px)
	a.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	a.mouse_filter = Control.MOUSE_FILTER_IGNORE
	a.draw.connect(func():
		a.draw_circle(Vector2(size_px, size_px) / 2.0, size_px / 2.0, c)
		var f := OsUi.bold()
		a.draw_string(f, Vector2(0, size_px * 0.68), who.left(1).to_upper(), HORIZONTAL_ALIGNMENT_CENTER, size_px, int(size_px * 0.48), Color.WHITE))
	parent.add_child(a)


func _flip(book: String, key: String) -> void:
	var d: Dictionary = col().social[book]
	if d.has(key):
		d.erase(key)
	else:
		d[key] = true
	col().save()
	os.refresh()


func comment(key: String, text: String) -> void:
	if text.strip_edges() == "":
		return
	var d: Dictionary = col().social["comments"]
	if not d.has(key):
		d[key] = []
	d[key].append(text.strip_edges())
	col().save()
	os.refresh()


func _post(parent: Node, p: Dictionary) -> void:
	var s: Dictionary = col().social
	var key: String = p["key"]
	var c := OsUi.card(parent, OsUi.SURFACE, 10)
	var row := OsUi.hbox(c, 14)
	var w := clampf(os.size.x * 0.34, 260.0, 420.0)
	OsUi.picture(row, p["tex"], Vector2(w, w * 0.66))
	var v := OsUi.vbox(row, 6)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var who := OsUi.hbox(v)
	_avatar(who, p["who"], 32)
	var names := OsUi.vbox(who, 0)
	OsUi.label(names, p["who"]).add_theme_font_override("font", OsUi.bold())
	OsUi.label(names, os.ago(p["stamp"]) + ("" if p["mine"] or not PEOPLE.has(p["who"]) else "  -  " + PEOPLE[p["who"]][1]), "Muted")
	if not p["mine"]:
		OsUi.space(who)
		var following: Array = s["following"]
		OsUi.button(who, "Following" if following.has(p["who"]) else "Follow", func():
			if following.has(p["who"]):
				following.erase(p["who"])
			else:
				following.append(p["who"])
			col().save()
			os.refresh(), "" if following.has(p["who"]) else "Primary")
	OsUi.label(v, p["caption"], "", true)
	if p["tags"] != "":
		OsUi.label(v, p["tags"], "Accent", true)
	if String(p.get("scene", "")) != "":
		OsUi.label(v, "Set: " + String(p["scene"]), "", true)
	var bar := OsUi.hbox(v, 6)
	var liked: bool = s["liked"].has(key)
	var lb := OsUi.button(bar, str(int(p["likes"]) + (1 if liked else 0)), _flip.bind("liked", key), "Primary" if liked else "", true, "heart")
	lb.name = "Like_" + key
	var mine: Array = s["comments"].get(key, [])
	OsUi.button(bar, str((p["comments"] as Array).size() + mine.size()), func(): pass, "", true, "comment")
	var saved: bool = s["saved"].has(key)
	OsUi.button(bar, "Saved" if saved else "Save", _flip.bind("saved", key), "Primary" if saved else "", true, "bookmark").name = "Save_" + key
	for cm in (p["comments"] as Array).slice(-2):
		OsUi.label(v, "%s  %s" % [cm[0], cm[1]], "Muted", true)
	for t in mine.slice(-2):
		OsUi.label(v, "%s  %s" % [s["name"], t], "", true)
	var reply := OsUi.hbox(v, 6)
	var line := LineEdit.new()
	line.placeholder_text = "Add a comment"
	line.max_length = 80
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.text_submitted.connect(func(t): comment(key, t))
	reply.add_child(line)
	OsUi.button(reply, "Post", func(): comment(key, line.text))


func _feed(body: VBoxContainer) -> void:
	for p in posts():
		_post(body, p)


func _tile(g: GridContainer, p: Dictionary, size: float) -> void:
	var c := OsUi.card(g, OsUi.SURFACE, 6)
	OsUi.picture(c, p["tex"], Vector2(size, size * 0.72))
	var row := OsUi.hbox(c, 4)
	row.add_child(OsIcon.make("heart", 14))
	OsUi.label(row, str(int(p["likes"])), "Muted")
	OsUi.space(row)
	OsUi.label(row, p["who"], "Muted")


func _explore(body: VBoxContainer) -> void:
	var g := OsUi.grid(body, clampi(int((os.size.x - 90.0) / 220.0), 3, 5), 10)
	var all := posts().filter(func(p): return not p["mine"])
	all.sort_custom(func(a, b): return a["likes"] > b["likes"])
	for p in all:
		_tile(g, p, 150.0)


func _activity(body: VBoxContainer) -> void:
	var any := false
	for p in posts():
		if not p["mine"]:
			continue
		for cm in p["comments"]:
			any = true
			var c := OsUi.card(body, OsUi.SURFACE, 8)
			var row := OsUi.hbox(c)
			_avatar(row, cm[0], 26)
			OsUi.label(row, "%s commented: %s" % [cm[0], cm[1]], "", true)
			OsUi.label(row, os.ago(p["stamp"]), "Muted")
	if not any:
		OsUi.label(body, "Comments on your photographs will appear here.", "Muted")


func _profile(body: VBoxContainer) -> void:
	var s: Dictionary = col().social
	var head := OsUi.card(body, OsUi.SURFACE_2, 14)
	var row := OsUi.hbox(head, 18)
	_avatar(row, s["name"], 62)
	var v := OsUi.vbox(row, 2)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	OsUi.label(v, s["name"], "Heading")
	OsUi.label(v, s["bio"], "Muted", true)
	for stat in [["Posts", eco().posts.size()], ["Followers", eco().followers], ["Following", (s["following"] as Array).size()], ["Reputation", eco().reputation()]]:
		var box := OsUi.vbox(row, 0)
		box.alignment = BoxContainer.ALIGNMENT_CENTER
		OsUi.label(box, str(stat[1]), "Heading").horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		OsUi.label(box, stat[0], "Muted")
	OsUi.label(body, "Rank: %s.  Next: %s." % [eco().rank_name(), Progress.next(eco())], "Muted", true)
	var mine := posts().filter(func(p): return p["mine"])
	if mine.is_empty():
		OsUi.label(body, "No photographs published yet. Use Create to publish one.", "Muted")
		return
	var g := OsUi.grid(body, clampi(int((os.size.x - 90.0) / 220.0), 3, 5), 10)
	for p in mine:
		_tile(g, p, 150.0)


func _create(body: VBoxContainer) -> void:
	var waiting: Array = col().photos.filter(func(p): return not bool(p["posted"]))
	var photo := {}
	for p in waiting:
		if p["id"] == chosen:
			photo = p
	if photo.is_empty():
		OsUi.label(body, "Choose a photograph from your gallery", "Heading")
		if waiting.is_empty():
			OsUi.label(body, "Your gallery is empty. Take a photograph at the photography station, then come back.", "Muted", true)
			OsUi.button(body, "Go to the photography station", func(): hub().go("photo"), "Primary")
			return
		var g := OsUi.grid(body, clampi(int((os.size.x - 90.0) / 200.0), 3, 5), 10)
		for p in waiting:
			var c := OsUi.card(g, OsUi.SURFACE, 8)
			OsUi.picture(c, decode(p["thumb"]), Vector2(150, 120), false)
			OsUi.button(c, "Choose", func():
				chosen = p["id"]
				caption = ""
				tags = []
				os.refresh()).name = "Pick_" + String(p["id"])
		return
	var row := OsUi.hbox(body, 14)
	var w := clampf(os.size.x * 0.32, 240.0, 400.0)
	OsUi.picture(row, decode(photo["thumb"]), Vector2(w, w * 0.75), false)
	var v := OsUi.vbox(row, 8)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	OsUi.label(v, "New post", "Heading")
	var line := LineEdit.new()
	line.name = "Caption"
	line.placeholder_text = "Write a caption (optional)"
	line.max_length = 120
	line.text = caption
	line.text_changed.connect(func(t): caption = t)
	v.add_child(line)
	OsUi.label(v, "Hashtags (optional)", "Muted")
	var chips := OsUi.flow(v)
	for t in TAG_IDEAS:
		OsUi.chip(chips, t, tags.has(t), func():
			if tags.has(t):
				tags.erase(t)
			else:
				tags.append(t)
			os.refresh())
	if col().shared_before(photo):
		OsUi.label(v, "You already shared a shot just like this one. It can be posted, but it will not earn followers or money.", "Accent", true)
	elif int(col().social.get("shots", {}).get(photo["model"], 0)) >= Collection.PAID_SHOTS:
		OsUi.label(v, "Followers have seen plenty of this model. A new build will earn again.", "Accent", true)
	elif not col().social.get("kits_shot", {}).has(photo["kit"]):
		OsUi.label(v, "First picture of this kit: bonus followers.", "Accent", true)
	var actions := OsUi.hbox(v)
	OsUi.button(actions, "Publish", publish, "Primary").name = "Publish"
	OsUi.button(actions, "Choose another", func():
		chosen = ""
		os.refresh())


func publish() -> void:
	if col().upload(chosen, eco(), caption, " ".join(tags)):
		os.notify("Your photograph is on Modelgram")
		page = "feed"
		chosen = ""
		os.refresh()
